import SwiftUI

struct BatchEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<DateComponents>()
    @State private var jobID: UUID?
    @State private var band: ShiftBand = .day
    @State private var changeBreaks = false
    @State private var minutes = 0
    @State private var changeType = true
    @State private var deleting = false
    @State private var confirm = false

    var job: Job? { store.archive.jobs.first { $0.id == jobID } }
    var calendar: Calendar {
        var cal = Calendar.current
        cal.timeZone = job.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current
        return cal
    }
    var body: some View {
        let source = store.archive.scheduledShifts(jobID: jobID, startingOn: selected, calendar: calendar)
        let edits = source.map { shift in
            var copy = shift
            if changeType { copy.band = band }
            if changeBreaks { copy.unpaidBreakMinutes = minutes }
            return copy
        }
        NavigationStack {
            Form {
                Section {
                    Picker("Job", selection: $jobID) {
                        ForEach(store.archive.jobs) { Text($0.name).tag(Optional($0.id)) }
                    }.onChange(of: jobID) { selected = [] }
                    MultiDatePicker("Days", selection: $selected).environment(\.timeZone, calendar.timeZone)
                } footer: {
                    Text("Select dates when shifts start in the job’s time zone. Recorded hours are excluded.")
                }
                Section {
                    Toggle("Change shift label", isOn: $changeType)
                    if changeType {
                        Picker("Shift type", selection: $band) {
                            ForEach(ShiftBand.allCases.filter { $0 != .off }, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                    Toggle("Change unpaid breaks", isOn: $changeBreaks)
                    if changeBreaks {
                        Stepper(value: $minutes, in: 0...720, step: 5) {
                            LabeledContent("Unpaid break (minutes)", value: minutes.formatted())
                        }
                    }
                    if !edits.allSatisfy(\.isValid) { Text("Breaks must be shorter than shifts.").foregroundStyle(.red) }
                    Button("Delete selected shifts", role: .destructive) { deleting = true; confirm = true }.disabled(source.isEmpty)
                }
                Section("Review") {
                    LabeledContent("Shifts", value: source.count.formatted())
                    ForEach(edits) { ShiftRow(shift: $0) }
                }.environment(\.timeZone, calendar.timeZone)
            }
            .navigationTitle("Edit multiple days").navigationBarTitleDisplayMode(.inline)
            .onAppear { jobID = store.archive.jobs.first?.id }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { deleting = false; confirm = true }
                        .disabled(edits == source || !edits.allSatisfy(\.isValid))
                }
            }
            .confirmationDialog("Update selected shifts?", isPresented: $confirm, titleVisibility: .visible) {
                if deleting {
                    Button("Delete", role: .destructive) {
                        var value = store.archive
                        let ids = Set(source.map(\.id))
                        value.shifts.removeAll { ids.contains($0.id) }
                        if store.commit(value) { dismiss() }
                    }
                } else {
                    Button("Save") { if store.save(shifts: edits) { dismiss() } }
                }
            } message: { Text("\(source.count) shifts") }
        }
    }
}
