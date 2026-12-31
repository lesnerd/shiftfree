import SwiftUI
import EventKit
import ActivityKit

@MainActor
final class ShiftCalendar {
    private let events = EKEventStore()
    private let defaults = UserDefaults.standard

    func authorize() async throws -> Bool {
        try await events.requestFullAccessToEvents()
    }

    func sync(_ archive: Archive) throws {
        guard defaults.bool(forKey: "calendarEnabled") else { return }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw IntegrationError.permission
        }
        let calendar: EKCalendar
        if let identifier = defaults.string(forKey: "shiftCalendarID") {
            guard let saved = events.calendar(withIdentifier: identifier) else {
                defaults.removeObject(forKey: "shiftCalendarID")
                defaults.set(false, forKey: "calendarEnabled")
                throw IntegrationError.calendar
            }
            guard saved.allowsContentModifications else {
                throw IntegrationError.calendar
            }
            calendar = saved
        } else {
            guard let source = events.defaultCalendarForNewEvents?.source else { throw IntegrationError.calendar }
            calendar = EKCalendar(for: .event, eventStore: events)
            calendar.title = "ShiftFree"
            calendar.source = source
            try events.saveCalendar(calendar, commit: true)
            defaults.set(calendar.calendarIdentifier, forKey: "shiftCalendarID")
        }

        let today = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .year, value: 1, to: today)!
        let predicate = events.predicateForEvents(withStart: today, end: end, calendars: [calendar])
        let prefix = "shiftfree://schedule/"
        var existing: [String: EKEvent] = [:]
        for event in events.events(matching: predicate) {
            guard let key = event.url?.absoluteString, key.hasPrefix(prefix),
                  UUID(uuidString: String(key.dropFirst(prefix.count))) != nil, !event.hasRecurrenceRules else { continue }
            existing[key] = event
        }
        let names = Dictionary(uniqueKeysWithValues: archive.jobs.map { ($0.id, $0.name) })
        do {
            for shift in archive.shifts {
                let start = shift.scheduled?.start ?? shift.start
                let finish = shift.scheduled?.end ?? shift.end
                guard start < end, finish > today, !shift.clocked || shift.scheduled != nil else { continue }
                let key = prefix + shift.id.uuidString
                let event = existing.removeValue(forKey: key) ?? EKEvent(eventStore: events)
                let name = names[shift.jobID] ?? "ShiftFree"
                if event.title == name && event.startDate == start && event.endDate == finish { continue }
                event.calendar = calendar
                event.url = URL(string: key)
                event.title = name
                event.startDate = start
                event.endDate = finish
                try events.save(event, span: .thisEvent, commit: false)
            }
            for event in existing.values { try events.remove(event, span: .thisEvent, commit: false) }
            try events.commit()
        } catch {
            events.reset()
            throw error
        }
    }

    enum IntegrationError: LocalizedError {
        case permission, calendar
        var errorDescription: String? {
            switch self {
            case .permission: return String(localized: "Allow full calendar access in iOS Settings to sync shifts.")
            case .calendar: return String(localized: "Calendar unavailable. Check your default calendar account and the ShiftFree calendar.")
            }
        }
    }
}

extension Store {
    func refreshIntegrations() async {
        guard !readOnly else { return }
        if !ProcessInfo.processInfo.arguments.contains("-ShiftFreeUITesting") {
            do { try shiftCalendar.sync(archive) } catch { self.error = error.localizedDescription }
        }
        await refreshActivity()
    }

    func refreshActivity() async {
        guard !readOnly else { return }
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-ShiftFreeUITesting") && !args.contains("-LiveShiftFixture") { return }
        let clock = archive.clock
        for activity in Activity<ClockAttributes>.activities {
            if let clock, activity.attributes.start == clock.startedAt, activity.attributes.jobID == clock.jobID { continue }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard let clock, archive.clock == clock, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // A persistent Live Activity has no app-controlled unlock gate. Never send pay.
        var state = ClockAttributes.ContentState(breakStart: clock.breakStartedAt, breakSeconds: clock.breakSeconds)
        state.scheduledEnd = archive.livePlan(for: clock)?.end ?? clock.expectedEnd
        let content = ActivityContent(state: state, staleDate: nil)
        if let current = Activity<ClockAttributes>.activities.first(where: { $0.attributes.start == clock.startedAt && $0.attributes.jobID == clock.jobID }) {
            if current.content.state != state { await current.update(content) }
        } else if UIApplication.shared.applicationState == .active {
            do {
                _ = try Activity.request(attributes: ClockAttributes(start: clock.startedAt, jobID: clock.jobID), content: content)
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct IntegrationSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage("calendarEnabled") private var calendarEnabled = false
    @AppStorage("wakeLead") private var wake: Int?
    @AppStorage("leaveLead") private var leave: Int?
    @AppStorage("restHours") private var restHours = 0
    @AppStorage("beginAlert") private var begin = false
    @AppStorage("finishAlert") private var finish = false

    var body: some View {
        Section("Apple Calendar") {
            Toggle("Sync scheduled shifts", isOn: Binding(get: { calendarEnabled }, set: { enabled in
                if !enabled { calendarEnabled = false; return }
                Task {
                    do {
                        guard try await store.shiftCalendar.authorize() else { throw ShiftCalendar.IntegrationError.permission }
                        guard !store.readOnly else { return }
                        calendarEnabled = true
                        try store.shiftCalendar.sync(store.archive)
                    } catch { calendarEnabled = false; store.error = error.localizedDescription }
                }
            })).disabled(store.readOnly)
            Text("One-way sync for the next year. Job names and scheduled times go to a ShiftFree calendar in your default account. Changes here replace calendar edits. Turning sync off leaves existing events.").font(.caption)
        }
        Section("Smart shift alerts") {
            Picker("Minimum rest", selection: $restHours) {
                Text("Off").tag(0)
                ForEach(1...24, id: \.self) { Text("\($0) h").tag($0) }
            }.onChange(of: restHours) { _, hours in
                Task {
                    if hours > 0 { _ = await store.enableReminders() }
                    await store.refreshReminders()
                }
            }
            Text("Flags short breaks between shifts across all jobs in Schedule. With notifications enabled, alerts arrive 30 minutes before the earlier shift ends.").font(.caption)
            lead("Wake up", $wake)
            lead("Leave for work", $leave)
            Toggle("Clock-in reminder", isOn: authorized($begin, off: false))
            Toggle("Clock-out reminder", isOn: authorized($finish, off: false))
            Text("Applies to all scheduled shifts. These are notifications and may be silenced by Focus or device settings.").font(.caption)
        }
    }

    func lead(_ label: LocalizedStringKey, _ value: Binding<Int?>) -> some View {
        Picker(label, selection: authorized(value, off: nil)) {
            Text("Off").tag(Int?.none)
            ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120, 150, 180, 240], id: \.self) { minutes in
                Text("\(minutes) min before").tag(Optional(minutes))
            }
        }
    }

    func authorized<T: Equatable>(_ value: Binding<T>, off: T) -> Binding<T> {
        Binding(get: { value.wrappedValue }, set: { selection in
            Task {
                if selection != off { guard await store.enableReminders() else { return } }
                value.wrappedValue = selection
                await store.refreshReminders()
            }
        })
    }
}
