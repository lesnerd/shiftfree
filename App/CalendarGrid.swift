import SwiftUI
struct CalendarGrid: View {
    @Binding var selected: Date
    let shifts: [Shift]
    @Environment(\.calendar) var calendar
    @Environment(\.locale) var locale
    var month: Date { calendar.dateInterval(of: .month, for: selected)!.start }
    var days: [Date] {
        let offset = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -offset, to: month)!
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.backward") }.accessibilityLabel("Previous month")
                Spacer()
                Text(selected.formatted(.dateTime.month(.wide).year().locale(locale))).font(.headline)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.forward") }.accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 6) {
                ForEach(0..<7, id: \.self) { index in Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7]).font(.caption).foregroundStyle(.secondary) }
                ForEach(days, id: \.self) { date in
                    let count = shifts.filter { calendar.isDate($0.start, inSameDayAs: date) || ($0.start < date && $0.end > date) }.count
                    Button { selected = date } label: {
                        VStack(spacing: 3) {
                            Text(calendar.component(.day, from: date), format: .number).font(.body.monospacedDigit())
                            Circle().fill(count > 0 ? Color.teal : Color.clear).frame(width: 5, height: 5)
                        }.frame(maxWidth: .infinity, minHeight: 40)
                            .background(calendar.isDate(date, inSameDayAs: selected) ? Color.teal.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(calendar.isDate(date, equalTo: month, toGranularity: .month) ? Color.primary : Color.secondary)
                    }.buttonStyle(.plain).accessibilityLabel(date.formatted(date: .complete, time: .omitted)).accessibilityValue(count.formatted() + " " + String(localized: "Shifts"))
                }
            }
        }.padding(.vertical, 8)
    }
    func move(_ months: Int) { if let date = calendar.date(byAdding: .month, value: months, to: selected) { selected = date } }
}
