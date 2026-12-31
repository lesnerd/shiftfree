import SwiftUI
import WidgetKit

private struct CalendarEntry: TimelineEntry {
    let date: Date
    let grid: ScheduleGrid
}

private struct CalendarProvider: TimelineProvider {
    let monthly: Bool

    func placeholder(in context: Context) -> CalendarEntry {
        let job = Job(name: "ShiftFree")
        var archive = Archive()
        archive.jobs = [job]
        let now = Date()
        archive.shifts = (-31...31).filter { $0 % 3 != 0 }.map {
            let start = Calendar.current.startOfDay(for: now).addingTimeInterval(Double($0 * 24 + 8) * 3600)
            return Shift(jobID: job.id, start: start, end: start.addingTimeInterval(28800))
        }
        return CalendarEntry(date: now, grid: ScheduleGrid(archive, date: now, monthly: monthly))
    }

    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        let current = entry()
        let midnight = Calendar.current.dateInterval(of: .day, for: current.date)!.end
        completion(Timeline(entries: [current], policy: .after(midnight)))
    }

    private func entry() -> CalendarEntry {
        let file = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.shiftfree.shared")?.appendingPathComponent("widget.json")
        let archive = file.flatMap { try? Archive.decode(Data(contentsOf: $0)) } ?? Archive()
        let now = Date()
        return CalendarEntry(date: now, grid: ScheduleGrid(archive, date: now, monthly: monthly))
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration { calendarConfiguration(monthly: false) }
}
struct MonthWidget: Widget {
    var body: some WidgetConfiguration { calendarConfiguration(monthly: true) }
}
private func calendarConfiguration(monthly: Bool) -> some WidgetConfiguration {
        StaticConfiguration(kind: monthly ? "ShiftFreeMonth" : "ShiftFreeWeek", provider: CalendarProvider(monthly: monthly)) { entry in
            CalendarWidgetView(entry: entry, monthly: monthly)
                .privacySensitive().containerBackground(.background, for: .widget)
        }
        .configurationDisplayName(monthly ? "Month" : "Week")
        .description("See shifts, overnight work and days off.")
        .supportedFamilies(monthly ? [.systemLarge] : [.systemMedium])
}

private struct CalendarWidgetView: View {
    let entry: CalendarEntry
    let monthly: Bool
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(entry.date, format: .dateTime.month(.wide).year()).font(.headline)
                Spacer()
                Text("ShiftFree").font(.caption.bold()).foregroundStyle(.teal)
            }
            HStack(spacing: 2) {
                ForEach(entry.grid.days.prefix(7)) { day in
                    Text(day.date, format: .dateTime.weekday(.abbreviated))
                        .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<(entry.grid.days.count / 7), id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(entry.grid.days.dropFirst(row * 7).prefix(7)) { day in
                        cell(day).opacity(day.visible ? 1 : 0)
                    }
                }
            }
        }.lineLimit(1).minimumScaleFactor(0.55)
    }
    func cell(_ day: ScheduleGrid.Day) -> some View {
        let today = Calendar.current.isDate(day.date, inSameDayAs: entry.date)
        let tint = day.items.first?.color.tint ?? Color.secondary
        return VStack(spacing: 2) {
            Text(day.date, format: .dateTime.day()).font(.caption.bold())
            if let item = day.items.first {
                Text((item.continuing ? "↳" : "") + item.code + (day.items.count > 1 ? "+\(day.items.count - 1)" : ""))
                    .font(.caption2.bold()).foregroundStyle(tint)
                if !monthly {
                    Text(item.continuing ? item.end : item.start, style: .time).font(.caption2)
                }
            } else { Text("–").font(.caption2).foregroundStyle(.secondary) }
        }.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            .background(tint.opacity(day.items.isEmpty ? 0.045 : 0.15), in: RoundedRectangle(cornerRadius: 7))
            .overlay { if today { RoundedRectangle(cornerRadius: 7).strokeBorder(.teal, lineWidth: 2) } }
    }
}
