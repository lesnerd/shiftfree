import SwiftUI

extension ShiftBand {
    var title: String {
        switch self {
        case .day: String(localized: "Day shift")
        case .evening: String(localized: "Evening shift")
        case .night: String(localized: "Night shift")
        case .full: String(localized: "24 hours")
        case .off: String(localized: "Day off")
        }
    }
    var symbol: String {
        switch self {
        case .day: "sun.max.fill"
        case .evening: "sunset.fill"
        case .night: "moon.stars.fill"
        case .full: "clock.fill"
        case .off: "minus"
        }
    }
    var color: Color {
        switch self {
        case .day: .teal
        case .evening: .orange
        case .night: .indigo
        case .full: .blue
        case .off: .secondary
        }
    }
}

extension RotationPreset {
    var title: String {
        switch self {
        case .four: String(localized: "4 on, 4 off")
        case .mixed: String(localized: "2 days, 2 nights, 4 off")
        case .dupont: "DuPont"
        case .panama: "Panama · 2-2-3"
        case .twoOff: String(localized: "24 hours on, 48 off")
        case .fourOff: String(localized: "24 hours on, 96 off")
        case .custom: String(localized: "Custom cycle")
        }
    }
}

extension Job {
    static func starter() -> Job {
        var job = Job(name: String(localized: "My job"), currency: Locale.current.currency?.identifier ?? "USD")
        job.rules.hourlyRate = 0
        return job
    }
}

struct StarterJobFields: View {
    @Binding var job: Job
    var requireRate = false
    var body: some View {
        Section {
            TextField("Name", text: $job.name)
            HStack {
                Text("Hourly rate")
                Spacer()
                TextField("Optional", value: $job.rules.hourlyRate, format: .number)
                    .multilineTextAlignment(.trailing).keyboardType(.decimalPad)
            }
            Picker("Currency", selection: $job.currency) {
                ForEach(Locale.commonISOCurrencyCodes.sorted(), id: \.self) { Text($0).tag($0) }
            }
        } footer: {
            if requireRate {
                Text("Enter your hourly rate and choose the shifts for this pay period. Review the estimate before saving.")
            } else {
                Text("Leave the rate at zero to skip pay. You can change it and set overtime rules in Jobs.")
            }
        }
    }
}

struct RotationRequest: Identifiable {
    let id = UUID()
    var date = Date()
    var shared: RotationPattern?
    var paycheck = false
}

struct RotationView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var job: Job
    @State private var start: Date
    @State private var days: Int
    @State private var pattern: RotationPattern
    @State private var position = 0
    @State private var invitation = ""
    @State private var invalidLink = false
    @State private var invalidTime = false
    @State private var preview: RotationReview?
    let request: RotationRequest

    init(request: RotationRequest, job: Job?) {
        self.request = request
        _job = State(initialValue: job ?? Job.starter())
        _start = State(initialValue: request.date)
        _days = State(initialValue: request.paycheck ? 14 : 28)
        let initial = request.shared ?? job?.rotation ?? RotationPattern(.four)
        _pattern = State(initialValue: initial)
        _position = State(initialValue: initial.position(at: request.date, in: job.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current))
    }

    var zone: TimeZone { TimeZone(identifier: job.timeZone) ?? .current }
    var ready: Bool {
        pattern.valid && !job.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        job.name.count <= 120 && job.rules.isValid && (!request.paycheck || job.rules.hourlyRate > 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                if store.archive.jobs.isEmpty {
                    StarterJobFields(job: $job, requireRate: request.paycheck)
                } else {
                    Picker("Job", selection: Binding(get: { job.id }, set: { id in
                        if let selected = store.archive.jobs.first(where: { $0.id == id }) {
                            job = selected
                            if request.shared == nil { load(job.rotation ?? RotationPattern(.four)) }
                        }
                    })) {
                        ForEach(store.archive.jobs) { Text($0.name).tag($0.id) }
                    }
                }
                Section {
                    Menu {
                        ForEach(RotationPreset.allCases, id: \.self) { preset in
                            Button(preset.title) { load(RotationPattern(preset)) }
                        }
                        if let saved = job.rotation { Button("Saved rotation") { load(saved) } }
                    } label: {
                        HStack {
                            Text("Pattern").foregroundStyle(.primary)
                            Spacer()
                            Text(RotationPreset(rawValue: pattern.cycle.map(\.rawValue).joined())?.title ?? RotationPreset.custom.title)
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                    }.accessibilityIdentifier("choosePattern")
                    CycleEditor(pattern: $pattern, position: $position)
                    if !pattern.valid {
                        Text("Include a workday. Check that shifts don’t overlap and breaks are shorter than shifts.").foregroundStyle(.red)
                    }
                } header: {
                    Text(request.shared == nil ? "Rotation" : "Shared rotation")
                }
                Section {
                    DatePicker("Starts", selection: $start, displayedComponents: .date).environment(\.timeZone, zone)
                        .onChange(of: start) { old, new in
                            if pattern == job.rotation && position == pattern.position(at: old, in: zone) {
                                position = pattern.position(at: new, in: zone)
                            }
                        }
                    Picker("Start on cycle day", selection: $position) {
                        ForEach(pattern.cycle.indices, id: \.self) { index in
                            Text("\(index + 1) · \(pattern.cycle[index].title)").tag(index)
                        }
                    }
                    Picker("Days", selection: $days) {
                        ForEach(Array(Set([7, 14, 28, 90, 180, 365, 366, days])).sorted(), id: \.self) {
                            Text($0, format: .number).tag($0)
                        }
                    }
                    Stepper(value: $days, in: 1...366) { Text("\(days) days") }
                } footer: { Text(zone.identifier) }
                Section("Shift times") {
                    ForEach(pattern.types, id: \.self) { type in
                        HoursEditor(type: type, hours: $pattern[type])
                    }
                }
                Section {
                    if pattern.valid {
                        ShareLink(item: pattern.message) { Label("Share rotation", systemImage: "square.and.arrow.up") }
                    }
                    DisclosureGroup("Use a shared rotation") {
                        TextField("Paste invitation", text: $invitation, axis: .vertical)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                        Button("Load rotation") {
                            guard let shared = RotationPattern(invitation: invitation) else { invalidLink = true; return }
                            load(shared)
                            invitation = ""
                        }
                    }
                } footer: {
                    Text("Only the cycle, times and unpaid breaks are shared. Each person chooses their own start date.")
                }
            }
            .navigationTitle(request.paycheck ? "Estimate paycheck" : "Rotation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Preview rotation", action: review).disabled(!ready) }
            }
            .onChange(of: pattern.cycle) {
                // A removed type cannot leave a hidden validation error in the editor.
                for type in ShiftBand.allCases where type != .off && !pattern.cycle.contains(type) && !pattern[type].valid {
                    pattern[type] = RotationPattern(.four)[type]
                }
            }
            .alert("Invalid rotation link", isPresented: $invalidLink) { Button("OK") {} }
            .alert("Check your shift times", isPresented: $invalidTime) { Button("OK") {} } message: {
                Text("A local time may be unavailable during a clock change, or a break may be too long.")
            }
            .navigationDestination(item: $preview) { review in
                RotationPreview(review: review) { dismiss() }
            }
        }
    }

    func load(_ value: RotationPattern) {
        position = value.position(at: start, in: zone)
        pattern = value
    }

    func review() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        do {
            let candidates = try pattern.shifts(job: job, from: start, position: position, days: days)
            var target = job
            target.rotation = pattern.anchored(at: start, position: position, in: zone)
            preview = RotationReview(job: target, archive: store.archive, batch: ScheduleBatch(candidates, in: store.archive))
        } catch { invalidTime = true }
    }
}

private struct CycleEditor: View {
    @Binding var pattern: RotationPattern
    @Binding var position: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 6)], spacing: 6) {
                ForEach(pattern.cycle.indices, id: \.self) { index in
                    let type = pattern.cycle[index]
                    Menu {
                        ForEach(ShiftBand.allCases, id: \.self) { option in
                            Button(option.title, systemImage: option.symbol) { pattern.cycle[index] = option }
                        }
                        Button("Start here") { position = index }
                        if pattern.cycle.count > 1 {
                            Button("Delete", role: .destructive) {
                                pattern.cycle.remove(at: index)
                                if index < position || position == pattern.cycle.count { position -= 1 }
                            }
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Text(index + 1, format: .number).font(.caption.monospacedDigit())
                            Image(systemName: type.symbol).font(.body)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(type.color)
                        .background(type.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(index == position ? type.color : .clear, lineWidth: 2))
                    }.accessibilityLabel("\(index + 1) · \(type.title)").accessibilityIdentifier("cycle-\(index)")
                }
            }
            Menu {
                ForEach(ShiftBand.allCases, id: \.self) { option in
                    Button(option.title, systemImage: option.symbol) { pattern.cycle.append(option) }
                }
            } label: { Label("Add cycle day", systemImage: "plus.circle") }.disabled(pattern.cycle.count >= 366)
            Text("Tap a day to change its shift or start the cycle there.").font(.caption).foregroundStyle(.secondary)
        }.buttonStyle(.borderless)
    }
}

private struct HoursEditor: View {
    let type: ShiftBand
    @Binding var hours: ShiftHours
    // Use a fixed 24-hour day for the picker, independent of today's DST transitions.
    func time(_ key: WritableKeyPath<ShiftHours, Int>) -> Binding<Date> {
        Binding(get: { Date(timeIntervalSinceReferenceDate: Double(hours[keyPath: key] * 60)) },
                set: { value in
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = .gmt
            hours[keyPath: key] = cal.component(.hour, from: value) * 60 + cal.component(.minute, from: value)
            if type == .full { hours.end = hours.start }
        })
    }
    var body: some View {
        DisclosureGroup {
            DatePicker("Starts", selection: time(\.start), displayedComponents: .hourAndMinute)
            if type != .full { DatePicker("Ends", selection: time(\.end), displayedComponents: .hourAndMinute) }
            Stepper(value: $hours.unpaid, in: 0...720, step: 5) {
                LabeledContent("Unpaid break (minutes)", value: hours.unpaid.formatted())
            }
        } label: {
            HStack {
                Label(type.title, systemImage: type.symbol).foregroundStyle(type.color)
                Spacer()
                Text(hours.range).font(.subheadline.monospacedDigit())
            }
        }.environment(\.timeZone, .gmt)
    }
}

private extension ShiftHours {
    var range: String {
        func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
        return clock(start) + "–" + clock(end) + (end <= start ? " +1" : "")
    }
}

extension RotationPattern {
    var message: String {
        var lines = ["ShiftFree · " + cycle.map { $0.rawValue }.joined(separator: " ")]
        for type in types {
            let hours = self[type]
            lines.append("\(type.rawValue) · \(type.title) · \(hours.range) · \(String(localized: "Unpaid break (minutes)")) \(hours.unpaid)")
        }
        if cycle.contains(.off) { lines.append("O · " + ShiftBand.off.title) }
        lines.append(String(localized: "Open the link or paste this message in Rotation → Use a shared rotation."))
        return (lines + [link, "https://apps.apple.com/app/id6843361383"]).joined(separator: "\n")
    }
}

private struct RotationReview: Hashable {
    let id = UUID()
    let job: Job
    let archive: Archive
    let batch: ScheduleBatch
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

private struct RotationPreview: View {
    @EnvironmentObject private var store: Store
    let review: RotationReview
    let finish: () -> Void
    @State private var gross: Decimal?
    @State private var failed = false
    var batch: ScheduleBatch { review.batch }
    var job: Job { review.job }
    var body: some View {
        List {
            Section {
                LabeledContent("Shifts", value: batch.additions.count.formatted())
                LabeledContent("Paid hours", value: batch.hours.formatted(.number.precision(.fractionLength(0...2))))
                if job.rules.hourlyRate > 0 || !job.rules.rateChanges.isEmpty {
                    if let gross {
                        LabeledContent("Estimated gross", value: gross.formatted(.currency(code: job.currency)))
                        LabeledContent("Estimated net", value: NetEstimate(gross: gross, rules: job.rules).net.formatted(.currency(code: job.currency)))
                    } else { ProgressView() }
                }
                if let rotation = job.rotation {
                    ShareLink(item: rotation.message) { Label("Share rotation", systemImage: "square.and.arrow.up") }
                }
            } footer: {
                Text("Totals cover new shifts only. Review overtime and deductions in Jobs.")
            }
            if store.archive != review.archive {
                Text("Your schedule changed. Go back and preview again.").foregroundStyle(.red)
            }
            if !batch.conflicts.isEmpty {
                Section("Skipped for shifts or leave") {
                    ForEach(batch.conflicts) { row($0) }
                }
            }
            if batch.additions.isEmpty { Text("No shifts to add") }
            Section("Review") { ForEach(batch.additions) { row($0) } }
        }
        .navigationTitle("Preview rotation")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add shifts") {
                    if store.apply(batch, job: job, expected: review.archive) { finish() }
                    else { failed = true }
                }.disabled(batch.additions.isEmpty || store.archive != review.archive)
            }
        }
        .task {
            guard job.rules.hourlyRate > 0 || !job.rules.rateChanges.isEmpty else { return }
            gross = await Task.detached(priority: .userInitiated) { [review] in
                review.batch.gross(job: review.job, in: review.archive)
            }.value
        }
        .alert("Unable to complete", isPresented: $failed) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
    }
    func row(_ shift: Shift) -> some View {
        let type = shift.band ?? .day
        return HStack {
            Image(systemName: type.symbol).foregroundStyle(type.color).accessibilityLabel(type.title)
            VStack(alignment: .leading) {
                Text(shift.start, format: .dateTime.weekday().month().day().year()).font(.headline)
                HStack {
                    Text(shift.start, style: .time)
                    Image(systemName: "arrow.right")
                    Text(shift.end, style: .time)
                    if let hours = job.rotation?[type], hours.end <= hours.start { Text("+1") }
                }.foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(shift.paidHours, specifier: "%.2f") h").monospacedDigit()
        }.environment(\.timeZone, TimeZone(identifier: job.timeZone) ?? .current)
    }
}
