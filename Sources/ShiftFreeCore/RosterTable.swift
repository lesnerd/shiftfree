import Foundation
import CoreGraphics

/// Coordinates use Vision's normalized, bottom-left origin.
struct RosterWord: Sendable {
    let text: String
    let box: CGRect
}

enum RosterTable {
    private static let timePattern = try! NSRegularExpression(
        pattern: #"(?i)(?<![\d:])(?:(\d{1,2})[.:](\d{2})\s*([ap]m)?|(\d{1,2})\s*([ap]m))(?![\d:])"#)

    private struct Row {
        var text = ""
        init(_ words: [RosterWord]) {
            for word in words.sorted(by: { $0.box.midX < $1.box.midX }) {
                if !text.isEmpty { text += " " }
                text += word.text
            }
        }
    }

    private static func date(_ token: String, reference: LocalDay, monthFirst: Bool) -> String? {
        let clean = token.trimmingCharacters(in: CharacterSet(charactersIn: ",()[]"))
        let parts = clean.components(separatedBy: CharacterSet(charactersIn: "/-"))
        let values = parts.compactMap(Int.init)
        guard values.count == parts.count, values.allSatisfy({ (1...2200).contains($0) }) else { return nil }
        let day: LocalDay
        switch values.count {
        case 3 where parts[0].count == 4:
            day = LocalDay(year: values[0], month: values[1], day: values[2])
        case 2, 3:
            let year = values.count == 3 ? values[2] : reference.year
            day = LocalDay(year: year < 100 ? 2000 + year : year, month: values[monthFirst ? 0 : 1], day: values[monthFirst ? 1 : 0])
        case 1:
            day = LocalDay(year: reference.year, month: reference.month, day: values[0])
        default: return nil
        }
        guard day.date != nil else { return nil }
        return String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }

    private static func time(_ match: NSTextCheckingResult, in text: NSString) -> String? {
        func part(_ index: Int) -> String {
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : text.substring(with: range)
        }
        guard var hour = Int(part(1) + part(4)), let minute = Int("0" + part(2)), minute < 60 else { return nil }
        let meridiem = (part(3) + part(5)).lowercased()
        if !meridiem.isEmpty {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (meridiem == "pm" ? 12 : 0)
        }
        guard hour < 24 else { return nil }
        return String(format: "%02d:%02d", hour, minute)
    }

    static func lines(_ words: [RosterWord], reference: LocalDay, monthFirst: Bool) -> [String] {
        var groups: [[RosterWord]] = []
        for word in words.prefix(5000).sorted(by: { $0.box.midY > $1.box.midY }) {
            if let last = groups.last?.first,
               abs(last.box.midY - word.box.midY) < 0.6 * max(last.box.height, word.box.height) {
                groups[groups.count - 1].append(word)
            } else { groups.append([word]) }
        }
        var columns: [(x: CGFloat, date: String)] = []
        var output: [String] = []
        for group in groups {
            let row = Row(group)
            let raw = row.text as NSString
            let matches = timePattern.matches(in: row.text, range: NSRange(location: 0, length: raw.length))
            let dates = group.compactMap { word -> (x: CGFloat, date: String)? in
                guard let value = date(word.text, reference: reference, monthFirst: monthFirst) else { return nil }
                return (word.box.midX, value)
            }
            if matches.isEmpty && dates.count >= 2 {
                columns = dates.sorted { $0.x < $1.x }
                continue
            }
            if columns.count >= 2 && dates.isEmpty {
                let margin = (columns[1].x - columns[0].x) / 2
                let names = group.filter { $0.box.midX < columns[0].x - margin }
                let label = Row(names).text
                let cells = Dictionary(grouping: group.filter { $0.box.midX >= columns[0].x - margin }) { word in
                    columns.indices.min { abs(columns[$0].x - word.box.midX) < abs(columns[$1].x - word.box.midX) }!
                }
                for index in cells.keys.sorted() {
                    let cell = Row(cells[index] ?? []).text
                    if ["off", "o", "-", "–", "—"].contains(cell.lowercased()) { continue }
                    output += ranges(cell, label: label, date: columns[index].date)
                }
            } else if let day = dates.first?.date, let first = matches.first {
                let label = raw.substring(to: first.range.location).trimmingCharacters(in: .whitespaces)
                output += ranges(row.text, label: label.contains(day) ? "" : label, date: day)
            } else {
                output.append(row.text)
            }
        }
        return Array(output.prefix(500))
    }

    private static func ranges(_ text: String, label: String, date: String) -> [String] {
        let raw = text as NSString
        let matches = timePattern.matches(in: text, range: NSRange(location: 0, length: raw.length))
        let prefix = (label.isEmpty ? "" : label + " · ") + date + " "
        guard !matches.isEmpty, matches.count.isMultiple(of: 2) else { return [prefix + text] }
        return stride(from: 0, to: matches.count, by: 2).map { index in
            guard let start = time(matches[index], in: raw), let end = time(matches[index + 1], in: raw) else {
                return prefix + text
            }
            return prefix + start + "-" + end
        }
    }
}
