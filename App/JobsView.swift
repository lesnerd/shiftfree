import SwiftUI
extension JobColor {
    var tint: Color {
        switch self {
        case .teal: return .teal
        case .blue: return .blue
        case .orange: return .orange
        case .purple: return .purple
        case .pink: return .pink
        case .green: return .green
        case .gray: return .gray
        }
    }
}
struct JobsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ads: Ads
    @State private var editing: Job?
    var body: some View {
        NavigationStack {
            List {
                if store.archive.jobs.isEmpty { ContentUnavailableView("Add your first job", systemImage: "briefcase", description: Text("Keep each job’s currency and pay rules separate.")) }
                ForEach(store.archive.jobs) { job in
                    Button { editing = job } label: {
                        HStack {
                            Circle().fill(job.color.tint).frame(width: 12, height: 12)
                            VStack(alignment: .leading) { Text(job.name).font(.headline); Text(currentRate(for: job), format: .currency(code: job.currency)).foregroundStyle(.secondary) }
                            if !job.workplaces.isEmpty {
                                Spacer()
                                Image(systemName: "mappin.circle.fill").foregroundStyle(job.color.tint)
                                    .accessibilityLabel("Workplace")
                            }
                        }
                    }.foregroundStyle(.primary)
                }
            }.navigationTitle("Jobs").toolbar { Button { editing = Job(name: "", currency: Locale.current.currency?.identifier ?? "USD") } label: { Label("Add job", systemImage: "plus") } }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if ads.showBanner { AdPlacement().padding(.horizontal, 8).background(.regularMaterial) }
                }
                .sheet(item: $editing) { JobEditor(job: $0) }
        }
    }
    func currentRate(for job: Job) -> Decimal {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: job.timeZone) ?? .current
        return job.rules.rate(on: LocalDay(Date(), calendar: calendar))
    }
}
struct JobEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var job: Job
    var body: some View {
        NavigationStack {
            Form {
                Section("Job") {
                    TextField("Name", text: $job.name)
                    Picker("Currency", selection: $job.currency) { ForEach(Locale.commonISOCurrencyCodes.sorted(), id: \.self) { Text($0).tag($0) } }
                    Picker("Time zone", selection: $job.timeZone) { ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) } }
                    Picker("Color", selection: $job.color) {
                        ForEach(JobColor.allCases, id: \.self) { color in
                            HStack {
                                Circle().fill(color.tint).frame(width: 12, height: 12)
                                colorName(color)
                            }.tag(color)
                        }
                    }
                    decimal("Hourly rate", value: $job.rules.hourlyRate)
                    Text("Rate before any raise.").font(.caption).foregroundStyle(.secondary)
                }
                WorkplaceSection(arrivals: store.arrivals, jobID: job.id, workplaces: $job.workplaces)
                Section("Pay raises") {
                    ForEach($job.rules.rateChanges) { $change in
                        VStack {
                            DatePicker("Effective date", selection: localDay($change.effective), displayedComponents: .date)
                            decimal("Hourly rate", value: $change.hourlyRate)
                        }
                    }.onDelete { job.rules.rateChanges.remove(atOffsets: $0) }
                    Button("Add raise") {
                        job.rules.rateChanges.append(RateChange(effective: LocalDay(Date(), calendar: jobCalendar), hourlyRate: job.rules.rate(on: LocalDay(Date(), calendar: jobCalendar))))
                        job.rules.rateChanges.sort { $0.effective < $1.effective }
                    }
                    Text("Shifts before a raise keep the earlier rate.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Overtime") {
                    number("Daily threshold (hours)", value: $job.rules.dailyThreshold)
                    number("Weekly threshold (hours)", value: $job.rules.weeklyThreshold)
                    Toggle("Monthly overtime", isOn: Binding(get: { job.rules.monthlyThreshold != nil }, set: { job.rules.monthlyThreshold = $0 ? 160 : nil }))
                    if job.rules.monthlyThreshold != nil {
                        number("Monthly threshold (hours)", value: Binding(get: { job.rules.monthlyThreshold ?? 160 }, set: { job.rules.monthlyThreshold = $0 }))
                        Text("Counts regular hours in the job’s calendar month. Daily and weekly overtime are not counted again.").font(.caption).foregroundStyle(.secondary)
                    }
                    decimal("Overtime multiplier", value: $job.rules.overtimeMultiplier)
                    Toggle("Double time", isOn: Binding(get: { job.rules.doubleTimeThreshold != nil }, set: { enabled in job.rules.doubleTimeThreshold = enabled ? min(168, max(job.rules.dailyThreshold + 1, 12)) : nil })).disabled(job.rules.dailyThreshold >= 168)
                    if let threshold = job.rules.doubleTimeThreshold {
                        number("Double-time threshold (hours)", value: Binding(get: { threshold }, set: { job.rules.doubleTimeThreshold = $0 }))
                        decimal("Double-time multiplier", value: $job.rules.doubleTimeMultiplier)
                    }
                    Picker("Week starts", selection: $job.rules.weekStartsOn) { ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) } }
                }
                Section("Weekend days") {
                    ForEach(1...7, id: \.self) { day in
                        Toggle(Calendar.current.weekdaySymbols[day - 1], isOn: Binding(get: { job.rules.weekendDays.contains(day) }, set: { selected in
                            if selected { job.rules.weekendDays = Array(Set(job.rules.weekendDays + [day])).sorted() } else { job.rules.weekendDays.removeAll { $0 == day } }
                        }))
                    }
                }
                Section("Hourly premiums") {
                    decimal("Weekend premium", value: $job.rules.weekendPremium)
                    decimal("Night premium", value: $job.rules.nightPremium)
                    Stepper(value: $job.rules.nightStart, in: 0...23) { LabeledContent("Night starts (hour)", value: job.rules.nightStart.formatted()) }
                    Stepper(value: $job.rules.nightEnd, in: 0...23) { LabeledContent("Night ends (hour)", value: job.rules.nightEnd.formatted()) }
                }
                Section("Time clock") {
                    Picker("Round clocked times", selection: $job.rules.roundingMinutes) {
                        ForEach(PayRules.roundingChoices, id: \.self) { minutes in
                            if minutes == 0 { Text("Off").tag(0) }
                            else { Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes], width: .abbreviated))).tag(minutes) }
                        }
                    }
                    Text("Rounds time-clock start and end to the nearest interval in the job’s time zone. Manually entered shifts are not changed.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Tax estimate") {
                    decimal("Estimated tax (%)", value: $job.rules.taxPercent)
                    Text("A flat percentage for planning only. It is not tax advice or a payroll calculation.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Deductions") {
                    ForEach($job.rules.deductions) { $deduction in
                        VStack {
                            TextField("Name", text: $deduction.name)
                            decimal("Percent", value: $deduction.percent)
                            Toggle("Pre-tax", isOn: $deduction.preTax)
                        }
                    }.onDelete { job.rules.deductions.remove(atOffsets: $0) }
                    Button("Add deduction") { job.rules.deductions.append(Deduction(name: "", percent: 0, preTax: true)) }
                    Text("Pre-tax deductions reduce the amount the tax percentage applies to.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Leave allowance") {
                    number("Vacation days per year", value: $job.annualLeaveDays)
                    Text("Enter your allowance in days. Recorded leave uses the number of days you enter for each absence.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Paid leave") {
                    number("Hours per leave day", value: $job.leaveHoursPerDay)
                    Toggle("Vacation", isOn: leaveKind(.vacation))
                    Toggle("Sick leave", isOn: leaveKind(.sick))
                    Toggle("Other leave", isOn: leaveKind(.other))
                    Text("Unpaid leave is never paid. Leave hours do not count toward overtime.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Payday") {
                    Toggle("Track payday", isOn: Binding(get: { job.payday != nil }, set: { enabled in
                        job.payday = enabled ? PaydaySchedule(anchor: LocalDay(Date()), frequency: .monthly) : nil
                    }))
                    if let schedule = job.payday {
                        Picker("Frequency", selection: Binding(get: { schedule.frequency }, set: { job.payday?.frequency = $0 })) {
                            Text("Weekly").tag(PaydaySchedule.Frequency.weekly)
                            Text("Every two weeks").tag(PaydaySchedule.Frequency.biweekly)
                            Text("Monthly").tag(PaydaySchedule.Frequency.monthly)
                        }
                        DatePicker("First payday", selection: Binding(get: { schedule.anchor.date ?? Date() }, set: { job.payday?.anchor = LocalDay($0) }), displayedComponents: .date)
                        Text("Payday is a reminder of your expected payment date. It does not change pay estimates.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Monthly goal") {
                    Toggle("Monthly goal", isOn: Binding(get: { job.goal != nil }, set: { enabled in job.goal = enabled ? IncomeGoal(monthlyAmount: job.goal?.monthlyAmount ?? 0, basis: job.goal?.basis ?? .gross) : nil }))
                    if job.goal != nil {
                        decimal("Amount", value: Binding(get: { job.goal?.monthlyAmount ?? 0 }, set: { job.goal?.monthlyAmount = $0 }))
                        Picker("Basis", selection: Binding(get: { job.goal?.basis ?? .gross }, set: { job.goal?.basis = $0 })) {
                            Text("Gross").tag(IncomeGoal.Basis.gross)
                            Text("Net").tag(IncomeGoal.Basis.net)
                        }
                    }
                }
                Section { Text("Gross estimates, before tax. Daily, weekly and monthly overtime never stack. Monthly overtime is optional and counts regular hours only. Premiums are additive. Unpaid breaks are deducted from the end. Default weekend: Saturday and Sunday. A raise keeps earlier shifts at the earlier rate. Other rule changes recalculate history.").font(.caption) }
            }.navigationTitle("Job")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { if store.save(job: job) { dismiss() } }.disabled(job.name.trimmingCharacters(in: .whitespaces).isEmpty || !job.rules.isValid || !job.paySettingsValid || !job.annualLeaveDays.isFinite || !(0...366).contains(job.annualLeaveDays)) }
                }
        }
    }
    var jobCalendar: Calendar { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: job.timeZone) ?? .current; return calendar }
    func localDay(_ day: Binding<LocalDay>) -> Binding<Date> {
        Binding(get: { jobCalendar.date(from: DateComponents(year: day.wrappedValue.year, month: day.wrappedValue.month, day: day.wrappedValue.day)) ?? Date() }, set: { day.wrappedValue = LocalDay($0, calendar: jobCalendar) })
    }
    func leaveKind(_ kind: LeaveKind) -> Binding<Bool> {
        Binding(get: { job.paidLeaveKinds.contains(kind) }, set: { selected in
            if selected { if !job.paidLeaveKinds.contains(kind) { job.paidLeaveKinds.append(kind) } }
            else { job.paidLeaveKinds.removeAll { $0 == kind } }
        })
    }
    func decimal(_ title: LocalizedStringKey, value: Binding<Decimal>) -> some View { HStack { Text(title); Spacer(); TextField(title, value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) } }
    func number(_ title: LocalizedStringKey, value: Binding<Double>) -> some View { HStack { Text(title); Spacer(); TextField(title, value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) } }
    @ViewBuilder func colorName(_ color: JobColor) -> some View {
        switch color {
        case .teal: Text("Teal")
        case .blue: Text("Blue")
        case .orange: Text("Orange")
        case .purple: Text("Purple")
        case .pink: Text("Pink")
        case .green: Text("Green")
        case .gray: Text("Gray")
        }
    }
}
struct RotationView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var jobID: UUID?
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(8 * 3600)
    @State private var pattern = "11110000"
    @State private var days = 28
    @State private var preview: [Shift] = []
    var body: some View {
        NavigationStack {
            Form {
                Picker("Job", selection: $jobID) { ForEach(store.archive.jobs) { Text($0.name).tag(Optional($0.id)) } }
                DatePicker("Starts", selection: $start)
                DatePicker("Ends", selection: $end)
                TextField("Pattern", text: $pattern).keyboardType(.numberPad)
                Text("1 = work, 0 = off. Example: 11110000.").font(.caption)
                Stepper(value: $days, in: 1...366) { LabeledContent("Days", value: days.formatted()) }
                Button("Preview rotation") {
                    guard let job = store.archive.jobs.first(where: { $0.id == jobID }), !pattern.isEmpty, pattern.allSatisfy({ $0 == "1" || $0 == "0" }) else { store.error = String(localized: "Use only 1 and 0 for the pattern."); return }
                    preview = Rotation.generate(template: Shift(jobID: job.id, start: start, end: end), pattern: pattern.map { $0 == "1" }, days: days, timeZone: TimeZone(identifier: job.timeZone)!)
                }
                Section("Review") { ForEach(preview) { ShiftRow(shift: $0) } }
            }.navigationTitle("Rotation")
                .onAppear { jobID = store.archive.jobs.first?.id }
                .onChange(of: pattern) { _, _ in preview = [] }.onChange(of: start) { _, _ in preview = [] }.onChange(of: end) { _, _ in preview = [] }.onChange(of: days) { _, _ in preview = [] }.onChange(of: jobID) { _, _ in preview = [] }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Add shifts") { if store.save(shifts: preview) { dismiss() } }.disabled(preview.isEmpty) }
                }
        }
    }
}
