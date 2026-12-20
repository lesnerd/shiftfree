import CoreLocation
import UIKit
import UserNotifications

struct WorkplacePrompt {
    let id: UUID
    let event: WorkplaceEvent
    let jobName: String
    let site: Workplace
    let plan: Shift?

    var canSnooze: Bool { event.canSnooze(minutes: site.snoozeMinutes, now: Date()) }
}

@MainActor
final class ArrivalMonitor: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate, UNUserNotificationCenterDelegate {
    private weak var store: Store?
    private let manager = CLLocationManager()
    private let center = UNUserNotificationCenter.current()
    private let prefix = "workplace."
    private let historyKey = "arrivalReminders"
    private let category = "workplaceReminder"
    private let snoozeAction = "snoozeWorkplace"
    private let testing = ProcessInfo.processInfo.arguments.contains("-ShiftFreeUITesting")
    @Published private(set) var hasLocationAccess = false
    @Published private(set) var notificationsDenied = false

    init(store: Store) {
        self.store = store
        super.init()
        guard !testing else { return }
        center.delegate = self
        let snooze = UNNotificationAction(identifier: snoozeAction, title: String(localized: "Snooze"))
        center.setNotificationCategories([UNNotificationCategory(identifier: category, actions: [snooze], intentIdentifiers: [])])
        manager.delegate = self
        refresh()
    }

    func requestAccess() async {
        guard !testing else { return }
        do {
            notificationsDenied = try await !center.requestAuthorization(options: [.alert, .sound, .badge])
            guard !notificationsDenied else { return }
            if manager.authorizationStatus == .notDetermined || manager.authorizationStatus == .authorizedWhenInUse {
                manager.requestAlwaysAuthorization()
            }
        } catch { store?.error = error.localizedDescription }
    }

    func refresh() {
        guard !testing else { return }
        reconcile()
        Task {
            let status = await center.notificationSettings().authorizationStatus
            notificationsDenied = status == .denied
            reconcile()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { reconcile() }

    // Both directions stay enabled so clocking in inside the region does not
    // lose the boundary state iOS needs for a subsequent departure.
    func reconcile() {
        guard !testing, let store, !store.readOnly else { return }
        hasLocationAccess = manager.authorizationStatus == .authorizedAlways &&
            manager.accuracyAuthorization == .fullAccuracy &&
            CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)
        let now = Date()
        let places = hasLocationAccess && !notificationsDenied ? store.archive.workplacesToMonitor(at: now) : []
        var needed = Dictionary(uniqueKeysWithValues: places.map { (prefix + $0.id.uuidString, $0) })
        for region in manager.monitoredRegions where region.identifier.hasPrefix(prefix) {
            if let site = needed[region.identifier], site.matches(region), region.notifyOnExit {
                needed[region.identifier] = nil
            } else {
                manager.stopMonitoring(for: region)
                clear([region.identifier])
            }
        }
        for (key, place) in needed {
            let region = CLCircularRegion(center: place.coordinate, radius: Double(place.radius), identifier: key)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
        }
        if let prompt = store.workplacePrompt, !isCurrent(prompt) { store.workplacePrompt = nil }
        let stale = reminded.compactMap { key, token -> String? in
            guard let site = places.first(where: { prefix + $0.id.uuidString == key }),
                  store.archive.workplaceEvent(at: site.id, now: now)?.token == token else { return key }
            return nil
        }
        clear(stale)
    }

    private var reminded: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: historyKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: historyKey) }
    }

    private func clear(_ keys: [String]) {
        guard !keys.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: keys)
        center.removeDeliveredNotifications(withIdentifiers: keys)
        reminded = reminded.filter { !keys.contains($0.key) }
    }

    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        store?.error = error.localizedDescription
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        handle(region, entering: true)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        handle(region, entering: false)
    }

    private func handle(_ region: CLRegion, entering: Bool) {
        let key = region.identifier
        guard hasLocationAccess, !notificationsDenied, let id = siteID(key), let prompt = makePrompt(id),
              prompt.site.matches(region) else { return }
        switch prompt.event {
        case .arrival where !entering: return
        case .departure where entering:
            // Coming back to work cancels an outstanding clock-out reminder.
            clear([key])
            if store?.workplacePrompt?.id == id { store?.workplacePrompt = nil }
            return
        default: break
        }
        guard reminded[key] != prompt.event.token else { return }
        reminded[key] = prompt.event.token
        if UIApplication.shared.applicationState == .active {
            store?.workplacePrompt = prompt
        } else {
            Task { await notify(prompt, snoozing: false) }
        }
    }

    func isCurrent(_ prompt: WorkplacePrompt) -> Bool {
        guard let current = makePrompt(prompt.id) else { return false }
        return current.event == prompt.event && current.site == prompt.site && current.plan == prompt.plan
    }

    private func makePrompt(_ id: UUID) -> WorkplacePrompt? {
        guard let store, !store.readOnly, let event = store.archive.workplaceEvent(at: id, now: Date()),
              let job = store.archive.jobs.first(where: { $0.workplace(for: id) != nil }),
              let site = job.workplace(for: id) else { return nil }
        let plan: Shift?
        switch event {
        case .arrival(let shift): plan = shift
        case .departure(let clock): plan = store.archive.livePlan(for: clock)
        }
        return WorkplacePrompt(id: id, event: event, jobName: job.name, site: site, plan: plan)
    }

    private func siteID(_ key: String) -> UUID? {
        guard key.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(key.dropFirst(prefix.count)))
    }

    private func prompt(for request: UNNotificationRequest) -> WorkplacePrompt? {
        guard let id = siteID(request.identifier), let prompt = makePrompt(id),
              let token = request.content.userInfo["event"] as? String,
              reminded[request.identifier] == token, prompt.event.token == token else { return nil }
        return prompt
    }

    func snooze(_ prompt: WorkplacePrompt) async {
        guard prompt.canSnooze else { return }
        await notify(prompt, snoozing: true)
    }

    private func notify(_ prompt: WorkplacePrompt, snoozing: Bool) async {
        guard !testing, isCurrent(prompt) else { return }
        let key = prefix + prompt.id.uuidString
        let content = UNMutableNotificationContent()
        content.title = "ShiftFree"
        switch prompt.event {
        case .arrival: content.body = String(localized: "You’ve arrived for a scheduled shift. Clock in?")
        case .departure: content.body = String(localized: "You left work with a timer running. Clock out?")
        }
        content.userInfo = ["event": prompt.event.token]
        content.sound = .default
        if prompt.canSnooze { content.categoryIdentifier = category }
        let trigger = snoozing ? UNTimeIntervalNotificationTrigger(timeInterval: Double(prompt.site.snoozeMinutes * 60), repeats: false) : nil
        do {
            try await center.add(UNNotificationRequest(identifier: key, content: content, trigger: trigger))
            if reminded[key] != prompt.event.token { center.removePendingNotificationRequests(withIdentifiers: [key]) }
        } catch {
            if reminded[key] == prompt.event.token { reminded[key] = nil }
            store?.error = error.localizedDescription
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if notification.request.identifier.hasSuffix(ShiftAlert.Kind.leave.rawValue) {
            return [.banner, .sound]
        }
        if let prompt = prompt(for: notification.request) { store?.workplacePrompt = prompt }
        return []
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let prompt = prompt(for: response.notification.request) else { return }
        switch response.actionIdentifier {
        case snoozeAction: await snooze(prompt)
        case UNNotificationDefaultActionIdentifier: store?.workplacePrompt = prompt
        default: break
        }
    }

    #if DEBUG
    func simulateEvent(at id: UUID) {
        if testing { store?.workplacePrompt = makePrompt(id) }
    }
    #endif
}

extension Workplace {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }

    func matches(_ region: CLRegion) -> Bool {
        guard let circle = region as? CLCircularRegion else { return false }
        return abs(circle.center.latitude - latitude) < 0.000001 && abs(circle.center.longitude - longitude) < 0.000001 &&
            abs(circle.radius - Double(radius)) < 1
    }
}
