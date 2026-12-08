import SwiftUI
import UIKit
struct ReportsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ads: Ads
    @State private var from = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var through = Date()
    @State private var share: SharedFile?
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
            List {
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
                ForEach(store.archive.jobs) { job in
                    let lines = PayEngine.calculate(job: job, shifts: store.archive.shifts, interval: interval)
                    Section(job.name) {
                        LabeledContent("Regular hours", value: lines.reduce(0) { $0 + $1.regularHours }.formatted(.number.precision(.fractionLength(2))))
                        LabeledContent("Overtime hours", value: lines.reduce(0) { $0 + $1.overtimeHours }.formatted(.number.precision(.fractionLength(2))))
                        LabeledContent("Double-time hours", value: lines.reduce(0) { $0 + $1.doubleTimeHours }.formatted(.number.precision(.fractionLength(2))))
                        let adjustments = lines.reduce(Decimal.zero) { $0 + $1.adjustment }
                        let gross = lines.reduce(Decimal.zero) { $0 + $1.gross }
                        if adjustments != 0 { LabeledContent("Tips and adjustments", value: adjustments.formatted(.currency(code: job.currency))) }
                        HStack { Text("Estimated pay"); Spacer(); Text(gross, format: .currency(code: job.currency)).font(.headline) }
                        if job.rules.taxPercent > 0 { LabeledContent("Estimated after tax", value: afterTax(gross, job: job).formatted(.currency(code: job.currency))) }
                        LabeledContent("Vacation days used", value: store.archive.leaveUsed(jobID: job.id, year: LocalDay(through).year).formatted(.number.precision(.fractionLength(2))))
                        LabeledContent("Vacation days remaining", value: (job.annualLeaveDays - store.archive.leaveUsed(jobID: job.id, year: LocalDay(through).year)).formatted(.number.precision(.fractionLength(2))))
                        if let next = job.payday?.next(onOrAfter: LocalDay(Date())) {
                            LabeledContent("Next payday", value: displayDate(next))
                        }
                    }
                }
                Section { NavigationLink("Country tax planner") { TaxPlannerView() } }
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
                .sheet(item: $share, onDismiss: { if completedShare { completedShare = false; ads.completedReport() } }) { file in ShareSheet(url: file.url) { completedShare = true } }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if ads.ready { AdPlacement().padding(.horizontal, 8).background(.regularMaterial) }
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
    func afterTax(_ gross: Decimal, job: Job) -> Decimal { gross * (100 - job.rules.taxPercent) / 100 }
    func export(_ name: String, data: Data) { do { share = SharedFile(url: try store.exported(name, data: data)) } catch { store.error = error.localizedDescription } }
    func displayDate(_ day: LocalDay) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))?.formatted(date: .abbreviated, time: .omitted) ?? ""
    }
    func reportPDF() -> Data {
        var paragraphs = ["ShiftFree", String(localized: "Gross estimate • before tax"), "\(interval.start.formatted(date: .abbreviated, time: .omitted)) – \(through.formatted(date: .abbreviated, time: .omitted))"]
        for job in store.archive.jobs {
            let lines = PayEngine.calculate(job: job, shifts: store.archive.shifts, interval: interval)
            let hours = lines.reduce(0) { $0 + $1.regularHours + $1.overtimeHours + $1.doubleTimeHours }.formatted(.number.precision(.fractionLength(2)))
            let gross = lines.reduce(Decimal.zero) { $0 + $1.gross }
            let adjustments = lines.reduce(Decimal.zero) { $0 + $1.adjustment }
            let used = store.archive.leaveUsed(jobID: job.id, year: LocalDay(through).year)
            var text = "\(job.name)\n\(String(localized: "Paid hours")): \(hours)"
            if adjustments != 0 { text += "\n\(String(localized: "Tips and adjustments")): \(adjustments.formatted(.currency(code: job.currency)))" }
            text += "\n\(String(localized: "Estimated pay")): \(gross.formatted(.currency(code: job.currency)))"
            if job.rules.taxPercent > 0 { text += "\n\(String(localized: "Estimated after tax")): \(afterTax(gross, job: job).formatted(.currency(code: job.currency)))" }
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
