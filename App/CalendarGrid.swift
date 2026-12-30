import SwiftUI
enum CalendarSpan: Hashable { case month, week, year }
struct CalendarGrid: View {
    @AppStorage("compactCalendar") private var compact = false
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
                    Button("Today") { selected = Date() }.buttonStyle(.borderless)
                    Spacer()
                    if compact { legend("Shifts", color: .teal) }
                    legend("Leave", color: .orange)
                    legend("Payday", color: .purple)
                    Spacer()
                    Button { compact.toggle() } label: {
                        Image(systemName: compact ? "rectangle.grid.2x2" : "ellipsis")
                            .font(.body).frame(minWidth: 32, minHeight: 32)
                    }.buttonStyle(.borderless).accessibilityLabel(compact ? "Show shift labels" : "Show dots")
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
    // This calendar is a single self-sizing List row. A lazy grid can alternate
    // between estimated and measured heights during tab transitions on iOS 26.
    // Measure all rows together (at most 42 dates), including a partial final row.
    private func dateRows<Cell: View>(_ dates: [Date], columns: Int, @ViewBuilder cell: @escaping (Date) -> Cell) -> some View {
        ForEach(Array(stride(from: 0, to: dates.count, by: columns)), id: \.self) { start in
            GridRow {
                ForEach(dates[start...].prefix(columns), id: \.self) { date in
                    cell(date).frame(minWidth: 0, maxWidth: .infinity)
                }
            }
        }
    }
    func dayGrid(_ dates: [Date], limitToMonth: Bool) -> some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 6) {
            GridRow {
                ForEach(0..<7, id: \.self) { index in
                    Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7])
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(minWidth: 0, maxWidth: .infinity)
                }
            }
            dateRows(dates, columns: 7) { date in dayButton(date, limitToMonth: limitToMonth) }
        }.fixedSize(horizontal: false, vertical: true)
    }
    func dayButton(_ date: Date, limitToMonth: Bool) -> some View {
        let dayShifts = shifts.filter { calendar.isDate($0.start, inSameDayAs: date) || ($0.start < date && $0.end > date) }
        let marks = dayShifts.sorted { $0.start > $1.start }.map { shift in
            let job = jobs.first { $0.id == shift.jobID }
            var local = calendar
            local.timeZone = job.flatMap { TimeZone(identifier: $0.timeZone) } ?? calendar.timeZone
            return CalendarMark(band: shift.band ?? .inferred(for: shift, calendar: local),
                                color: job?.color ?? .teal, continuing: shift.start < date)
        }
        let localDay = LocalDay(date, calendar: calendar)
        let onLeave = leave.contains { $0.start <= localDay && localDay <= $0.end }
        let payday = jobs.contains { $0.payday?.next(onOrAfter: localDay) == localDay }
        return Button { selected = date } label: {
            CalendarDayCell(day: calendar.component(.day, from: date), marks: marks, compact: compact, today: calendar.isDateInToday(date), hasLeave: onLeave, isPayday: payday, isSelected: calendar.isDate(date, inSameDayAs: selected), isInMonth: !limitToMonth || calendar.isDate(date, equalTo: month, toGranularity: .month))
        }.buttonStyle(.plain).accessibilityLabel(date.formatted(date: .complete, time: .omitted)).accessibilityValue(accessibilityValue(count: dayShifts.count, onLeave: onLeave, payday: payday) + " " + marks.map(\.description).joined(separator: ", "))
    }
    var yearGrid: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            dateRows(yearMonths, columns: 3) { monthStart in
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
        }.fixedSize(horizontal: false, vertical: true)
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
private struct CalendarMark {
    let band: ShiftBand
    let color: JobColor
    let continuing: Bool
    var description: String { (continuing ? String(localized: "Continues") + " " : "") + band.title }
}

private struct CalendarDayCell: View {
    let day: Int
    let marks: [CalendarMark]
    let compact: Bool
    let today: Bool
    let hasLeave: Bool
    let isPayday: Bool
    let isSelected: Bool
    let isInMonth: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(day, format: .number).font(.body.monospacedDigit()).fontWeight(today ? .bold : .regular)
                .foregroundStyle(today ? Color.teal : isInMonth ? .primary : .secondary)
            if !compact {
                Group {
                    if let first = marks.first {
                        HStack(spacing: 2) {
                            if marks.count == 1 {
                                Image(systemName: first.continuing ? "arrow.turn.down.right" : first.band.symbol)
                            }
                            let code = first.band == .full ? "24" : first.band.rawValue
                            Text(marks.count > 1 ? code + "+" + (marks.count - 1).formatted() : code)
                        }
                        .font(.caption2.bold()).minimumScaleFactor(0.6).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 18)
                        .foregroundStyle(.primary)
                        .background(first.band.color.opacity(first.continuing ? 0.12 : 0.28), in: RoundedRectangle(cornerRadius: 5))
                    } else { Color.clear.frame(height: 18) }
                }
            }
            HStack(spacing: 2) {
                ForEach(Array(marks.prefix(3).enumerated()), id: \.offset) { _, mark in
                    Circle().fill(mark.color.tint).frame(width: 5, height: 5)
                }
                if hasLeave { Circle().fill(.orange).frame(width: 5, height: 5) }
                if isPayday { Circle().fill(.purple).frame(width: 5, height: 5) }
            }.frame(height: 5)
        }.padding(.horizontal, 2).padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(isSelected ? Color.teal.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? Color.teal : .clear, lineWidth: 1.5))
    }
}
