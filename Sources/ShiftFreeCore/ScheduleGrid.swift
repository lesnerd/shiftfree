import Foundation

struct ScheduleGrid {
    struct Item {
        let name: String
        let color: JobColor
        let code: String
        let start: Date
        let end: Date
        let continuing: Bool
    }
    struct Day: Identifiable {
        let date: Date
        var id: Date { date }
        let visible: Bool
        var items: [Item] = []
    }
    let days: [Day]

    init(_ archive: Archive, date: Date, monthly: Bool, calendar: Calendar = .current, jobID: UUID? = nil) {
        let period = calendar.dateInterval(of: monthly ? .month : .weekOfYear, for: date)!
        let start = calendar.dateInterval(of: .weekOfYear, for: period.start)!.start
        let count = calendar.dateComponents([.day], from: start, to: period.end).day ?? 7
        var grid = (0..<((count + 6) / 7 * 7)).map { index in
            let day = calendar.date(byAdding: .day, value: index, to: start)!
            return Day(date: day, visible: day >= period.start && day < period.end)
        }
        let jobs = Dictionary(uniqueKeysWithValues: archive.jobs.map { ($0.id, $0) })
        let shifts = archive.shifts.filter {
            ($0.jobID == jobID || jobID == nil) && $0.start < period.end && $0.end > period.start
        }.sorted { $0.start < $1.start }
        for shift in shifts {
            guard let job = jobs[shift.jobID] else { continue }
            var local = calendar
            local.timeZone = TimeZone(identifier: job.timeZone) ?? calendar.timeZone
            let band = shift.band ?? .inferred(for: shift, calendar: local)
            let code = band == .full ? "24" : band.rawValue
            for i in grid.indices where grid[i].visible && grid[i].date < shift.end {
                let day = grid[i].date
                guard shift.start < calendar.date(byAdding: .day, value: 1, to: day)! else { continue }
                grid[i].items.append(Item(name: job.name, color: job.color, code: code,
                                          start: shift.start, end: shift.end, continuing: shift.start < day))
            }
        }
        days = grid
    }
}

#if os(iOS)
import SwiftUI
extension JobColor {
    var tint: Color {
        switch self {
        case .teal: return .teal
        case .blue: return .blue
        case .orange: return .orange
        case .purple: return .purple
        case .pink: return .pink
        case .green: return .green
        case .gray: return .gray
        }
    }
}
#endif
