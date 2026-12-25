import Foundation

enum ShiftBand: String, CaseIterable, Codable, Sendable {
    case day = "D", evening = "E", night = "N", full = "F", off = "O"

    static func inferred(for shift: Shift, calendar: Calendar) -> Self {
        if calendar.date(byAdding: .day, value: 1, to: shift.start) == shift.end { return .full }
        switch calendar.component(.hour, from: shift.start) {
        case 5..<12: return .day
        case 12..<18: return .evening
        default: return .night
        }
    }
}

struct ShiftHours: Codable, Equatable, Sendable {
    // Minutes after local midnight. Equal endpoints span one full local day.
    var start: Int
    var end: Int
    var unpaid = 0
    var valid: Bool {
        (0..<1440).contains(start) && (0..<1440).contains(end) &&
        (0...720).contains(unpaid) && unpaid < end - start + (end <= start ? 1440 : 0)
    }
}

enum RotationPreset: String, CaseIterable {
    case four = "DDDDOOOO"
    case mixed = "DDNNOOOO"
    case dupont = "NNNNOOODDDONNNOOODDDDOOOOOOO"
    case panama = "DDOODDDOODDOOO"
    case twoOff = "FOO"
    case fourOff = "FOOOO"
    case custom = "DENO"
}

struct RotationPattern: Codable, Equatable, Sendable {
    var cycle: [ShiftBand]
    // Only the private archive remembers which day the worker chose.
    private var anchor: LocalDay?

    func anchored(at start: Date, position: Int, in zone: TimeZone) -> Self {
        var copy = self
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        if cycle.indices.contains(position), let first = calendar.date(byAdding: .day, value: -position, to: start) {
            copy.anchor = LocalDay(first, calendar: calendar)
        }
        return copy
    }

    func position(at start: Date, in zone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let origin = anchor?.date, let target = LocalDay(start, calendar: calendar).date, !cycle.isEmpty else { return 0 }
        let distance = Int(target.timeIntervalSince(origin) / 86400)
        return (distance % cycle.count + cycle.count) % cycle.count
    }

    var day = ShiftHours(start: 420, end: 1140)
    var evening = ShiftHours(start: 840, end: 1320)
    var night = ShiftHours(start: 1140, end: 420)
    var full = ShiftHours(start: 480, end: 480)

    init(_ preset: RotationPreset) {
        cycle = preset.rawValue.compactMap { ShiftBand(rawValue: String($0)) }
        if preset == .custom { day = ShiftHours(start: 360, end: 840); night.start = 1320; night.end = 360 }
    }

    var types: [ShiftBand] { ShiftBand.allCases.filter { $0 != .off && cycle.contains($0) } }

    subscript(type: ShiftBand) -> ShiftHours {
        get {
            switch type {
            case .day: return day
            case .evening: return evening
            case .night: return night
            case .full: return full
            case .off: return ShiftHours(start: 0, end: 0)
            }
        }
        set {
            switch type {
            case .day: day = newValue
            case .evening: evening = newValue
            case .night: night = newValue
            case .full: full = newValue
            case .off: break
            }
        }
    }

    var valid: Bool {
        guard anchor == nil || anchor?.date != nil, (1...366).contains(cycle.count), !types.isEmpty,
              [day, evening, night, full].allSatisfy(\.valid), full.start == full.end else { return false }
        for (index, type) in cycle.enumerated() where type != .off {
            let next = cycle[(index + 1) % cycle.count]
            let hours = self[type]
            if next != .off && hours.end <= hours.start && hours.end > self[next].start { return false }
        }
        return true
    }

    // This allowlist deliberately has no job, date, note, location or pay fields.
    var link: String {
        let times = types.map { type in
            let hours = self[type]
            return "\(hours.start)-\(hours.end)-\(hours.unpaid)"
        }
        return "shiftfree://rotation/1/" + cycle.map(\.rawValue).joined() + "/" + times.joined(separator: "/")
    }

    init?(invitation: String) {
        guard invitation.utf8.count <= 4096,
              let link = invitation.split(whereSeparator: \.isWhitespace).first(where: { $0.hasPrefix("shiftfree://rotation/1/") }) else { return nil }
        let parts = link.dropFirst("shiftfree://rotation/1/".count).split(separator: "/", omittingEmptySubsequences: false)
        guard let code = parts.first, (1...366).contains(code.utf8.count) else { return nil }
        self.init(.four)
        cycle = code.compactMap { ShiftBand(rawValue: String($0)) }
        guard cycle.count == code.utf8.count, parts.count == types.count + 1 else { return nil }
        for (type, part) in zip(types, parts.dropFirst()) {
            let fields = part.split(separator: "-", omittingEmptySubsequences: false)
            guard fields.count == 3, let start = Int(fields[0]), let end = Int(fields[1]), let rest = Int(fields[2]) else { return nil }
            self[type] = ShiftHours(start: start, end: end, unpaid: rest)
        }
        guard valid, self.link == link else { return nil }
    }

    func shifts(job: Job, from date: Date, position: Int, days: Int) throws -> [Shift] {
        guard valid, cycle.indices.contains(position), (1...366).contains(days),
              let zone = TimeZone(identifier: job.timeZone) else { throw DataError.invalid }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let origin = calendar.startOfDay(for: date)
        func timestamp(_ index: Int, _ minutes: Int) throws -> Date {
            guard let day = calendar.date(byAdding: .day, value: index, to: origin),
                  let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0,
                                           of: day, matchingPolicy: .strict, repeatedTimePolicy: .first),
                  calendar.isDate(time, inSameDayAs: day) else { throw DataError.invalid }
            return time
        }
        var shifts: [Shift] = []
        for index in 0..<days {
            let type = cycle[(position + index) % cycle.count]
            if type == .off { continue }
            let hours = self[type]
            let start = try timestamp(index, hours.start)
            let end = try timestamp(index + (hours.end <= hours.start ? 1 : 0), hours.end)
            var shift = Shift(jobID: job.id, start: start, end: end, unpaidBreakMinutes: hours.unpaid)
            shift.band = type
            guard shift.isValid, shifts.last.map({ $0.end <= start }) ?? true else { throw DataError.invalid }
            shifts.append(shift)
        }
        return shifts
    }
}

struct ScheduleBatch: Sendable {
    var additions: [Shift] = []
    var conflicts: [Shift] = []
    var hours: Double { additions.reduce(0) { $0 + $1.paidHours } }

    init(_ candidates: [Shift], in archive: Archive) {
        // A sorted sweep checks overlap across all jobs without rescanning history for every date.
        guard let first = candidates.map(\.start).min(), let last = candidates.map(\.end).max() else { return }
        var occupied = archive.shifts.compactMap { shift -> DateInterval? in
            guard shift.end > first, shift.start < last else { return nil }
            return DateInterval(start: shift.start, end: shift.end)
        }
        let zones = Dictionary(uniqueKeysWithValues: archive.jobs.map { ($0.id, TimeZone(identifier: $0.timeZone) ?? .current) })
        for entry in archive.leave {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = zones[entry.jobID] ?? .current
            func midnight(_ day: LocalDay) -> Date? {
                cal.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
            }
            guard let start = midnight(entry.start), let last = midnight(entry.end),
                  let end = cal.date(byAdding: .day, value: 1, to: last) else { continue }
            occupied.append(DateInterval(start: start, end: end))
        }
        occupied.sort { $0.start < $1.start }
        var index = 0
        var busyUntil = Date.distantPast
        // Rotation candidates are chronological and non-overlapping.
        for shift in candidates {
            while index < occupied.count && occupied[index].start < shift.end {
                busyUntil = max(busyUntil, occupied[index].end)
                index += 1
            }
            if busyUntil > shift.start {
                conflicts.append(shift)
            } else {
                additions.append(shift)
                busyUntil = shift.end
            }
        }
    }

    func gross(job: Job, in archive: Archive) -> Decimal {
        guard let first = additions.first, let last = additions.last else { return 0 }
        // Keep the whole preceding overtime windows without repricing years of unrelated shifts.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: job.timeZone) ?? .current
        cal.firstWeekday = job.rules.weekStartsOn
        let week = cal.dateInterval(of: .weekOfYear, for: first.start)?.start ?? .distantPast
        let cutoff = job.rules.monthlyThreshold == nil ? week : .distantPast
        let history = archive.shifts.filter { $0.jobID == job.id && $0.end > cutoff && $0.start < last.end }
        let ids = Set(additions.map(\.id))
        return PayEngine.calculate(job: job, shifts: history + additions)
            .filter { ids.contains($0.id) }.reduce(Decimal.zero) { $0 + $1.gross }
    }
}

extension Archive {
    func scheduledShifts(jobID: UUID?, startingOn dates: Set<DateComponents>, calendar: Calendar) -> [Shift] {
        guard let jobID, !dates.isEmpty else { return [] }
        let days = Set(dates.compactMap { calendar.date(from: $0) }.map { calendar.startOfDay(for: $0) })
        return shifts.filter {
            !$0.clocked && $0.jobID == jobID && days.contains(calendar.startOfDay(for: $0.start))
        }.sorted { $0.start < $1.start }
    }

    mutating func undoAdditions(_ additions: [Shift]) {
        let originals = Dictionary(uniqueKeysWithValues: additions.map { ($0.id, $0) })
        shifts.removeAll { originals[$0.id] == $0 }
    }
}
