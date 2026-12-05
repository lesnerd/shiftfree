import Foundation
public enum Exchange {
    static func csvCell(_ value: String) -> String {
        let safe = ["=", "+", "-", "@", "\t", "\r"].contains(where: { value.hasPrefix($0) }) ? "'" + value : value
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    public static func csv(archive: Archive, interval: DateInterval) -> String {
        let iso = ISO8601DateFormatter()
        var rows = ["Job,Start,End,Paid hours,Overtime hours,Gross estimate,Currency,Note"]
        for job in archive.jobs {
            let lines = Dictionary(uniqueKeysWithValues: PayEngine.calculate(job: job, shifts: archive.shifts, interval: interval).map { ($0.id, $0) })
            for shift in archive.shifts.filter({ $0.jobID == job.id && $0.end > interval.start && $0.start < interval.end }).sorted(by: { $0.start < $1.start }) {
                guard let line = lines[shift.id] else { continue }
                rows.append([job.name, iso.string(from: shift.start), iso.string(from: shift.end), String(line.regularHours + line.overtimeHours), String(line.overtimeHours), NSDecimalNumber(decimal: line.gross).stringValue, job.currency, shift.note].map(csvCell).joined(separator: ","))
            }
        }
        return rows.joined(separator: "\r\n")
    }
    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,")
    }
    static func folded(_ line: String) -> String {
        var result = "", bytes = 0
        for character in line {
            let length = String(character).utf8.count
            if bytes + length > 73 { result += "\r\n "; bytes = 1 }
            result.append(character); bytes += length
        }
        return result
    }
    public static func calendar(archive: Archive, now: Date = Date()) -> String {
        let format = DateFormatter(); format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = .gmt; format.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//ShiftFree//Schedule//EN", "CALSCALE:GREGORIAN"]
        for shift in archive.shifts.sorted(by: { $0.start < $1.start }) {
            let title = archive.jobs.first { $0.id == shift.jobID }?.name ?? "ShiftFree"
            lines += ["BEGIN:VEVENT", "UID:\(shift.id.uuidString)@shiftfree", "DTSTAMP:\(format.string(from: now))", "DTSTART:\(format.string(from: shift.start))", "DTEND:\(format.string(from: shift.end))", "SUMMARY:\(escaped(title))", "DESCRIPTION:\(escaped(shift.note))", "END:VEVENT"]
        }
        lines.append("END:VCALENDAR")
        return lines.map(folded).joined(separator: "\r\n") + "\r\n"
    }
}
public struct RosterCandidate: Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var source: String
    public var start: Date?
    public var end: Date?
    public var selected = false
}
public enum RosterParser {
    /// Deliberately accepts only unambiguous ISO dates and 24-hour times. Other lines require manual correction.
    public static func parse(_ text: String, timeZone: TimeZone) -> [RosterCandidate] {
        let pattern = #"(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2})\s*[-–]\s*(\d{2}:\d{2})"#
        let regex = try! NSRegularExpression(pattern: pattern)
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = timeZone; formatter.dateFormat = "yyyy-MM-dd HH:mm"; formatter.isLenient = false
        var cal = Calendar(identifier: .gregorian); cal.timeZone = timeZone
        return text.split(whereSeparator: \.isNewline).prefix(500).map { raw in
            let line = String(raw)
            guard let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return RosterCandidate(source: line) }
            func part(_ i: Int) -> String { String(line[Range(match.range(at: i), in: line)!]) }
            let start = formatter.date(from: "\(part(1)) \(part(2))")
            var end = formatter.date(from: "\(part(1)) \(part(3))")
            if let s = start, let e = end, e <= s { end = cal.date(byAdding: .day, value: 1, to: e) }
            return RosterCandidate(source: line, start: start, end: end)
        }
    }
}
