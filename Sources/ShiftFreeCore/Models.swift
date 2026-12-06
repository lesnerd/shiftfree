import Foundation

public struct PayRules: Codable, Equatable, Sendable {
    public var hourlyRate: Decimal = 20
    public var dailyThreshold: Double = 8
    public var weeklyThreshold: Double = 40
    public var monthlyThreshold: Double? = nil
    public var overtimeMultiplier: Decimal = 1.5
    public var doubleTimeThreshold: Double? = nil
    public var doubleTimeMultiplier: Decimal = 2
    public var weekendPremium: Decimal = 0
    public var weekendDays: [Int] = [1, 7]
    public var nightPremium: Decimal = 0
    public var nightStart: Int = 22
    public var nightEnd: Int = 6
    public var weekStartsOn: Int = 2 // Calendar weekday: Sunday = 1
    public init() {}
    private enum CodingKeys: String, CodingKey { case hourlyRate, dailyThreshold, weeklyThreshold, monthlyThreshold, overtimeMultiplier, doubleTimeThreshold, doubleTimeMultiplier, weekendPremium, weekendDays, nightPremium, nightStart, nightEnd, weekStartsOn }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hourlyRate = try values.decode(Decimal.self, forKey: .hourlyRate)
        dailyThreshold = try values.decode(Double.self, forKey: .dailyThreshold)
        weeklyThreshold = try values.decode(Double.self, forKey: .weeklyThreshold)
        monthlyThreshold = try values.decodeIfPresent(Double.self, forKey: .monthlyThreshold)
        overtimeMultiplier = try values.decode(Decimal.self, forKey: .overtimeMultiplier)
        doubleTimeThreshold = try values.decodeIfPresent(Double.self, forKey: .doubleTimeThreshold)
        doubleTimeMultiplier = try values.decodeIfPresent(Decimal.self, forKey: .doubleTimeMultiplier) ?? 2
        weekendPremium = try values.decode(Decimal.self, forKey: .weekendPremium)
        weekendDays = try values.decodeIfPresent([Int].self, forKey: .weekendDays) ?? [1, 7]
        nightPremium = try values.decode(Decimal.self, forKey: .nightPremium)
        nightStart = try values.decode(Int.self, forKey: .nightStart)
        nightEnd = try values.decode(Int.self, forKey: .nightEnd)
        weekStartsOn = try values.decode(Int.self, forKey: .weekStartsOn)
    }
    public var isValid: Bool {
        weekendDays.allSatisfy { (1...7).contains($0) } && Set(weekendDays).count == weekendDays.count && hourlyRate >= 0 && hourlyRate <= 1_000_000 && dailyThreshold > 0 && dailyThreshold <= 168 && weeklyThreshold > 0 && weeklyThreshold <= 168 && (monthlyThreshold.map { $0.isFinite && $0 > 0 && $0 <= 744 } ?? true) && overtimeMultiplier >= 1 && overtimeMultiplier <= 10 && (doubleTimeThreshold.map { $0.isFinite && $0 > dailyThreshold && $0 <= 168 && doubleTimeMultiplier >= overtimeMultiplier } ?? true) && doubleTimeMultiplier >= 1 && doubleTimeMultiplier <= 10 && weekendPremium >= 0 && nightPremium >= 0 && (0...23).contains(nightStart) && (0...23).contains(nightEnd) && (1...7).contains(weekStartsOn)
    }
}
public enum JobColor: String, CaseIterable, Codable, Sendable { case teal, blue, orange, purple, pink, green, gray }
public struct Job: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var currency: String
    public var timeZone: String
    public var color: JobColor = .teal
    public var rules = PayRules()
    public var annualLeaveDays: Double = 0
    public var payday: PaydaySchedule?
    public init(name: String, currency: String = "USD", timeZone: String = TimeZone.current.identifier) {
        self.name = name; self.currency = currency; self.timeZone = timeZone
    }
    private enum CodingKeys: String, CodingKey { case id, name, currency, timeZone, color, rules, annualLeaveDays, payday }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        currency = try values.decode(String.self, forKey: .currency)
        timeZone = try values.decode(String.self, forKey: .timeZone)
        color = try values.decodeIfPresent(JobColor.self, forKey: .color) ?? .teal
        rules = try values.decode(PayRules.self, forKey: .rules)
        annualLeaveDays = try values.decodeIfPresent(Double.self, forKey: .annualLeaveDays) ?? 0
        payday = try values.decodeIfPresent(PaydaySchedule.self, forKey: .payday)
    }
}
public struct LocalDay: Codable, Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int
    public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }
    public init(_ date: Date, calendar: Calendar = .current) {
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        self.init(year: gregorian.component(.year, from: date), month: gregorian.component(.month, from: date), day: gregorian.component(.day, from: date))
    }
    public var date: Date? {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
        guard (1900...2200).contains(year), let value = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              LocalDay(value, calendar: calendar) == self else { return nil }
        return value
    }
    public static func < (lhs: Self, rhs: Self) -> Bool { (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day) }
}
public enum LeaveKind: String, CaseIterable, Codable, Sendable { case vacation, sick, unpaid, other }
public struct LeaveEntry: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var jobID: UUID
    public var start: LocalDay
    public var end: LocalDay
    public var days: Double
    public var kind: LeaveKind
    public var note: String
    public init(jobID: UUID, start: LocalDay, end: LocalDay, days: Double, kind: LeaveKind = .vacation, note: String = "") {
        self.jobID = jobID; self.start = start; self.end = end; self.days = days; self.kind = kind; self.note = note
    }
    public var isValid: Bool {
        guard let first = start.date, let last = end.date, start.year == end.year, end >= start else { return false }
        return last.timeIntervalSince(first) <= 365 * 86400 && days.isFinite && days > 0 && days <= 366 && note.count <= 2000
    }
}
public struct PaydaySchedule: Codable, Equatable, Sendable {
    public enum Frequency: String, CaseIterable, Codable, Sendable { case weekly, biweekly, monthly }
    public var anchor: LocalDay
    public var frequency: Frequency
    public init(anchor: LocalDay, frequency: Frequency) { self.anchor = anchor; self.frequency = frequency }
    public var isValid: Bool { anchor.date != nil }
    public struct Period: Equatable, Sendable {
        public let start: LocalDay
        public let endExclusive: LocalDay
    }
    public func period(containing target: LocalDay) -> Period? {
        guard let anchorDate = anchor.date, let targetDate = target.date, targetDate >= anchorDate else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
        let start: LocalDay
        switch frequency {
        case .weekly, .biweekly:
            let step = frequency == .weekly ? 7 : 14
            let elapsed = calendar.dateComponents([.day], from: anchorDate, to: targetDate).day ?? 0
            guard let date = calendar.date(byAdding: .day, value: elapsed / step * step, to: anchorDate) else { return nil }
            start = LocalDay(date, calendar: calendar)
        case .monthly:
            let months = (target.year - anchor.year) * 12 + target.month - anchor.month
            guard months >= 0 else { return nil }
            func payday(_ offset: Int) -> LocalDay? {
                guard let first = calendar.date(from: DateComponents(year: anchor.year, month: anchor.month + offset, day: 1)),
                      let range = calendar.range(of: .day, in: .month, for: first) else { return nil }
                return LocalDay(year: calendar.component(.year, from: first), month: calendar.component(.month, from: first), day: min(anchor.day, range.count))
            }
            guard let candidate = payday(months) else { return nil }
            guard let selected = candidate <= target ? candidate : payday(months - 1) else { return nil }
            start = selected
        }
        guard let startDate = start.date, let dayAfter = calendar.date(byAdding: .day, value: 1, to: startDate),
              let end = next(onOrAfter: LocalDay(dayAfter, calendar: calendar)) else { return nil }
        return Period(start: start, endExclusive: end)
    }
    public func next(onOrAfter target: LocalDay) -> LocalDay? {
        guard let anchorDate = anchor.date, let targetDate = target.date else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
        if targetDate <= anchorDate { return anchor }
        switch frequency {
        case .weekly, .biweekly:
            let step = frequency == .weekly ? 7 : 14
            let elapsed = calendar.dateComponents([.day], from: anchorDate, to: targetDate).day ?? 0
            return calendar.date(byAdding: .day, value: ((elapsed + step - 1) / step) * step, to: anchorDate).map { LocalDay($0, calendar: calendar) }
        case .monthly:
            var month = (target.year - anchor.year) * 12 + target.month - anchor.month
            month = max(month, 0)
            func candidate(_ offset: Int) -> LocalDay? {
                guard let first = calendar.date(from: DateComponents(year: anchor.year, month: anchor.month + offset, day: 1)),
                      let range = calendar.range(of: .day, in: .month, for: first) else { return nil }
                return LocalDay(year: calendar.component(.year, from: first), month: calendar.component(.month, from: first), day: min(anchor.day, range.count))
            }
            guard let current = candidate(month) else { return nil }
            return current >= target ? current : candidate(month + 1)
        }
    }
}
public struct Shift: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var jobID: UUID
    public var start: Date
    public var end: Date
    public var unpaidBreakMinutes: Int
    public var note: String
    public var reminderMinutes: Int?
    public init(jobID: UUID, start: Date, end: Date, unpaidBreakMinutes: Int = 0, note: String = "", reminderMinutes: Int? = nil) {
        self.jobID = jobID; self.start = start; self.end = end; self.unpaidBreakMinutes = unpaidBreakMinutes; self.note = note; self.reminderMinutes = reminderMinutes
    }
    public var paidHours: Double { max(0, end.timeIntervalSince(start) / 3600 - Double(unpaidBreakMinutes) / 60) }
    public var isValid: Bool { start.timeIntervalSince1970 >= -2208988800 && end.timeIntervalSince1970 <= 7258118400 && note.count <= 2000 && end > start && end.timeIntervalSince(start) <= 7 * 86400 && unpaidBreakMinutes >= 0 && Double(unpaidBreakMinutes) * 60 < end.timeIntervalSince(start) && (reminderMinutes == nil || (0...10080).contains(reminderMinutes!)) }
}
public struct ShiftTemplate: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var example: Shift
    public init(name: String, example: Shift) { self.name = name; self.example = example }
    public var isValid: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 120 && example.isValid }
    public func shift(on day: LocalDay, timeZone: TimeZone) -> Shift? {
        guard isValid, let target = day.date else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let sourceDay = LocalDay(example.start, calendar: calendar)
        guard let source = sourceDay.date else { return nil }
        var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
        let offset = utc.dateComponents([.day], from: source, to: target).day ?? 0
        guard let start = calendar.date(byAdding: .day, value: offset, to: example.start),
              let end = calendar.date(byAdding: .day, value: offset, to: example.end) else { return nil }
        let result = Shift(jobID: example.jobID, start: start, end: end, unpaidBreakMinutes: example.unpaidBreakMinutes, note: example.note, reminderMinutes: example.reminderMinutes)
        return result.isValid ? result : nil
    }
}
public struct ClockSession: Codable, Equatable, Sendable {
    public var jobID: UUID
    public var startedAt: Date
    public init(jobID: UUID, startedAt: Date) { self.jobID = jobID; self.startedAt = startedAt }
}
public enum DataError: Error, LocalizedError {
    case invalid, unsupportedVersion, overlapping
    public var errorDescription: String? {
        switch self {
        case .invalid: return NSLocalizedString("Invalid data. Check dates, breaks and pay rules.", comment: "")
        case .unsupportedVersion: return NSLocalizedString("This backup needs a newer version of ShiftFree.", comment: "")
        case .overlapping: return NSLocalizedString("Shifts for the same job cannot overlap.", comment: "")
        }
    }
}
public struct Archive: Codable, Equatable, Sendable {
    public var version = 1
    public var jobs: [Job] = []
    public var shifts: [Shift] = []
    public var leave: [LeaveEntry] = []
    public var templates: [ShiftTemplate] = []
    public var clock: ClockSession?
    public init() {}
    private enum CodingKeys: String, CodingKey { case version, jobs, shifts, leave, templates, clock }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        jobs = try values.decode([Job].self, forKey: .jobs)
        shifts = try values.decode([Shift].self, forKey: .shifts)
        leave = try values.decodeIfPresent([LeaveEntry].self, forKey: .leave) ?? []
        templates = try values.decodeIfPresent([ShiftTemplate].self, forKey: .templates) ?? []
        clock = try values.decodeIfPresent(ClockSession.self, forKey: .clock)
    }
    public mutating func clockIn(jobID: UUID, at date: Date) throws {
        guard clock == nil, jobs.contains(where: { $0.id == jobID }), date.timeIntervalSince1970 >= -2208988800, date.timeIntervalSince1970 <= 7258118400 else { throw DataError.invalid }
        clock = ClockSession(jobID: jobID, startedAt: date)
        do { _ = try validated() } catch { clock = nil; throw error }
    }
    @discardableResult public mutating func clockOut(at date: Date) throws -> Shift {
        guard let clock else { throw DataError.invalid }
        let shift = Shift(jobID: clock.jobID, start: clock.startedAt, end: date)
        guard shift.isValid else { throw DataError.invalid }
        var candidate = self
        candidate.clock = nil
        candidate.shifts.append(shift)
        _ = try candidate.validated()
        self = candidate
        return shift
    }
    public func leaveUsed(jobID: UUID, year: Int) -> Double {
        leave.filter { $0.jobID == jobID && $0.start.year == year && $0.kind == .vacation }.reduce(0) { $0 + $1.days }
    }
    public func validated() throws -> Archive {
        guard version == 1 else { throw DataError.unsupportedVersion }
        guard jobs.count <= 1000, shifts.count <= 100_000, leave.count <= 100_000, templates.count <= 1000,
              Set(jobs.map(\.id)).count == jobs.count, Set(shifts.map(\.id)).count == shifts.count, Set(leave.map(\.id)).count == leave.count, Set(templates.map(\.id)).count == templates.count,
              jobs.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 120 && $0.rules.isValid && $0.annualLeaveDays.isFinite && (0...366).contains($0.annualLeaveDays) && ($0.payday?.isValid ?? true) && TimeZone(identifier: $0.timeZone) != nil && Locale.commonISOCurrencyCodes.contains($0.currency) }),
              shifts.allSatisfy({ shift in shift.isValid && jobs.contains(where: { job in job.id == shift.jobID }) }),
              leave.allSatisfy({ entry in entry.isValid && jobs.contains(where: { $0.id == entry.jobID }) }),
              templates.allSatisfy({ template in template.isValid && jobs.contains(where: { $0.id == template.example.jobID }) }),
              clock.map({ session in jobs.contains(where: { $0.id == session.jobID }) && session.startedAt.timeIntervalSince1970 >= -2208988800 && session.startedAt.timeIntervalSince1970 <= 7258118400 }) ?? true else { throw DataError.invalid }
        for job in jobs {
            let sorted = shifts.filter { $0.jobID == job.id }.sorted { $0.start < $1.start }
            for (a,b) in zip(sorted, sorted.dropFirst()) where a.end > b.start { throw DataError.overlapping }
            let absences = leave.filter { $0.jobID == job.id }.sorted { $0.start < $1.start }
            for (a,b) in zip(absences, absences.dropFirst()) where a.end >= b.start { throw DataError.invalid }
        }
        return self
    }
    public func encoded() throws -> Data { let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; return try encoder.encode(validated()) }
    public static func decode(_ data: Data) throws -> Archive {
        guard data.count <= 30_000_000 else { throw DataError.invalid }
        return try JSONDecoder().decode(Archive.self, from: data).validated()
    }
}
public enum Rotation {
    // Pattern is a sequence of work/off days. Calendar arithmetic preserves local wall time across DST.
    public static func generate(template: Shift, pattern: [Bool], days: Int, timeZone: TimeZone) -> [Shift] {
        guard template.isValid, !pattern.isEmpty, (1...730).contains(days) else { return [] }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        return (0..<days).compactMap { day in
            guard pattern[day % pattern.count], let start = calendar.date(byAdding: .day, value: day, to: template.start), let end = calendar.date(byAdding: .day, value: day, to: template.end) else { return nil }
            return Shift(jobID: template.jobID, start: start, end: end, unpaidBreakMinutes: template.unpaidBreakMinutes, note: template.note, reminderMinutes: template.reminderMinutes)
        }
    }
}
