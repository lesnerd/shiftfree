import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit

struct ClockAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var breakStart: Date?
        var breakSeconds: Double
        // Decode older activities so refresh can replace their pay-bearing state.
        var estimatedPay: String?
        var estimatedAt: Date?
        var scheduledEnd: Date?
    }
    let start: Date
    let jobID: UUID
}
#endif

struct ShiftAlert {
    enum Kind: String { case rest, wake, leave, begin, finish, reminder }
    let shiftID: UUID
    let date: Date
    let kind: Kind

    static func upcoming(in archive: Archive, now: Date, wake: Int?, leave: Int?, begin: Bool, finish: Bool, restHours: Int = 0) -> [Self] {
        var alerts: [Self] = []
        let warnings = RestGap.warnings(archive.shifts, hours: restHours)
        let shortRest = Set(warnings.map(\.previous.id))
        let jobs = Dictionary(uniqueKeysWithValues: archive.jobs.map { ($0.id, $0) })
        for shift in archive.shifts where !shift.clocked && shift.end > now {
            var times = Set<Date>()
            func add(_ kind: Kind, _ date: Date) {
                guard date > now, times.insert(date).inserted else { return }
                alerts.append(Self(shiftID: shift.id, date: date, kind: kind))
            }
            let running = archive.clock.map { $0.jobID == shift.jobID && $0.startedAt < shift.end && shift.start <= now.addingTimeInterval(3600) } ?? false
            if !running {
                if let wake { add(.wake, shift.start.addingTimeInterval(-60 * Double(wake))) }
                if let minutes = jobs[shift.jobID]?.workplace(for: shift.workplaceID)?.travelLead ?? leave {
                    add(.leave, shift.start.addingTimeInterval(-60 * Double(minutes)))
                }
                if begin { add(.begin, shift.start) }
                if let minutes = shift.reminderMinutes { add(.reminder, shift.start.addingTimeInterval(-60 * Double(minutes))) }
            }
            if shortRest.contains(shift.id) { add(.rest, shift.end.addingTimeInterval(-1800)) }
            if finish { add(.finish, shift.end) }
        }
        return Array(alerts.sorted { $0.date < $1.date }.prefix(60))
    }
}

#if os(iOS)
import SwiftUI

/// Shared time labels for the Home dial and the Live Activity. The middle
/// value uses a system clock so it keeps advancing when the app is suspended.
struct ShiftTimes: View {
    let start: Date
    let end: Date?
    let accent: Color
    var now: Date? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(spacing: 3) {
                Text("Start").font(.caption)
                Text(start, style: .time).bold()
            }.frame(maxWidth: .infinity)
            VStack(spacing: 3) {
                if let now {
                    Text("Now").font(.caption.bold())
                    Text(now, style: .time).bold()
                } else if #available(iOS 18, *) {
                    Text("Now").font(.caption.bold())
                    Text(.currentDate, format: .dateTime.hour().minute()).bold()
                } else {
                    Text("Elapsed").font(.caption.bold())
                    Text(start, style: .timer).bold()
                }
            }
            .foregroundStyle(accent)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .background { RoundedRectangle(cornerRadius: 12).fill(accent.opacity(0.13)).padding(.vertical, -5) }
            VStack(spacing: 3) {
                Text("End").font(.caption)
                if let end {
                    Text(end, style: .time).bold()
                    if !Calendar.current.isDate(start, inSameDayAs: end) {
                        Text(end, format: .dateTime.month().day()).font(.caption2)
                    }
                } else { Text("—") }
            }.frame(maxWidth: .infinity)
        }.font(.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
    }
}
#endif
