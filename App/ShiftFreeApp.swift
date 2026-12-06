import SwiftUI
@main struct ShiftFreeApp: App {
    @StateObject private var store = Store()
    @StateObject private var ads = Ads()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).environmentObject(ads)
                .task { store.publishWidget(); await store.refreshReminders(); await ads.prepare() }
                .onChange(of: phase) { _, value in if value == .active { Task { await store.refreshReminders() } } }
                .alert("Unable to complete", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        }
    }
}
struct RootView: View {
    var body: some View {
        TabView {
            ScheduleView().tabItem { Label("Schedule", systemImage: "calendar") }
            JobsView().tabItem { Label("Jobs", systemImage: "briefcase") }
            LeaveView().tabItem { Label("Leave", systemImage: "sun.max") }
            ReportsView().tabItem { Label("Reports", systemImage: "chart.bar.xaxis") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }.tint(.teal)
    }
}
struct ShiftRow: View {
    @EnvironmentObject var store: Store
    let shift: Shift
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(.teal).frame(width: 5)
            VStack(alignment: .leading, spacing: 5) {
                Text(store.archive.jobs.first { $0.id == shift.jobID }?.name ?? "ShiftFree").font(.headline)
                Text(shift.start.formatted(date: .abbreviated, time: .shortened))
                Text(shift.end.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                if !shift.note.isEmpty { Text(shift.note).font(.caption).lineLimit(2) }
            }
            Spacer()
            Text(shift.paidHours, format: .number.precision(.fractionLength(1))).font(.title3.monospacedDigit())
                .accessibilityLabel(Text("Paid hours") + Text(" \(shift.paidHours.formatted())"))
        }.padding(.vertical, 4)
    }
}
struct ScheduleView: View {
    @EnvironmentObject var store: Store
    @State private var day = Date()
    @State private var editing: Shift?
    @State private var adding = false
    @State private var roster = false
    @State private var rotations = false
    @State private var all = false
    @State private var clockJobID: UUID?
    @State private var confirmDiscardClock = false
    var shifts: [Shift] { store.archive.shifts.filter { all || Calendar.current.isDate($0.start, inSameDayAs: day) || ($0.start < Calendar.current.startOfDay(for: day) && $0.end > Calendar.current.startOfDay(for: day)) }.sorted { $0.start < $1.start } }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    CalendarGrid(selected: $day, shifts: store.archive.shifts, leave: store.archive.leave, jobs: store.archive.jobs)
                    Toggle("All shifts", isOn: $all)
                }
                if !store.archive.jobs.isEmpty {
                    Section("Time clock") {
                        if let clock = store.archive.clock {
                            LabeledContent("Job", value: store.archive.jobs.first(where: { $0.id == clock.jobID })?.name ?? "")
                            LabeledContent("Started", value: clock.startedAt.formatted(date: .abbreviated, time: .shortened))
                            LabeledContent("Elapsed") { Text(clock.startedAt, style: .timer).monospacedDigit() }
                            Button("Clock out") { _ = store.clockOut() }
                            Button("Discard timer", role: .destructive) { confirmDiscardClock = true }
                        } else {
                            Picker("Job", selection: Binding(get: { clockJobID ?? store.archive.jobs[0].id }, set: { clockJobID = $0 })) {
                                ForEach(store.archive.jobs) { Text($0.name).tag($0.id) }
                            }
                            Button("Clock in") { _ = store.clockIn(jobID: clockJobID ?? store.archive.jobs[0].id) }
                        }
                    }
                }
                Section("Shifts") {
                    if shifts.isEmpty { ContentUnavailableView("No shifts yet", systemImage: "calendar.badge.plus", description: Text("Add a job, then plan your next shift.")) }
                    ForEach(shifts) { shift in Button { editing = shift } label: { ShiftRow(shift: shift).foregroundStyle(.primary) }.swipeActions { Button("Delete", role: .destructive) { store.delete(shift) } } }
                }
            }.navigationTitle("ShiftFree")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu { Button("Rotation") { rotations = true }; Button("Import roster") { roster = true } } label: { Image(systemName: "ellipsis.circle") }.disabled(store.archive.jobs.isEmpty)
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Label("Add shift", systemImage: "plus") }.disabled(store.archive.jobs.isEmpty) }
                }
                .sheet(isPresented: $adding) { ShiftEditor(initial: Shift(jobID: store.archive.jobs.first!.id, start: day, end: day.addingTimeInterval(8 * 3600))) }
                .sheet(item: $editing) { ShiftEditor(initial: $0) }
                .sheet(isPresented: $roster) { RosterView() }
                .sheet(isPresented: $rotations) { RotationView() }
                .confirmationDialog("Discard timer?", isPresented: $confirmDiscardClock) {
                    Button("Discard timer", role: .destructive) { store.discardClock() }
                } message: { Text("This timer will not become a shift.") }
        }
    }
}
struct ShiftEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var shift: Shift
    @State private var reminder = false
    init(initial: Shift) { _shift = State(initialValue: initial); _reminder = State(initialValue: initial.reminderMinutes != nil) }
    var body: some View {
        NavigationStack {
            Form {
                Picker("Job", selection: $shift.jobID) { ForEach(store.archive.jobs) { Text($0.name).tag($0.id) } }
                DatePicker("Starts", selection: $shift.start)
                DatePicker("Ends", selection: $shift.end)
                Stepper(value: $shift.unpaidBreakMinutes, in: 0...720, step: 5) { LabeledContent("Unpaid break (minutes)", value: shift.unpaidBreakMinutes.formatted()) }
                TextField("Notes", text: $shift.note, axis: .vertical)
                Toggle("Reminder", isOn: $reminder)
                if reminder { Picker("Minutes before", selection: Binding(get: { shift.reminderMinutes ?? 30 }, set: { shift.reminderMinutes = $0 })) { ForEach([0, 15, 30, 60, 120], id: \.self) { Text($0, format: .number).tag($0) } } }
                Text("Times use your device time zone. Pay uses the job’s time zone.").font(.caption).foregroundStyle(.secondary)
                if !shift.isValid { Text("End must follow start; break must be shorter than the shift.").foregroundStyle(.red) }
            }.navigationTitle("Shift")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { Task {
                        if reminder { guard await store.enableReminders() else { return }; shift.reminderMinutes = shift.reminderMinutes ?? 30 } else { shift.reminderMinutes = nil }
                        if store.save(shifts: [shift]) { dismiss() }
                    } }.disabled(!shift.isValid) }
                }
        }
    }
}
