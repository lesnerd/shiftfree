import Foundation

struct AgentRequest: Decodable {
    enum Action: String, Decodable {
        case jobs, next_shift, shifts_on, clock_status, add_shift, edit_shift, clock_in, clock_out
    }
    struct Arguments: Decodable {
        var jobID: UUID?
        var shiftID: UUID?
        var start: String?
        var end: String?
        var breakMinutes: Int?
        var date: String?
    }
    let name: Action
    let arguments: Arguments

    struct Review {
        let original: Archive
        let candidate: Archive
        let summary: String
        let result: Data
        let expires: TimeInterval

        func approved(current: Archive, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) throws -> Archive {
            guard uptime < expires, current == original else { throw DataError.invalid }
            return candidate
        }
    }
    enum Outcome {
        case reply(Data)
        case review(Review)
    }

    func prepare(_ archive: Archive, now: Date = Date(), zone: TimeZone = .current) throws -> Outcome {
        let iso = ISO8601DateFormatter()
        iso.timeZone = zone
        let args = arguments
        func encode(_ fields: [String: Any]) throws -> Data {
            var value = fields
            value["timeZone"] = zone.identifier
            value["asOf"] = iso.string(from: now)
            return try JSONSerialization.data(withJSONObject: value)
        }
        func row(_ shift: Shift) -> [String: Any] {
            ["shiftID": shift.id.uuidString, "jobID": shift.jobID.uuidString,
             "job": archive.jobs.first { $0.id == shift.jobID }?.name ?? "",
             "start": iso.string(from: shift.start), "end": iso.string(from: shift.end),
             "breakMinutes": shift.unpaidBreakMinutes, "clocked": shift.clocked]
        }
        func describe(_ shift: Shift) -> String {
            "\(iso.string(from: shift.start)) → \(iso.string(from: shift.end))\nUnpaid break: \(shift.unpaidBreakMinutes) min"
        }
        func timestamp(_ text: String?) throws -> Date {
            guard let text, text.utf8.count <= 25,
                  text.range(of: #"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(Z|[+-]\d\d:\d\d)$"#, options: .regularExpression) != nil,
                  let date = iso.date(from: text) else { throw DataError.invalid }
            return date
        }
        var value = archive
        var details: String
        var result: [String: Any] = ["saved": true]
        let jobID: UUID
        switch name {
        case .jobs:
            return .reply(try encode(["jobs": archive.jobs.map {
                ["jobID": $0.id.uuidString, "name": $0.name, "timeZone": $0.timeZone]
            }]))
        case .clock_status:
            var status: [String: Any] = ["running": archive.clock != nil]
            if let clock = archive.clock {
                status["jobID"] = clock.jobID.uuidString
                status["start"] = iso.string(from: clock.startedAt)
                status["onBreak"] = clock.breakStartedAt != nil
            }
            return .reply(try encode(status))
        case .next_shift:
            let next = archive.shifts.lazy.filter { $0.end > now }.min { $0.start < $1.start }
            return .reply(try encode(["shifts": [next].compactMap { $0 }.map(row)]))
        case .shifts_on:
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.calendar = calendar
            format.timeZone = zone
            format.dateFormat = "yyyy-MM-dd"
            guard let day = args.date, let date = format.date(from: day), format.string(from: date) == day,
                  let interval = calendar.dateInterval(of: .day, for: date) else { throw DataError.invalid }
            let shifts = archive.shifts.filter { $0.start < interval.end && $0.end > interval.start }
            return .reply(try encode(["shifts": shifts.sorted { $0.start < $1.start }.map(row)]))
        case .add_shift, .edit_shift:
            let start = try timestamp(args.start)
            let end = try timestamp(args.end)
            guard let minutes = args.breakMinutes, (0...10080).contains(minutes) else { throw DataError.invalid }
            let updated: Shift
            if name == .edit_shift {
                guard let index = value.shifts.firstIndex(where: { $0.id == args.shiftID }),
                      !value.shifts[index].clocked else { throw DataError.invalid }
                details = "Edit shift\nBefore\n" + describe(value.shifts[index]) + "\nAfter\n"
                value.shifts[index].start = start
                value.shifts[index].end = end
                value.shifts[index].unpaidBreakMinutes = minutes
                updated = value.shifts[index]
            } else {
                guard let id = args.jobID else { throw DataError.invalid }
                updated = Shift(jobID: id, start: start, end: end, unpaidBreakMinutes: minutes)
                value.shifts.append(updated)
                details = "Add shift\n"
            }
            jobID = updated.jobID
            details += describe(updated)
            result["shift"] = row(updated)
        case .clock_in:
            guard let id = args.jobID else { throw DataError.invalid }
            jobID = id
            try value.clockIn(jobID: id, at: now)
            details = "Clock in at " + iso.string(from: now)
            result["running"] = true
        case .clock_out:
            let plan = try value.matchingPlan(at: now)
            let entry = try value.clockOut(at: now, replacing: plan)
            jobID = entry.jobID
            details = "Clock out\n" + describe(entry)
            if let plan { details += "\nReplace planned hours for pay\n" + describe(plan) }
            result["shift"] = row(entry)
            result["running"] = false
        }
        guard let job = archive.jobs.first(where: { $0.id == jobID }) else { throw DataError.invalid }
        return .review(Review(original: archive, candidate: try value.validated(),
                              summary: "\(job.name) · \(zone.identifier)\n\(details)",
                              result: try encode(result), expires: ProcessInfo.processInfo.systemUptime + 45))
    }
}
