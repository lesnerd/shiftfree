import SwiftUI
struct CalendarGrid: View {
    @Binding var selected: Date
    let shifts: [Shift]
    let leave: [LeaveEntry]
    let jobs: [Job]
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
                    let dayShifts = shifts.filter { calendar.isDate($0.start, inSameDayAs: date) || ($0.start < date && $0.end > date) }
                    let count = dayShifts.count
                    let colors = dayShifts.prefix(3).map { shift in jobs.first(where: { $0.id == shift.jobID })?.color ?? .teal }
                    let localDay = LocalDay(date, calendar: calendar)
                    let onLeave = leave.contains { $0.start <= localDay && localDay <= $0.end }
                    let payday = jobs.contains { $0.payday?.next(onOrAfter: localDay) == localDay }
                    Button { selected = date } label: {
                        CalendarDayCell(day: calendar.component(.day, from: date), shiftColors: colors, hasLeave: onLeave, isPayday: payday, isSelected: calendar.isDate(date, inSameDayAs: selected), isInMonth: calendar.isDate(date, equalTo: month, toGranularity: .month))
                    }.buttonStyle(.plain).accessibilityLabel(date.formatted(date: .complete, time: .omitted)).accessibilityValue(accessibilityValue(count: count, onLeave: onLeave, payday: payday))
                }
            }
            HStack(spacing: 14) {
                legend("Shifts", color: .teal)
                legend("Leave", color: .orange)
                legend("Payday", color: .purple)
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 8)
    }
    func legend(_ title: LocalizedStringKey, color: Color) -> some View {
        HStack(spacing: 4) { Circle().fill(color).frame(width: 6, height: 6); Text(title) }
    }
    func move(_ months: Int) { if let date = calendar.date(byAdding: .month, value: months, to: selected) { selected = date } }
    func accessibilityValue(count: Int, onLeave: Bool, payday: Bool) -> String {
        var parts = [count.formatted() + " " + String(localized: "Shifts")]
        if onLeave { parts.append(String(localized: "Leave")) }
        if payday { parts.append(String(localized: "Payday")) }
        return parts.joined(separator: ", ")
    }
}
private struct CalendarDayCell: View {
    let day: Int
    let shiftColors: [JobColor]
    let hasLeave: Bool
    let isPayday: Bool
    let isSelected: Bool
    let isInMonth: Bool
    var body: some View {
        VStack(spacing: 3) {
            Text(day, format: .number).font(.body.monospacedDigit())
            HStack(spacing: 2) {
                ForEach(Array(shiftColors.enumerated()), id: \.offset) { pair in
                    Circle().fill(pair.element.tint).frame(width: 5, height: 5)
                }
                Circle().fill(hasLeave ? Color.orange : Color.clear).frame(width: 5, height: 5)
                Circle().fill(isPayday ? Color.purple : Color.clear).frame(width: 5, height: 5)
            }
        }.frame(maxWidth: .infinity, minHeight: 40)
            .background(isSelected ? Color.teal.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .foregroundStyle(isInMonth ? Color.primary : Color.secondary)
    }
}
