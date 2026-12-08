import Foundation

public struct NetEstimate: Equatable, Sendable {
    public var preTax: Decimal
    public var tax: Decimal
    public var postTax: Decimal
    public var net: Decimal
    public init(gross: Decimal, rules: PayRules) {
        let prePercent = rules.deductions.filter(\.preTax).reduce(Decimal.zero) { $0 + $1.percent }
        let postPercent = rules.deductions.filter { !$0.preTax }.reduce(Decimal.zero) { $0 + $1.percent }
        preTax = gross * prePercent / 100
        tax = (gross - preTax) * rules.taxPercent / 100
        postTax = gross * postPercent / 100
        net = gross - preTax - tax - postTax
    }
}
public struct EarningsSummary: Equatable, Sendable {
    public var regularHours: Double
    public var overtimeHours: Double
    public var doubleTimeHours: Double
    public var adjustments: Decimal
    public var shiftGross: Decimal
    public var leaveHours: Double
    public var leaveGross: Decimal
    public var gross: Decimal
    public var net: NetEstimate
}
public struct GoalProgress: Equatable, Sendable {
    public var earned: Decimal
    public var target: Decimal
    public var basis: IncomeGoal.Basis
    public var shiftsNeeded: Int?
    public var hasHistory: Bool
}
public struct PayslipCheck: Equatable, Sendable {
    public var expectedGross: Decimal
    public var expectedNet: Decimal
    public var grossDifference: Decimal
    public var netDifference: Decimal?
    public var grossMismatch: Bool
    public var netMismatch: Bool
}
public enum Earnings {
    public static func summary(job: Job, archive: Archive, interval: DateInterval) -> EarningsSummary {
        let lines = PayEngine.calculate(job: job, shifts: archive.shifts, interval: interval)
        let leave = PayEngine.leavePay(job: job, leave: archive.leave, interval: interval)
        let adjustments = lines.reduce(Decimal.zero) { $0 + $1.adjustment }
        let shiftGross = lines.reduce(Decimal.zero) { $0 + $1.gross }
        let gross = shiftGross + leave.gross
        return EarningsSummary(regularHours: lines.reduce(0) { $0 + $1.regularHours }, overtimeHours: lines.reduce(0) { $0 + $1.overtimeHours }, doubleTimeHours: lines.reduce(0) { $0 + $1.doubleTimeHours }, adjustments: adjustments, shiftGross: shiftGross, leaveHours: leave.hours, leaveGross: leave.gross, gross: gross, net: NetEstimate(gross: gross, rules: job.rules))
    }
    public static func interval(job: Job, from start: LocalDay, through end: LocalDay) -> DateInterval? {
        guard end >= start, let zone = TimeZone(identifier: job.timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        guard let first = calendar.date(from: DateComponents(year: start.year, month: start.month, day: start.day)),
              let last = calendar.date(from: DateComponents(year: end.year, month: end.month, day: end.day)),
              let endExclusive = calendar.date(byAdding: .day, value: 1, to: last), first < endExclusive else { return nil }
        return DateInterval(start: first, end: endExclusive)
    }
    public static func goalProgress(job: Job, archive: Archive, now: Date = Date()) -> GoalProgress? {
        guard let goal = job.goal, let zone = TimeZone(identifier: job.timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        guard let month = calendar.dateInterval(of: .month, for: now) else { return nil }
        let earnedSummary = summary(job: job, archive: archive, interval: month)
        let earned = goal.basis == .net ? earnedSummary.net.net : earnedSummary.gross
        let recent = archive.shifts.filter { $0.jobID == job.id && $0.isValid && $0.start <= now }.sorted { $0.start > $1.start }.prefix(10)
        guard !recent.isEmpty else { return GoalProgress(earned: earned, target: goal.monthlyAmount, basis: goal.basis, shiftsNeeded: nil, hasHistory: false) }
        let lines = Dictionary(uniqueKeysWithValues: PayEngine.calculate(job: job, shifts: archive.shifts).map { ($0.id, $0.gross) })
        let total = recent.reduce(Decimal.zero) { partial, shift in
            let gross = lines[shift.id, default: 0]
            return partial + (goal.basis == .net ? NetEstimate(gross: gross, rules: job.rules).net : gross)
        }
        let typical = total / Decimal(recent.count)
        let remaining = max(Decimal.zero, goal.monthlyAmount - earned)
        return GoalProgress(earned: earned, target: goal.monthlyAmount, basis: goal.basis, shiftsNeeded: shiftsNeeded(remaining: remaining, typical: typical), hasHistory: true)
    }
    /// Paid minus expected. Flagged when the absolute difference exceeds the larger of 1 currency unit and 1% of expected.
    public static func reconcile(payslip: Payslip, job: Job, archive: Archive) -> PayslipCheck? {
        guard payslip.jobID == job.id, let period = interval(job: job, from: payslip.start, through: payslip.end) else { return nil }
        let expected = summary(job: job, archive: archive, interval: period)
        let netDifference = payslip.net.map { $0 - expected.net.net }
        return PayslipCheck(expectedGross: expected.gross, expectedNet: expected.net.net, grossDifference: payslip.gross - expected.gross, netDifference: netDifference, grossMismatch: outsideTolerance(paid: payslip.gross, expected: expected.gross), netMismatch: payslip.net.map { outsideTolerance(paid: $0, expected: expected.net.net) } ?? false)
    }
    static func outsideTolerance(paid: Decimal, expected: Decimal) -> Bool {
        abs(paid - expected) > max(Decimal(1), abs(expected) / 100)
    }
    static func shiftsNeeded(remaining: Decimal, typical: Decimal) -> Int? {
        guard typical > 0 else { return nil }
        if remaining <= 0 { return 0 }
        var source = remaining / typical
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .up)
        return NSDecimalNumber(decimal: rounded).intValue
    }
}
