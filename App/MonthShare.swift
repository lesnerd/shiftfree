import SwiftUI

struct MonthShare: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var direction
    @State var date: Date
    @State private var jobID: UUID?
    @State private var dark = false
    @State private var names = false
    @State private var times = true
    @State private var file: SharedFile?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                let grid = ScheduleGrid(store.archive, date: date, monthly: true, jobID: jobID)
                let poster = MonthPoster(date: date, grid: grid, names: names, times: times)
                    .environment(\.layoutDirection, direction)
                    .environment(\.colorScheme, dark ? .dark : .light)
                    .environment(\.dynamicTypeSize, .medium)
                let renderer = ImageRenderer(content: poster)
                let image = renderer.uiImage
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Calendar preview")
                }
                Section {
                    HStack {
                        Button { move(-1) } label: { Image(systemName: "chevron.backward") }.accessibilityLabel("Previous month")
                        Spacer()
                        Text(date, format: .dateTime.month(.wide).year()).bold()
                        Spacer()
                        Button { move(1) } label: { Image(systemName: "chevron.forward") }.accessibilityLabel("Next month")
                    }.buttonStyle(.borderless)
                    Picker("Job", selection: $jobID) {
                        Text("All jobs").tag(UUID?.none)
                        ForEach(store.archive.jobs) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Toggle("Show times", isOn: $times)
                    Toggle("Show job names", isOn: $names)
                    Toggle("Dark background", isOn: $dark)
                }
                Section {
                    Button("Share image", systemImage: "square.and.arrow.up") {
                        do {
                            guard let data = image?.pngData() else { throw DataError.invalid }
                            file = SharedFile(url: try store.exported("ShiftFree.png", data: data))
                        } catch { failed = true }
                    }.disabled(image == nil)
                    Text("Only the preview is shared. Pay, notes, locations and leave stay private. Times use this device’s time zone.").font(.caption)
                    if failed || image == nil { Text("Could not create the image.").foregroundStyle(.red) }
                }
            }.navigationTitle("Share month as image")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
                .sheet(item: $file) { ShareSheet(url: $0.url) }
        }
    }
    func move(_ count: Int) { date = Calendar.current.date(byAdding: .month, value: count, to: date) ?? date }
}

struct MonthPoster: View {
    let date: Date
    let grid: ScheduleGrid
    let names: Bool
    let times: Bool

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(date, format: .dateTime.month(.wide).year()).font(.system(size: 58, weight: .bold, design: .rounded))
                Spacer()
                Text("ShiftFree").font(.system(size: 28, weight: .bold)).foregroundStyle(.teal)
            }.padding(.bottom, 16)
            HStack(spacing: 8) {
                ForEach(grid.days.prefix(7)) { day in
                    Text(day.date, format: .dateTime.weekday(.abbreviated)).frame(maxWidth: .infinity)
                }
            }.foregroundStyle(.secondary)
            ForEach(0..<(grid.days.count / 7), id: \.self) { row in
                let days = grid.days.dropFirst(row * 7).prefix(7)
                let count = min(5, days.map { $0.items.count }.max() ?? 0)
                HStack(spacing: 8) {
                    ForEach(days) { day in
                        cell(day).opacity(day.visible ? 1 : 0)
                    }
                }.frame(height: 88 + CGFloat(max(1, count) * (names ? 59 : 34)))
            }
            HStack(spacing: 28) {
                Text("D · Day")
                Text("E · Evening")
                Text("N · Night")
                Text("24 · Full day")
                Text("↳ · Continues")
                Spacer()
                if times { Text(TimeZone.current.identifier) }
            }.font(.system(size: 21, weight: .medium)).foregroundStyle(.secondary).padding(.top, 18)
        }.font(.system(size: 24, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.65)
            .padding(44).frame(width: 1540).background(Color(uiColor: .systemBackground))
    }
    func cell(_ day: ScheduleGrid.Day) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(day.date, format: .dateTime.day()).font(.system(size: 29, weight: .bold))
            ForEach(Array(day.items.prefix(5).enumerated()), id: \.offset) { _, item in
                HStack(spacing: 7) {
                    Capsule().fill(item.color.tint).frame(width: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text((item.continuing ? "↳" : "") + item.code)
                            if times {
                                Text(item.start.formatted(date: .omitted, time: .shortened) + "–" + item.end.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 18, weight: .medium)).monospacedDigit()
                            }
                        }
                        if names { Text(item.name).font(.system(size: 18)).foregroundStyle(.secondary) }
                    }
                }.frame(height: names ? 54 : 29)
            }
            if day.items.count > 5 { Text("+\(day.items.count - 5)").font(.system(size: 18)) }
            Spacer(minLength: 0)
        }.padding(10).frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background((day.items.first?.color.tint ?? .secondary).opacity(day.items.isEmpty ? 0.055 : 0.13), in: RoundedRectangle(cornerRadius: 16))
    }
}
