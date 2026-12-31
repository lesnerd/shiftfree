import Foundation

public struct RateChange: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var effective: LocalDay
    public var hourlyRate: Decimal
}
public struct Deduction: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var percent: Decimal
    public var preTax: Bool
}
public struct IncomeGoal: Codable, Equatable, Sendable {
    public enum Basis: String, Codable, CaseIterable, Sendable { case gross, net }
    public var monthlyAmount: Decimal
    public var basis: Basis
}
public struct Payslip: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var jobID: UUID
    public var start: LocalDay
    public var end: LocalDay
    public var gross: Decimal
    public var net: Decimal?
    public var note: String = ""
    public var isValid: Bool {
        guard let first = start.date, let last = end.date, end >= start else { return false }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
        let span = calendar.dateComponents([.day], from: first, to: last).day ?? 999
        let netOK = net.map { $0 >= 0 && $0 <= gross } ?? true
        return span <= 366 && gross >= 0 && gross <= 1_000_000_000 && netOK && note.count <= 2000
    }
}
public struct PayRules: Codable, Equatable, Sendable {
    public var hourlyRate: Decimal = 20
    public var dailyThreshold: Double = 8
    public var weeklyThreshold: Double = 40
    public var monthlyThreshold: Double? = nil
    public var overtimeMultiplier: Decimal = 1.5
    public var doubleTimeThreshold: Double? = nil
    public var doubleTimeMultiplier: Decimal = 2
    var holidays: [Holiday] = []
    public var weekendPremium: Decimal = 0
    public var weekendDays: [Int] = [1, 7]
    public var nightPremium: Decimal = 0
    public var nightStart: Int = 22
    public var nightEnd: Int = 6
    public var weekStartsOn: Int = 2 // Calendar weekday: Sunday = 1
    /// Applied only when a time-clock session becomes a shift. 0 keeps the exact clocked times.
    public var roundingMinutes: Int = 0
    public var taxPercent: Decimal = 0
    public var rateChanges: [RateChange] = []
    public var deductions: [Deduction] = []
    public static let roundingChoices = [0, 1, 5, 6, 10, 15, 30]
    public init() {}
    private enum CodingKeys: String, CodingKey { case holidays, hourlyRate, dailyThreshold, weeklyThreshold, monthlyThreshold, overtimeMultiplier, doubleTimeThreshold, doubleTimeMultiplier, weekendPremium, weekendDays, nightPremium, nightStart, nightEnd, weekStartsOn, roundingMinutes, taxPercent, rateChanges, deductions }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hourlyRate = try values.decode(Decimal.self, forKey: .hourlyRate)
        dailyThreshold = try values.decode(Double.self, forKey: .dailyThreshold)
        weeklyThreshold = try values.decode(Double.self, forKey: .weeklyThreshold)
        monthlyThreshold = try values.decodeIfPresent(Double.self, forKey: .monthlyThreshold)
        overtimeMultiplier = try values.decode(Decimal.self, forKey: .overtimeMultiplier)
        doubleTimeThreshold = try values.decodeIfPresent(Double.self, forKey: .doubleTimeThreshold)
        doubleTimeMultiplier = try values.decodeIfPresent(Decimal.self, forKey: .doubleTimeMultiplier) ?? 2
        holidays = try values.decodeIfPresent([Holiday].self, forKey: .holidays) ?? []
        weekendPremium = try values.decode(Decimal.self, forKey: .weekendPremium)
        weekendDays = try values.decodeIfPresent([Int].self, forKey: .weekendDays) ?? [1, 7]
        nightPremium = try values.decode(Decimal.self, forKey: .nightPremium)
        nightStart = try values.decode(Int.self, forKey: .nightStart)
        nightEnd = try values.decode(Int.self, forKey: .nightEnd)
        weekStartsOn = try values.decode(Int.self, forKey: .weekStartsOn)
        roundingMinutes = try values.decodeIfPresent(Int.self, forKey: .roundingMinutes) ?? 0
        taxPercent = try values.decodeIfPresent(Decimal.self, forKey: .taxPercent) ?? 0
        rateChanges = try values.decodeIfPresent([RateChange].self, forKey: .rateChanges) ?? []
        deductions = try values.decodeIfPresent([Deduction].self, forKey: .deductions) ?? []
    }
    /// The rate before the first change, or the last change whose effective date is on or before `day`.
    public func rate(on day: LocalDay) -> Decimal {
        rateChanges.filter { $0.effective <= day }.max { $0.effective < $1.effective }?.hourlyRate ?? hourlyRate
    }
    public var isValid: Bool {
        Holiday.valid(holidays) && Self.roundingChoices.contains(roundingMinutes) && taxPercent >= 0 && taxPercent < 100 && weekendDays.allSatisfy { (1...7).contains($0) } && Set(weekendDays).count == weekendDays.count && hourlyRate >= 0 && hourlyRate <= 1_000_000 && dailyThreshold > 0 && dailyThreshold <= 168 && weeklyThreshold > 0 && weeklyThreshold <= 168 && (monthlyThreshold.map { $0.isFinite && $0 > 0 && $0 <= 744 } ?? true) && overtimeMultiplier >= 1 && overtimeMultiplier <= 10 && (doubleTimeThreshold.map { $0.isFinite && $0 > dailyThreshold && $0 <= 168 && doubleTimeMultiplier >= overtimeMultiplier } ?? true) && doubleTimeMultiplier >= 1 && doubleTimeMultiplier <= 10 && weekendPremium >= 0 && nightPremium >= 0 && (0...23).contains(nightStart) && (0...23).contains(nightEnd) && (1...7).contains(weekStartsOn) && rateChanges.count <= 100 && Set(rateChanges.map(\.effective)).count == rateChanges.count && rateChanges.allSatisfy { $0.effective.date != nil && $0.hourlyRate >= 0 && $0.hourlyRate <= 1_000_000 } && deductions.count <= 20 && Set(deductions.map(\.id)).count == deductions.count && deductions.allSatisfy { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 60 && $0.percent >= 0 && $0.percent <= 100 } && deductions.filter(\.preTax).reduce(Decimal.zero) { $0 + $1.percent } < 100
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
    /// 0 leaves recorded absences out of pay estimates.
    public var leaveHoursPerDay: Double = 0
    public var paidLeaveKinds: [LeaveKind] = [.vacation, .sick]
    public var workplaces: [Workplace] = []
    var rotation: RotationPattern?
    public var goal: IncomeGoal?
    public init(name: String, currency: String = "USD", timeZone: String = TimeZone.current.identifier) {
        self.name = name; self.currency = currency; self.timeZone = timeZone
    }
    private enum CodingKeys: String, CodingKey { case id, name, currency, timeZone, color, rules, annualLeaveDays, payday, leaveHoursPerDay, paidLeaveKinds, goal, workplaces, rotation }
    private enum LegacyKeys: String, CodingKey { case workplace }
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
        leaveHoursPerDay = try values.decodeIfPresent(Double.self, forKey: .leaveHoursPerDay) ?? 0
        paidLeaveKinds = try values.decodeIfPresent([LeaveKind].self, forKey: .paidLeaveKinds) ?? [.vacation, .sick]
        rotation = try values.decodeIfPresent(RotationPattern.self, forKey: .rotation)
        goal = try values.decodeIfPresent(IncomeGoal.self, forKey: .goal)
        if let sites = try values.decodeIfPresent([Workplace].self, forKey: .workplaces) {
            workplaces = sites
        } else if let site = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Workplace.self, forKey: .workplace) {
            workplaces = [site]
        }
    }
    public var paySettingsValid: Bool {
        leaveHoursPerDay.isFinite && (0...24).contains(leaveHoursPerDay) && !paidLeaveKinds.contains(.unpaid) && Set(paidLeaveKinds).count == paidLeaveKinds.count && (goal.map { $0.monthlyAmount > 0 && $0.monthlyAmount <= 1_000_000_000 } ?? true)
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
public struct ScheduledHours: Codable, Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let breakMinutes: Int
    public var paidHours: Double { end.timeIntervalSince(start) / 3600 - Double(breakMinutes) / 60 }
    var valid: Bool {
        start.timeIntervalSince1970 >= -2208988800 && end.timeIntervalSince1970 <= 7258118400 &&
        end.timeIntervalSince(start) <= 7 * 86400 && breakMinutes >= 0 && paidHours > 0
    }
}

public struct Shift: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var jobID: UUID
    public var start: Date
    public var end: Date
    public var unpaidBreakMinutes: Int
    public var note: String
    public var workplaceID: UUID?
    public var reminderMinutes: Int?
    public var scheduled: ScheduledHours?
    var band: ShiftBand?
    public var clocked = false
    /// Tips, bonuses or deductions in the job currency, added to that shift's gross estimate.
    public var adjustment: Decimal = 0
    public init(jobID: UUID, start: Date, end: Date, unpaidBreakMinutes: Int = 0, note: String = "", reminderMinutes: Int? = nil, adjustment: Decimal = 0, workplaceID: UUID? = nil) {
        self.workplaceID = workplaceID
        self.jobID = jobID; self.start = start; self.end = end; self.unpaidBreakMinutes = unpaidBreakMinutes; self.note = note; self.reminderMinutes = reminderMinutes; self.adjustment = adjustment
    }
    private enum CodingKeys: String, CodingKey { case id, jobID, workplaceID, start, end, unpaidBreakMinutes, note, reminderMinutes, adjustment, scheduled, clocked, band }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        jobID = try values.decode(UUID.self, forKey: .jobID)
        workplaceID = try values.decodeIfPresent(UUID.self, forKey: .workplaceID)
        start = try values.decode(Date.self, forKey: .start)
        end = try values.decode(Date.self, forKey: .end)
        unpaidBreakMinutes = try values.decode(Int.self, forKey: .unpaidBreakMinutes)
        note = try values.decode(String.self, forKey: .note)
        scheduled = try values.decodeIfPresent(ScheduledHours.self, forKey: .scheduled)
        band = try values.decodeIfPresent(ShiftBand.self, forKey: .band)
        clocked = try values.decodeIfPresent(Bool.self, forKey: .clocked) ?? false
        reminderMinutes = try values.decodeIfPresent(Int.self, forKey: .reminderMinutes)
        adjustment = try values.decodeIfPresent(Decimal.self, forKey: .adjustment) ?? 0
    }
    public var paidHours: Double { max(0, end.timeIntervalSince(start) / 3600 - Double(unpaidBreakMinutes) / 60) }
    public var isValid: Bool { band != .off && (scheduled == nil || (clocked && scheduled?.valid == true)) && start.timeIntervalSince1970 >= -2208988800 && end.timeIntervalSince1970 <= 7258118400 && note.count <= 2000 && end > start && end.timeIntervalSince(start) <= 7 * 86400 && unpaidBreakMinutes >= 0 && Double(unpaidBreakMinutes) * 60 < end.timeIntervalSince(start) && (reminderMinutes == nil || (0...10080).contains(reminderMinutes!)) && adjustment >= -1_000_000 && adjustment <= 1_000_000 }
}
public enum TimeRounding {
    /// Rounds to the nearest multiple of `minutes` past the local hour, so half-hour time zones round on their own clock.
    public static func round(_ date: Date, minutes: Int, timeZone: TimeZone) -> Date {
        guard minutes > 0, 60 % minutes == 0 else { return date }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        guard let hour = calendar.dateInterval(of: .hour, for: date) else { return date }
        let step = Double(minutes) * 60
        return hour.start.addingTimeInterval((date.timeIntervalSince(hour.start) / step).rounded() * step)
    }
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
        var result = Shift(jobID: example.jobID, start: start, end: end, unpaidBreakMinutes: example.unpaidBreakMinutes, note: example.note, reminderMinutes: example.reminderMinutes, workplaceID: example.workplaceID)
        result.band = example.band
        return result.isValid ? result : nil
    }
}
public struct ClockSession: Codable, Equatable, Sendable {
    public var jobID: UUID
    public var workplaceID: UUID?
    public var startedAt: Date
    public var expectedEnd: Date?
    public var breakStartedAt: Date?
    public var breakSeconds: Double = 0
    public init(jobID: UUID, startedAt: Date) { self.jobID = jobID; self.startedAt = startedAt }
    private enum CodingKeys: String, CodingKey { case jobID, workplaceID, startedAt, breakStartedAt, breakSeconds, expectedEnd }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        jobID = try values.decode(UUID.self, forKey: .jobID)
        workplaceID = try values.decodeIfPresent(UUID.self, forKey: .workplaceID)
        startedAt = try values.decode(Date.self, forKey: .startedAt)
        expectedEnd = try values.decodeIfPresent(Date.self, forKey: .expectedEnd)
        breakStartedAt = try values.decodeIfPresent(Date.self, forKey: .breakStartedAt)
        breakSeconds = try values.decodeIfPresent(Double.self, forKey: .breakSeconds) ?? 0
    }
    public func totalBreak(at date: Date) -> Double { breakSeconds + (breakStartedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0) }
    var isValid: Bool {
        (expectedEnd.map { $0 > startedAt && $0.timeIntervalSince(startedAt) <= 7 * 86400 } ?? true) &&
        startedAt.timeIntervalSince1970 >= -2208988800 && startedAt.timeIntervalSince1970 <= 7258118400 && breakSeconds.isFinite && breakSeconds >= 0 && breakSeconds <= 7 * 86400 && (breakStartedAt.map { $0 >= startedAt && $0.timeIntervalSince1970 <= 7258118400 } ?? true)
    }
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
    public var payslips: [Payslip] = []
    public init() {}
    private enum CodingKeys: String, CodingKey { case version, jobs, shifts, leave, templates, clock, payslips }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        jobs = try values.decode([Job].self, forKey: .jobs)
        shifts = try values.decode([Shift].self, forKey: .shifts)
        leave = try values.decodeIfPresent([LeaveEntry].self, forKey: .leave) ?? []
        templates = try values.decodeIfPresent([ShiftTemplate].self, forKey: .templates) ?? []
        clock = try values.decodeIfPresent(ClockSession.self, forKey: .clock)
        payslips = try values.decodeIfPresent([Payslip].self, forKey: .payslips) ?? []
    }
    public mutating func clockIn(jobID: UUID, at date: Date) throws {
        guard clock == nil, jobs.contains(where: { $0.id == jobID }), date.timeIntervalSince1970 >= -2208988800, date.timeIntervalSince1970 <= 7258118400 else { throw DataError.invalid }
        var session = ClockSession(jobID: jobID, startedAt: date)
        let plan = livePlan(for: session)
        session.workplaceID = jobs.first { $0.id == jobID }?.workplace(for: plan?.workplaceID)?.id
        clock = session
        do { _ = try validated() } catch { clock = nil; throw error }
    }
    public mutating func startClockBreak(at date: Date) throws {
        guard var session = clock, session.breakStartedAt == nil, date >= session.startedAt else { throw DataError.invalid }
        session.breakStartedAt = date
        clock = session
    }
    public mutating func endClockBreak(at date: Date) throws {
        guard var session = clock, let began = session.breakStartedAt, date >= began else { throw DataError.invalid }
        session.breakSeconds += date.timeIntervalSince(began)
        session.breakStartedAt = nil
        clock = session
    }
    /// Break time recorded on the clock becomes the shift's unpaid break. Job rounding moves only the start and end.
    func clockEntry(at date: Date) throws -> Shift {
        guard let clock, let job = jobs.first(where: { $0.id == clock.jobID }) else { throw DataError.invalid }
        var start = clock.startedAt, end = date
        if let zone = TimeZone(identifier: job.timeZone), job.rules.roundingMinutes > 0 {
            let roundedStart = TimeRounding.round(start, minutes: job.rules.roundingMinutes, timeZone: zone)
            let roundedEnd = TimeRounding.round(end, minutes: job.rules.roundingMinutes, timeZone: zone)
            if roundedEnd > roundedStart { start = roundedStart; end = roundedEnd }
        }
        let breakMinutes = Int((clock.totalBreak(at: date) / 60).rounded())
        let shift = Shift(jobID: clock.jobID, start: start, end: end, unpaidBreakMinutes: breakMinutes, workplaceID: clock.workplaceID)
        guard shift.isValid else { throw DataError.invalid }
        return shift
    }

    public func matchingPlan(at date: Date) throws -> Shift? {
        let entry = try clockEntry(at: date)
        let matches = shifts.filter { $0.jobID == entry.jobID && $0.start < entry.end && entry.start < $0.end }
        guard matches.count <= 1, matches.first?.clocked != true else { throw DataError.overlapping }
        return matches.first
    }

    @discardableResult public mutating func clockOut(at date: Date, replacing plan: Shift? = nil) throws -> Shift {
        var shift = try clockEntry(at: date)
        shift.clocked = true
        var candidate = self
        if let plan {
            guard try matchingPlan(at: date) == plan else { throw DataError.invalid }
            shift.id = plan.id
            shift.band = plan.band
            shift.workplaceID = plan.workplaceID ?? clock?.workplaceID
            shift.note = plan.note
            shift.adjustment = plan.adjustment
            shift.scheduled = ScheduledHours(start: plan.start, end: plan.end, breakMinutes: plan.unpaidBreakMinutes)
            candidate.shifts.removeAll { $0.id == plan.id }
        }
        candidate.clock = nil
        candidate.shifts.append(shift)
        _ = try candidate.validated()
        self = candidate
        return shift
    }
    /// New shifts moved by whole days in each job's time zone, keeping local wall time. Tips and adjustments are not copied.
    public func copies(of source: [Shift], movedByDays days: Int) -> [Shift] {
        source.compactMap { shift in
            guard let zone = jobs.first(where: { $0.id == shift.jobID }).flatMap({ TimeZone(identifier: $0.timeZone) }) else { return nil }
            var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
            guard let start = calendar.date(byAdding: .day, value: days, to: shift.start), let end = calendar.date(byAdding: .day, value: days, to: shift.end) else { return nil }
            var copy = Shift(jobID: shift.jobID, start: start, end: end, unpaidBreakMinutes: shift.unpaidBreakMinutes, note: shift.note, reminderMinutes: shift.reminderMinutes, workplaceID: shift.workplaceID)
            copy.band = shift.band
            return copy
        }
    }
    /// Matches job names and notes, ignoring case and diacritics. Newest shifts first.
    public func search(_ query: String) -> [Shift] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let names = Dictionary(uniqueKeysWithValues: jobs.map { ($0.id, $0.name) })
        return shifts.filter { shift in
            shift.note.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil || (names[shift.jobID]?.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
        }.sorted { $0.start > $1.start }
    }
    public func leaveUsed(jobID: UUID, year: Int) -> Double {
        leave.filter { $0.jobID == jobID && $0.start.year == year && $0.kind == .vacation }.reduce(0) { $0 + $1.days }
    }
    public func validated() throws -> Archive {
        guard version == 1 else { throw DataError.unsupportedVersion }
        let workplaces = jobs.flatMap(\.workplaces)
        func validSite(_ id: UUID?, for jobID: UUID) -> Bool {
            guard let job = jobs.first(where: { $0.id == jobID }) else { return false }
            return id == nil || job.workplace(for: id) != nil
        }
        guard workplaces.allSatisfy(\.isValid), Set(workplaces.map(\.id)).count == workplaces.count,
              workplaces.filter(\.monitored).count <= Workplace.monitoringLimit,
              jobs.count <= 1000, shifts.count <= 100_000, leave.count <= 100_000, templates.count <= 1000, payslips.count <= 10_000,
              Set(jobs.map(\.id)).count == jobs.count, Set(shifts.map(\.id)).count == shifts.count, Set(leave.map(\.id)).count == leave.count, Set(templates.map(\.id)).count == templates.count, Set(payslips.map(\.id)).count == payslips.count,
              jobs.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 120 && ($0.rotation?.valid ?? true) && $0.rules.isValid && $0.paySettingsValid && $0.annualLeaveDays.isFinite && (0...366).contains($0.annualLeaveDays) && ($0.payday?.isValid ?? true) && TimeZone(identifier: $0.timeZone) != nil && Locale.commonISOCurrencyCodes.contains($0.currency) }),
              shifts.allSatisfy({ shift in shift.isValid && validSite(shift.workplaceID, for: shift.jobID) }),
              leave.allSatisfy({ entry in entry.isValid && jobs.contains(where: { $0.id == entry.jobID }) }),
              templates.allSatisfy({ template in template.isValid && validSite(template.example.workplaceID, for: template.example.jobID) }),
              payslips.allSatisfy({ slip in slip.isValid && jobs.contains(where: { $0.id == slip.jobID }) }),
              clock.map({ session in validSite(session.workplaceID, for: session.jobID) && session.isValid }) ?? true else { throw DataError.invalid }
        for job in jobs {
            let sorted = shifts.filter { $0.jobID == job.id }.sorted { $0.start < $1.start }
            for (a,b) in zip(sorted, sorted.dropFirst()) where a.end > b.start { throw DataError.overlapping }
            let absences = leave.filter { $0.jobID == job.id }.sorted { $0.start < $1.start }
            for (a,b) in zip(absences, absences.dropFirst()) where a.end >= b.start { throw DataError.invalid }
        }
        return self
    }
    /// Names, colors, labels and current month / upcoming times only. Rates, goals, notes, adjustments, and payslips stay out of the widget snapshot.
    public func widgetSnapshot(now: Date = Date()) -> Archive {
        var snapshot = self
        snapshot.jobs = jobs.map { Job(name: $0.name, currency: $0.currency, timeZone: $0.timeZone) }
        for index in snapshot.jobs.indices { snapshot.jobs[index].id = jobs[index].id; snapshot.jobs[index].color = jobs[index].color }
        let from = Calendar.current.date(byAdding: .day, value: -38, to: now) ?? now
        snapshot.shifts = shifts.filter { $0.end > from }.map {
            var copy = Shift(jobID: $0.jobID, start: $0.start, end: $0.end)
            copy.band = $0.band
            return copy
        }
        snapshot.leave = []
        snapshot.templates = []
        snapshot.clock = nil
        snapshot.payslips = []
        return snapshot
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
