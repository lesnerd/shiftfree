import Foundation

struct Holiday: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var date: LocalDay
    var name: String
    var multiplier: Decimal = 2

    static func valid(_ holidays: [Self]) -> Bool {
        holidays.count <= 1000 && Set(holidays.map(\.date)).count == holidays.count &&
        Set(holidays.map(\.id)).count == holidays.count && holidays.allSatisfy {
            $0.date.date != nil && $0.name.count <= 120 && (1...10).contains($0.multiplier)
        }
    }
}

struct RestGap: Identifiable {
    let previous: Shift
    let next: Shift
    var id: UUID { next.id }
    var seconds: TimeInterval { next.start.timeIntervalSince(previous.end) }

    // Keep the furthest end so a short shift nested inside another cannot hide a warning.
    static func warnings(_ shifts: [Shift], hours: Int) -> [Self] {
        guard (1...24).contains(hours) else { return [] }
        var result: [Self] = []
        var previous: Shift?
        for next in shifts.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let previous, next.start.timeIntervalSince(previous.end) < Double(hours * 3600) {
                result.append(Self(previous: previous, next: next))
            }
            if next.end > (previous?.end ?? .distantPast) { previous = next }
        }
        return result
    }
}
