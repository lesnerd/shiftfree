import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: Store
    @AppStorage("showHomeEarnings") private var showHomeEarnings = true
    @State private var selected: UUID?
    @State private var settings = false
    @State private var recovery: StartRecovery?
    @State private var roster = false
    @State private var starting = false
    @State private var adding: Job?
    @State private var editingEnd = false
    @State private var target = Date()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let clock = store.archive.clock, let job = store.archive.jobs.first(where: { $0.id == clock.jobID }) {
                        let plan = store.archive.livePlan(for: clock)
                        LiveShiftCard(clock: clock, job: job, end: plan?.end ?? clock.expectedEnd, estimate: store.liveEarnings, showEarnings: showHomeEarnings)
                        HStack(spacing: 12) {
                            if clock.breakStartedAt == nil {
                                Button("Start break", systemImage: "pause.fill") { _ = store.startClockBreak() }
                            } else {
                                Button("End break", systemImage: "play.fill") { _ = store.endClockBreak() }
                            }
                            ClockOutButton(clock: clock).buttonStyle(.borderedProminent)
                        }.buttonStyle(.bordered).controlSize(.large).buttonBorderShape(.capsule)
                        if let site = job.workplace(for: clock.workplaceID), clock.workplaceID != nil {
                            Label(site.displayName, systemImage: "mappin").font(.subheadline)
                        }
                        if let missed = store.archive.missedStart(for: job.id, now: Date()) {
                            Button("Correct late clock-in") { recovery = StartRecovery(plan: missed, clock: clock) }
                        }
                        if plan == nil {
                            Button {
                                target = clock.expectedEnd ?? max(Date().addingTimeInterval(3600), clock.startedAt.addingTimeInterval(8 * 3600))
                                editingEnd = true
                            } label: { Label(clock.expectedEnd == nil ? "Set expected end" : "Edit expected end", systemImage: "clock.badge.checkmark") }
                            .sheet(isPresented: $editingEnd) {
                                NavigationStack {
                                    Form {
                                        DatePicker("Expected end", selection: $target, in: clock.startedAt.addingTimeInterval(1)...clock.startedAt.addingTimeInterval(604800))
                                        Text("This only sets the progress indicator. Clock out when you finish.").font(.footnote)
                                    }.navigationTitle("Expected end").navigationBarTitleDisplayMode(.inline)
                                        .toolbar {
                                            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editingEnd = false } }
                                            ToolbarItem(placement: .confirmationAction) {
                                                Button("Save") {
                                                    var updated = store.archive
                                                    updated.clock?.expectedEnd = target
                                                    if store.commit(updated) { editingEnd = false }
                                                }
                                            }
                                        }
                                }.presentationDetents([.medium, .large])
                            }
                        }
                        if showHomeEarnings {
                            Text("Gross estimate before tax, adjustments and clock rounding. Unpaid breaks pause earnings.")
                                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                    } else {
                        TimelineView(.everyMinute) { tick in ready(at: tick.date) }
                    }
                }.padding().frame(maxWidth: 620).frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { settings = true }
                }
            }
            .sheet(isPresented: $settings) { SettingsView() }
            .sheet(item: $recovery) { StartRecoveryView(request: $0) }
            .sheet(isPresented: $roster) { RosterView() }
            .sheet(isPresented: $starting) { StartTrackingView() }
            .sheet(item: $adding) { JobEditor(job: $0) }
        }
    }

    @ViewBuilder func ready(at now: Date) -> some View {
        let upcoming = store.archive.shifts.filter { !$0.clocked && $0.end > now }.min { $0.start < $1.start }
        let jobs = store.archive.jobs
        if let job = jobs.first(where: { $0.id == (selected ?? upcoming?.jobID) }) ?? jobs.first {
            let next = store.archive.shifts.filter { !$0.clocked && $0.jobID == job.id && $0.end > now }.min { $0.start < $1.start }
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Label("Time clock", systemImage: "stopwatch").font(.headline)
                    Spacer()
                    Picker("Job", selection: Binding(get: { job.id }, set: { selected = $0 })) {
                        ForEach(jobs) { Text($0.name).tag($0.id) }
                    }.tint(.mint)
                }
                if let next {
                    Text(next.start <= now ? "Scheduled now" : "Next shift").foregroundStyle(.mint)
                    if let site = job.workplace(for: next.workplaceID) {
                        Label(site.displayName, systemImage: "mappin")
                        if next.start > now, let minutes = site.travelLead {
                            LabeledContent("Leave by", value: next.start.addingTimeInterval(-Double(minutes * 60)).formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.mint)
                        }
                    }
                    Text(next.start, format: .dateTime.weekday(.wide).month().day()).font(.title.bold())
                    HStack {
                        Text(next.start, style: .time)
                        Image(systemName: "arrow.right")
                        Text(next.end, style: .time)
                        if !Calendar.current.isDate(next.start, inSameDayAs: next.end) { Text(next.end, format: .dateTime.month().day()) }
                    }.font(.headline)
                    Text("\(next.paidHours, specifier: "%.2f") paid hours").foregroundStyle(.secondary)
                } else {
                    Text("Ready to work?").font(.largeTitle.bold())
                    Text("Clock in to track your hours and watch your estimated earnings grow.")
                }
                if let missed = store.archive.missedStart(for: job.id, now: now) {
                    Button("Forgot to clock in?") { recovery = StartRecovery(plan: missed, clock: nil) }
                        .foregroundStyle(.mint)
                }
                Button { _ = store.clockIn(jobID: job.id) } label: {
                    Label("Clock in", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black).controlSize(.large).buttonBorderShape(.capsule)
            }.shiftPanel()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "calendar.badge.clock").font(.largeTitle).foregroundStyle(.mint)
                Text("Welcome to ShiftFree").font(.title.bold())
                Text("Start with your schedule or track time as you work.").foregroundStyle(.white.opacity(0.86))
            }.frame(maxWidth: .infinity, alignment: .leading).shiftPanel()
            VStack(spacing: 10) {
                choice("Set up my rotation", "repeat", .teal) { store.rotationRequest = RotationRequest() }
                choice("Import my schedule", "text.viewfinder", .blue) { roster = true }
                choice("Track my hours", "timer", .orange) { starting = true }
                choice("Estimate my paycheck", "banknote", .indigo) { store.rotationRequest = RotationRequest(paycheck: true) }
            }
            Button("Add job", systemImage: "plus") { adding = Job.starter() }
                .buttonStyle(.bordered).controlSize(.large)
        }
    }

    func choice(_ title: LocalizedStringKey, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title3).foregroundStyle(color)
                    .frame(width: 42, height: 42).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                Text(title).font(.headline).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(.secondary)
            }.padding(12).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain)
    }
}

private struct StartTrackingView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var job = Job.starter()
    var body: some View {
        NavigationStack {
            Form {
                StarterJobFields(job: $job)
                Button("Clock in") {
                    var archive = store.archive
                    archive.jobs.append(job)
                    do {
                        try archive.clockIn(jobID: job.id, at: Date())
                        if store.commit(archive) { dismiss() }
                    } catch { store.error = error.localizedDescription }
                }.disabled(job.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || job.name.count > 120 || !job.rules.isValid)
            }
            .navigationTitle("Track my hours")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private extension View {
    func shiftPanel() -> some View {
        padding(24).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white)
            .background(LinearGradient(colors: [Color(red: 0.04, green: 0.15, blue: 0.21), Color(red: 0.03, green: 0.26, blue: 0.29)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 30))
    }
}

private struct LiveShiftCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false
    let clock: ClockSession
    let job: Job
    let end: Date?
    let estimate: LiveEarnings?
    let showEarnings: Bool

    var body: some View {
        TimelineView(.periodic(from: clock.startedAt, by: 1)) { tick in
            let now = tick.date
            let elapsed = max(0, now.timeIntervalSince(clock.startedAt))
            let breaks = clock.totalBreak(at: now)
            let working = clock.breakStartedAt == nil
            let progress = end.map { min(1, elapsed / max(1, $0.timeIntervalSince(clock.startedAt))) }
            let accent: Color = working ? .mint : .orange
            VStack(spacing: 22) {
                HStack {
                    Text(job.name).font(.headline).lineLimit(2)
                    Spacer()
                    Label(working ? "Working" : "On break", systemImage: working ? "waveform" : "pause.fill")
                        .font(.subheadline.bold()).foregroundStyle(accent)
                }
                ShiftDial(progress: progress, accent: accent, working: working, entered: entered) {
                    VStack(spacing: 6) {
                        if showEarnings {
                            Text("Estimated gross").font(.subheadline)
                            if let gross = estimate?.gross(for: clock, at: now) {
                                Text(gross, format: .currency(code: job.currency))
                                    .font(.system(size: 43, weight: .bold, design: .rounded)).monospacedDigit()
                                    .lineLimit(1).minimumScaleFactor(0.4)
                                    .contentTransition(.numericText())
                                    .animation(reduceMotion ? nil : .easeOut(duration: 0.28), value: gross)
                            } else { Text("—").font(.largeTitle) }
                        } else {
                            Text(Duration.seconds(max(0, (elapsed - breaks).rounded(.down))), format: .time(pattern: .hourMinuteSecond))
                                .font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.5)
                        }
                        if let progress {
                            Text("\(Int(progress * 100))% of shift").foregroundStyle(accent).font(.subheadline.bold())
                        } else {
                            Text("No end time set").font(.caption.bold()).foregroundStyle(accent)
                        }
                    }.padding(.horizontal, 23)
                }.onAppear {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { entered = true }
                }
                ShiftTimes(start: clock.startedAt, end: end, accent: accent, now: now)
                Divider().overlay(.white.opacity(0.2))
                HStack(alignment: .top) {
                    metric("Paid time", seconds: elapsed - breaks)
                    Spacer()
                    metric("Breaks", seconds: breaks)
                    if let end {
                        Spacer()
                        metric(now < end ? "Remaining" : "Past end", seconds: abs(end.timeIntervalSince(now)))
                            .foregroundStyle(accent)
                    }
                }
            }.shiftPanel()
        }
    }

    func metric(_ title: LocalizedStringKey, seconds: Double) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption)
            Text(Duration.seconds(max(0, seconds.rounded(.down))), format: .time(pattern: .hourMinuteSecond))
                .font(.subheadline.bold()).monospacedDigit()
        }.lineLimit(1).minimumScaleFactor(0.65)
    }
}

private struct ShiftDial<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    let progress: Double?
    let accent: Color
    let working: Bool
    let entered: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width
            let fraction = (entered || reduceMotion) ? progress ?? 0 : 0
            // A 252-degree sweep leaves the two endpoints above their labels.
            ZStack {
                Circle().trim(from: 0, to: 0.7)
                    .stroke(.white.opacity(0.15), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(144))
                if progress != nil {
                    Circle().trim(from: 0, to: 0.7 * fraction)
                        .stroke(AngularGradient(colors: [.cyan, accent], center: .center, startAngle: .zero, endAngle: .degrees(252)),
                                style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(144))
                    ForEach(0..<9) { index in
                        Circle().fill(.white.opacity(index == 0 || index == 8 ? 0.95 : 0.35))
                            .frame(width: index.isMultiple(of: 2) ? 5 : 3)
                            .offset(y: -size / 2)
                            .rotationEffect(.degrees(-126 + 31.5 * Double(index)))
                    }
                    ZStack {
                        if working && !reduceMotion {
                            Circle().fill(accent.opacity(0.4)).frame(width: 30, height: 30)
                                .phaseAnimator([false, true]) { halo, large in
                                    halo.scaleEffect(large ? 1.25 : 0.65).opacity(large ? 0.25 : 1)
                                } animation: { _ in .easeInOut(duration: 1.1) }
                        }
                        Circle().fill(.white).frame(width: 16, height: 16)
                            .overlay(Circle().fill(accent).frame(width: 7))
                    }.shadow(color: accent, radius: 6)
                        .offset(y: -size / 2)
                        .rotationEffect(.degrees(-126 + fraction * 252))
                }
            }.frame(width: size, height: size)
                .scaleEffect(x: direction == .rightToLeft ? -1 : 1)
                .accessibilityHidden(true)
            content().frame(width: size, height: size)
        }.aspectRatio(1 / 0.82, contentMode: .fit).frame(maxWidth: 278)
    }
}

private struct StartRecovery: Identifiable {
    let plan: Shift
    let clock: ClockSession?
    var id: UUID { plan.id }
}

private struct StartRecoveryView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let request: StartRecovery
    @State private var start: Date

    init(request: StartRecovery) {
        self.request = request
        _start = State(initialValue: request.plan.start)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Job", value: store.archive.jobs.first { $0.id == request.plan.jobID }?.name ?? "")
                    LabeledContent("Scheduled start", value: request.plan.start.formatted())
                    DatePicker("Actual start", selection: $start, in: request.plan.start...max(request.plan.start, request.clock?.startedAt ?? Date()))
                } footer: {
                    Text("Choose when you actually started. The timer and estimated earnings will include this time.")
                }
            }
            .navigationTitle("Correct clock-in").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        _ = store.recoverStart(for: request.plan, at: start, expectedClock: request.clock)
                        dismiss()
                    }
                }
            }
        }.presentationDetents([.medium, .large])
    }
}
