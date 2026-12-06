import Foundation
import UIKit

enum MonthlySchedulePDF {
    static func render(archive: Archive, month: Date, locale: Locale = .current, calendar: Calendar = .current) -> Data {
        var calendar = calendar
        calendar.locale = locale
        guard let range = calendar.dateInterval(of: .month, for: month),
              let daysInMonth = calendar.range(of: .day, in: .month, for: range.start) else { return Data() }
        let shifts = archive.shifts.filter { $0.start < range.end && $0.end > range.start }.sorted { $0.start < $1.start }
        let jobs = Dictionary(uniqueKeysWithValues: archive.jobs.map { ($0.id, $0.name) })
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 26
        let width = page.width - 2 * margin
        let column = width / 7
        let offset = (calendar.component(.weekday, from: range.start) - calendar.firstWeekday + 7) % 7
        let rows = (offset + daysInMonth.count + 6) / 7
        let rightToLeft = locale.identifier.hasPrefix("ar") || locale.identifier.hasPrefix("he")
        let rowHeight = min(CGFloat(105), CGFloat(690) / CGFloat(rows))
        let time = DateFormatter(); time.locale = locale; time.calendar = calendar; time.timeZone = calendar.timeZone; time.timeStyle = .short
        let dayDate = DateFormatter(); dayDate.locale = locale; dayDate.calendar = calendar; dayDate.timeZone = calendar.timeZone; dayDate.dateStyle = .medium
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { context in
            context.beginPage()
            draw(month.formatted(.dateTime.month(.wide).year().locale(locale)), in: CGRect(x: margin, y: 28, width: width, height: 35), size: 23, bold: true)
            draw(String(localized: "Monthly schedule"), in: CGRect(x: margin, y: 67, width: width, height: 22), size: 12)
            let top: CGFloat = 112
            for index in 0..<7 {
                let symbol = calendar.shortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7]
                let columnIndex = rightToLeft ? 6 - index : index
                draw(symbol, in: CGRect(x: margin + CGFloat(columnIndex) * column + 3, y: 92, width: column - 6, height: 18), size: 10, bold: true)
            }
            for index in 0..<(rows * 7) {
                let columnIndex = rightToLeft ? 6 - index % 7 : index % 7
                let rect = CGRect(x: margin + CGFloat(columnIndex) * column, y: top + CGFloat(index / 7) * rowHeight, width: column, height: rowHeight)
                UIColor.lightGray.setStroke()
                UIBezierPath(rect: rect).stroke()
                let number = index - offset + 1
                guard daysInMonth.contains(number), let date = calendar.date(byAdding: .day, value: number - 1, to: range.start) else { continue }
                draw(number.formatted(.number.locale(locale)), in: rect.insetBy(dx: 4, dy: 3), size: 11, bold: true)
                let endOfDay = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400)
                let entries = shifts.filter { $0.start < endOfDay && $0.end > date }
                for (position, shift) in entries.prefix(3).enumerated() {
                    let label = "\(time.string(from: shift.start))–\(time.string(from: shift.end)) \(jobs[shift.jobID] ?? "ShiftFree")"
                    draw(label, in: CGRect(x: rect.minX + 4, y: rect.minY + 23 + CGFloat(position) * 22, width: column - 8, height: 21), size: 8)
                }
                if entries.count > 3 { draw("+\(entries.count - 3)", in: CGRect(x: rect.minX + 4, y: rect.maxY - 16, width: column - 8, height: 14), size: 8) }
            }
            draw(String(localized: "All shift details follow on the next pages."), in: CGRect(x: margin, y: top + CGFloat(rows) * rowHeight + 14, width: width, height: 22), size: 10)

            guard !shifts.isEmpty else { return }
            context.beginPage()
            var y: CGFloat = 30
            draw(String(localized: "Shift details"), in: CGRect(x: margin, y: y, width: width, height: 30), size: 20, bold: true)
            y += 42
            func ensureSpace(_ height: CGFloat) {
                if y + height > page.height - margin { context.beginPage(); y = 30 }
            }
            for shift in shifts {
                ensureSpace(64)
                let heading = "\(dayDate.string(from: shift.start))  •  \(jobs[shift.jobID] ?? "ShiftFree")  •  \(time.string(from: shift.start))–\(time.string(from: shift.end))"
                draw(heading, in: CGRect(x: margin, y: y, width: width, height: 34), size: 12, bold: true)
                y += 35
                let detail = "\(String(localized: "Paid hours")): \(shift.paidHours.formatted(.number.precision(.fractionLength(2)).locale(locale)))  •  \(String(localized: "Unpaid break (minutes)")): \(shift.unpaidBreakMinutes.formatted(.number.locale(locale)))"
                draw(detail, in: CGRect(x: margin, y: y, width: width, height: 22), size: 10)
                y += 25
                if !shift.note.isEmpty {
                    let characters = Array(shift.note)
                    for start in stride(from: 0, to: characters.count, by: 110) {
                        let text = String(characters[start..<min(start + 110, characters.count)])
                        let height = textHeight(text, width: width - 12, size: 10) + 4
                        ensureSpace(height)
                        draw(text, in: CGRect(x: margin + 12, y: y, width: width - 12, height: height), size: 10)
                        y += height
                    }
                }
                y += 10
            }
        }
    }
    private static func attributes(size: CGFloat, bold: Bool = false) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle(); paragraph.baseWritingDirection = .natural; paragraph.lineBreakMode = .byWordWrapping
        return [.font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.black, .paragraphStyle: paragraph]
    }
    private static func draw(_ text: String, in rect: CGRect, size: CGFloat, bold: Bool = false) {
        (text as NSString).draw(in: rect, withAttributes: attributes(size: size, bold: bold))
    }
    private static func textHeight(_ text: String, width: CGFloat, size: CGFloat) -> CGFloat {
        (text as NSString).boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes(size: size), context: nil).height.rounded(.up)
    }
}
