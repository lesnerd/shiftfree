import SwiftUI
import WidgetKit
import ActivityKit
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
@main struct ShiftWidgets: WidgetBundle {
    var body: some Widget {
        ShiftFreeWidget()
        ClockWidget()
    }
}
struct ShiftFreeWidget: Widget {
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

struct ClockWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ClockAttributes.self) { context in
            VStack(spacing: 8) {
                HStack {
                    status(context)
                    Spacer()
                    timer(context).font(.title2.bold())
                }
                details(context)
            }.padding().activityBackgroundTint(.black).foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { status(context) }
                DynamicIslandExpandedRegion(.trailing) { timer(context).font(.headline) }
                DynamicIslandExpandedRegion(.bottom) {
                    details(context)
                }
            } compactLeading: {
                dial(context)
            } compactTrailing: {
                if let pay = context.state.estimatedPay, !context.isStale {
                    Text(pay).monospacedDigit().foregroundStyle(accent(context)).lineLimit(1)
                        .minimumScaleFactor(0.55).frame(maxWidth: 76).privacySensitive()
                } else {
                    timer(context).frame(width: 68).minimumScaleFactor(0.7)
                }
            } minimal: {
                dial(context)
            }.keylineTint(accent(context))
        }
    }

    @ViewBuilder func details(_ context: ActivityViewContext<ClockAttributes>) -> some View {
        if let pay = context.state.estimatedPay, let date = context.state.estimatedAt {
            HStack {
                Text(pay).bold().foregroundStyle(accent(context)).privacySensitive()
                Spacer()
                Text("Est. at \(date, style: .time)").font(.caption).foregroundStyle(.secondary)
            }
        }
        VStack(spacing: 10) {
            if let end = context.state.scheduledEnd, end > context.attributes.start {
                ProgressView(timerInterval: context.attributes.start...end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear).tint(accent(context))
                    .accessibilityLabel("Shift progress")
            }
            ShiftTimes(start: context.attributes.start, end: context.state.scheduledEnd, accent: accent(context))
        }.padding(.vertical, 5)
    }

    func accent(_ context: ActivityViewContext<ClockAttributes>) -> Color {
        context.state.breakStart == nil ? .mint : .orange
    }

    @ViewBuilder func dial(_ context: ActivityViewContext<ClockAttributes>) -> some View {
        if let end = context.state.scheduledEnd, end > context.attributes.start {
            ProgressView(timerInterval: context.attributes.start...end, countsDown: false) {
                EmptyView()
            } currentValueLabel: { EmptyView() }
                .progressViewStyle(.circular).tint(accent(context))
                .frame(width: 22, height: 22)
                .overlay {
                    if context.state.breakStart != nil {
                        Image(systemName: "pause.fill").font(.system(size: 8)).foregroundStyle(.orange)
                    }
                }.accessibilityLabel("Shift progress")
        } else { icon(context) }
    }

    func icon(_ context: ActivityViewContext<ClockAttributes>) -> some View {
        Image(systemName: context.state.breakStart == nil ? "timer" : "cup.and.saucer.fill").foregroundStyle(accent(context))
    }

    func status(_ context: ActivityViewContext<ClockAttributes>) -> some View {
        Label { Text(context.state.breakStart == nil ? "Working" : "On break") } icon: { icon(context) }
    }

    func timer(_ context: ActivityViewContext<ClockAttributes>) -> some View {
        Text(context.state.breakStart ?? context.attributes.start.addingTimeInterval(context.state.breakSeconds), style: .timer)
            .monospacedDigit().multilineTextAlignment(.trailing)
    }
}
