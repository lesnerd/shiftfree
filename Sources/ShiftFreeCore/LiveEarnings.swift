import Foundation

extension Archive {
    func livePlan(for clock: ClockSession) -> Shift? {
        shifts.filter {
            !$0.clocked && $0.jobID == clock.jobID && $0.end > clock.startedAt &&
            $0.start <= clock.startedAt.addingTimeInterval(3600)
        }.min { $0.start < $1.start }
    }
}

/// Cache the pay engine's minute boundaries once per session. A break stops the
/// paid timeline, matching the report convention of deducting breaks at the end.
struct LiveEarnings: Sendable {
    let start: Date
    let jobID: UUID
    let currency: String
    private var points: [(date: Date, gross: Decimal)]

    init(job: Job, shifts: [Shift], start: Date) {
        self.start = start
        jobID = job.id
        currency = job.currency
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: job.timeZone) ?? .gmt
        calendar.firstWeekday = job.rules.weekStartsOn
        // A week may straddle the month boundary. Include the whole preceding
        // month so its monthly threshold can affect regular hours in this week.
        let month = calendar.dateInterval(of: .month, for: start)!.start
        let historyStart = calendar.date(byAdding: .month, value: -1, to: month)!
        var history = shifts.filter { $0.jobID == job.id && $0.end > historyStart && $0.end <= start }
        let entry = Shift(jobID: job.id, start: start, end: start.addingTimeInterval(7 * 86400))
        history.append(entry)
        var samples: [(Date, Decimal)] = [(start, 0)]
        _ = PayEngine.calculate(job: job, shifts: history, interval: nil) { id, end, gross in
            if id == entry.id { samples.append((end, gross)) }
        }
        points = samples
    }

    func gross(for clock: ClockSession, at now: Date) -> Decimal? {
        guard clock.startedAt == start, clock.jobID == jobID else { return nil }
        let paid = max(0, now.timeIntervalSince(start) - clock.totalBreak(at: now))
        let date = start.addingTimeInterval(paid)
        guard let last = points.last, date <= last.date else { return nil }
        if paid == 0 { return 0 }
        var low = 0, high = points.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if points[middle].date < date { low = middle } else { high = middle }
        }
        let a = points[low], b = points[high]
        let fraction = date.timeIntervalSince(a.date) / b.date.timeIntervalSince(a.date)
        return a.gross + (b.gross - a.gross) * Decimal(fraction)
    }
}
