import SwiftUI
enum CalendarSpan: Hashable { case month, week, year }
struct CalendarGrid: View {
    @Binding var selected: Date
    @Binding var span: CalendarSpan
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
    var weekDays: [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: selected)!.start
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
    var yearMonths: [Date] {
        guard let start = calendar.dateInterval(of: .year, for: selected)?.start else { return [] }
        let count = calendar.range(of: .month, in: .year, for: start)?.count ?? 12
        return (0..<count).compactMap { calendar.date(byAdding: .month, value: $0, to: start) }
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.backward") }.accessibilityLabel(backLabel)
                Spacer()
                title.font(.headline).multilineTextAlignment(.center)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.forward") }.accessibilityLabel(forwardLabel)
            }
            Picker("Calendar", selection: $span) {
                Text("Month").tag(CalendarSpan.month)
                Text("Week").tag(CalendarSpan.week)
                Text("Year").tag(CalendarSpan.year)
            }.pickerStyle(.segmented)
            switch span {
            case .month: dayGrid(days, limitToMonth: true)
            case .week: dayGrid(weekDays, limitToMonth: false)
            case .year: yearGrid
            }
            if span != .year {
                HStack(spacing: 14) {
                    legend("Shifts", color: .teal)
                    legend("Leave", color: .orange)
                    legend("Payday", color: .purple)
                }.font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 8)
    }
    var title: Text {
        switch span {
        case .month: return Text(selected.formatted(.dateTime.month(.wide).year().locale(locale)))
        case .year: return Text(selected.formatted(.dateTime.year().locale(locale)))
        case .week:
            let week = calendar.dateInterval(of: .weekOfYear, for: selected)!
            let end = calendar.date(byAdding: .day, value: -1, to: week.end) ?? week.end
            return Text(week.start.formatted(date: .abbreviated, time: .omitted) + " – " + end.formatted(date: .abbreviated, time: .omitted))
        }
    }
    var backLabel: LocalizedStringKey { span == .week ? "Previous week" : span == .year ? "Previous year" : "Previous month" }
    var forwardLabel: LocalizedStringKey { span == .week ? "Next week" : span == .year ? "Next year" : "Next month" }
    func dayGrid(_ dates: [Date], limitToMonth: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 6) {
            ForEach(0..<7, id: \.self) { index in Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7]).font(.caption).foregroundStyle(.secondary) }
            ForEach(dates, id: \.self) { date in dayButton(date, limitToMonth: limitToMonth) }
        }
    }
    func dayButton(_ date: Date, limitToMonth: Bool) -> some View {
        let dayShifts = shifts.filter { calendar.isDate($0.start, inSameDayAs: date) || ($0.start < date && $0.end > date) }
        let colors = dayShifts.prefix(3).map { shift in jobs.first(where: { $0.id == shift.jobID })?.color ?? .teal }
        let localDay = LocalDay(date, calendar: calendar)
        let onLeave = leave.contains { $0.start <= localDay && localDay <= $0.end }
        let payday = jobs.contains { $0.payday?.next(onOrAfter: localDay) == localDay }
        return Button { selected = date } label: {
            CalendarDayCell(day: calendar.component(.day, from: date), shiftColors: colors, hasLeave: onLeave, isPayday: payday, isSelected: calendar.isDate(date, inSameDayAs: selected), isInMonth: !limitToMonth || calendar.isDate(date, equalTo: month, toGranularity: .month))
        }.buttonStyle(.plain).accessibilityLabel(date.formatted(date: .complete, time: .omitted)).accessibilityValue(accessibilityValue(count: dayShifts.count, onLeave: onLeave, payday: payday))
    }
    var yearGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(yearMonths, id: \.self) { monthStart in
                let interval = calendar.dateInterval(of: .month, for: monthStart)
                let hasShift = interval.map { range in shifts.contains { $0.start < range.end && $0.end > range.start } } ?? false
                Button {
                    let wanted = calendar.component(.day, from: selected)
                    let count = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? wanted
                    if let date = calendar.date(byAdding: .day, value: min(wanted, count) - 1, to: monthStart) { selected = date; span = .month }
                } label: {
                    VStack(spacing: 4) {
                        Text(monthStart.formatted(.dateTime.month(.abbreviated).locale(locale))).font(.body)
                        Circle().fill(hasShift ? Color.teal : Color.clear).frame(width: 5, height: 5)
                    }.frame(maxWidth: .infinity, minHeight: 44)
                        .background(calendar.isDate(monthStart, equalTo: selected, toGranularity: .month) ? Color.teal.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityLabel(monthStart.formatted(.dateTime.month(.wide).year().locale(locale)))
            }
        }
    }
    func legend(_ title: LocalizedStringKey, color: Color) -> some View {
        HStack(spacing: 4) { Circle().fill(color).frame(width: 6, height: 6); Text(title) }
    }
    func move(_ steps: Int) {
        let component: Calendar.Component = span == .week ? .weekOfYear : span == .year ? .year : .month
        if let date = calendar.date(byAdding: component, value: steps, to: selected) { selected = date }
    }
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
