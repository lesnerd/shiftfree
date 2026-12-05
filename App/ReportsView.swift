import SwiftUI
import UIKit
struct ReportsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ads: Ads
    @State private var from = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var through = Date()
    @State private var share: SharedFile?
    @State private var completedShare = false
    var interval: DateInterval { DateInterval(start: Calendar.current.startOfDay(for: from), end: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: max(from, through)))!) }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("From", selection: $from, displayedComponents: .date)
                    DatePicker("Through", selection: $through, in: from..., displayedComponents: .date)
                    Text("Gross estimate • before tax").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(store.archive.jobs) { job in
                    let lines = PayEngine.calculate(job: job, shifts: store.archive.shifts, interval: interval)
                    Section(job.name) {
                        LabeledContent("Regular hours", value: lines.reduce(0) { $0 + $1.regularHours }.formatted(.number.precision(.fractionLength(2))))
                        LabeledContent("Overtime hours", value: lines.reduce(0) { $0 + $1.overtimeHours }.formatted(.number.precision(.fractionLength(2))))
                        HStack { Text("Estimated pay"); Spacer(); Text(lines.reduce(Decimal.zero) { $0 + $1.gross }, format: .currency(code: job.currency)).font(.headline) }
                    }
                }
                Section("Share report") {
                    Button("Export CSV") { export("ShiftFree-report.csv", data: Data(Exchange.csv(archive: store.archive, interval: interval).utf8)) }
                    Button("Export PDF") { export("ShiftFree-report.pdf", data: reportPDF()) }
                }
                Section { Text("Currencies stay separate. Report dates use device time; pay rules use job time.").font(.caption) }
                if ads.ready { Section { AdPlacement(); Button("Report an ad") { ads.reportAd() }.font(.caption) } }
            }.navigationTitle("Reports")
                .sheet(item: $share, onDismiss: { if completedShare { completedShare = false; ads.completedReport() } }) { file in ShareSheet(url: file.url) { completedShare = true } }
        }
    }
    func export(_ name: String, data: Data) { do { share = SharedFile(url: try store.exported(name, data: data)) } catch { store.error = error.localizedDescription } }
    func reportPDF() -> Data {
        var paragraphs = ["ShiftFree", String(localized: "Gross estimate • before tax"), "\(interval.start.formatted(date: .abbreviated, time: .omitted)) – \(through.formatted(date: .abbreviated, time: .omitted))"]
        for job in store.archive.jobs {
            let lines = PayEngine.calculate(job: job, shifts: store.archive.shifts, interval: interval)
            let hours = lines.reduce(0) { $0 + $1.regularHours + $1.overtimeHours }.formatted(.number.precision(.fractionLength(2)))
            let pay = lines.reduce(Decimal.zero) { $0 + $1.gross }.formatted(.currency(code: job.currency))
            paragraphs.append("\(job.name)\n\(String(localized: "Paid hours")): \(hours)\n\(String(localized: "Estimated pay")): \(pay)")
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
