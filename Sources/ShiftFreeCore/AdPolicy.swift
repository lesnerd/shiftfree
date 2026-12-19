import Foundation

public struct AdPolicy: Codable, Sendable {
    // Keep the original coding keys for upgrades, including pre-App Open installs.
    public var firstUse: Date
    public var impressions: [Date] = []
    private var opens: [Date]?

    public init(firstUse: Date = Date()) { self.firstUse = firstUse }

    private func allowsFullScreen(now: Date, consent: Bool) -> Bool {
        guard consent, now.timeIntervalSince(firstUse) >= 86_400 else { return false }
        let recent = (impressions + (opens ?? [])).filter { now.timeIntervalSince($0) < 86_400 }
        return recent.count < 2 && recent.allSatisfy { now.timeIntervalSince($0) >= 1_800 }
    }

    public func allowsOpen(now: Date, consent: Bool) -> Bool {
        allowsFullScreen(now: now, consent: consent)
            && (opens ?? []).allSatisfy { now.timeIntervalSince($0) >= 14_400 }
    }

    public func eligible(now: Date, consent: Bool, completedReport: Bool) -> Bool {
        completedReport && allowsFullScreen(now: now, consent: consent)
    }

    public mutating func recordOpen(now: Date) {
        opens = (opens ?? []).filter { now.timeIntervalSince($0) < 86_400 } + [now]
    }

    public mutating func record(now: Date) {
        impressions = impressions.filter { now.timeIntervalSince($0) < 86_400 } + [now]
    }
}

extension Archive {
    // A running clock remains authoritative on breaks and after the planned end.
    func protectsShift(at now: Date) -> Bool {
        clock != nil || shifts.contains { !$0.clocked && $0.start <= now && now < $0.end }
    }

    func nextShiftBoundary(after now: Date) -> Date? {
        guard clock == nil else { return nil }
        return shifts.lazy.filter { !$0.clocked && $0.end > now }
            .map { $0.start > now ? $0.start : $0.end }.min()
    }
}

/// Only genuine opportunities trigger a retry. Never schedule a delayed consent prompt.
struct ConsentRecovery {
    private var failures = 0
    private var retryAfter: Date?
    private(set) var finished = false

    func canAttempt(at now: Date) -> Bool {
        !finished && (retryAfter.map { now >= $0 } ?? true)
    }

    mutating func complete() { finished = true }

    mutating func failed(at now: Date) {
        let delays: [TimeInterval] = [30, 120, 600]
        retryAfter = now.addingTimeInterval(delays[min(failures, delays.count - 1)])
        failures += 1
        finished = false
    }
}

/// A single outstanding load per format. Invalidation also rejects stale failure callbacks.
struct AdCache<Ad> {
    private let lifetime: TimeInterval
    private var cached: (ad: Ad, loaded: Date)?
    private var loading: UUID?
    private var retryAfter: Date?

    init(lifetime: TimeInterval) { self.lifetime = lifetime }

    mutating func invalidate() {
        cached = nil
        loading = nil
        retryAfter = nil
    }

    mutating func discardExpired(at now: Date) {
        if let cached, !(0..<lifetime).contains(now.timeIntervalSince(cached.loaded)) {
            self.cached = nil
        }
    }

    mutating func begin(at now: Date) -> UUID? {
        discardExpired(at: now)
        guard cached == nil, loading == nil, retryAfter.map({ now >= $0 }) ?? true else { return nil }
        let token = UUID()
        loading = token
        return token
    }

    mutating func finish(_ token: UUID, ad: Ad?, at now: Date) {
        guard token == loading else { return }
        loading = nil
        cached = ad.map { ($0, now) }
        retryAfter = ad == nil ? now.addingTimeInterval(60) : nil
    }

    mutating func take(at now: Date) -> Ad? {
        discardExpired(at: now)
        defer { cached = nil }
        return cached?.ad
    }
}
