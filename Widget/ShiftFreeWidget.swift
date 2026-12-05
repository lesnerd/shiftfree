import SwiftUI
import WidgetKit
struct ShiftEntry: TimelineEntry { let date: Date; let title: String; let start: Date? }
struct ShiftProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftEntry { ShiftEntry(date: Date(), title: "ShiftFree", start: Date().addingTimeInterval(3600)) }
    func getSnapshot(in context: Context, completion: @escaping (ShiftEntry) -> Void) { completion(entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) {
        let current = entry()
        let refresh = min(current.start?.addingTimeInterval(60) ?? .distantFuture, Date().addingTimeInterval(900))
        completion(Timeline(entries: [current], policy: .after(max(refresh, Date().addingTimeInterval(60)))))
    }
    func entry() -> ShiftEntry {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.shiftfree.shared")?.appendingPathComponent("widget.json"), let data = try? Data(contentsOf: url), let archive = try? Archive.decode(data), let shift = archive.shifts.filter({ $0.end > Date() }).sorted(by: { $0.start < $1.start }).first else { return ShiftEntry(date: Date(), title: String(localized: "No upcoming shifts"), start: nil) }
        return ShiftEntry(date: Date(), title: archive.jobs.first { $0.id == shift.jobID }?.name ?? "ShiftFree", start: shift.start)
    }
}
@main struct ShiftFreeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShiftFreeNextShift", provider: ShiftProvider()) { entry in
            VStack(alignment: .leading, spacing: 8) {
                Label("ShiftFree", systemImage: "calendar").font(.caption).foregroundStyle(.teal)
                Text(entry.title).font(.headline)
                if let start = entry.start { Text(start, style: .date); Text(start, style: .time).font(.title2) }
            }.containerBackground(.background, for: .widget).privacySensitive()
        }.configurationDisplayName("Next shift").description("Your next shift at a glance.").supportedFamilies([.systemSmall, .systemMedium])
    }
}
