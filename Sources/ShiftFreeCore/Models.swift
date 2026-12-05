import Foundation

public struct PayRules: Codable, Equatable, Sendable {
    public var hourlyRate: Decimal = 20
    public var dailyThreshold: Double = 8
    public var weeklyThreshold: Double = 40
    public var overtimeMultiplier: Decimal = 1.5
    public var weekendPremium: Decimal = 0
    public var weekendDays: [Int] = [1, 7]
    public var nightPremium: Decimal = 0
    public var nightStart: Int = 22
    public var nightEnd: Int = 6
    public var weekStartsOn: Int = 2 // Calendar weekday: Sunday = 1
    public init() {}
    private enum CodingKeys: String, CodingKey { case hourlyRate, dailyThreshold, weeklyThreshold, overtimeMultiplier, weekendPremium, weekendDays, nightPremium, nightStart, nightEnd, weekStartsOn }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hourlyRate = try values.decode(Decimal.self, forKey: .hourlyRate)
        dailyThreshold = try values.decode(Double.self, forKey: .dailyThreshold)
        weeklyThreshold = try values.decode(Double.self, forKey: .weeklyThreshold)
        overtimeMultiplier = try values.decode(Decimal.self, forKey: .overtimeMultiplier)
        weekendPremium = try values.decode(Decimal.self, forKey: .weekendPremium)
        weekendDays = try values.decodeIfPresent([Int].self, forKey: .weekendDays) ?? [1, 7]
        nightPremium = try values.decode(Decimal.self, forKey: .nightPremium)
        nightStart = try values.decode(Int.self, forKey: .nightStart)
        nightEnd = try values.decode(Int.self, forKey: .nightEnd)
        weekStartsOn = try values.decode(Int.self, forKey: .weekStartsOn)
    }
    public var isValid: Bool {
        weekendDays.allSatisfy { (1...7).contains($0) } && Set(weekendDays).count == weekendDays.count && hourlyRate >= 0 && hourlyRate <= 1_000_000 && dailyThreshold > 0 && dailyThreshold <= 168 && weeklyThreshold > 0 && weeklyThreshold <= 168 && overtimeMultiplier >= 1 && overtimeMultiplier <= 10 && weekendPremium >= 0 && nightPremium >= 0 && (0...23).contains(nightStart) && (0...23).contains(nightEnd) && (1...7).contains(weekStartsOn)
    }
}
public struct Job: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var currency: String
    public var timeZone: String
    public var rules = PayRules()
    public init(name: String, currency: String = "USD", timeZone: String = TimeZone.current.identifier) {
        self.name = name; self.currency = currency; self.timeZone = timeZone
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
    public init() {}
    public func validated() throws -> Archive {
        guard version == 1 else { throw DataError.unsupportedVersion }
        guard jobs.count <= 1000, shifts.count <= 100_000,
              Set(jobs.map(\.id)).count == jobs.count, Set(shifts.map(\.id)).count == shifts.count,
              jobs.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 120 && $0.rules.isValid && TimeZone(identifier: $0.timeZone) != nil && Locale.commonISOCurrencyCodes.contains($0.currency) }),
              shifts.allSatisfy({ shift in shift.isValid && jobs.contains(where: { job in job.id == shift.jobID }) }) else { throw DataError.invalid }
        for job in jobs {
            let sorted = shifts.filter { $0.jobID == job.id }.sorted { $0.start < $1.start }
            for (a,b) in zip(sorted, sorted.dropFirst()) where a.end > b.start { throw DataError.overlapping }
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
