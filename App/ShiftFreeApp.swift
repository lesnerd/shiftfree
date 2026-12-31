import SwiftUI
@main struct ShiftFreeApp: App {
    @StateObject private var store: Store

    init() {
        // A region event can launch the app in the background without a scene.
        let store = Store()
        _store = StateObject(wrappedValue: store)
        _ = store.arrivals
    }

    private var showingWorkplacePrompt: Binding<Bool> {
        Binding(get: { store.workplacePrompt != nil }, set: { showing in
            guard !showing, let prompt = store.workplacePrompt else { return }
            // SwiftUI dismisses the alert during a view update.
            Task { @MainActor in
                if store.workplacePrompt?.event == prompt.event { store.workplacePrompt = nil }
            }
        })
    }

    private var workplaceTitle: LocalizedStringKey {
        if case .departure = store.workplacePrompt?.event { return "Clock out now?" }
        return "Clock in for this shift?"
    }

    @StateObject private var ads = Ads()
    @Environment(\.scenePhase) private var phase
    #if DEBUG
    // Match the per-launch archive isolation so a failed UI run cannot
    // leave earnings enabled for a retry or change the user's preference.
    private let preferences = ProcessInfo.processInfo.arguments.contains("-ShiftFreeUITesting")
        ? UserDefaults(suiteName: "ShiftFree-UITests-\(UUID().uuidString)")!
        : UserDefaults.standard
    #endif
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).environmentObject(ads)
                #if DEBUG
                .defaultAppStorage(preferences)
                #endif
                .task { store.publishWidget(); await store.refreshIntegrations(); await store.refreshReminders() }
                .task(id: phase) {
                    guard phase == .active else { return }
                    while !Task.isCancelled {
                        store.drive.request(store)
                        try? await Task.sleep(for: .seconds(60))
                    }
                }
                .task(id: store.archive) { await store.prepareLiveEarnings() }
                .onChange(of: store.archive) { ads.scheduleChanged() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    ads.scheduleChanged()
                    store.arrivals.reconcile()
                }
                .onChange(of: phase, initial: true) { previous, value in
                    ads.sceneChanged(value, store: store)
                    if value == .active, previous != value {
                        store.arrivals.refresh()
                        Task { await store.refreshIntegrations(); await store.refreshReminders() }
                    }
                }
                .alert(workplaceTitle, isPresented: showingWorkplacePrompt, presenting: store.workplacePrompt) { prompt in
                    switch prompt.event {
                    case .arrival(let plan):
                        Button("Clock in") {
                            guard store.arrivals.isCurrent(prompt) else { return }
                            _ = store.clockIn(jobID: plan.jobID)
                        }
                        if store.archive.missedStart(for: plan.jobID, now: Date()) == plan {
                            Button("Use scheduled start") {
                                guard store.arrivals.isCurrent(prompt) else { return }
                                _ = store.recoverStart(for: plan, at: plan.start, expectedClock: nil)
                            }
                        }
                    case .departure:
                        Button("Clock out") { store.confirmDeparture(prompt) }
                    }
                    if prompt.canSnooze {
                        Button("Snooze \(prompt.site.snoozeMinutes) min") { Task { await store.arrivals.snooze(prompt) } }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { prompt in
                    switch prompt.event {
                    case .arrival(let shift):
                        Text("\(prompt.jobName) · \(prompt.site.displayName)\n\(shift.start.formatted(date: .abbreviated, time: .shortened)) – \(shift.end.formatted(date: .abbreviated, time: .shortened))")
                    case .departure(let clock):
                        Text("\(prompt.jobName) · \(prompt.site.displayName)\nClocked in \(clock.startedAt.formatted()). Clocking out now uses actual hours for pay and keeps the original schedule.")
                    }
                }
                .alert("Unable to complete", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        }
    }
}
struct RootView: View {
    @EnvironmentObject private var store: Store
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            HomeView().tag(0).tabItem { Label("Home", systemImage: "house.fill") }
            ScheduleView().tag(1).tabItem { Label("Schedule", systemImage: "calendar") }
            JobsView().tag(2).tabItem { Label("Jobs", systemImage: "briefcase") }
            LeaveView().tag(3).tabItem { Label("Leave", systemImage: "sun.max") }
            ReportsView().tag(4).tabItem { Label("Reports", systemImage: "chart.bar.xaxis") }
        }.tint(.teal)
        .sheet(item: $store.rotationRequest) { request in
            RotationView(request: request, job: store.archive.jobs.first)
        }
        .onOpenURL { url in
            guard url.scheme == "shiftfree" else { return }
            guard let pattern = RotationPattern(invitation: url.absoluteString) else {
                store.error = String(localized: "Invalid rotation link")
                return
            }
            store.rotationRequest = RotationRequest(shared: pattern)
        }
        .onChange(of: store.scheduleFocus) { if store.scheduleFocus != nil { tab = 1 } }
    }
}
struct ShiftRow: View {
    @EnvironmentObject var store: Store
    let shift: Shift
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(store.archive.jobs.first(where: { $0.id == shift.jobID })?.color.tint ?? .teal).frame(width: 5)
            VStack(alignment: .leading, spacing: 5) {
                Text(store.archive.jobs.first { $0.id == shift.jobID }?.name ?? "ShiftFree").font(.headline)
                if let band = shift.band {
                    Label(band.title, systemImage: band.symbol).font(.caption.bold()).foregroundStyle(band.color)
                }
                if let site = store.archive.workplace(for: shift) {
                    Label(site.displayName, systemImage: "mappin").font(.caption).foregroundStyle(.secondary)
                }
                Text(shift.start.formatted(date: .abbreviated, time: .shortened))
                Text(shift.end.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                if let plan = shift.scheduled {
                    Text("Scheduled \(plan.paidHours, specifier: "%.2f") h · Actual \(shift.paidHours, specifier: "%.2f") h").font(.caption).foregroundStyle(.teal)
                } else if shift.clocked { Text("Clocked").font(.caption) }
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
    @EnvironmentObject var ads: Ads
    @Environment(\.calendar) private var calendar
    @State private var day = Date()
    @State private var span = CalendarSpan.month
    @State private var editing: Shift?
    @State private var addingShift: Shift?
    @State private var sharingMonth = false
    @State private var roster = false
    @State private var undo = false
    @State private var bulk = false
    @State private var managingTemplates = false
    @State private var all = false
    @State private var clockJobID: UUID?
    @State private var confirmDiscardClock = false
    @State private var confirmDeleteWeek = false
    @State private var query = ""
    var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var weekShifts: [Shift] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: day) else { return [] }
        return store.archive.shifts.filter { week.contains($0.start) && $0.start < week.end }.sorted { $0.start < $1.start }
    }
    var shifts: [Shift] {
        if searching { return store.archive.search(query) }
        return store.archive.shifts.filter { shift in
            if all { return true }
            if span == .week, let week = calendar.dateInterval(of: .weekOfYear, for: day) { return shift.start < week.end && shift.end > week.start }
            let start = calendar.startOfDay(for: day)
            return calendar.isDate(shift.start, inSameDayAs: day) || (shift.start < start && shift.end > start)
        }.sorted { $0.start < $1.start }
    }
    var lookup: Availability { Availability.lookup(shifts: store.archive.shifts, leave: store.archive.leave, from: LocalDay(day, calendar: calendar), timeZone: calendar.timeZone) }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    if !store.undoBatch.isEmpty {
                        Button("Undo added shifts", systemImage: "arrow.uturn.backward") { undo = true }
                    }
                    CalendarGrid(selected: $day, span: $span, shifts: store.archive.shifts, leave: store.archive.leave, jobs: store.archive.jobs)
                    Toggle("All shifts", isOn: $all)
                }
                RestWarnings()
                shiftsSection
                clockSection
                workingSection
            }.navigationTitle("ShiftFree")
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if ads.showBanner { AdPlacement().padding(.horizontal, 8).background(.regularMaterial) }
                }
                .searchable(text: $query, prompt: Text("Search shifts"))
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button("Rotation") { store.rotationRequest = RotationRequest(date: day) }
                            Button("Share month as image", systemImage: "photo") { sharingMonth = true }
                            Button("Import roster") { roster = true }
                            Button("Edit multiple days") { bulk = true }.disabled(store.archive.jobs.isEmpty)
                            Menu("Add from template") {
                                ForEach(store.archive.templates) { template in
                                    Button(template.name) {
                                        guard let job = store.archive.jobs.first(where: { $0.id == template.example.jobID }), let zone = TimeZone(identifier: job.timeZone) else { return }
                                        addingShift = template.shift(on: LocalDay(day, calendar: Calendar.current), timeZone: zone)
                                    }
                                }
                            }.disabled(store.archive.templates.isEmpty)
                            Button("Manage templates") { managingTemplates = true }
                            Divider()
                            Button("Copy week to next week") { _ = store.save(shifts: store.archive.copies(of: weekShifts, movedByDays: 7)) }.disabled(weekShifts.isEmpty)
                            Button("Delete this week’s shifts", role: .destructive) { confirmDeleteWeek = true }.disabled(weekShifts.isEmpty)
                        } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Schedule options")
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button { addingShift = Shift(jobID: store.archive.jobs[0].id, start: day, end: day.addingTimeInterval(8 * 3600)) } label: { Label("Add shift", systemImage: "plus") }.disabled(store.archive.jobs.isEmpty) }
                }
                .sheet(item: $addingShift) { ShiftEditor(initial: $0) }
                .sheet(item: $editing) { ShiftEditor(initial: $0) }
                .sheet(isPresented: $bulk) { BatchEditor() }
                .sheet(isPresented: $sharingMonth) { MonthShare(date: day) }
                .sheet(isPresented: $roster) { RosterView() }
                .onChange(of: store.scheduleFocus, initial: true) {
                    if let date = store.scheduleFocus {
                        day = date
                        span = .month
                        query = ""
                        all = false
                        store.scheduleFocus = nil
                    }
                }
                .confirmationDialog("Undo added shifts", isPresented: $undo, titleVisibility: .visible) {
                    Button("Undo added shifts", role: .destructive) { store.undoLastBatch() }
                } message: {
                    Text("Remove unchanged shifts from the last batch. Edited shifts, recorded hours and job settings are kept.")
                }
                .sheet(isPresented: $managingTemplates) { TemplateManager() }
                .confirmationDialog("Discard timer?", isPresented: $confirmDiscardClock) {
                    Button("Discard timer", role: .destructive) { store.discardClock() }
                } message: { Text("This timer will not become a shift.") }
                .confirmationDialog("Delete these shifts?", isPresented: $confirmDeleteWeek, titleVisibility: .visible) {
                    Button("Delete this week’s shifts", role: .destructive) { store.delete(shifts: Set(weekShifts.map(\.id))) }
                } message: { Text("This removes every shift that starts in the selected week.") }
        }
    }
    var workingSection: some View {
        Section("Am I working?") {
            if let start = lookup.nextShiftStart {
                Button { day = start; span = .month } label: { LabeledContent("Next shift", value: start.formatted(date: .abbreviated, time: .shortened)) }.foregroundStyle(.primary)
            } else { LabeledContent("Next shift", value: String(localized: "None in the next year")) }
            if let off = lookup.nextDayOff {
                Button { select(off) } label: { LabeledContent("Next day off", value: dayText(off)) }.foregroundStyle(.primary)
            } else { LabeledContent("Next day off", value: String(localized: "None in the next year")) }
            if let weekend = lookup.nextFreeWeekend {
                Button { select(weekend) } label: { LabeledContent("Next free weekend", value: weekendText(weekend)) }.foregroundStyle(.primary)
            } else { LabeledContent("Next free weekend", value: String(localized: "None in the next year")) }
            Text("A free day has no shift and no leave. A free weekend is the next Saturday and Sunday that are both free, up to one year from the selected day.").font(.caption).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder var clockSection: some View {
        if !store.archive.jobs.isEmpty {
            Section("Time clock") {
                if let clock = store.archive.clock {
                    LabeledContent("Job", value: store.archive.jobs.first(where: { $0.id == clock.jobID })?.name ?? "")
                    LabeledContent("Started", value: clock.startedAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Elapsed") { Text(clock.startedAt, style: .timer).monospacedDigit() }
                    if let breakStart = clock.breakStartedAt {
                        LabeledContent("On break") { Text(breakStart, style: .timer).monospacedDigit() }
                        Button("End break") { _ = store.endClockBreak() }
                    } else {
                        if clock.breakSeconds > 0 {
                            LabeledContent("Break so far", value: Duration.seconds(clock.breakSeconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                        }
                        Button("Start break") { _ = store.startClockBreak() }
                    }
                    ClockOutButton(clock: clock)
                    Button("Discard timer", role: .destructive) { confirmDiscardClock = true }
                } else {
                    Picker("Job", selection: Binding(get: { clockJobID ?? store.archive.jobs[0].id }, set: { clockJobID = $0 })) {
                        ForEach(store.archive.jobs) { Text($0.name).tag($0.id) }
                    }
                    Button("Clock in") { _ = store.clockIn(jobID: clockJobID ?? store.archive.jobs[0].id) }
                }
            }
        }
    }
    var shiftsSection: some View {
        Section {
            if shifts.isEmpty {
                if searching { ContentUnavailableView("No matching shifts", systemImage: "magnifyingglass") }
                else { ContentUnavailableView("No shifts yet", systemImage: "calendar.badge.plus", description: Text("Add a job, then plan your next shift.")) }
            }
            ForEach(shifts) { shift in Button { editing = shift } label: { ShiftRow(shift: shift).foregroundStyle(.primary) }.swipeActions {
                Button("Delete", role: .destructive) { store.delete(shift) }
                Button("Duplicate") {
                    addingShift = store.archive.copies(of: [shift], movedByDays: 1).first
                }.tint(.teal)
            } }
        } header: { Text(searching ? LocalizedStringKey("Search results") : span == .week && !all ? LocalizedStringKey("This week") : LocalizedStringKey("Shifts")) }
    }
    func select(_ local: LocalDay) {
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        if let date = gregorian.date(from: DateComponents(year: local.year, month: local.month, day: local.day)) { day = date; span = .month }
    }
    func dayText(_ local: LocalDay) -> String { selectDate(local)?.formatted(date: .abbreviated, time: .omitted) ?? "" }
    func weekendText(_ saturday: LocalDay) -> String {
        guard let start = selectDate(saturday) else { return "" }
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        guard let sunday = gregorian.date(byAdding: .day, value: 1, to: start) else { return dayText(saturday) }
        return start.formatted(date: .abbreviated, time: .omitted) + " – " + sunday.formatted(date: .abbreviated, time: .omitted)
    }
    func selectDate(_ local: LocalDay) -> Date? {
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: DateComponents(year: local.year, month: local.month, day: local.day))
    }
}
struct ShiftEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var shift: Shift
    @State private var reminder = false
    @State private var namingTemplate = false
    @State private var templateName = ""
    init(initial: Shift) { _shift = State(initialValue: initial); _reminder = State(initialValue: initial.reminderMinutes != nil) }
    var body: some View {
        NavigationStack {
            Form {
                Picker("Job", selection: $shift.jobID) { ForEach(store.archive.jobs) { Text($0.name).tag($0.id) } }
                    .onChange(of: shift.jobID) { shift.workplaceID = nil }
                if let job = store.archive.jobs.first(where: { $0.id == shift.jobID }), !job.workplaces.isEmpty {
                    Picker("Workplace", selection: $shift.workplaceID) {
                        Text("Default · \(job.workplaces[0].displayName)").tag(UUID?.none)
                        ForEach(job.workplaces) { Text($0.displayName).tag(Optional($0.id)) }
                    }
                    if !shift.clocked, let lead = job.workplace(for: shift.workplaceID)?.travelLead {
                        LabeledContent("Leave by", value: shift.start.addingTimeInterval(-60 * Double(lead)).formatted(date: .abbreviated, time: .shortened))
                    }
                }
                if let plan = shift.scheduled {
                    Section("Scheduled hours") {
                        LabeledContent("Starts", value: plan.start.formatted())
                        LabeledContent("Ends", value: plan.end.formatted())
                        LabeledContent("Unpaid break (minutes)", value: plan.breakMinutes.formatted())
                        LabeledContent("Paid hours", value: plan.paidHours.formatted(.number.precision(.fractionLength(2))))
                        LabeledContent("Actual minus scheduled (hours)", value: (shift.paidHours - plan.paidHours).formatted(.number.precision(.fractionLength(2))))
                    }
                    Text("Actual hours").font(.headline)
                }
                Picker("Shift type", selection: $shift.band) {
                    Text("Automatic").tag(ShiftBand?.none)
                    ForEach(ShiftBand.allCases.filter { $0 != .off }, id: \.self) { band in
                        Label(band.title, systemImage: band.symbol).tag(Optional(band))
                    }
                }
                DatePicker("Starts", selection: $shift.start)
                DatePicker("Ends", selection: $shift.end)
                Stepper(value: $shift.unpaidBreakMinutes, in: 0...720, step: 5) { LabeledContent("Unpaid break (minutes)", value: shift.unpaidBreakMinutes.formatted()) }
                TextField("Notes", text: $shift.note, axis: .vertical)
                HStack {
                    Text("Tip or adjustment")
                    Spacer()
                    TextField("Tip or adjustment", value: $shift.adjustment, format: .number).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                    Text(store.archive.jobs.first(where: { $0.id == shift.jobID })?.currency ?? "").foregroundStyle(.secondary)
                }
                Text("Use a negative amount for deductions. It is added to estimated pay for this shift.").font(.caption).foregroundStyle(.secondary)
                if let job = store.archive.jobs.first(where: { $0.id == shift.jobID }), shift.isValid {
                    RestWarnings(candidate: shift)
                    let editing = store.archive.shifts.contains { $0.id == shift.id }
                    let delta = PayEngine.marginal(job: job, shifts: store.archive.shifts, candidate: shift, replacing: editing ? shift.id : nil)
                    if editing {
                        Section("Pay change") {
                            LabeledContent("Estimated pay", value: signedMoney(delta.gross, code: job.currency))
                            LabeledContent("Estimated net", value: signedMoney(delta.net, code: job.currency))
                        }
                    } else {
                        Section("If you take this shift") {
                            LabeledContent("Estimated pay", value: signedMoney(delta.gross, code: job.currency))
                            LabeledContent("Estimated net", value: signedMoney(delta.net, code: job.currency))
                        }
                    }
                }
                Toggle("Reminder", isOn: $reminder)
                if reminder { Picker("Minutes before", selection: Binding(get: { shift.reminderMinutes ?? 30 }, set: { shift.reminderMinutes = $0 })) { ForEach([0, 15, 30, 60, 120], id: \.self) { Text($0, format: .number).tag($0) } } }
                Button("Save as template") {
                    let jobName = store.archive.jobs.first(where: { $0.id == shift.jobID })?.name ?? "Shift"
                    templateName = "\(jobName) \(shift.start.formatted(date: .omitted, time: .shortened))"
                    namingTemplate = true
                }.disabled(!shift.isValid)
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
                .alert("Save as template", isPresented: $namingTemplate) {
                    TextField("Template name", text: $templateName)
                    Button("Cancel", role: .cancel) {}
                    Button("Save") {
                        var example = shift
                        example.reminderMinutes = reminder ? (shift.reminderMinutes ?? 30) : nil
                        _ = store.save(template: ShiftTemplate(name: templateName.trimmingCharacters(in: .whitespacesAndNewlines), example: example))
                    }.disabled(templateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || templateName.count > 120)
                }
        }
    }
    func signedMoney(_ value: Decimal, code: String) -> String {
        let text = value.formatted(.currency(code: code))
        return value > 0 ? "+" + text : text
    }
}
struct TemplateManager: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                if store.archive.templates.isEmpty { ContentUnavailableView("No templates yet", systemImage: "square.on.square", description: Text("Open a shift and save it as a template.")) }
                ForEach(store.archive.templates) { template in
                    VStack(alignment: .leading) {
                        Text(template.name).font(.headline)
                        Text(store.archive.jobs.first(where: { $0.id == template.example.jobID })?.name ?? "")
                            .foregroundStyle(.secondary)
                    }.swipeActions { Button("Delete", role: .destructive) { store.delete(template) } }
                }
            }.navigationTitle("Templates")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}


struct ClockOutButton: View {
    @EnvironmentObject var store: Store
    let clock: ClockSession
    @State private var match: Shift?
    @State private var stopped = Date()

    var body: some View {
        Button("Clock out") {
            stopped = Date()
            do {
                match = try store.archive.matchingPlan(at: stopped)
                if match == nil { _ = store.clockOut(at: stopped) }
            } catch { store.error = error.localizedDescription }
        }
        .alert("Use clocked hours for pay?", isPresented: Binding(get: { match != nil }, set: { if !$0 { match = nil } }), presenting: match) { plan in
            Button("Use actual hours") { _ = store.clockOut(at: stopped, replacing: plan) }
            Button("Keep timer running", role: .cancel) {}
        } message: { plan in
            Text("Scheduled \(plan.start.formatted()) – \(plan.end.formatted()). Clocked \(clock.startedAt.formatted()) – \(stopped.formatted()). The original schedule will stay available for comparison.")
        }
    }
}
