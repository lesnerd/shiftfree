import SwiftUI

struct LeaveView: View {
    @EnvironmentObject var store: Store
    @State private var editing: LeaveEntry?
    @State private var year = LocalDay(Date()).year

    var body: some View {
        NavigationStack {
            List {
                if store.archive.jobs.isEmpty {
                    ContentUnavailableView("Add a job first", systemImage: "briefcase")
                } else {
                    Section {
                        Stepper(value: $year, in: 1900...2200) { LabeledContent("Year", value: year.formatted(.number.grouping(.never))) }
                    }
                    ForEach(store.archive.jobs) { job in
                        let used = store.archive.leaveUsed(jobID: job.id, year: year)
                        Section(job.name) {
                            LabeledContent("Vacation days used", value: used.formatted(.number.precision(.fractionLength(2))))
                            LabeledContent("Vacation days remaining", value: (job.annualLeaveDays - used).formatted(.number.precision(.fractionLength(2))))
                            ForEach(store.archive.leave.filter { $0.jobID == job.id && $0.start.year == year }.sorted { $0.start < $1.start }) { entry in
                                Button { editing = entry } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(label(for: entry.kind)).font(.headline)
                                        Text("\(display(entry.start)) – \(display(entry.end)) · \(entry.days.formatted(.number.precision(.fractionLength(2))))")
                                            .font(.caption).foregroundStyle(.secondary)
                                        if !entry.note.isEmpty { Text(entry.note).font(.caption).foregroundStyle(.secondary) }
                                    }
                                }.foregroundStyle(.primary)
                                    .swipeActions { Button("Delete", role: .destructive) { store.delete(entry) } }
                            }
                        }
                    }
                    Section { Text("Leave is tracked in days you enter. Split an absence at New Year to keep each year's balance accurate. Paid leave uses the job's hours per leave day and does not count toward overtime.").font(.caption).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Leave")
            .toolbar { Button { if let job = store.archive.jobs.first { editing = LeaveEntry(jobID: job.id, start: LocalDay(Date()), end: LocalDay(Date()), days: 1) } } label: { Label("Add leave", systemImage: "plus") }.disabled(store.archive.jobs.isEmpty) }
            .sheet(item: $editing) { LeaveEditor(entry: $0) }
        }
    }
    func label(for kind: LeaveKind) -> LocalizedStringKey {
        switch kind { case .vacation: "Vacation"; case .sick: "Sick leave"; case .unpaid: "Unpaid leave"; case .other: "Other leave" }
    }
    func display(_ day: LocalDay) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))?.formatted(date: .abbreviated, time: .omitted) ?? ""
    }
}

struct LeaveEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var entry: LeaveEntry
    private var startDate: Binding<Date> { Binding(get: { displayDate(entry.start) }, set: { entry.start = LocalDay($0) }) }
    private var endDate: Binding<Date> { Binding(get: { displayDate(entry.end) }, set: { entry.end = LocalDay($0) }) }
    var body: some View {
        NavigationStack {
            Form {
                Picker("Job", selection: $entry.jobID) { ForEach(store.archive.jobs) { Text($0.name).tag($0.id) } }
                Picker("Leave type", selection: $entry.kind) {
                    Text("Vacation").tag(LeaveKind.vacation)
                    Text("Sick leave").tag(LeaveKind.sick)
                    Text("Unpaid leave").tag(LeaveKind.unpaid)
                    Text("Other leave").tag(LeaveKind.other)
                }
                DatePicker("From", selection: startDate, displayedComponents: .date)
                DatePicker("Through", selection: endDate, displayedComponents: .date)
                HStack { Text("Days to count"); Spacer(); TextField("Days to count", value: $entry.days, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                TextField("Notes", text: $entry.note, axis: .vertical)
                if !entry.isValid { Text("Use dates in one calendar year and enter a positive number of days.").foregroundStyle(.red) }
            }
            .navigationTitle("Leave")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if store.save(leave: entry) { dismiss() } }.disabled(!entry.isValid) }
            }
        }
    }
    private func displayDate(_ day: LocalDay) -> Date {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) ?? Date()
    }
}
