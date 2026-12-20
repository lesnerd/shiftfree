import Foundation

public struct Workplace: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var latitude: Double
    public var longitude: Double
    public var name: String
    public var remindOnArrival = false
    public var remindOnDeparture = false
    public var radius = 150
    public var arrivalMinutes = 60
    public var snoozeMinutes = 10
    public var commuteMinutes: Int?
    public var bufferMinutes = 0

    public init(latitude: Double, longitude: Double, name: String = "") {
        id = UUID()
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        latitude = try values.decode(Double.self, forKey: .latitude)
        longitude = try values.decode(Double.self, forKey: .longitude)
        name = try values.decode(String.self, forKey: .name)
        remindOnArrival = try values.decodeIfPresent(Bool.self, forKey: .remindOnArrival) ?? false
        remindOnDeparture = try values.decodeIfPresent(Bool.self, forKey: .remindOnDeparture) ?? false
        radius = try values.decodeIfPresent(Int.self, forKey: .radius) ?? 150
        arrivalMinutes = try values.decodeIfPresent(Int.self, forKey: .arrivalMinutes) ?? 60
        snoozeMinutes = try values.decodeIfPresent(Int.self, forKey: .snoozeMinutes) ?? 10
        commuteMinutes = try values.decodeIfPresent(Int.self, forKey: .commuteMinutes)
        bufferMinutes = try values.decodeIfPresent(Int.self, forKey: .bufferMinutes) ?? 0
    }

    static let monitoringLimit = 20
    var monitored: Bool { remindOnArrival || remindOnDeparture }
    var travelLead: Int? { commuteMinutes.map { $0 + bufferMinutes } }
    var isValid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude) && name.count <= 256 &&
        (100...1000).contains(radius) && (0...60).contains(arrivalMinutes) &&
        (1...60).contains(snoozeMinutes) && (0...120).contains(bufferMinutes) &&
        (commuteMinutes.map { (1...720).contains($0) } ?? true)
    }
}

extension Job {
    func workplace(for id: UUID?) -> Workplace? {
        guard let id else { return workplaces.first }
        return workplaces.first { $0.id == id }
    }
}

extension Archive {
    func workplace(for shift: Shift) -> Workplace? {
        jobs.first { $0.id == shift.jobID }?.workplace(for: shift.workplaceID)
    }

    mutating func updateJob(_ job: Job) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }) else { jobs.append(job); return }
        let removed = Set(jobs[i].workplaces.map(\.id)).subtracting(job.workplaces.map(\.id))
        jobs[i] = job
        guard !removed.isEmpty else { return }
        // A removed site reverts to the job default on shifts and templates.
        for index in shifts.indices where shifts[index].workplaceID.map(removed.contains) == true {
            shifts[index].workplaceID = nil
        }
        for index in templates.indices where templates[index].example.workplaceID.map(removed.contains) == true {
            templates[index].example.workplaceID = nil
        }
        if let site = clock?.workplaceID, removed.contains(site) { clock?.workplaceID = nil }
    }

    func workplacesToMonitor(at now: Date) -> [Workplace] {
        let defaults = Dictionary(uniqueKeysWithValues: jobs.compactMap { job in job.workplaces.first.map { (job.id, $0.id) } })
        var scheduled = Set<UUID>()
        for shift in shifts where !shift.clocked && shift.end > now {
            if let site = shift.workplaceID ?? defaults[shift.jobID] { scheduled.insert(site) }
        }
        return jobs.flatMap(\.workplaces).filter { site in
            (site.remindOnArrival && scheduled.contains(site.id)) ||
            (site.remindOnDeparture && clock?.workplaceID == site.id)
        }
    }

    func arrivalShift(at workplaceID: UUID, now: Date) -> Shift? {
        guard clock == nil,
              let job = jobs.first(where: { $0.workplace(for: workplaceID) != nil }),
              let site = job.workplace(for: workplaceID), site.remindOnArrival,
              let plan = livePlan(for: ClockSession(jobID: job.id, startedAt: now)),
              job.workplace(for: plan.workplaceID)?.id == site.id,
              plan.start.timeIntervalSince(now) <= Double(site.arrivalMinutes * 60) else { return nil }
        return plan
    }

    func departureClock(at workplaceID: UUID) -> ClockSession? {
        guard let clock, clock.workplaceID == workplaceID, clock.breakStartedAt == nil,
              jobs.first(where: { $0.id == clock.jobID })?.workplace(for: workplaceID)?.remindOnDeparture == true else { return nil }
        return clock
    }

    /// Offer a correction only for an ongoing plan, before any break is recorded.
    func missedStart(for jobID: UUID, now: Date) -> Shift? {
        if let clock, clock.jobID != jobID || clock.breakStartedAt != nil || clock.breakSeconds > 0 { return nil }
        let began = clock?.startedAt ?? now
        return shifts.first {
            $0.jobID == jobID && !$0.clocked && $0.start.addingTimeInterval(300) <= began && now < $0.end
        }
    }

    mutating func recoverStart(for plan: Shift, at date: Date, now: Date, expectedClock: ClockSession?) throws {
        guard clock == expectedClock, missedStart(for: plan.jobID, now: now) == plan,
              date >= plan.start, date <= (clock?.startedAt ?? now) else { throw DataError.invalid }
        if var session = clock {
            session.startedAt = date
            guard session.isValid else { throw DataError.invalid }
            clock = session
        } else {
            try clockIn(jobID: plan.jobID, at: date)
        }
    }
}

enum WorkplaceEvent: Equatable {
    case arrival(Shift)
    case departure(ClockSession)

    var token: String {
        switch self {
        case .arrival(let shift): return shift.id.uuidString
        case .departure(let clock): return "exit-\(clock.startedAt.timeIntervalSinceReferenceDate.bitPattern)"
        }
    }

    func canSnooze(minutes: Int, now: Date) -> Bool {
        switch self {
        case .arrival(let shift): return now.addingTimeInterval(Double(minutes * 60)) < shift.end
        case .departure: return true
        }
    }
}

extension Archive {
    func workplaceEvent(at id: UUID, now: Date) -> WorkplaceEvent? {
        if let clock = departureClock(at: id) { return .departure(clock) }
        if let shift = arrivalShift(at: id, now: now) { return .arrival(shift) }
        return nil
    }
}
