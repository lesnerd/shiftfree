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
    public static func calculate(job: Job, shifts: [Shift], interval: DateInterval? = nil) -> [PayLine] {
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
                    line.regularHours += regular; line.overtimeHours += overtime; line.doubleTimeHours += doubleTime
                    line.gross += Decimal(regular) * rules.hourlyRate + Decimal(overtime) * rules.hourlyRate * rules.overtimeMultiplier + Decimal(doubleTime) * rules.hourlyRate * rules.doubleTimeMultiplier + Decimal(hours) * premium
                }
                cursor = end
            }
            return line
        }
    }
}
public struct AdPolicy: Codable, Sendable {
    public var firstUse: Date
    public var impressions: [Date] = []
    public init(firstUse: Date = Date()) { self.firstUse = firstUse }
    public func eligible(now: Date, consent: Bool, completedReport: Bool) -> Bool {
        consent && completedReport && now.timeIntervalSince(firstUse) >= 86400 && impressions.filter { now.timeIntervalSince($0) < 86400 }.count < 2 && (impressions.max().map { now.timeIntervalSince($0) >= 1800 } ?? true)
    }
    public mutating func record(now: Date) { impressions = impressions.filter { now.timeIntervalSince($0) < 86400 }; impressions.append(now) }
}
