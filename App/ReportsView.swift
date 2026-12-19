import SwiftUI
import UIKit
import Charts
struct ReportsView: View {
    private enum Destination: Hashable { case earnings, payslips, tax }
    @EnvironmentObject var store: Store
    @EnvironmentObject var ads: Ads
    @State private var from = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var through = Date()
    @State private var share: SharedFile?
    @State private var shareID: UUID?
    @State private var completedShare = false
    @State private var periodJobID: UUID?
    var interval: DateInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = periodJobID.flatMap { id in store.archive.jobs.first(where: { $0.id == id }) }.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current
        let first = LocalDay(from)
        let last = LocalDay(max(from, through))
        let start = calendar.date(from: DateComponents(year: first.year, month: first.month, day: first.day))!
        let lastStart = calendar.date(from: DateComponents(year: last.year, month: last.month, day: last.day))!
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: lastStart)!)
    }
    var body: some View {
        NavigationStack {
            AdaptiveList {
                NavigationLink(value: Destination.earnings) { Label("Earnings dashboard", systemImage: "chart.bar.fill") }
                Section {
                    Menu("Quick range") {
                        Button("This week") { apply(Calendar.current.dateInterval(of: .weekOfYear, for: Date())) }
                        Button("This month") { apply(Calendar.current.dateInterval(of: .month, for: Date())) }
                        Button("Last month") {
                            let previous = Calendar.current.date(byAdding: .month, value: -1, to: Date())
                            apply(previous.flatMap { Calendar.current.dateInterval(of: .month, for: $0) })
                        }
                        Button("This year") { apply(Calendar.current.dateInterval(of: .year, for: Date())) }
                        Menu("Current payday cycle") {
                            ForEach(store.archive.jobs.filter { $0.payday != nil }) { job in
                                Button(job.name) { applyPayPeriod(for: job) }
                            }
                        }.disabled(!store.archive.jobs.contains { $0.payday != nil })
                    }
                    DatePicker("From", selection: $from, displayedComponents: .date)
                    DatePicker("Through", selection: $through, in: from..., displayedComponents: .date)
                    if let id = periodJobID, let job = store.archive.jobs.first(where: { $0.id == id }) {
                        LabeledContent("Pay period time zone", value: job.timeZone).font(.caption)
                        Text("Payday-to-payday dates may differ from your employer's payroll period.").font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Gross estimate • before tax").font(.caption).foregroundStyle(.secondary)
                }
                Section { NavigationLink("Payslips", value: Destination.payslips) }
            } detail: {
                ForEach(store.archive.jobs) { job in
                    let summary = Earnings.summary(job: job, archive: store.archive, interval: interval)
                    Section(job.name) {
                        LabeledContent("Regular hours", value: summary.regularHours.formatted(.number.precision(.fractionLength(2))))
                        LabeledContent("Overtime hours", value: summary.overtimeHours.formatted(.number.precision(.fractionLength(2))))
                        LabeledContent("Double-time hours", value: summary.doubleTimeHours.formatted(.number.precision(.fractionLength(2))))
                        if summary.adjustments != 0 { LabeledContent("Tips and adjustments", value: summary.adjustments.formatted(.currency(code: job.currency))) }
                        if summary.leaveHours != 0 || summary.leaveGross != 0 { LabeledContent("Paid leave", value: summary.leaveGross.formatted(.currency(code: job.currency))) }
                        HStack { Text("Estimated pay"); Spacer(); Text(summary.gross, format: .currency(code: job.currency)).font(.headline) }
                        if summary.net.preTax + summary.net.postTax != 0 { LabeledContent("Deductions", value: (summary.net.preTax + summary.net.postTax).formatted(.currency(code: job.currency))) }
                        if job.rules.taxPercent > 0 || !job.rules.deductions.isEmpty { LabeledContent("Estimated after tax", value: summary.net.net.formatted(.currency(code: job.currency))) }
                        LabeledContent("Vacation days used", value: store.archive.leaveUsed(jobID: job.id, year: LocalDay(through).year).formatted(.number.precision(.fractionLength(2))))
                        LabeledContent("Vacation days remaining", value: (job.annualLeaveDays - store.archive.leaveUsed(jobID: job.id, year: LocalDay(through).year)).formatted(.number.precision(.fractionLength(2))))
                        if let next = job.payday?.next(onOrAfter: LocalDay(Date())) {
                            LabeledContent("Next payday", value: displayDate(next))
                        }
                        if let progress = Earnings.goalProgress(job: job, archive: store.archive) { goalRow(progress, currency: job.currency) }
                    }
                }
                Section { NavigationLink("Country tax planner", value: Destination.tax) }
                Section("Share report") {
                    Button("Export CSV") { export("ShiftFree-report.csv", data: Data(Exchange.csv(archive: store.archive, interval: interval).utf8)) }
                    Button("Export PDF") { export("ShiftFree-report.pdf", data: reportPDF()) }
                    Button("Export monthly schedule PDF") {
                        export("ShiftFree-month-schedule.pdf", data: MonthlySchedulePDF.render(archive: store.archive, month: from))
                    }
                    Text("Monthly schedule uses the month of the From date.").font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    if periodJobID == nil { Text("Currencies stay separate. Report dates use device time; pay rules use job time.").font(.caption) }
                    else { Text("Currencies stay separate. Pay rules use each job's time zone.").font(.caption) }
                }
                if ads.ready { Section { Button("Report an ad") { ads.reportAd() }.font(.caption) } }
            }.navigationTitle("Reports")
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .earnings: EarningsDashboard()
                    case .payslips: PayslipsView()
                    case .tax: TaxPlannerView()
                    }
                }
                .onAppear { ads.reportsChanged(visible: true) }
                .onDisappear { ads.reportsChanged(visible: false) }
                .sheet(item: $share, onDismiss: {
                    shareID = nil
                    ads.endedReportShare(completed: completedShare)
                    completedShare = false
                }) { file in
                    ShareSheet(url: file.url) {
                        if shareID == file.id { completedShare = true }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if ads.showBanner { AdPlacement().padding(.horizontal, 8).background(.regularMaterial) }
                }
        }
    }
    func apply(_ range: DateInterval?) {
        guard let range else { return }
        periodJobID = nil
        from = range.start
        through = range.end.addingTimeInterval(-1)
    }
    func applyPayPeriod(for job: Job) {
        guard let zone = TimeZone(identifier: job.timeZone), let payday = job.payday else { return }
        var jobCalendar = Calendar(identifier: .gregorian); jobCalendar.timeZone = zone
        var deviceCalendar = Calendar(identifier: .gregorian); deviceCalendar.timeZone = .current
        guard let period = payday.period(containing: LocalDay(Date(), calendar: jobCalendar)),
              let first = deviceCalendar.date(from: DateComponents(year: period.start.year, month: period.start.month, day: period.start.day)),
              let end = deviceCalendar.date(from: DateComponents(year: period.endExclusive.year, month: period.endExclusive.month, day: period.endExclusive.day)) else { return }
        periodJobID = job.id
        from = first
        through = deviceCalendar.date(byAdding: .day, value: -1, to: end) ?? first
    }
    @ViewBuilder func goalRow(_ progress: GoalProgress, currency: String) -> some View {
        Text("This month's goal")
        ProgressView(value: progress.target > 0 ? min(1, max(0, NSDecimalNumber(decimal: progress.earned / progress.target).doubleValue)) : 0)
        LabeledContent(progress.basis == .net ? "Estimated net" : "Estimated pay", value: progress.earned.formatted(.currency(code: currency)) + " / " + progress.target.formatted(.currency(code: currency)))
        if !progress.hasHistory {
            Text("No shift history yet, so the number of shifts needed cannot be estimated.").font(.caption).foregroundStyle(.secondary)
        } else if let needed = progress.shiftsNeeded {
            LabeledContent("Shifts needed", value: needed.formatted())
            Text("This estimate ignores overtime on extra shifts.").font(.caption).foregroundStyle(.secondary)
        }
    }
    func export(_ name: String, data: Data) {
        do {
            let file = SharedFile(url: try store.exported(name, data: data))
            completedShare = false
            shareID = file.id
            ads.beganReportShare()
            share = file
        } catch { store.error = error.localizedDescription }
    }
    func displayDate(_ day: LocalDay) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))?.formatted(date: .abbreviated, time: .omitted) ?? ""
    }
    func reportPDF() -> Data {
        var paragraphs = ["ShiftFree", String(localized: "Gross estimate • before tax"), "\(interval.start.formatted(date: .abbreviated, time: .omitted)) – \(through.formatted(date: .abbreviated, time: .omitted))"]
        for job in store.archive.jobs {
            let summary = Earnings.summary(job: job, archive: store.archive, interval: interval)
            let hours = (summary.regularHours + summary.overtimeHours + summary.doubleTimeHours).formatted(.number.precision(.fractionLength(2)))
            let used = store.archive.leaveUsed(jobID: job.id, year: LocalDay(through).year)
            var text = "\(job.name)\n\(String(localized: "Paid hours")): \(hours)"
            if summary.adjustments != 0 { text += "\n\(String(localized: "Tips and adjustments")): \(summary.adjustments.formatted(.currency(code: job.currency)))" }
            if summary.leaveHours != 0 || summary.leaveGross != 0 { text += "\n\(String(localized: "Paid leave")): \(summary.leaveGross.formatted(.currency(code: job.currency)))" }
            text += "\n\(String(localized: "Estimated pay")): \(summary.gross.formatted(.currency(code: job.currency)))"
            if summary.net.preTax + summary.net.postTax != 0 { text += "\n\(String(localized: "Deductions")): \((summary.net.preTax + summary.net.postTax).formatted(.currency(code: job.currency)))" }
            if job.rules.taxPercent > 0 || !job.rules.deductions.isEmpty { text += "\n\(String(localized: "Estimated after tax")): \(summary.net.net.formatted(.currency(code: job.currency)))" }
            if let progress = Earnings.goalProgress(job: job, archive: store.archive) {
                text += "\n\(String(localized: "This month's goal")): \(progress.earned.formatted(.currency(code: job.currency))) / \(progress.target.formatted(.currency(code: job.currency)))"
                if let needed = progress.shiftsNeeded { text += "\n\(String(localized: "Shifts needed")): \(needed.formatted())" }
            }
            text += "\n\(String(localized: "Vacation days used")): \(used.formatted(.number.precision(.fractionLength(2))))\n\(String(localized: "Vacation days remaining")): \((job.annualLeaveDays - used).formatted(.number.precision(.fractionLength(2))))"
            paragraphs.append(text)
        }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
        return renderer.pdfData { context in
            context.beginPage(); var y: CGFloat = 36
            let paragraphStyle = NSMutableParagraphStyle(); paragraphStyle.baseWritingDirection = .natural
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 15), .paragraphStyle: paragraphStyle]
            for paragraph in paragraphs {
                let height = (paragraph as NSString).boundingRect(with: CGSize(width: 523, height: CGFloat.greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: attributes, context: nil).height + 20
                if y + height > 806 { context.beginPage(); y = 36 }
                (paragraph as NSString).draw(in: CGRect(x: 36, y: y, width: 523, height: height), withAttributes: attributes)
                y += height
            }
        }
    }
}


private struct MonthEstimate: Identifiable, Sendable {
    let id: Date
    let summary: EarningsSummary

    static func history(job: Job, archive: Archive, now: Date) async -> [Self] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: job.timeZone) ?? .gmt
        guard let current = calendar.dateInterval(of: .month, for: now) else { return [] }
        var result: [Self] = []
        for offset in -5...0 {
            guard !Task.isCancelled,
                  let start = calendar.date(byAdding: .month, value: offset, to: current.start),
                  let month = calendar.dateInterval(of: .month, for: start) else { return [] }
            let summary = Earnings.summary(job: job, archive: archive, interval: month)
            result.append(Self(id: start, summary: summary))
        }
        return result
    }
}

private struct EarningsDashboard: View {
    @EnvironmentObject var store: Store
    @State private var selection: UUID?
    @State private var months: [MonthEstimate] = []
    @State private var net = false

    var body: some View {
        Group {
            if let job = store.archive.jobs.first(where: { $0.id == selection }) ?? store.archive.jobs.first {
                AdaptiveList {
                    Picker("Job", selection: Binding(get: { job.id }, set: { selection = $0 })) {
                        ForEach(store.archive.jobs) { Text($0.name).tag($0.id) }
                    }
                    if let latest = months.last {
                        Section("This month") {
                            Text(latest.summary.gross, format: .currency(code: job.currency))
                                .font(.largeTitle.bold()).minimumScaleFactor(0.6).lineLimit(1)
                            Text("Estimated gross including scheduled shifts and paid leave").font(.caption).foregroundStyle(.secondary)
                            LabeledContent("Estimated net", value: latest.summary.net.net.formatted(.currency(code: job.currency)))
                            if let previous = months.dropLast().last {
                                LabeledContent("Gross change from last month", value: (latest.summary.gross - previous.summary.gross).formatted(.currency(code: job.currency).sign(strategy: .always())))
                            }
                            LabeledContent("Regular hours", value: latest.summary.regularHours.formatted(.number.precision(.fractionLength(2))))
                            LabeledContent("Overtime including double time", value: (latest.summary.overtimeHours + latest.summary.doubleTimeHours).formatted(.number.precision(.fractionLength(2))))
                        }
                    } else { ProgressView() }
                } detail: {
                    if !months.isEmpty { trend(for: job) }
                }
            } else { ContentUnavailableView("Add a job first", systemImage: "briefcase") }
        }
        .navigationTitle("Earnings dashboard")
        .task(id: DashboardInput(job: selection, archive: store.archive)) {
            months = []
            let archive = store.archive
            guard let job = archive.jobs.first(where: { $0.id == selection }) ?? archive.jobs.first else { return }
            let history = await MonthEstimate.history(job: job, archive: archive, now: Date())
            if !Task.isCancelled { months = history }
        }
    }

    private struct DashboardInput: Equatable {
        let job: UUID?
        let archive: Archive
    }

    private func trend(for job: Job) -> some View {
        Section("Six-month trend") {
            Picker("Estimate", selection: $net) {
                Text("Gross").tag(false)
                Text("Net").tag(true)
            }.pickerStyle(.segmented)
            Chart(months) { month in
                BarMark(x: .value("Month", month.id, unit: .month),
                        y: .value(job.currency, NSDecimalNumber(decimal: amount(month)).doubleValue))
                    .foregroundStyle(job.color.tint.gradient).cornerRadius(4)
            }.chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated))
            } }.frame(height: 190)
            ForEach(months.reversed()) { month in
                LabeledContent { Text(amount(month), format: .currency(code: job.currency)) }
                    label: { Text(month.id, format: .dateTime.month(.wide).year()) }
            }
        }.environment(\.timeZone, TimeZone(identifier: job.timeZone) ?? .gmt)
    }

    func amount(_ month: MonthEstimate) -> Decimal {
        net ? month.summary.net.net : month.summary.gross
    }
}
