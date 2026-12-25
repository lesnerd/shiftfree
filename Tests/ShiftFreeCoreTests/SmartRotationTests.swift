import XCTest
#if SWIFT_PACKAGE
@testable import ShiftFreeCore
#endif

final class SmartRotationTests: XCTestCase {
    let job = Job(name: "Private Hospital", timeZone: "UTC")
    let start = ISO8601DateFormatter().date(from: "2026-01-01T12:00:00Z")!

    func testPresetsCoverOneCompleteCycle() throws {
        let plans: [(RotationPreset, Int, Int, Double)] = [
            (.four, 8, 4, 48), (.mixed, 8, 4, 48), (.dupont, 28, 14, 168),
            (.panama, 14, 7, 84), (.twoOff, 3, 1, 24), (.fourOff, 5, 1, 24), (.custom, 4, 3, 24)
        ]
        for (preset, days, count, hours) in plans {
            let pattern = RotationPattern(preset)
            XCTAssertEqual(pattern.cycle.count, days)
            let shifts = try pattern.shifts(job: job, from: start, position: 0, days: days)
            XCTAssertEqual(shifts.count, count)
            XCTAssertEqual(shifts.reduce(0) { $0 + $1.paidHours }, hours)
            let year = try pattern.shifts(job: job, from: start, position: 0, days: 366)
            XCTAssertTrue(zip(year, year.dropFirst()).allSatisfy { $0.end <= $1.start })
            let shared = try XCTUnwrap(RotationPattern(invitation: "ShiftFree\n\(pattern.link)\nhttps://apps.apple.com/app/id6843361383"))
            XCTAssertEqual(try shared.shifts(job: job, from: start, position: 0, days: days).map(\.start), shifts.map(\.start))
        }
    }

    func testPhaseAndBreaks() throws {
        var pattern = RotationPattern(.mixed)
        pattern.night.unpaid = 45
        let shifts = try pattern.shifts(job: job, from: start, position: 3, days: 6)
        XCTAssertEqual(shifts.map(\.band), [.night, .day])
        XCTAssertEqual(shifts.first?.paidHours, 11.25)
        XCTAssertEqual(shifts.first?.start, start.addingTimeInterval(7 * 3600))
        XCTAssertEqual(shifts.last?.start, start.addingTimeInterval((5 * 24 - 5) * 3600))
        XCTAssertEqual(RotationPattern(invitation: pattern.link)?.night.unpaid, 45)
        XCTAssertThrowsError(try pattern.shifts(job: job, from: start, position: 8, days: 6))
        XCTAssertThrowsError(try pattern.shifts(job: job, from: start, position: 0, days: 367))
    }

    func testPhaseIsRestoredPrivatelyAcrossDST() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let spring = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-07T15:00:00Z"))
        let original = RotationPattern(.mixed)
        let saved = original.anchored(at: spring, position: 2, in: zone)
        let restored = try JSONDecoder().decode(RotationPattern.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(restored.position(at: spring, in: zone), 2)
        XCTAssertEqual(restored.position(at: spring.addingTimeInterval(23 * 3600), in: zone), 3)
        XCTAssertEqual(restored.position(at: spring.addingTimeInterval(-3 * 86400), in: zone), 7)
        XCTAssertEqual(saved.link, original.link)
        XCTAssertEqual(RotationPattern(invitation: saved.link)?.position(at: spring, in: zone), 0)
    }

    func testOnlyUsedClockFieldsAreShared() {
        var pattern = RotationPattern(.four)
        pattern.night.start = 1234
        XCTAssertEqual(pattern.link, "shiftfree://rotation/1/DDDDOOOO/420-1140-0")
        XCTAssertFalse(pattern.link.contains("1234"))
        for invalid in ["", "shiftfree://rotation/2/DO/420-1140-0", "shiftfree://rotation/1/OO/",
                        "shiftfree://rotation/1/FO/0-720-0", "shiftfree://rotation/1/DO/0-1440-0",
                        "shiftfree://rotation/1/NO/9999999999999999999-0-0", "shiftfree://rotation/1/DO/100-150-50",
                        "shiftfree://rotation/1/X/420-1140-0", pattern.link + "?extra", pattern.link + "/1-2-0",
                        "shiftfree://rotation/1/" + String(repeating: "D", count: 367) + "/420-1140-0"] {
            XCTAssertNil(RotationPattern(invitation: invalid), invalid)
        }
    }

    func testOverlapOnCycleBoundaryRejected() {
        var pattern = RotationPattern(.mixed)
        pattern.cycle = [.day, .off, .night]
        pattern.night.end = 480
        XCTAssertFalse(pattern.valid)
        XCTAssertNil(RotationPattern(invitation: pattern.link))
        pattern.night.end = 420
        XCTAssertTrue(pattern.valid)
    }

    func testDSTAndMissingLocalTime() throws {
        let local = Job(name: "Job", timeZone: "America/New_York")
        let spring = ISO8601DateFormatter().date(from: "2026-03-07T15:00:00Z")!
        let fall = ISO8601DateFormatter().date(from: "2026-10-31T15:00:00Z")!
        var pattern = RotationPattern(.mixed)
        pattern.cycle = [.night]
        let nights = try pattern.shifts(job: local, from: spring, position: 0, days: 2)
        XCTAssertEqual(nights.map(\.paidHours), [11, 12])
        XCTAssertEqual(try pattern.shifts(job: local, from: fall, position: 0, days: 1).first?.paidHours, 13)
        pattern.night.end = 150
        XCTAssertThrowsError(try pattern.shifts(job: local, from: spring, position: 0, days: 1))
    }

    func testBatchSkipsLeaveOtherJobsAndRecordedTime() throws {
        let shifts = try RotationPattern(.mixed).shifts(job: job, from: start, position: 0, days: 4)
        var archive = Archive()
        let other = Job(name: "Other", timeZone: "UTC")
        archive.jobs = [job, other]
        archive.shifts = [shifts[0], shifts[1]]
        archive.shifts[0].clocked = true
        archive.shifts[1].jobID = other.id
        let off = LocalDay(year: 2026, month: 1, day: 5)
        archive.leave = [LeaveEntry(jobID: job.id, start: off, end: off, days: 1)]
        let batch = ScheduleBatch(shifts, in: archive)
        XCTAssertEqual(batch.additions, [shifts[2]])
        XCTAssertEqual(batch.conflicts, [shifts[0], shifts[1], shifts[3]])
        XCTAssertEqual(batch.hours, 12)
        archive.shifts += batch.additions
        XCTAssertTrue(ScheduleBatch(shifts, in: archive).additions.isEmpty)
    }

    func testSavedPatternAndLabelRoundTripAndPay() throws {
        var saved = job
        saved.rotation = RotationPattern(.four)
        var archive = Archive()
        archive.jobs = [saved]
        let shifts = try XCTUnwrap(saved.rotation).shifts(job: saved, from: start, position: 0, days: 1)
        let batch = ScheduleBatch(shifts, in: archive)
        XCTAssertEqual(NSDecimalNumber(decimal: batch.gross(job: saved, in: archive)).doubleValue, 280, accuracy: 0.01)
        archive.shifts = shifts
        XCTAssertEqual(try Archive.decode(archive.encoded()), archive)
        XCTAssertEqual(archive.copies(of: shifts, movedByDays: 1).first?.band, .day)
        try archive.clockIn(jobID: saved.id, at: shifts[0].start)
        XCTAssertEqual(try archive.clockOut(at: shifts[0].end, replacing: shifts[0]).band, .day)
        saved.rotation?.cycle = []
        archive.jobs = [saved]
        XCTAssertThrowsError(try archive.validated())
    }

    func testBulkDatesAndUndoProtectEditsAndActualHours() throws {
        var archive = Archive()
        let local = Job(name: "West", timeZone: "America/Los_Angeles")
        archive.jobs = [local, job]
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: local.timeZone))
        let batch = try RotationPattern(.mixed).shifts(job: local, from: start, position: 0, days: 4)
        archive.shifts = batch
        archive.shifts[1].clocked = true
        archive.shifts[2].note = "Edited"
        let other = Shift(jobID: job.id, start: batch[0].start, end: batch[0].end)
        archive.shifts.append(other)
        let dates = Set([1, 2, 3].map { DateComponents(year: 2026, month: 1, day: $0) })
        XCTAssertEqual(archive.scheduledShifts(jobID: local.id, startingOn: dates, calendar: cal).map(\.id), [batch[0].id, batch[2].id])
        archive.undoAdditions(batch)
        XCTAssertEqual(archive.shifts.map(\.id), [batch[1].id, batch[2].id, other.id])
    }

    func testPreviewAccountsForOtherShiftsAndOvertime() throws {
        var saved = job
        saved.rules.dailyThreshold = 24
        saved.rules.weeklyThreshold = 12
        saved.rules.weekStartsOn = 2
        saved.rules.nightPremium = 1
        var archive = Archive()
        archive.jobs = [saved]
        let shifts = try RotationPattern(.mixed).shifts(job: saved, from: start, position: 0, days: 4)
        archive.shifts = [shifts[0]]
        let batch = ScheduleBatch(shifts, in: archive)
        let expected = PayEngine.calculate(job: saved, shifts: shifts).dropFirst().reduce(Decimal.zero) { $0 + $1.gross }
        XCTAssertEqual(batch.gross(job: saved, in: archive), expected)
        XCTAssertGreaterThan(expected, 36 * saved.rules.hourlyRate)
    }
}
