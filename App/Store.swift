import SwiftUI
import UserNotifications
import WidgetKit
import UniformTypeIdentifiers

@MainActor final class Store: ObservableObject {
    @Published private(set) var archive = Archive()
    @Published private(set) var liveEarnings: LiveEarnings?

    func prepareLiveEarnings() async {
        liveEarnings = nil
        guard let clock = archive.clock, let job = archive.jobs.first(where: { $0.id == clock.jobID }) else { return }
        let shifts = archive.shifts
        let estimate = await Task.detached(priority: .userInitiated) {
            LiveEarnings(job: job, shifts: shifts, start: clock.startedAt)
        }.value
        guard !Task.isCancelled, archive.clock == clock else { return }
        liveEarnings = estimate
    }

    @Published var error: String?
    @Published var readOnly = false
    static let group = "group.app.shiftfree.shared"
    private let url: URL
    let shiftCalendar = ShiftCalendar()
    nonisolated static let archiveURL: URL = {
        let fm = FileManager.default
        let directoryName = ProcessInfo.processInfo.arguments.contains("-ShiftFreeUITesting") ? "UITests-\(UUID().uuidString)" : "ShiftFree"
        let directory = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(directoryName, isDirectory: true)
        return directory.appendingPathComponent("archive.json")
    }()
    init() {
        let fm = FileManager.default
        url = Self.archiveURL
        let directory = url.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            if fm.fileExists(atPath: url.path) { archive = try Archive.decode(Data(contentsOf: url)) }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ShiftFreeUITesting"),
               ProcessInfo.processInfo.arguments.contains("-LiveShiftFixture") {
                let job = Job(name: "City Hospital", currency: "USD")
                let start = Date().addingTimeInterval(-15300)
                archive.jobs = [job]
                archive.shifts = [Shift(jobID: job.id, start: start, end: start.addingTimeInterval(28800))]
                try archive.clockIn(jobID: job.id, at: start)
                archive.clock?.breakSeconds = 900
            }
            #endif
        } catch { self.error = error.localizedDescription; readOnly = true }
    }
    @discardableResult func commit(_ value: Archive, recovering: Bool = false) -> Bool {
        guard !readOnly || recovering else { error = String(localized: "Storage is unavailable. Export your backup before recovery."); return false }
        do {
            let data = try value.encoded()
            if FileManager.default.fileExists(atPath: url.path) {
                let previous = try Data(contentsOf: url)
                try previous.write(to: url.deletingLastPathComponent().appendingPathComponent("previous.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            archive = value; readOnly = false
            publishWidget()
            Task { await refreshIntegrations(); await refreshReminders() }
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func save(job: Job) -> Bool {
        var value = archive
        if let i = value.jobs.firstIndex(where: { $0.id == job.id }) { value.jobs[i] = job } else { value.jobs.append(job) }
        return commit(value)
    }
    func save(shifts: [Shift]) -> Bool {
        var value = archive
        for shift in shifts {
            if let i = value.shifts.firstIndex(where: { $0.id == shift.id }) { value.shifts[i] = shift } else { value.shifts.append(shift) }
        }
        return commit(value)
    }
    func save(template: ShiftTemplate) -> Bool {
        var value = archive
        if let index = value.templates.firstIndex(where: { $0.id == template.id }) { value.templates[index] = template }
        else { value.templates.append(template) }
        return commit(value)
    }
    func delete(_ template: ShiftTemplate) { var value = archive; value.templates.removeAll { $0.id == template.id }; commit(value) }
    func save(leave entry: LeaveEntry) -> Bool {
        var value = archive
        if let index = value.leave.firstIndex(where: { $0.id == entry.id }) { value.leave[index] = entry } else { value.leave.append(entry) }
        return commit(value)
    }
    func clockIn(jobID: UUID) -> Bool {
        var value = archive
        do { try value.clockIn(jobID: jobID, at: Date()); return commit(value) }
        catch { self.error = error.localizedDescription; return false }
    }
    func clockOut(at date: Date, replacing plan: Shift? = nil) -> Bool {
        var value = archive
        do { try value.clockOut(at: date, replacing: plan); return commit(value) }
        catch { self.error = error.localizedDescription; return false }
    }
    func startClockBreak() -> Bool {
        var value = archive
        do { try value.startClockBreak(at: Date()); return commit(value) }
        catch { self.error = error.localizedDescription; return false }
    }
    func endClockBreak() -> Bool {
        var value = archive
        do { try value.endClockBreak(at: Date()); return commit(value) }
        catch { self.error = error.localizedDescription; return false }
    }
    func discardClock() { var value = archive; value.clock = nil; commit(value) }
    func delete(shifts ids: Set<UUID>) { var value = archive; value.shifts.removeAll { ids.contains($0.id) }; commit(value) }
    func delete(_ entry: LeaveEntry) { var value = archive; value.leave.removeAll { $0.id == entry.id }; commit(value) }
    func delete(_ shift: Shift) { var value = archive; value.shifts.removeAll { $0.id == shift.id }; commit(value) }
    func save(payslip: Payslip) -> Bool {
        var value = archive
        if let index = value.payslips.firstIndex(where: { $0.id == payslip.id }) { value.payslips[index] = payslip } else { value.payslips.append(payslip) }
        return commit(value)
    }
    func delete(_ payslip: Payslip) { var value = archive; value.payslips.removeAll { $0.id == payslip.id }; commit(value) }
    func publishWidget() {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.group) else { return }
        // Minimized widget snapshot: never share rates, notes or salary data with the extension.
        var snapshot = archive.widgetSnapshot()
        snapshot.payslips = []
        do { try snapshot.encoded().write(to: groupURL.appendingPathComponent("widget.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); WidgetCenter.shared.reloadAllTimelines() }
        catch { self.error = error.localizedDescription }
    }
    private var refreshingReminders = false
    private var needsReminderRefresh = false
    func refreshReminders() async {
        if refreshingReminders { needsReminderRefresh = true; return }
        refreshingReminders = true
        repeat {
            needsReminderRefresh = false
            await scheduleReminders()
        } while needsReminderRefresh
        refreshingReminders = false
    }
    private func scheduleReminders() async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        let defaults = UserDefaults.standard
        let alerts = ShiftAlert.upcoming(in: archive, now: Date(),
            wake: defaults.object(forKey: "wakeLead") as? Int,
            leave: defaults.object(forKey: "leaveLead") as? Int,
            begin: defaults.bool(forKey: "beginAlert"), finish: defaults.bool(forKey: "finishAlert"))
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = "ShiftFree"
            switch alert.kind {
            case .wake: content.body = String(localized: "Time to wake up for your shift.")
            case .leave: content.body = String(localized: "Time to leave for work.")
            case .begin: content.body = String(localized: "Your shift is starting. Remember to clock in.")
            case .finish: content.body = String(localized: "Your scheduled shift is ending. Check your time clock.")
            case .reminder: content.body = String(localized: "Your shift starts soon.")
            }
            content.sound = .default
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: alert.date)
            components.calendar = calendar
            components.timeZone = .gmt
            let request = UNNotificationRequest(identifier: alert.shiftID.uuidString + alert.kind.rawValue, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
            do { try await center.add(request) } catch { self.error = error.localizedDescription }
        }
    }
    func enableReminders() async -> Bool {
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            if !allowed { error = String(localized: "Enable notifications in iOS Settings to receive reminders.") }
            return allowed
        } catch { self.error = error.localizedDescription; return false }
    }
    func backupData() throws -> Data {
        if readOnly, FileManager.default.fileExists(atPath: url.path) { return try Data(contentsOf: url) }
        return try archive.encoded()
    }
    func exported(_ name: String, data: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return file
    }
}
struct SharedFile: Identifiable { let id = UUID(); let url: URL }
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    var completion: (() -> Void)? = nil
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            if completed, error == nil { completion?() }
        }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
