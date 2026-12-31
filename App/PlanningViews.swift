import SwiftUI
import EventKit

struct RestWarnings: View {
    @EnvironmentObject var store: Store
    @AppStorage("restHours") private var hours = 0
    var candidate: Shift?
    var gaps: [RestGap] {
        guard hours > 0 else { return [] }
        var shifts = store.archive.shifts
        if let candidate {
            shifts.removeAll { $0.id == candidate.id }
            shifts.append(candidate)
        }
        let now = Date()
        return RestGap.warnings(shifts, hours: hours).filter { gap in
            if let candidate { return gap.previous.id == candidate.id || gap.next.id == candidate.id }
            return gap.next.start > now
        }
    }
    var body: some View {
        let warnings = gaps
        if !warnings.isEmpty {
            Section("Short rest") {
                ForEach(warnings.prefix(3)) { gap in
                    VStack(alignment: .leading) {
                        Label(gap.seconds < 0 ? String(localized: "Shifts overlap") :
                            Duration.seconds(Int(gap.seconds)).formatted(.units(allowed: [.hours, .minutes])),
                              systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(line(gap.previous, at: gap.previous.end))
                        Text(line(gap.next, at: gap.next.start))
                    }.font(.subheadline)
                }
                if warnings.count > 3 { Text("+\(warnings.count - 3)").foregroundStyle(.secondary) }
            }
        }
    }
    func line(_ shift: Shift, at date: Date) -> String {
        let name = store.archive.jobs.first { $0.id == shift.jobID }?.name ?? ""
        return name + " · " + date.formatted(date: .abbreviated, time: .shortened)
    }
}

struct HolidayEditor: View {
    @Binding var holidays: [Holiday]
    @State private var events = EKEventStore()
    @State private var calendars: [EKCalendar] = []
    @State private var calendarID: String?
    @State private var year = LocalDay(Date()).year
    @State private var denied = false
    @State private var multiplier: Decimal = 2
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return cal
    }
    var body: some View {
        Form {
            Section {
                Text("For hours worked on a holiday, the higher of the holiday and overtime rates applies. Night and weekend premiums are added separately. Dates follow the job’s time zone.")
                Stepper(value: $multiplier, in: 1...10, step: 0.25) {
                    LabeledContent("New holiday rate", value: multiplier.formatted() + "×")
                }
                Button("Add holiday") {
                    var date = utc.startOfDay(for: LocalDay(Date()).date ?? Date())
                    while holidays.contains(where: { $0.date.date == date }) { date = utc.date(byAdding: .day, value: 1, to: date)! }
                    holidays.insert(Holiday(date: LocalDay(date, calendar: utc), name: "", multiplier: multiplier), at: 0)
                }.disabled(holidays.count >= 1000)
            }
            Section("Public holidays") {
                if calendars.isEmpty {
                    Button("Choose a holiday calendar") {
                        Task {
                            if (try? await events.requestFullAccessToEvents()) == true {
                                calendars = events.calendars(for: .event)
                            }
                            denied = calendars.isEmpty
                        }
                    }
                    if denied { Text("No calendars available. Check Calendar access in Settings or add dates manually.") }
                } else {
                    Picker("Calendar", selection: $calendarID) {
                        Text("Choose a calendar").tag(String?.none)
                        ForEach(calendars, id: \.calendarIdentifier) { Text($0.title).tag(Optional($0.calendarIdentifier)) }
                    }
                    Stepper(year.formatted(.number.grouping(.never)), value: $year, in: 1900...2200)
                    if let calendarID {
                        let dates = suggestions(calendarID)
                        if dates.isEmpty { Text("No new all-day events for this year.") }
                        ForEach(dates, id: \.date) { date in
                            Button { holidays.insert(date, at: 0) } label: {
                                Label(date.name + " · " + dateLabel(date.date), systemImage: "plus.circle")
                            }.disabled(holidays.count >= 1000)
                        }
                    }
                }
            }
            Section("Paid dates") {
                if !Holiday.valid(holidays) { Text("Use a different date for each holiday and a multiplier from 1 to 10.").foregroundStyle(.orange) }
                ForEach($holidays) { $holiday in
                    VStack {
                        TextField("Holiday name", text: $holiday.name)
                        DatePicker("Date", selection: Binding(get: { holiday.date.date ?? Date() }, set: { holiday.date = LocalDay($0, calendar: utc) }), displayedComponents: .date).environment(\.timeZone, .gmt)
                        HStack {
                            Text("Multiplier")
                            TextField("Multiplier", value: $holiday.multiplier, format: .number)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            Text("×")
                        }
                    }
                }.onDelete { holidays.remove(atOffsets: $0) }
            }
        }.navigationTitle("Holiday pay")
    }
    func dateLabel(_ day: LocalDay) -> String {
        var format = Date.FormatStyle.dateTime.month().day()
        format.timeZone = .gmt
        return day.date?.formatted(format) ?? ""
    }
    func suggestions(_ id: String) -> [Holiday] {
        guard let calendar = events.calendar(withIdentifier: id) else { return [] }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        let first = local.date(from: DateComponents(year: year, month: 1, day: 1))!
        let end = local.date(byAdding: .year, value: 1, to: first)!
        var days = Set(holidays.map(\.date))
        let predicate = events.predicateForEvents(withStart: first, end: end, calendars: [calendar])
        var result: [Holiday] = []
        for event in events.events(matching: predicate) where event.isAllDay {
            var day = max(first, local.startOfDay(for: event.startDate))
            while day < min(end, event.endDate) {
                let date = LocalDay(day, calendar: local)
                if days.insert(date).inserted {
                    result.append(Holiday(date: date, name: String((event.title ?? "").prefix(120)), multiplier: multiplier))
                }
                day = local.date(byAdding: .day, value: 1, to: day)!
            }
        }
        return result.sorted { $0.date < $1.date }
    }
}
