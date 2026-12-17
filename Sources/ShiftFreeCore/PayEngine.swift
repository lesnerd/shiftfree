import Foundation
public struct PayLine: Identifiable, Sendable {
    public var id: UUID
    public var regularHours: Double = 0
    public var overtimeHours: Double = 0
    public var doubleTimeHours: Double = 0
    /// Included in `gross`.
    public var adjustment: Decimal = 0
    public var gross: Decimal = 0
}
public enum PayEngine {
    /// All history is passed in so a report beginning mid-week or mid-month does not reset overtime.
    /// Unpaid breaks are deducted from the end; premiums are additive and not multiplied.
    /// Daily overtime does not consume the weekly or monthly regular-hours allowance.
    /// Monthly overtime is optional and resets at the job calendar’s month boundary.
    /// A shift's tip or adjustment counts once, in the report containing the shift's start.
    /// Each worked minute uses the rate in effect on that job-local day. Leave hours are paid separately and do not count toward overtime.
    public static func calculate(job: Job, shifts: [Shift], interval: DateInterval? = nil) -> [PayLine] {
        calculate(job: job, shifts: shifts, interval: interval, onSegment: nil)
    }

    static func calculate(job: Job, shifts: [Shift], interval: DateInterval?,
                          onSegment: ((UUID, Date, Decimal) -> Void)?) -> [PayLine] {
        guard job.rules.isValid else { return [] }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: job.timeZone) ?? .gmt
        cal.firstWeekday = job.rules.weekStartsOn; cal.minimumDaysInFirstWeek = 1
        var daily: [Date: Double] = [:], weekly: [Date: Double] = [:], monthly: [Date: Double] = [:]
        let rules = job.rules
        return shifts.filter { $0.jobID == job.id && $0.isValid }.sorted { $0.start < $1.start }.map { shift in
            var line = PayLine(id: shift.id)
            if interval?.contains(shift.start) ?? true, shift.start != interval?.end {
                line.adjustment = shift.adjustment
                line.gross = shift.adjustment
            }
            var cursor = shift.start
            let paidEnd = shift.end.addingTimeInterval(-Double(shift.unpaidBreakMinutes) * 60)
            while cursor < paidEnd {
                let day = cal.startOfDay(for: cursor)
                let week = cal.dateInterval(of: .weekOfYear, for: cursor)!.start
                let month = cal.dateInterval(of: .month, for: cursor)!.start
                let nextMinute = cursor.addingTimeInterval(60)
                let midnight = cal.date(byAdding: .day, value: 1, to: day)!
                let hourEnd = cal.dateInterval(of: .hour, for: cursor)!.end
                var end = min(nextMinute, paidEnd, midnight, hourEnd)
                if let interval {
                    if cursor < interval.start { end = min(end, interval.start) }
                    if cursor < interval.end { end = min(end, interval.end) }
                }
                let hours = end.timeIntervalSince(cursor) / 3600
                let priorDaily = daily[day, default: 0]
                let monthlyRemaining = rules.monthlyThreshold.map { max(0, $0 - monthly[month, default: 0]) } ?? hours
                let regular = min(hours, max(0, rules.dailyThreshold - priorDaily), max(0, rules.weeklyThreshold - weekly[week, default: 0]), monthlyRemaining)
                let doubleTime = rules.doubleTimeThreshold.map { threshold in
                    max(0, priorDaily + hours - threshold) - max(0, priorDaily - threshold)
                } ?? 0
                let overtime = max(0, hours - regular - doubleTime)
                daily[day, default: 0] += hours
                weekly[week, default: 0] += regular
                monthly[month, default: 0] += regular
                if interval == nil || (cursor >= interval!.start && cursor < interval!.end) {
                    let hour = cal.component(.hour, from: cursor)
                    let night = rules.nightStart > rules.nightEnd ? hour >= rules.nightStart || hour < rules.nightEnd : hour >= rules.nightStart && hour < rules.nightEnd
                    let weekday = cal.component(.weekday, from: cursor)
                    let premium = (rules.weekendDays.contains(weekday) ? rules.weekendPremium : 0) + (night ? rules.nightPremium : 0)
                    let rate = rules.rate(on: LocalDay(day, calendar: cal))
                    line.regularHours += regular; line.overtimeHours += overtime; line.doubleTimeHours += doubleTime
                    line.gross += Decimal(regular) * rate + Decimal(overtime) * rate * rules.overtimeMultiplier + Decimal(doubleTime) * rate * rules.doubleTimeMultiplier + Decimal(hours) * premium
                }
                onSegment?(shift.id, end, line.gross)
                cursor = end
            }
            return line
        }
    }
    /// Days of a paid entry share `days` evenly. A job-local day counts when its start falls in `interval`.
    public static func leavePay(job: Job, leave: [LeaveEntry], interval: DateInterval? = nil) -> (hours: Double, gross: Decimal) {
        guard job.rules.isValid, job.leaveHoursPerDay > 0, let zone = TimeZone(identifier: job.timeZone) else { return (0, 0) }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
        var hours = 0.0
        var gross = Decimal.zero
        for entry in leave where entry.jobID == job.id && entry.isValid && entry.kind != .unpaid && job.paidLeaveKinds.contains(entry.kind) {
            guard let first = entry.start.date, let last = entry.end.date else { continue }
            let span = (utc.dateComponents([.day], from: first, to: last).day ?? 0) + 1
            guard span > 0 else { continue }
            let perDay = entry.days / Double(span) * job.leaveHoursPerDay
            var cursor = first
            while cursor <= last {
                let local = LocalDay(cursor, calendar: utc)
                if let dayStart = cal.date(from: DateComponents(year: local.year, month: local.month, day: local.day)), interval.map({ dayStart >= $0.start && dayStart < $0.end }) ?? true {
                    hours += perDay
                    gross += Decimal(perDay) * job.rules.rate(on: local)
                }
                guard let next = utc.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = next
            }
        }
        return (hours, gross)
    }
    /// Gross and estimated-net change over the union of the candidate's job-calendar week and month. `replacing` is left out of both sides.
    public static func marginal(job: Job, shifts: [Shift], candidate: Shift, replacing: UUID? = nil) -> (gross: Decimal, net: Decimal) {
        guard job.rules.isValid, candidate.jobID == job.id, candidate.isValid, let window = marginalWindow(job: job, candidate: candidate) else { return (0, 0) }
        let base = shifts.filter { $0.id != candidate.id && $0.id != replacing }
        func total(_ list: [Shift]) -> Decimal { calculate(job: job, shifts: list, interval: window).reduce(Decimal.zero) { $0 + $1.gross } }
        let withCandidate = total(base + [candidate])
        let without = total(base)
        let gross = withCandidate - without
        let net = NetEstimate(gross: withCandidate, rules: job.rules).net - NetEstimate(gross: without, rules: job.rules).net
        return (gross, net)
    }
    private static func marginalWindow(job: Job, candidate: Shift) -> DateInterval? {
        guard let zone = TimeZone(identifier: job.timeZone) else { return nil }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone; cal.firstWeekday = job.rules.weekStartsOn; cal.minimumDaysInFirstWeek = 1
        let paidEnd = candidate.end.addingTimeInterval(-Double(candidate.unpaidBreakMinutes) * 60)
        let points = paidEnd > candidate.start ? [candidate.start, paidEnd.addingTimeInterval(-1)] : [candidate.start]
        var lower = Date.distantFuture, upper = Date.distantPast
        for point in points {
            guard let week = cal.dateInterval(of: .weekOfYear, for: point), let month = cal.dateInterval(of: .month, for: point) else { return nil }
            lower = min(lower, min(week.start, month.start)); upper = max(upper, max(week.end, month.end))
        }
        guard lower < upper else { return nil }
        return DateInterval(start: lower, end: upper)
    }
}
public struct AdPolicy: Codable, Sendable {
    public var firstUse: Date
    public var impressions: [Date] = []
    public init(firstUse: Date = Date()) { self.firstUse = firstUse }
    // Optional so existing installations retain their first-use date and report history.
    private var opens: [Date]?
    public func allowsOpen(now: Date, consent: Bool) -> Bool {
        let recent = (opens ?? []).filter { now.timeIntervalSince($0) < 86400 }
        return consent && now.timeIntervalSince(firstUse) >= 86400 && recent.count < 2
            && recent.allSatisfy { now.timeIntervalSince($0) >= 14400 }
            && impressions.allSatisfy { now.timeIntervalSince($0) >= 1800 }
    }
    public mutating func recordOpen(now: Date) {
        opens = (opens ?? []).filter { now.timeIntervalSince($0) < 86400 } + [now]
    }
    public func eligible(now: Date, consent: Bool, completedReport: Bool) -> Bool {
        consent && completedReport && (opens ?? []).allSatisfy { now.timeIntervalSince($0) >= 1800 } && now.timeIntervalSince(firstUse) >= 86400 && impressions.filter { now.timeIntervalSince($0) < 86400 }.count < 2 && (impressions.max().map { now.timeIntervalSince($0) >= 1800 } ?? true)
    }
    public mutating func record(now: Date) { impressions = impressions.filter { now.timeIntervalSince($0) < 86400 }; impressions.append(now) }
}
