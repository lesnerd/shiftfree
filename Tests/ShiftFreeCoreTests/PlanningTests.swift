import XCTest
#if SWIFT_PACKAGE
@testable import ShiftFreeCore
#endif

final class PlanningTests: XCTestCase {
    let job = Job(name: "A", timeZone: "UTC")
    let second = Job(name: "B", timeZone: "UTC")
    let midnight = ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z")!
    func shift(_ job: Job, _ from: Int, _ to: Int) -> Shift {
        Shift(jobID: job.id, start: midnight.addingTimeInterval(Double(from * 3600)),
              end: midnight.addingTimeInterval(Double(to * 3600)))
    }

    func testHolidayAcrossMidnightAndOvertime() throws {
        var j = job
        j.rules.holidays = [Holiday(date: LocalDay(year: 2027, month: 1, day: 1), name: "NY", multiplier: 1.75)]
        j.rules.dailyThreshold = 1
        j.rules.doubleTimeThreshold = 2
        j.rules.nightPremium = 1
        var archive = Archive()
        archive.jobs = [j]
        archive.shifts = [shift(j, -1, 3)]
        let restored = try Archive.decode(archive.encoded())
        XCTAssertEqual(archive, restored)
        let pay = try XCTUnwrap(PayEngine.calculate(job: j, shifts: archive.shifts).first)
        XCTAssertEqual(NSDecimalNumber(decimal: pay.gross).doubleValue, 20 + 35 + 35 + 40 + 4, accuracy: 0.001)
        j.timeZone = "America/New_York"
        let local = try XCTUnwrap(PayEngine.calculate(job: j, shifts: archive.shifts).first)
        XCTAssertEqual(NSDecimalNumber(decimal: local.gross).doubleValue, 20 + 30 + 80, accuracy: 0.001)
        j.rules.holidays.append(j.rules.holidays[0])
        XCTAssertFalse(j.rules.isValid)
        j.rules.holidays.removeLast()
        j.rules.holidays[0].multiplier = 0
        XCTAssertFalse(j.rules.isValid)
    }

    func testRestAcrossJobsNestedAndBoundary() {
        var archive = Archive()
        archive.jobs = [job, second]
        let a = shift(job, -2, 7), b = shift(second, 0, 1), c = shift(second, 9, 12)
        archive.shifts = [c, b, a, shift(job, 20, 21)]
        let gaps = RestGap.warnings(archive.shifts, hours: 8)
        XCTAssertEqual(gaps.map(\.seconds), [-7 * 3600, 2 * 3600])
        XCTAssertEqual(gaps.last?.previous.id, a.id)
        XCTAssertTrue(RestGap.warnings(archive.shifts, hours: 0).isEmpty)
        let alerts = ShiftAlert.upcoming(in: archive, now: midnight, wake: nil, leave: nil, begin: false, finish: false, restHours: 8)
        XCTAssertEqual(alerts.map(\.date), [a.end.addingTimeInterval(-1800)])
    }

    func testWidgetAndImageMonths() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 1
        calendar.timeZone = .gmt
        var archive = Archive()
        archive.jobs = [job, second]
        archive.shifts = [shift(job, -2, 3), shift(second, 4, 24)]
        archive.shifts[1].band = .evening
        archive.shifts[1].note = "private"
        let snapshot = archive.widgetSnapshot(now: midnight.addingTimeInterval(25 * 86400))
        XCTAssertEqual(snapshot.shifts.last?.note, "")
        let days = ScheduleGrid(snapshot, date: midnight, monthly: true, calendar: calendar).days
        XCTAssertEqual(days.count, 42)
        XCTAssertEqual(days.filter(\.visible).count, 31)
        XCTAssertEqual(days[5].items.map(\.continuing), [true, false])
        XCTAssertEqual(days[5].items.last?.code, "E")
        XCTAssertTrue(days[6].items.isEmpty)
        let week = ScheduleGrid(snapshot, date: midnight, monthly: false, calendar: calendar, jobID: job.id)
        XCTAssertEqual(week.days.count, 7)
        XCTAssertEqual(week.days[5].items.count, 1)
    }

    func testTableWithSplitColumnsMultiplePeopleAndNightShift() {
        func word(_ text: String, _ x: Double, _ y: Double) -> RosterWord {
            RosterWord(text: text, box: CGRect(x: x, y: y, width: 0.08, height: 0.04))
        }
        let words = [word("01/02", 0.3, 0.9), word("02/02", 0.7, 0.9),
                     word("Alex", 0.01, 0.8), word("7am", 0.2, 0.802), word("3pm", 0.4, 0.8),
                     word("22:00–06:00", 0.7, 0.8), word("Mo", 0.01, 0.7), word("08:30-16:00", 0.71, 0.7)]
        let lines = RosterTable.lines(words.reversed(), reference: LocalDay(year: 2027, month: 1, day: 1), monthFirst: false)
        XCTAssertEqual(lines, ["Alex · 2027-02-01 07:00-15:00", "Alex · 2027-02-02 22:00-06:00", "Mo · 2027-02-02 08:30-16:00"])
        let parsed = RosterParser.parse(lines.joined(separator: "\n"), timeZone: .gmt)
        XCTAssertTrue(parsed.allSatisfy { !$0.selected })
        XCTAssertEqual(parsed[1].end?.timeIntervalSince(parsed[1].start ?? midnight), 28800)
        let damaged = words.map { $0.text.contains("22:00") ? RosterWord(text: "22:00–06:O?", box: $0.box) : $0 }
        let partial = RosterTable.lines(damaged, reference: LocalDay(year: 2027, month: 1, day: 1), monthFirst: false)
        XCTAssertEqual(partial[0], lines[0])
        XCTAssertEqual(partial[2], lines[2])
        XCTAssertTrue(partial[1].contains("06:O?"))
        let vertical = [word("12/31/26", 0, 0.7), word("09:00", 0.5, 0.7), word("18:30", 0.8, 0.7)]
        let result = RosterTable.lines(vertical, reference: LocalDay(midnight), monthFirst: true)
        XCTAssertTrue(result.first?.hasSuffix("2026-12-31 09:00-18:30") == true)
    }

    func testTwoDeviceExchangeAndDelete() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func sync(_ name: String, _ device: Archive) throws -> Archive {
            let file = DriveFile(folder: folder, baseline: folder.appendingPathComponent(name))
            let update = try file.exchange(device: device, resolving: nil, choice: nil)
            try update.baselineData?.write(to: file.baseline)
            return update.archive
        }
        var a = Archive()
        a.jobs = [job]
        a.jobs[0].workplaces = [Workplace(latitude: 0, longitude: 0)]
        a.jobs[0].workplaces[0].remindOnDeparture = true
        try a.clockIn(jobID: job.id, at: midnight)
        let initial = try sync("a", a)
        XCTAssertEqual(initial, a)
        var b = try sync("b", Archive())
        XCTAssertNil(b.clock)
        XCTAssertFalse(b.jobs[0].workplaces[0].remindOnDeparture)
        b.jobs.append(second)
        b = try sync("b", b)
        a.shifts.append(shift(job, -5, -2))
        a = try sync("a", a)
        XCTAssertEqual(a.jobs.count, 2)
        b = try sync("b", b)
        XCTAssertEqual(b.shifts, a.shifts)
        b.shifts = []
        b = try sync("b", b)
        a = try sync("a", a)
        XCTAssertTrue(a.shifts.isEmpty)
        a.jobs[0].name = "Alice"
        b.jobs[0].name = "Bob"
        _ = try sync("a", a)
        XCTAssertThrowsError(try sync("b", b)) { XCTAssertTrue($0 is DriveFile.Conflict) }
        XCTAssertEqual(try sync("a", a), a)
        let file = DriveFile(folder: folder, baseline: folder.appendingPathComponent("b"))
        let conflict = DriveFile.Conflict(device: b, remote: ArchiveSync.portable(a))
        let accepted = try file.exchange(device: b, resolving: conflict, choice: .folder)
        XCTAssertEqual(accepted.archive.jobs.first?.name, "Alice")
        XCTAssertNil(accepted.archive.clock)
        try Data("bad".utf8).write(to: folder.appendingPathComponent("ShiftFree-sync.json"))
        XCTAssertThrowsError(try sync("b", b))
        try FileManager.default.removeItem(at: folder.appendingPathComponent("ShiftFree-sync.json"))
        XCTAssertThrowsError(try sync("a", a))
    }
}
