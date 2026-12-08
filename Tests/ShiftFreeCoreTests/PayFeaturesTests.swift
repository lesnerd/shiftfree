import XCTest
#if SWIFT_PACKAGE
@testable import ShiftFreeCore
#endif
final class PayFeaturesTests: XCTestCase {
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    func near(_ value: Decimal, _ expected: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(NSDecimalNumber(decimal: value).doubleValue, expected, accuracy: 0.001, file: file, line: line)
    }
    func job(_ zone: String = "UTC") -> Job { Job(name: "Hospital", timeZone: zone) }
    func shift(_ job: Job, _ start: String, _ end: String) -> Shift { Shift(jobID: job.id, start: date(start), end: date(end)) }
    func testRaiseLeavesEarlierShiftsUnchanged() {
        var j = job(); j.rules.hourlyRate = 20
        let february = shift(j, "2026-02-02T08:00:00Z", "2026-02-02T16:00:00Z")
        let before = PayEngine.calculate(job: j, shifts: [february])[0].gross
        j.rules.rateChanges = [RateChange(effective: LocalDay(year: 2026, month: 3, day: 1), hourlyRate: 40)]
        let lines = PayEngine.calculate(job: j, shifts: [february, shift(j, "2026-03-02T08:00:00Z", "2026-03-02T16:00:00Z")])
        XCTAssertEqual(lines[0].gross, before)
        near(lines[0].gross, 160)
        near(lines[1].gross, 320)
    }
    func testOvernightShiftUsesBothRatesInJobTimeZone() {
        var utc = job(); utc.rules.hourlyRate = 20
        utc.rules.rateChanges = [RateChange(effective: LocalDay(year: 2026, month: 3, day: 1), hourlyRate: 30)]
        let crossed = PayEngine.calculate(job: utc, shifts: [shift(utc, "2026-02-28T22:00:00Z", "2026-03-01T06:00:00Z")])[0]
        XCTAssertEqual(crossed.regularHours, 8, accuracy: 0.00001)
        near(crossed.gross, 220)
        var york = job("America/New_York"); york.rules.hourlyRate = 10
        york.rules.rateChanges = [RateChange(effective: LocalDay(year: 2026, month: 3, day: 1), hourlyRate: 20)]
        let local = PayEngine.calculate(job: york, shifts: [shift(york, "2026-03-01T04:00:00Z", "2026-03-01T07:00:00Z")])[0]
        XCTAssertEqual(local.regularHours, 3, accuracy: 0.00001)
        near(local.gross, 50)
    }
    func testOvertimeMultiplierUsesTheDaysRate() {
        var j = job(); j.rules.hourlyRate = 10
        j.rules.rateChanges = [RateChange(effective: LocalDay(year: 2026, month: 3, day: 1), hourlyRate: 30)]
        let line = PayEngine.calculate(job: j, shifts: [shift(j, "2026-03-02T08:00:00Z", "2026-03-02T18:00:00Z")])[0]
        XCTAssertEqual(line.regularHours, 8, accuracy: 0.00001)
        XCTAssertEqual(line.overtimeHours, 2, accuracy: 0.00001)
        near(line.gross, 330)
    }
    func testOldJSONWithoutNewKeysDecodesAndPaysIdentically() throws {
        let j = job()
        var archive = Archive(); archive.jobs = [j]
        archive.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]
        let before = PayEngine.calculate(job: j, shifts: archive.shifts)[0].gross
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: archive.encoded()) as? [String: Any])
        object.removeValue(forKey: "payslips")
        var jobs = try XCTUnwrap(object["jobs"] as? [[String: Any]])
        jobs[0].removeValue(forKey: "leaveHoursPerDay")
        jobs[0].removeValue(forKey: "paidLeaveKinds")
        jobs[0].removeValue(forKey: "goal")
        var rules = try XCTUnwrap(jobs[0]["rules"] as? [String: Any])
        rules.removeValue(forKey: "rateChanges")
        rules.removeValue(forKey: "deductions")
        jobs[0]["rules"] = rules
        object["jobs"] = jobs
        let decoded = try Archive.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(decoded.payslips.isEmpty)
        XCTAssertEqual(decoded.jobs[0].leaveHoursPerDay, 0)
        XCTAssertEqual(decoded.jobs[0].paidLeaveKinds, [.vacation, .sick])
        XCTAssertNil(decoded.jobs[0].goal)
        XCTAssertTrue(decoded.jobs[0].rules.rateChanges.isEmpty)
        XCTAssertTrue(decoded.jobs[0].rules.deductions.isEmpty)
        XCTAssertEqual(PayEngine.calculate(job: decoded.jobs[0], shifts: decoded.shifts)[0].gross, before)
        near(before, 160)
    }
    func testLeavePayAllocationKindsAndZeroHours() {
        var j = job(); j.leaveHoursPerDay = 8; j.rules.hourlyRate = 20
        let vacation = LeaveEntry(jobID: j.id, start: LocalDay(year: 2026, month: 12, day: 1), end: LocalDay(year: 2026, month: 12, day: 4), days: 2, kind: .vacation)
        let all = PayEngine.leavePay(job: j, leave: [vacation])
        XCTAssertEqual(all.hours, 16, accuracy: 0.00001)
        XCTAssertEqual(all.gross, 320)
        let partial = PayEngine.leavePay(job: j, leave: [vacation], interval: DateInterval(start: date("2026-12-03T00:00:00Z"), end: date("2026-12-05T00:00:00Z")))
        XCTAssertEqual(partial.hours, 8, accuracy: 0.00001)
        XCTAssertEqual(partial.gross, 160)
        let unpaid = LeaveEntry(jobID: j.id, start: vacation.start, end: vacation.end, days: 2, kind: .unpaid)
        let other = LeaveEntry(jobID: j.id, start: LocalDay(year: 2026, month: 11, day: 2), end: LocalDay(year: 2026, month: 11, day: 2), days: 1, kind: .other)
        XCTAssertEqual(PayEngine.leavePay(job: j, leave: [unpaid, other]).gross, 0)
        j.rules.rateChanges = [RateChange(effective: LocalDay(year: 2026, month: 12, day: 3), hourlyRate: 30)]
        let raised = PayEngine.leavePay(job: j, leave: [vacation])
        XCTAssertEqual(raised.gross, 400)
        j.leaveHoursPerDay = 0
        XCTAssertEqual(PayEngine.leavePay(job: j, leave: [vacation]).hours, 0, accuracy: 0.00001)
        XCTAssertEqual(PayEngine.leavePay(job: j, leave: [vacation]).gross, 0)
        var archive = Archive(); archive.jobs = [j]; archive.leave = [vacation]
        j.leaveHoursPerDay = 8
        archive.jobs = [j]
        let summary = Earnings.summary(job: j, archive: archive, interval: DateInterval(start: date("2026-12-03T00:00:00Z"), end: date("2026-12-05T00:00:00Z")))
        XCTAssertEqual(summary.leaveGross, 240)
        XCTAssertEqual(summary.gross, summary.shiftGross + summary.leaveGross)
    }
    func testUnpaidLeaveKindIsRejected() {
        var j = job(); j.paidLeaveKinds = [.vacation, .unpaid]
        var archive = Archive(); archive.jobs = [j]
        XCTAssertThrowsError(try archive.validated())
        j.paidLeaveKinds = [.unpaid]
        archive.jobs = [j]
        XCTAssertThrowsError(try archive.validated())
        j.paidLeaveKinds = [.vacation, .sick]
        archive.jobs = [j]
        XCTAssertNoThrow(try archive.validated())
    }
    func testNetEstimatePreTaxAndPostTax() {
        var rules = PayRules(); rules.taxPercent = 20
        rules.deductions = [Deduction(name: "Pension", percent: 5, preTax: true), Deduction(name: "Union", percent: 1, preTax: false)]
        let estimate = NetEstimate(gross: 1000, rules: rules)
        XCTAssertEqual(estimate.preTax, 50)
        XCTAssertEqual(estimate.tax, 190)
        XCTAssertEqual(estimate.postTax, 10)
        XCTAssertEqual(estimate.net, 750)
        var taxOnly = PayRules(); taxOnly.taxPercent = 20
        XCTAssertEqual(NetEstimate(gross: 1000, rules: taxOnly).net, 800)
    }
    func testMarginalIncludesLaterOvertimeAndEditExcludesOriginal() {
        var j = job(); j.rules.weekStartsOn = 2
        let later = ["2026-03-03", "2026-03-04", "2026-03-05", "2026-03-06", "2026-03-07"].map { shift(j, "\($0)T08:00:00Z", "\($0)T16:00:00Z") }
        let monday = shift(j, "2026-03-02T08:00:00Z", "2026-03-02T16:00:00Z")
        let added = PayEngine.marginal(job: j, shifts: later, candidate: monday)
        near(added.gross, 240)
        let original = monday
        var edited = Shift(jobID: j.id, start: original.start, end: date("2026-03-02T18:00:00Z"))
        let replaced = PayEngine.marginal(job: j, shifts: [original], candidate: edited, replacing: original.id)
        near(replaced.gross, 220)
        edited = original
        edited.end = date("2026-03-02T18:00:00Z")
        let sameIdentity = PayEngine.marginal(job: j, shifts: [original], candidate: edited, replacing: original.id)
        near(sameIdentity.gross, 220)
        near(sameIdentity.net, 220)
    }
    func testPayslipToleranceBothSides() throws {
        let j = job()
        var archive = Archive(); archive.jobs = [j]
        archive.shifts = [shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")]
        let day = LocalDay(year: 2026, month: 12, day: 1)
        var slip = Payslip(jobID: j.id, start: day, end: day, gross: 0)
        let expected = try XCTUnwrap(Earnings.reconcile(payslip: slip, job: j, archive: archive)).expectedGross
        near(expected, 160)
        let percent = abs(expected) / 100
        func flagged(_ paid: Decimal, net: Decimal? = nil) -> PayslipCheck {
            slip.gross = paid; slip.net = net
            return Earnings.reconcile(payslip: slip, job: j, archive: archive)!
        }
        XCTAssertFalse(flagged(expected).grossMismatch)
        XCTAssertNil(flagged(expected).netDifference)
        XCTAssertFalse(flagged(expected + percent).grossMismatch)
        XCTAssertTrue(flagged(expected + percent + Decimal(string: "0.01")!).grossMismatch)
        XCTAssertFalse(flagged(expected - percent).grossMismatch)
        XCTAssertTrue(flagged(expected - percent - Decimal(string: "0.01")!).grossMismatch)
        archive.shifts = [shift(j, "2026-12-02T08:00:00Z", "2026-12-02T09:00:00Z")]
        let smallDay = LocalDay(year: 2026, month: 12, day: 2)
        slip = Payslip(jobID: j.id, start: smallDay, end: smallDay, gross: 0)
        let small = try XCTUnwrap(Earnings.reconcile(payslip: slip, job: j, archive: archive)).expectedGross
        near(small, 20)
        XCTAssertFalse(flagged(small + 1, net: small + 1).grossMismatch)
        XCTAssertFalse(flagged(small + 1, net: small + 1).netMismatch)
        let over = flagged(small + Decimal(string: "1.01")!, net: small - Decimal(string: "1.01")!)
        XCTAssertTrue(over.grossMismatch)
        XCTAssertTrue(over.netMismatch)
        near(over.grossDifference, 1.01)
    }
    func testGoalShiftsNeededAndNoHistory() throws {
        var j = job(); j.goal = IncomeGoal(monthlyAmount: 1000, basis: .gross)
        var archive = Archive(); archive.jobs = [j]
        let now = date("2026-12-15T12:00:00Z")
        let empty = Earnings.goalProgress(job: j, archive: archive, now: now)
        XCTAssertEqual(empty?.hasHistory, false)
        XCTAssertNil(empty?.shiftsNeeded)
        XCTAssertEqual(empty?.earned, 0)
        archive.shifts = [shift(j, "2026-12-10T08:00:00Z", "2026-12-10T16:00:00Z")]
        let progress = Earnings.goalProgress(job: j, archive: archive, now: now)
        near(try XCTUnwrap(progress).earned, 160)
        XCTAssertEqual(progress?.shiftsNeeded, 6)
        var future = shift(j, "2027-01-10T08:00:00Z", "2027-01-10T16:00:00Z"); future.adjustment = 1000
        XCTAssertEqual(Earnings.goalProgress(job: j, archive: { var a = archive; a.shifts.append(future); return a }(), now: now)?.shiftsNeeded, 6)
        j.rules.taxPercent = 10
        j.goal = IncomeGoal(monthlyAmount: 300, basis: .net)
        archive.jobs = [j]
        let net = Earnings.goalProgress(job: j, archive: archive, now: now)
        near(try XCTUnwrap(net).earned, 144)
        XCTAssertEqual(net?.shiftsNeeded, 2)
    }
    func testPayFeatureValidationLimits() throws {
        var j = job()
        var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
        let origin = try XCTUnwrap(LocalDay(year: 2026, month: 1, day: 1).date)
        j.rules.rateChanges = (0..<101).map { offset in RateChange(effective: LocalDay(utc.date(byAdding: .day, value: offset, to: origin)!, calendar: utc), hourlyRate: 10) }
        XCTAssertFalse(j.rules.isValid)
        j.rules.rateChanges.removeLast()
        XCTAssertTrue(j.rules.isValid)
        j.rules.rateChanges[1].effective = j.rules.rateChanges[0].effective
        XCTAssertFalse(j.rules.isValid)
        j.rules.rateChanges = [RateChange(effective: LocalDay(year: 2026, month: 2, day: 31), hourlyRate: 10)]
        XCTAssertFalse(j.rules.isValid)
        j.rules.rateChanges = [RateChange(effective: LocalDay(year: 2026, month: 3, day: 1), hourlyRate: 1_000_001)]
        XCTAssertFalse(j.rules.isValid)
        j.rules.rateChanges = []
        j.rules.deductions = (0..<21).map { Deduction(name: "D\($0)", percent: 1, preTax: false) }
        XCTAssertFalse(j.rules.isValid)
        j.rules.deductions = [Deduction(name: " ", percent: 1, preTax: false)]
        XCTAssertFalse(j.rules.isValid)
        j.rules.deductions = [Deduction(name: String(repeating: "a", count: 61), percent: 1, preTax: true)]
        XCTAssertFalse(j.rules.isValid)
        j.rules.deductions = [Deduction(name: "Pension", percent: 101, preTax: true)]
        XCTAssertFalse(j.rules.isValid)
        j.rules.deductions = [Deduction(name: "A", percent: 50, preTax: true), Deduction(name: "B", percent: 50, preTax: true)]
        XCTAssertFalse(j.rules.isValid)
        j.rules.deductions = [Deduction(name: "A", percent: 100, preTax: false)]
        XCTAssertTrue(j.rules.isValid)
        j.leaveHoursPerDay = 24
        XCTAssertTrue(j.paySettingsValid)
        j.leaveHoursPerDay = 24.01
        XCTAssertFalse(j.paySettingsValid)
        j.leaveHoursPerDay = 0
        j.goal = IncomeGoal(monthlyAmount: 0, basis: .gross)
        XCTAssertFalse(j.paySettingsValid)
        j.goal = IncomeGoal(monthlyAmount: 1_000_000_000, basis: .net)
        XCTAssertTrue(j.paySettingsValid)
        j.goal = IncomeGoal(monthlyAmount: 1_000_000_001, basis: .gross)
        XCTAssertFalse(j.paySettingsValid)
        j.goal = nil
        j.paidLeaveKinds = [.vacation, .vacation]
        var archive = Archive(); archive.jobs = [j]
        XCTAssertThrowsError(try archive.validated())
        j.paidLeaveKinds = [.vacation, .sick]
        j.rules.deductions = []
        archive.jobs = [j]
        var slip = Payslip(jobID: j.id, start: LocalDay(year: 2024, month: 1, day: 1), end: LocalDay(year: 2025, month: 1, day: 2), gross: 10)
        XCTAssertFalse(slip.isValid)
        slip.end = LocalDay(year: 2025, month: 1, day: 1)
        XCTAssertTrue(slip.isValid)
        slip.end = LocalDay(year: 2023, month: 12, day: 31)
        XCTAssertFalse(slip.isValid)
        slip = Payslip(jobID: j.id, start: LocalDay(year: 2026, month: 1, day: 1), end: LocalDay(year: 2026, month: 1, day: 2), gross: -1)
        XCTAssertFalse(slip.isValid)
        slip.gross = 1_000_000_000
        slip.net = 1_000_000_001
        XCTAssertFalse(slip.isValid)
        slip.net = 10
        slip.note = String(repeating: "n", count: 2001)
        XCTAssertFalse(slip.isValid)
        slip.note = ""
        slip.net = nil
        archive.payslips = [slip, slip]
        XCTAssertThrowsError(try archive.validated())
        archive.payslips = [Payslip(jobID: UUID(), start: slip.start, end: slip.end, gross: 1)]
        XCTAssertThrowsError(try archive.validated())
        archive.payslips = [slip]
        XCTAssertNoThrow(try archive.validated())
        let restored = try Archive.decode(archive.encoded())
        XCTAssertEqual(restored.payslips, archive.payslips)
        XCTAssertEqual(restored.jobs[0].rules.deductions, [])
    }
    func testCSVIncludesPaidLeaveRowsOnly() {
        var j = job(); j.leaveHoursPerDay = 8
        var archive = Archive(); archive.jobs = [j]
        archive.leave = [
            LeaveEntry(jobID: j.id, start: LocalDay(year: 2026, month: 12, day: 1), end: LocalDay(year: 2026, month: 12, day: 1), days: 1, kind: .vacation),
            LeaveEntry(jobID: j.id, start: LocalDay(year: 2026, month: 12, day: 2), end: LocalDay(year: 2026, month: 12, day: 2), days: 1, kind: .unpaid)
        ]
        let csv = Exchange.csv(archive: archive, interval: DateInterval(start: date("2026-12-01T00:00:00Z"), end: date("2026-12-03T00:00:00Z")))
        XCTAssertTrue(csv.contains("Vacation"))
        XCTAssertTrue(csv.contains("160"))
        XCTAssertFalse(csv.contains("Unpaid leave"))
    }
    func testWidgetSnapshotStripsPayslipsAndPayData() throws {
        var j = job(); j.rules.hourlyRate = 55; j.leaveHoursPerDay = 8
        j.goal = IncomeGoal(monthlyAmount: 2000, basis: .net)
        j.rules.deductions = [Deduction(name: "Pension", percent: 5, preTax: true)]
        var worked = shift(j, "2026-12-01T08:00:00Z", "2026-12-01T16:00:00Z")
        worked.adjustment = 12; worked.note = "secret"
        var archive = Archive(); archive.jobs = [j]; archive.shifts = [worked]
        archive.payslips = [Payslip(jobID: j.id, start: LocalDay(year: 2026, month: 12, day: 1), end: LocalDay(year: 2026, month: 12, day: 1), gross: 999, note: "paid")]
        let snapshot = archive.widgetSnapshot(now: date("2026-01-01T00:00:00Z"))
        XCTAssertTrue(snapshot.payslips.isEmpty)
        XCTAssertNil(snapshot.jobs[0].goal)
        XCTAssertEqual(snapshot.jobs[0].leaveHoursPerDay, 0)
        XCTAssertEqual(snapshot.jobs[0].rules.hourlyRate, 20)
        XCTAssertTrue(snapshot.jobs[0].rules.deductions.isEmpty)
        XCTAssertEqual(snapshot.shifts[0].adjustment, 0)
        XCTAssertEqual(snapshot.shifts[0].note, "")
        XCTAssertEqual(snapshot.jobs[0].id, j.id)
        XCTAssertNoThrow(try snapshot.validated())
    }
}
