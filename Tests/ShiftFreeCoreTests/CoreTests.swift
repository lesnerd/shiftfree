import XCTest
#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
#endif
#if SWIFT_PACKAGE
@testable import ShiftFreeCore
#endif
final class CoreTests: XCTestCase {
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    func job() -> Job { Job(name: "Hospital", timeZone: "UTC") }
    func shift(_ job: Job, _ start: String, _ end: String, breakMinutes: Int = 0) -> Shift { Shift(jobID: job.id, start: date(start), end: date(end), unpaidBreakMinutes: breakMinutes) }
    #if canImport(UIKit) && canImport(PDFKit)
    func testMonthlySchedulePDFIncludesGridAndDetailPages() {
        let job = job(); var archive = Archive(); archive.jobs = [job]
        archive.shifts = [shift(job, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]
        archive.shifts[0].note = "Handover"
        let data = MonthlySchedulePDF.render(archive: archive, month: date("2026-12-01T12:00:00Z"), locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian))
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
        let document = PDFDocument(data: data)
        XCTAssertEqual(document?.pageCount, 2)
        XCTAssertTrue(document?.page(at: 1)?.string?.contains("Handover") ?? false)
    }
    #endif
    func testConfigurableWeekendAndHourBoundary() {
        var j = job(); j.rules.weekendDays = [6]; j.rules.weekendPremium = 4; j.rules.nightPremium = 6
        let s = shift(j, "2026-12-04T21:59:30Z", "2026-12-04T22:00:30Z")
        let line = PayEngine.calculate(job: j, shifts: [s])[0]
        XCTAssertEqual(NSDecimalNumber(decimal: line.gross).doubleValue, 0.45, accuracy: 0.00001)
    }
    func testUnsafeDatesAndLongNamesRejected() {
        var j = job(); j.name = String(repeating: "a", count: 121)
        var a = Archive(); a.jobs = [j]; XCTAssertThrowsError(try a.validated())
        let invalid = Shift(jobID: j.id, start: Date(timeIntervalSince1970: 1e20), end: Date(timeIntervalSince1970: 1e20 + 3600))
        XCTAssertFalse(invalid.isValid)
    }
    func testEarlierPayRulesDefaultWeekendMigration() throws {
        let original = try JSONEncoder().encode(PayRules())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        object.removeValue(forKey: "weekendDays")
        let decoded = try JSONDecoder().decode(PayRules.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.weekendDays, [1, 7]); XCTAssertTrue(decoded.isValid)
    }
    func testDailyOvertimeAndBreak() {
        let j = job(); let s = shift(j, "2026-12-01T08:00:00Z", "2026-12-01T19:00:00Z", breakMinutes: 60)
        let line = PayEngine.calculate(job: j, shifts: [s])[0]
        XCTAssertEqual(line.regularHours, 8, accuracy: 0.00001); XCTAssertEqual(line.overtimeHours, 2, accuracy: 0.00001)
        XCTAssertEqual(NSDecimalNumber(decimal: line.gross).doubleValue, 220, accuracy: 0.00001)
    }
    func testWeeklyOvertimeDoesNotStackDaily() {
        let j = job()
        let shifts = (0..<6).map { Shift(jobID: j.id, start: date("2026-11-30T08:00:00Z").addingTimeInterval(Double($0) * 86400), end: date("2026-11-30T18:00:00Z").addingTimeInterval(Double($0) * 86400)) }
        let lines = PayEngine.calculate(job: j, shifts: shifts)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.regularHours }, 40, accuracy: 0.00001)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.overtimeHours }, 20, accuracy: 0.00001)
    }
    func testDoubleTimeOverridesWeeklyOvertime() {
        var j = job(); j.rules.dailyThreshold = 8; j.rules.weeklyThreshold = 4
        j.rules.doubleTimeThreshold = 12; j.rules.doubleTimeMultiplier = 2
        let line = PayEngine.calculate(job: j, shifts: [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T22:00:00Z")])[0]
        XCTAssertEqual(line.regularHours, 4, accuracy: 0.00001)
        XCTAssertEqual(line.overtimeHours, 8, accuracy: 0.00001)
        XCTAssertEqual(line.doubleTimeHours, 2, accuracy: 0.00001)
        XCTAssertEqual(NSDecimalNumber(decimal: line.gross).doubleValue, 400, accuracy: 0.00001)
    }
    func testDoubleTimeRuleMigrationAndInvalidTier() throws {
        let original = try JSONEncoder().encode(PayRules())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        object.removeValue(forKey: "doubleTimeThreshold"); object.removeValue(forKey: "doubleTimeMultiplier")
        var rules = try JSONDecoder().decode(PayRules.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(rules.doubleTimeThreshold)
        XCTAssertEqual(rules.doubleTimeMultiplier, 2)
        rules.doubleTimeThreshold = 7
        XCTAssertFalse(rules.isValid)
    }
    func testMonthlyOvertimeCountsRegularHoursOnly() {
        var j = job(); j.rules.dailyThreshold = 24; j.rules.weeklyThreshold = 168; j.rules.monthlyThreshold = 6
        let lines = PayEngine.calculate(job: j, shifts: [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T12:00:00Z"), shift(j, "2026-12-02T08:00:00Z", "2026-12-02T12:00:00Z")])
        XCTAssertEqual(lines[0].regularHours, 4, accuracy: 0.00001)
        XCTAssertEqual(lines[1].regularHours, 2, accuracy: 0.00001)
        XCTAssertEqual(lines[1].overtimeHours, 2, accuracy: 0.00001)
        XCTAssertEqual(NSDecimalNumber(decimal: lines[1].gross).doubleValue, 100, accuracy: 0.00001)
    }
    func testDailyOvertimeDoesNotConsumeMonthlyAllowance() {
        var j = job(); j.rules.weeklyThreshold = 168; j.rules.monthlyThreshold = 10
        let lines = PayEngine.calculate(job: j, shifts: [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T18:00:00Z"), shift(j, "2026-12-02T08:00:00Z", "2026-12-02T16:00:00Z")])
        XCTAssertEqual(lines[0].regularHours, 8, accuracy: 0.00001)
        XCTAssertEqual(lines[0].overtimeHours, 2, accuracy: 0.00001)
        XCTAssertEqual(lines[1].regularHours, 2, accuracy: 0.00001)
        XCTAssertEqual(lines[1].overtimeHours, 6, accuracy: 0.00001)
    }
    func testMonthlyOvertimeResetsOnMonthBoundary() {
        var j = job(); j.rules.dailyThreshold = 24; j.rules.weeklyThreshold = 168; j.rules.monthlyThreshold = 4
        let lines = PayEngine.calculate(job: j, shifts: [shift(j, "2026-12-31T20:00:00Z", "2027-01-01T04:00:00Z")])
        XCTAssertEqual(lines[0].regularHours, 8, accuracy: 0.00001)
        XCTAssertEqual(lines[0].overtimeHours, 0, accuracy: 0.00001)
    }
    func testMonthlyHistoryBeforeReport() {
        var j = job(); j.rules.dailyThreshold = 24; j.rules.weeklyThreshold = 168; j.rules.monthlyThreshold = 4
        let shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T12:00:00Z"), shift(j, "2026-12-02T08:00:00Z", "2026-12-02T12:00:00Z")]
        let lines = PayEngine.calculate(job: j, shifts: shifts, interval: DateInterval(start: date("2026-12-02T00:00:00Z"), end: date("2026-12-03T00:00:00Z")))
        XCTAssertEqual(lines.reduce(0) { $0 + $1.regularHours }, 0, accuracy: 0.00001)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.overtimeHours }, 4, accuracy: 0.00001)
    }
    func testMonthlyThresholdMigrationAndValidity() throws {
        let original = try JSONEncoder().encode(PayRules())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        object.removeValue(forKey: "monthlyThreshold")
        var rules = try JSONDecoder().decode(PayRules.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(rules.monthlyThreshold)
        XCTAssertTrue(rules.isValid)
        rules.monthlyThreshold = 160
        var archive = Archive(); var j = job(); j.rules = rules; archive.jobs = [j]
        XCTAssertEqual(try Archive.decode(archive.encoded()).jobs[0].rules.monthlyThreshold, 160)
        rules.monthlyThreshold = 0
        XCTAssertFalse(rules.isValid)
        rules.monthlyThreshold = 744
        XCTAssertTrue(rules.isValid)
        rules.monthlyThreshold = 745
        XCTAssertFalse(rules.isValid)
    }
    func testAvailabilityFindsDayOffAndFreeWeekend() {
        let zone = TimeZone.gmt
        let j = job()
        let worked = Availability.lookup(shifts: [shift(j, "2026-12-05T08:00:00Z", "2026-12-05T16:00:00Z"), shift(j, "2026-12-06T08:00:00Z", "2026-12-06T16:00:00Z")], leave: [], from: LocalDay(year: 2026, month: 12, day: 6), timeZone: zone)
        XCTAssertEqual(worked.nextShiftStart, date("2026-12-06T08:00:00Z"))
        XCTAssertEqual(worked.nextDayOff, LocalDay(year: 2026, month: 12, day: 7))
        XCTAssertEqual(worked.nextFreeWeekend, LocalDay(year: 2026, month: 12, day: 12))
        let open = Availability.lookup(shifts: [], leave: [], from: LocalDay(year: 2026, month: 12, day: 6), timeZone: zone)
        XCTAssertNil(open.nextShiftStart)
        XCTAssertEqual(open.nextDayOff, LocalDay(year: 2026, month: 12, day: 6))
        XCTAssertEqual(open.nextFreeWeekend, LocalDay(year: 2026, month: 12, day: 5))
    }
    func testOvernightAndLeaveBlockFreeWeekend() {
        let j = job()
        let leave = [LeaveEntry(jobID: j.id, start: LocalDay(year: 2026, month: 12, day: 13), end: LocalDay(year: 2026, month: 12, day: 13), days: 1)]
        let result = Availability.lookup(shifts: [shift(j, "2026-12-04T22:00:00Z", "2026-12-05T06:00:00Z")], leave: leave, from: LocalDay(year: 2026, month: 12, day: 4), timeZone: .gmt)
        XCTAssertEqual(result.nextShiftStart, date("2026-12-04T22:00:00Z"))
        XCTAssertEqual(result.nextDayOff, LocalDay(year: 2026, month: 12, day: 6))
        XCTAssertEqual(result.nextFreeWeekend, LocalDay(year: 2026, month: 12, day: 19))
        let far = Availability.lookup(shifts: [shift(j, "2028-12-06T08:00:00Z", "2028-12-06T16:00:00Z")], leave: [], from: LocalDay(year: 2026, month: 12, day: 6), timeZone: .gmt)
        XCTAssertNil(far.nextShiftStart)
    }
    func testMidweekReportKeepsHistory() {
        var j = job(); j.rules.weeklyThreshold = 8
        let shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z"), shift(j, "2026-12-02T08:00:00Z", "2026-12-02T16:00:00Z")]
        let report = DateInterval(start: date("2026-12-02T00:00:00Z"), end: date("2026-12-03T00:00:00Z"))
        let lines = PayEngine.calculate(job: j, shifts: shifts, interval: report)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.overtimeHours }, 8, accuracy: 0.00001)
    }
    func testOvernightSplitsDailyThreshold() {
        var j = job(); j.rules.dailyThreshold = 4
        let line = PayEngine.calculate(job: j, shifts: [shift(j, "2026-12-01T20:00:00Z", "2026-12-02T04:00:00Z")])[0]
        XCTAssertEqual(line.regularHours, 8, accuracy: 0.00001)
    }
    func testPremiumsAndCurrencyAreJobSpecific() {
        var j = job(); j.rules.nightPremium = 5; j.rules.weekendPremium = 3
        let other = Job(name: "Other", currency: "EUR")
        let lines = PayEngine.calculate(job: j, shifts: [shift(j, "2026-12-05T22:00:00Z", "2026-12-05T23:00:00Z"), Shift(jobID: other.id, start: Date(), end: Date().addingTimeInterval(3600))])
        XCTAssertEqual(lines.count, 1); XCTAssertEqual(NSDecimalNumber(decimal: lines[0].gross).doubleValue, 28, accuracy: 0.00001)
    }
    func testDSTActualElapsedHours() {
        var j = Job(name: "Night", timeZone: "America/New_York"); j.rules.dailyThreshold = 24
        let s = shift(j, "2026-03-08T05:00:00Z", "2026-03-08T12:00:00Z")
        XCTAssertEqual(PayEngine.calculate(job: j, shifts: [s])[0].regularHours, 7, accuracy: 0.00001)
    }
    func testRotationPreservesWallTimeAcrossDST() {
        let j = Job(name: "Work", timeZone: "America/New_York")
        let template = shift(j, "2026-03-07T14:00:00Z", "2026-03-07T22:00:00Z")
        let result = Rotation.generate(template: template, pattern: [true], days: 3, timeZone: TimeZone(identifier: j.timeZone)!)
        XCTAssertEqual(result[1].start, date("2026-03-08T13:00:00Z")); XCTAssertEqual(Set(result.map(\.id)).count, 3)
    }
    func testSavedTemplatePreservesWallTimeAndCreatesNewIdentity() throws {
        let job = Job(name: "Work", timeZone: "America/New_York")
        let original = shift(job, "2026-03-07T14:00:00Z", "2026-03-07T22:00:00Z")
        let template = ShiftTemplate(name: "Day shift", example: original)
        var archive = Archive(); archive.jobs = [job]; archive.templates = [template]
        let restored = try Archive.decode(archive.encoded())
        let copied = try XCTUnwrap(restored.templates[0].shift(on: LocalDay(year: 2026, month: 3, day: 8), timeZone: TimeZone(identifier: job.timeZone)!))
        XCTAssertEqual(copied.start, date("2026-03-08T13:00:00Z"))
        XCTAssertEqual(copied.end, date("2026-03-08T21:00:00Z"))
        XCTAssertNotEqual(copied.id, original.id)
        XCTAssertEqual(copied.jobID, job.id)
    }
    func testOldBackupDefaultsTemplatesAndRejectsOrphans() throws {
        let job = job(); var archive = Archive(); archive.jobs = [job]
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: archive.encoded()) as? [String: Any])
        object.removeValue(forKey: "templates")
        let restored = try Archive.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(restored.templates.isEmpty)
        archive.templates = [ShiftTemplate(name: "Example", example: shift(job, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z"))]
        XCTAssertNoThrow(try archive.validated())
        archive.jobs = []
        XCTAssertThrowsError(try archive.validated())
    }
    func testJobColorSurvivesBackup() throws {
        var job = job(); job.color = .purple
        var archive = Archive(); archive.jobs = [job]
        XCTAssertEqual(try Archive.decode(archive.encoded()).jobs[0].color, .purple)
    }
    func testArchiveRoundTripAndValidation() throws {
        let j = job(); var a = Archive(); a.jobs = [j]; a.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]
        XCTAssertEqual(try Archive.decode(a.encoded()), a)
        a.shifts.append(a.shifts[0]); XCTAssertThrowsError(try a.encoded())
        a.shifts = []; a.version = 9; XCTAssertThrowsError(try a.validated())
    }
    func testOldBackupDefaultsLeaveAndPayday() throws {
        let j = job(); var archive = Archive(); archive.jobs = [j]
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: archive.encoded()) as? [String: Any])
        object.removeValue(forKey: "leave")
        var jobs = try XCTUnwrap(object["jobs"] as? [[String: Any]])
        jobs[0].removeValue(forKey: "annualLeaveDays")
        jobs[0].removeValue(forKey: "payday")
        jobs[0].removeValue(forKey: "color")
        object["jobs"] = jobs
        let decoded = try Archive.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(decoded.leave.isEmpty)
        XCTAssertEqual(decoded.jobs[0].annualLeaveDays, 0)
        XCTAssertNil(decoded.jobs[0].payday)
        XCTAssertEqual(decoded.jobs[0].color, .teal)
        XCTAssertNil(decoded.clock)
    }
    func testTimeClockPersistsAndCreatesShift() throws {
        let j = job(); var archive = Archive(); archive.jobs = [j]
        let start = date("2026-12-01T08:00:00Z")
        try archive.clockIn(jobID: j.id, at: start)
        XCTAssertThrowsError(try archive.clockIn(jobID: j.id, at: start))
        let restored = try Archive.decode(archive.encoded())
        XCTAssertEqual(restored.clock?.startedAt, start)
        let shift = try archive.clockOut(at: date("2026-12-01T16:00:00Z"))
        XCTAssertNil(archive.clock)
        XCTAssertEqual(archive.shifts, [shift])
        XCTAssertEqual(PayEngine.calculate(job: j, shifts: archive.shifts)[0].regularHours, 8, accuracy: 0.00001)
    }
    func testClockOutRejectsOverlapWithoutLosingTimer() throws {
        let j = job(); var archive = Archive(); archive.jobs = [j]
        archive.shifts = [shift(j, "2026-12-01T12:00:00Z", "2026-12-01T16:00:00Z")]
        try archive.clockIn(jobID: j.id, at: date("2026-12-01T08:00:00Z"))
        XCTAssertThrowsError(try archive.clockOut(at: date("2026-12-01T17:00:00Z")))
        XCTAssertNotNil(archive.clock)
        XCTAssertEqual(archive.shifts.count, 1)
    }
    func testClockBreaksBecomeUnpaidBreak() throws {
        let j = job(); var archive = Archive(); archive.jobs = [j]
        try archive.clockIn(jobID: j.id, at: date("2026-12-01T08:00:00Z"))
        XCTAssertThrowsError(try archive.endClockBreak(at: date("2026-12-01T09:00:00Z")))
        try archive.startClockBreak(at: date("2026-12-01T12:00:00Z"))
        XCTAssertThrowsError(try archive.startClockBreak(at: date("2026-12-01T12:05:00Z")))
        try archive.endClockBreak(at: date("2026-12-01T12:20:00Z"))
        let restored = try Archive.decode(archive.encoded())
        XCTAssertEqual(restored.clock?.breakSeconds, 1200)
        try archive.startClockBreak(at: date("2026-12-01T15:00:00Z"))
        let shift = try archive.clockOut(at: date("2026-12-01T15:10:00Z"))
        XCTAssertEqual(shift.unpaidBreakMinutes, 30)
        XCTAssertEqual(shift.paidHours, 6.666666, accuracy: 0.001)
    }
    func testOldClockSessionDecodesWithoutBreaks() throws {
        let j = job(); var archive = Archive(); archive.jobs = [j]
        try archive.clockIn(jobID: j.id, at: date("2026-12-01T08:00:00Z"))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: archive.encoded()) as? [String: Any])
        var clock = try XCTUnwrap(object["clock"] as? [String: Any])
        clock.removeValue(forKey: "breakSeconds"); clock.removeValue(forKey: "breakStartedAt")
        object["clock"] = clock
        let decoded = try Archive.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.clock?.breakSeconds, 0)
        XCTAssertNil(decoded.clock?.breakStartedAt)
    }
    func testClockRoundingUsesJobRule() throws {
        var j = job(); j.rules.roundingMinutes = 15
        var archive = Archive(); archive.jobs = [j]
        try archive.clockIn(jobID: j.id, at: date("2026-12-01T08:07:00Z"))
        let shift = try archive.clockOut(at: date("2026-12-01T16:08:00Z"))
        XCTAssertEqual(shift.start, date("2026-12-01T08:00:00Z"))
        XCTAssertEqual(shift.end, date("2026-12-01T16:15:00Z"))
        var short = Archive(); short.jobs = [j]
        try short.clockIn(jobID: j.id, at: date("2026-12-02T08:01:00Z"))
        let kept = try short.clockOut(at: date("2026-12-02T08:05:00Z"))
        XCTAssertEqual(kept.start, date("2026-12-02T08:01:00Z"))
        XCTAssertEqual(kept.end, date("2026-12-02T08:05:00Z"))
    }
    func testRoundingFollowsHalfHourTimeZone() {
        let india = TimeZone(identifier: "Asia/Kolkata")!
        XCTAssertEqual(TimeRounding.round(date("2026-12-01T03:37:00Z"), minutes: 15, timeZone: india), date("2026-12-01T03:30:00Z"))
        XCTAssertEqual(TimeRounding.round(date("2026-12-01T03:38:00Z"), minutes: 6, timeZone: india), date("2026-12-01T03:36:00Z"))
    }
    func testRuleMigrationForRoundingAndTax() throws {
        let original = try JSONEncoder().encode(PayRules())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        object.removeValue(forKey: "roundingMinutes"); object.removeValue(forKey: "taxPercent")
        var rules = try JSONDecoder().decode(PayRules.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(rules.roundingMinutes, 0); XCTAssertEqual(rules.taxPercent, 0); XCTAssertTrue(rules.isValid)
        rules.roundingMinutes = 7; XCTAssertFalse(rules.isValid)
        rules.roundingMinutes = 6; rules.taxPercent = 100; XCTAssertFalse(rules.isValid)
        rules.taxPercent = 25; XCTAssertTrue(rules.isValid)
    }
    func testAdjustmentCountsOnceInReportOfShiftStart() throws {
        let j = job()
        var s = shift(j, "2026-12-01T20:00:00Z", "2026-12-02T04:00:00Z"); s.adjustment = 35
        let all = PayEngine.calculate(job: j, shifts: [s])[0]
        XCTAssertEqual(all.adjustment, 35)
        XCTAssertEqual(NSDecimalNumber(decimal: all.gross).doubleValue, 195, accuracy: 0.00001)
        let first = PayEngine.calculate(job: j, shifts: [s], interval: DateInterval(start: date("2026-12-01T00:00:00Z"), end: date("2026-12-02T00:00:00Z")))[0]
        let second = PayEngine.calculate(job: j, shifts: [s], interval: DateInterval(start: date("2026-12-02T00:00:00Z"), end: date("2026-12-03T00:00:00Z")))[0]
        XCTAssertEqual(first.adjustment, 35); XCTAssertEqual(second.adjustment, 0)
        var negative = s; negative.adjustment = -1_000_001
        XCTAssertFalse(negative.isValid)
        var archive = Archive(); archive.jobs = [j]; archive.shifts = [s]
        XCTAssertEqual(try Archive.decode(archive.encoded()).shifts[0].adjustment, 35)
        let csv = Exchange.csv(archive: archive, interval: DateInterval(start: date("2026-12-01T00:00:00Z"), end: date("2026-12-03T00:00:00Z")))
        XCTAssertTrue(csv.contains("\"Tips and adjustments\"") || csv.contains("Tips and adjustments"))
        XCTAssertTrue(csv.contains("\"35\""))
    }
    func testOldShiftDecodesWithoutAdjustment() throws {
        let j = job(); var archive = Archive(); archive.jobs = [j]; archive.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: archive.encoded()) as? [String: Any])
        var shifts = try XCTUnwrap(object["shifts"] as? [[String: Any]])
        shifts[0].removeValue(forKey: "adjustment")
        object["shifts"] = shifts
        XCTAssertEqual(try Archive.decode(JSONSerialization.data(withJSONObject: object)).shifts[0].adjustment, 0)
    }
    func testWeekCopyKeepsWallTimeAndDropsTips() throws {
        let j = Job(name: "Work", timeZone: "America/New_York")
        var original = shift(j, "2026-03-03T14:00:00Z", "2026-03-03T22:00:00Z"); original.adjustment = 20; original.note = "Ward B"
        var archive = Archive(); archive.jobs = [j]; archive.shifts = [original]
        let copies = archive.copies(of: [original], movedByDays: 7)
        XCTAssertEqual(copies[0].start, date("2026-03-10T13:00:00Z"))
        XCTAssertEqual(copies[0].note, "Ward B")
        XCTAssertEqual(copies[0].adjustment, 0)
        XCTAssertNotEqual(copies[0].id, original.id)
        archive.shifts += copies
        XCTAssertNoThrow(try archive.validated())
        archive.shifts += archive.copies(of: [original], movedByDays: 7)
        XCTAssertThrowsError(try archive.validated())
    }
    func testSearchMatchesJobAndNote() {
        let hospital = job(); let cafe = Job(name: "Café Luna", timeZone: "UTC")
        var archive = Archive(); archive.jobs = [hospital, cafe]
        var a = shift(hospital, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z"); a.note = "Night cover"
        let b = shift(cafe, "2026-12-03T08:00:00Z", "2026-12-03T12:00:00Z")
        archive.shifts = [a, b]
        XCTAssertEqual(archive.search("cafe").map(\.id), [b.id])
        XCTAssertEqual(archive.search("NIGHT").map(\.id), [a.id])
        XCTAssertEqual(archive.search("hospital").map(\.id), [a.id])
        XCTAssertTrue(archive.search("  ").isEmpty)
    }
    func testLeaveBalanceAndValidation() throws {
        var j = job(); j.annualLeaveDays = 20
        var archive = Archive(); archive.jobs = [j]
        archive.leave = [LeaveEntry(jobID: j.id, start: LocalDay(year: 2026, month: 12, day: 24), end: LocalDay(year: 2026, month: 12, day: 25), days: 1.5)]
        XCTAssertEqual(archive.leaveUsed(jobID: j.id, year: 2026), 1.5)
        XCTAssertEqual(archive.leaveUsed(jobID: j.id, year: 2027), 0)
        XCTAssertEqual(try Archive.decode(archive.encoded()), archive)
        archive.leave[0].end = LocalDay(year: 2027, month: 1, day: 1)
        XCTAssertThrowsError(try archive.validated())
        archive.leave[0].end = LocalDay(year: 2026, month: 12, day: 25)
        archive.leave[0].days = .infinity
        XCTAssertThrowsError(try archive.validated())
    }
    func testPaydayCadencesAndMonthEnd() {
        let weekly = PaydaySchedule(anchor: LocalDay(year: 2026, month: 12, day: 4), frequency: .weekly)
        XCTAssertEqual(weekly.next(onOrAfter: LocalDay(year: 2026, month: 12, day: 5)), LocalDay(year: 2026, month: 12, day: 11))
        let biweekly = PaydaySchedule(anchor: weekly.anchor, frequency: .biweekly)
        XCTAssertEqual(biweekly.next(onOrAfter: LocalDay(year: 2026, month: 12, day: 11)), LocalDay(year: 2026, month: 12, day: 18))
        let monthly = PaydaySchedule(anchor: LocalDay(year: 2026, month: 1, day: 31), frequency: .monthly)
        XCTAssertEqual(monthly.next(onOrAfter: LocalDay(year: 2026, month: 2, day: 1)), LocalDay(year: 2026, month: 2, day: 28))
        XCTAssertEqual(monthly.next(onOrAfter: LocalDay(year: 2028, month: 2, day: 1)), LocalDay(year: 2028, month: 2, day: 29))
    }
    func testPayPeriodsUsePaydayToPaydayBoundaries() {
        let weekly = PaydaySchedule(anchor: LocalDay(year: 2026, month: 12, day: 4), frequency: .weekly)
        XCTAssertEqual(weekly.period(containing: LocalDay(year: 2026, month: 12, day: 10)), .init(start: LocalDay(year: 2026, month: 12, day: 4), endExclusive: LocalDay(year: 2026, month: 12, day: 11)))
        XCTAssertEqual(weekly.period(containing: LocalDay(year: 2026, month: 12, day: 11))?.start, LocalDay(year: 2026, month: 12, day: 11))
        XCTAssertNil(weekly.period(containing: LocalDay(year: 2026, month: 12, day: 3)))
        let monthly = PaydaySchedule(anchor: LocalDay(year: 2026, month: 1, day: 31), frequency: .monthly)
        XCTAssertEqual(monthly.period(containing: LocalDay(year: 2026, month: 3, day: 1)), .init(start: LocalDay(year: 2026, month: 2, day: 28), endExclusive: LocalDay(year: 2026, month: 3, day: 31)))
        XCTAssertEqual(monthly.period(containing: LocalDay(year: 2028, month: 2, day: 29))?.start, LocalDay(year: 2028, month: 2, day: 29))
    }
    func testOverlappingShiftsRejected() {
        let j = job(); var a = Archive(); a.jobs = [j]
        a.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z"), shift(j, "2026-12-01T15:00:00Z", "2026-12-01T17:00:00Z")]
        XCTAssertThrowsError(try a.validated())
    }
    func testInvalidBreakAndOrphanRejected() {
        let j = job(); var a = Archive(); a.jobs = [j]; a.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T09:00:00Z", breakMinutes: 60)]
        XCTAssertThrowsError(try a.validated()); a.shifts[0].unpaidBreakMinutes = 0; a.jobs = []; XCTAssertThrowsError(try a.validated())
    }
    func testRosterRequiresExplicitReview() {
        let lines = RosterParser.parse("2026-12-05 22:00-06:00\n05/12/26 8-4\n2026-99-99 08:00-16:00", timeZone: .gmt)
        XCTAssertEqual(lines.count, 3); XCTAssertFalse(lines[0].selected)
        XCTAssertEqual(lines[0].end, date("2026-12-06T06:00:00Z")); XCTAssertNil(lines[1].start); XCTAssertNil(lines[2].start)
    }
    func testCalendarEscapingAndStableUID() {
        var j = job(); j.name = "A,B;C"; var a = Archive(); a.jobs = [j]; a.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]; a.shifts[0].note = "Hello\nBEGIN:VEVENT"
        let ics = Exchange.calendar(archive: a)
        XCTAssertTrue(ics.contains("SUMMARY:A\\,B\\;C")); XCTAssertTrue(ics.contains("Hello\\nBEGIN:VEVENT")); XCTAssertTrue(ics.contains("UID:\(a.shifts[0].id.uuidString)@shiftfree"))
    }
    func testCalendarExportsLeaveAsInclusiveAllDayEvent() {
        let j = job(); var archive = Archive(); archive.jobs = [j]
        archive.leave = [LeaveEntry(jobID: j.id, start: LocalDay(year: 2026, month: 12, day: 24), end: LocalDay(year: 2026, month: 12, day: 25), days: 2)]
        let ics = Exchange.calendar(archive: archive)
        XCTAssertTrue(ics.contains("DTSTART;VALUE=DATE:20261224"))
        XCTAssertTrue(ics.contains("DTEND;VALUE=DATE:20261226"))
        XCTAssertTrue(ics.contains("UID:\(archive.leave[0].id.uuidString)@shiftfree"))
    }
    func testCSVNeutralizesFormulas() {
        var j = job(); j.name = "=HYPERLINK(\"evil\")"; var a = Archive(); a.jobs = [j]; a.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]
        let csv = Exchange.csv(archive: a, interval: DateInterval(start: date("2026-12-01T00:00:00Z"), end: date("2026-12-02T00:00:00Z")))
        XCTAssertTrue(csv.contains("\"'=HYPERLINK("))
    }
    func testAppOpenLimits() throws {
        let start = Date()
        var policy = AdPolicy(firstUse: start)
        func allowed(_ seconds: Double) -> Bool {
            policy.allowsOpen(now: start.addingTimeInterval(seconds), consent: true)
        }
        XCTAssertFalse(allowed(86399))
        XCTAssertTrue(allowed(86400))
        let first = start.addingTimeInterval(86400)
        XCTAssertFalse(policy.allowsOpen(now: first, consent: false))
        policy.recordOpen(now: first)
        XCTAssertFalse(policy.eligible(now: first, consent: true, completedReport: true))
        XCTAssertFalse(allowed(100799))
        XCTAssertTrue(allowed(100800))
        policy.recordOpen(now: start.addingTimeInterval(100800))
        policy = try JSONDecoder().decode(AdPolicy.self, from: JSONEncoder().encode(policy))
        XCTAssertFalse(allowed(172799))
        XCTAssertTrue(allowed(172800))
    }

    func testAdsRespectConsentGraceAndRollingCaps() {
        let start = date("2026-12-01T00:00:00Z"); var policy = AdPolicy(firstUse: start)
        XCTAssertFalse(policy.eligible(now: start, consent: true, completedReport: true))
        let next = start.addingTimeInterval(86401)
        XCTAssertFalse(policy.eligible(now: next, consent: false, completedReport: true))
        XCTAssertFalse(policy.eligible(now: next, consent: true, completedReport: false))
        XCTAssertTrue(policy.eligible(now: next, consent: true, completedReport: true))
        policy.record(now: next)
        XCTAssertFalse(policy.eligible(now: next.addingTimeInterval(1799), consent: true, completedReport: true))
        policy.record(now: next.addingTimeInterval(1800))
        XCTAssertFalse(policy.eligible(now: next.addingTimeInterval(3600), consent: true, completedReport: true))
        XCTAssertTrue(policy.eligible(now: next.addingTimeInterval(86401), consent: true, completedReport: true))
    }
}

extension CoreTests {
    func testClockOutReconcilesScheduledShiftOnce() throws {
        let job = job()
        var archive = Archive()
        archive.jobs = [job]
        var plan = shift(job, "2026-12-01T22:00:00Z", "2026-12-02T06:00:00Z", breakMinutes: 30)
        plan.adjustment = 15
        plan.note = "Night"
        archive.shifts = [plan]
        try archive.clockIn(jobID: job.id, at: date("2026-12-01T21:55:00Z"))
        try archive.startClockBreak(at: date("2026-12-02T01:00:00Z"))
        try archive.endClockBreak(at: date("2026-12-02T01:15:00Z"))
        let end = date("2026-12-02T06:10:00Z")
        XCTAssertEqual(try archive.matchingPlan(at: end), plan)
        let recorded = try archive.clockOut(at: end, replacing: plan)
        XCTAssertEqual(archive.shifts, [recorded])
        XCTAssertNil(archive.clock)
        XCTAssertEqual(recorded.id, plan.id)
        XCTAssertEqual(recorded.note, plan.note)
        XCTAssertEqual(recorded.adjustment, 15)
        XCTAssertEqual(recorded.scheduled?.paidHours, 7.5)
        XCTAssertEqual(recorded.paidHours, 8)
        XCTAssertEqual(try Archive.decode(archive.encoded()), archive)
        try archive.clockIn(jobID: job.id, at: plan.start)
        XCTAssertThrowsError(try archive.clockOut(at: end, replacing: recorded))
        XCTAssertNotNil(archive.clock)
    }

    func testAmbiguousClockMatchKeepsBothPlans() throws {
        let job = job()
        var archive = Archive()
        archive.jobs = [job]
        archive.shifts = [shift(job, "2026-12-01T08:00:00Z", "2026-12-01T11:00:00Z"),
                          shift(job, "2026-12-01T12:00:00Z", "2026-12-01T16:00:00Z")]
        try archive.clockIn(jobID: job.id, at: archive.shifts[0].start)
        let before = archive
        XCTAssertThrowsError(try archive.clockOut(at: date("2026-12-01T14:00:00Z"), replacing: before.shifts[0]))
        XCTAssertEqual(archive, before)
    }

    func testAlertOrderDeduplicationAndClockState() throws {
        let job = job()
        var archive = Archive()
        archive.jobs = [job]
        var plan = shift(job, "2026-12-01T22:00:00Z", "2026-12-02T06:00:00Z")
        plan.reminderMinutes = 30
        archive.shifts = [plan]
        func alerts(_ now: Date) -> [ShiftAlert] {
            ShiftAlert.upcoming(in: archive, now: now, wake: 90, leave: 30, begin: true, finish: true)
        }
        let early = date("2026-12-01T20:00:00Z")
        XCTAssertEqual(alerts(early).map(\.kind), [.wake, .leave, .begin, .finish])
        XCTAssertEqual(alerts(early).first?.date, date("2026-12-01T20:30:00Z"))
        let start = date("2026-12-01T21:58:00Z")
        try archive.clockIn(jobID: job.id, at: start)
        XCTAssertEqual(alerts(start).map(\.kind), [.finish])
        try archive.clockOut(at: date("2026-12-02T05:55:00Z"), replacing: plan)
        XCTAssertTrue(alerts(early).isEmpty)
    }
}

extension CoreTests {
    func testLiveEarningsMatchesPayEngineAndExcludesPlannedDuplicate() throws {
        var job = job()
        job.rules.hourlyRate = 36
        job.rules.dailyThreshold = 8
        job.rules.overtimeMultiplier = 1.5
        job.rules.nightPremium = 4
        job.rules.nightStart = 22
        job.rules.nightEnd = 6
        let prior = shift(job, "2026-12-01T10:00:00Z", "2026-12-01T17:00:00Z")
        let plan = shift(job, "2026-12-01T21:00:00Z", "2026-12-02T05:00:00Z")
        let live = LiveEarnings(job: job, shifts: [prior, plan], start: plan.start)
        var clock = ClockSession(jobID: job.id, startedAt: plan.start)
        XCTAssertEqual(live.gross(for: clock, at: plan.start), 0)
        let seconds = try XCTUnwrap(live.gross(for: clock, at: plan.start.addingTimeInterval(15)))
        XCTAssertEqual(NSDecimalNumber(decimal: seconds).doubleValue, 0.15, accuracy: 0.001)
        clock.breakStartedAt = date("2026-12-01T23:00:00Z")
        let paused = try XCTUnwrap(live.gross(for: clock, at: date("2026-12-01T23:25:00Z")))
        XCTAssertEqual(NSDecimalNumber(decimal: paused).doubleValue, 94, accuracy: 0.001)
        clock.breakStartedAt = nil
        clock.breakSeconds = 1800
        var actual = plan
        actual.unpaidBreakMinutes = 30
        let final = try XCTUnwrap(PayEngine.calculate(job: job, shifts: [prior, actual]).last)
        XCTAssertEqual(live.gross(for: clock, at: actual.end), final.gross)
    }

    func testLiveEndIsOnlyAProgressTarget() throws {
        var archive = Archive()
        let job = job()
        archive.jobs = [job]
        let start = date("2026-12-01T20:00:00Z")
        try archive.clockIn(jobID: job.id, at: start)
        archive.clock?.expectedEnd = start.addingTimeInterval(28800)
        archive = try Archive.decode(archive.encoded())
        XCTAssertEqual(archive.clock?.expectedEnd, date("2026-12-02T04:00:00Z"))
        let actual = try archive.clockOut(at: start.addingTimeInterval(3600))
        XCTAssertEqual(actual.paidHours, 1)
    }
}

extension CoreTests {
    private func proposal(_ request: AgentRequest, _ archive: Archive, _ now: Date) throws -> AgentRequest.Review {
        guard case .review(let review) = try request.prepare(archive, now: now, zone: .gmt) else {
            XCTFail("Mutation did not prompt for review")
            throw DataError.invalid
        }
        return review
    }

    func testLiveAddAndEditReview() throws {
        let job = job()
        var archive = Archive()
        archive.jobs = [job]
        let now = date("2026-01-01T00:00:00Z")
        let add = AgentRequest(name: .add_shift, arguments: .init(jobID: job.id, start: "2026-01-01T08:00:00+01:00",
            end: "2026-01-01T16:00:00+01:00", breakMinutes: 30))
        let review = try proposal(add, archive, now)
        XCTAssertTrue(archive.shifts.isEmpty)
        XCTAssertThrowsError(try review.approved(current: archive, uptime: review.expires))
        archive = try review.approved(current: archive)
        XCTAssertThrowsError(try review.approved(current: archive))
        XCTAssertThrowsError(try add.prepare(archive))
        XCTAssertEqual(archive.shifts.first?.start, date("2026-01-01T07:00:00Z"))
        archive.shifts[0].note = "private"
        archive.shifts[0].adjustment = 42
        let id = archive.shifts[0].id
        let edit = AgentRequest(name: .edit_shift, arguments: .init(shiftID: id, start: "2026-01-01T08:00:00Z",
            end: "2026-01-01T16:00:00Z", breakMinutes: 15))
        let change = try proposal(edit, archive, now)
        XCTAssertTrue(change.summary.contains("Before"))
        XCTAssertFalse(String(decoding: change.result, as: UTF8.self).contains("private"))
        let updated = try change.approved(current: archive)
        XCTAssertEqual(updated.shifts[0].id, id)
        XCTAssertEqual(updated.shifts[0].note, "private")
        XCTAssertEqual(updated.shifts[0].adjustment, 42)
        XCTAssertEqual(updated.shifts[0].unpaidBreakMinutes, 15)
        archive.shifts[0].clocked = true
        XCTAssertThrowsError(try edit.prepare(archive))
    }

    func testLiveClockReviewMatchesPlan() throws {
        let job = job()
        var archive = Archive()
        archive.jobs = [job]
        let now = date("2026-01-01T00:00:00Z")
        let planned = Shift(jobID: job.id, start: now, end: now.addingTimeInterval(3600), note: "private")
        archive.shifts = [planned]
        let start = AgentRequest(name: .clock_in, arguments: .init(jobID: job.id))
        let stop = AgentRequest(name: .clock_out, arguments: .init())
        XCTAssertThrowsError(try stop.prepare(archive))
        let checkIn = try proposal(start, archive, now)
        XCTAssertNil(archive.clock)
        archive = try checkIn.approved(current: archive)
        XCTAssertThrowsError(try start.prepare(archive))
        let checkOut = try proposal(stop, archive, now.addingTimeInterval(3700))
        XCTAssertTrue(checkOut.summary.contains("Replace planned hours"))
        XCTAssertNotNil(archive.clock)
        archive = try checkOut.approved(current: archive)
        XCTAssertNil(archive.clock)
        XCTAssertEqual(archive.shifts.count, 1)
        XCTAssertEqual(archive.shifts[0].scheduled?.end, planned.end)
        XCTAssertEqual(archive.shifts[0].note, "private")
    }

    func testLiveDayAndPrivacy() throws {
        var archive = Archive()
        let job = job()
        archive.jobs = [job]
        archive.shifts = [Shift(jobID: job.id, start: date("2026-03-08T04:00:00Z"),
                                end: date("2026-03-08T08:00:00Z"), note: "private")]
        let query = AgentRequest(name: .shifts_on, arguments: .init(date: "2026-03-08"))
        guard case .reply(let data) = try query.prepare(archive, zone: TimeZone(identifier: "America/New_York")!) else {
            return XCTFail()
        }
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("2026-03-07T23:00:00-05:00"))
        XCTAssertTrue(text.contains("2026-03-08T04:00:00-04:00"))
        XCTAssertFalse(text.contains("private"))
        XCTAssertFalse(text.contains("hourlyRate"))
    }
}
