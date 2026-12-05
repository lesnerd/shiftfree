import XCTest
#if SWIFT_PACKAGE
@testable import ShiftFreeCore
#endif
final class CoreTests: XCTestCase {
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    func job() -> Job { Job(name: "Hospital", timeZone: "UTC") }
    func shift(_ job: Job, _ start: String, _ end: String, breakMinutes: Int = 0) -> Shift { Shift(jobID: job.id, start: date(start), end: date(end), unpaidBreakMinutes: breakMinutes) }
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
    func testArchiveRoundTripAndValidation() throws {
        let j = job(); var a = Archive(); a.jobs = [j]; a.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]
        XCTAssertEqual(try Archive.decode(a.encoded()), a)
        a.shifts.append(a.shifts[0]); XCTAssertThrowsError(try a.encoded())
        a.shifts = []; a.version = 9; XCTAssertThrowsError(try a.validated())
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
    func testCSVNeutralizesFormulas() {
        var j = job(); j.name = "=HYPERLINK(\"evil\")"; var a = Archive(); a.jobs = [j]; a.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]
        let csv = Exchange.csv(archive: a, interval: DateInterval(start: date("2026-12-01T00:00:00Z"), end: date("2026-12-02T00:00:00Z")))
        XCTAssertTrue(csv.contains("\"'=HYPERLINK("))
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
