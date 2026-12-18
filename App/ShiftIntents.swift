import AppIntents
import Foundation

private enum ScheduleLookup {
    static func read() throws -> Archive {
        do {
            return try Archive.decode(Data(contentsOf: Store.archiveURL))
        } catch CocoaError.fileReadNoSuchFile {
            return Archive()
        }
    }

    static func describe(_ shift: Shift, job: Job) -> String {
        let formatter = DateIntervalFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let range = formatter.string(from: shift.start, to: shift.end)
        return "\(job.name) · \(range)"
    }
}

struct ShiftsOnDateIntent: AppIntent {
    static var title: LocalizedStringResource = "Get shifts on date"
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Date") var date: Date

    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let archive = try ScheduleLookup.read()
        let jobs = Dictionary(uniqueKeysWithValues: archive.jobs.map { ($0.id, $0) })
        let day = Calendar.current.dateInterval(of: .day, for: date)!
        let results = archive.shifts.filter { $0.start < day.end && $0.end > day.start }
            .sorted { $0.start < $1.start }
            .compactMap { shift in
                jobs[shift.jobID].map { ScheduleLookup.describe(shift, job: $0) }
            }
        return .result(value: results)
    }
}

struct NextShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Get current or next shift"
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let archive = try ScheduleLookup.read()
        let now = Date()
        let answer: String
        if let shift = archive.shifts.filter({ $0.end > now }).min(by: { $0.start < $1.start }),
           let job = archive.jobs.first(where: { $0.id == shift.jobID }) {
            answer = ScheduleLookup.describe(shift, job: job)
        } else {
            answer = String(localized: "No current or upcoming shifts.")
        }
        return .result(value: answer, dialog: "\(answer)")
    }
}

struct ShiftShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextShiftIntent(), phrases: [
            "When is my next shift in \(.applicationName)",
            "Show my next shift in \(.applicationName)"
        ], shortTitle: "Next shift", systemImageName: "calendar.badge.clock")
    }
}
