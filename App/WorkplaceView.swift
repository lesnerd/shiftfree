import SwiftUI
import MapKit

struct WorkplaceSection: View {
    @EnvironmentObject private var store: Store
    @ObservedObject var arrivals: ArrivalMonitor
    let jobID: UUID
    @Binding var workplaces: [Workplace]
    @State private var adding = false

    private var atLimit: Bool {
        let others = store.archive.jobs.filter { $0.id != jobID }.flatMap(\.workplaces)
        return (others + workplaces).filter(\.monitored).count >= Workplace.monitoringLimit
    }

    // A form row may still read its binding while SwiftUI removes it. Never
    // retain an array index that could now be invalid or point to another site.
    private func binding(for site: Workplace) -> Binding<Workplace> {
        Binding(get: { workplaces.first { $0.id == site.id } ?? site }, set: { updated in
            guard let index = workplaces.firstIndex(where: { $0.id == site.id }) else { return }
            workplaces[index] = updated
        })
    }

    var body: some View {
        ForEach(workplaces) { place in
            Section {
                SiteSettings(place: binding(for: place), arrivals: arrivals, atLimit: atLimit)
                Button("Remove location", role: .destructive) {
                    let id = place.id
                    workplaces.removeAll { $0.id == id }
                }
            } header: {
                if place.id == workplaces.first?.id { Text("Default workplace") }
                else { Text("Workplace") }
            }
        }
        Section {
            Button { adding = true } label: { Label("Add location", systemImage: "mappin.and.ellipse") }
                .sheet(isPresented: $adding) {
                    WorkplacePicker(workplace: Binding(get: { nil }, set: { if let site = $0 { workplaces.append(site) } }))
                }
        } header: {
            if workplaces.isEmpty { Text("Workplace (optional)") }
        } footer: {
            if workplaces.count > 1 {
                Text("Choose a workplace when editing a shift. Shifts without a selection use the first location, including when you remove a site.")
            }
        }
    }
}

private struct SiteSettings: View {
    @Binding var place: Workplace
    @ObservedObject var arrivals: ArrivalMonitor
    let atLimit: Bool
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: { Label(place.displayName, systemImage: "mappin.circle.fill") }
            .sheet(isPresented: $picking) {
                WorkplacePicker(workplace: Binding(get: { place }, set: { if let pin = $0 { place = pin } }))
            }
        TextField("Location name", text: $place.name)
            .onChange(of: place.name) { if place.name.count > 256 { place.name = String(place.name.prefix(256)) } }
        Group {
            Toggle("Remind me when I arrive", isOn: permission($place.remindOnArrival))
            Toggle("Remind me to clock out when I leave", isOn: permission($place.remindOnDeparture))
        }.disabled(atLimit && !place.monitored)
        if atLimit && !place.monitored {
            Text("Turn off location reminders at another site to enable them here.").font(.footnote)
        }
        if place.monitored {
            if !arrivals.hasLocationAccess || arrivals.notificationsDenied {
                Text("Allow notifications and set Location to Always with Precise Location on.").font(.footnote)
                Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            }
            DisclosureGroup("Reminder settings") {
                Picker("Radius", selection: $place.radius) {
                    ForEach([100, 150, 200, 300, 500, 1000], id: \.self) { value in
                        Text(Measurement(value: Double(value), unit: UnitLength.meters), format: .measurement(width: .abbreviated, usage: .asProvided)).tag(value)
                    }
                }
                if place.remindOnArrival {
                    Picker("Earliest arrival", selection: $place.arrivalMinutes) {
                        Text("Shift start").tag(0)
                        ForEach([5, 10, 15, 30, 45, 60], id: \.self) { Text("\($0) min before").tag($0) }
                    }
                }
                Picker("Snooze", selection: $place.snoozeMinutes) {
                    ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
                }
                Text("Arrival reminders require a scheduled shift. Departure reminders require a running timer and pause during breaks.").font(.footnote)
            }
        }
        CommuteSettings(place: $place)
    }

    func permission(_ value: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue }, set: { enabled in
            value.wrappedValue = enabled
            if enabled { Task { await arrivals.requestAccess() } }
        })
    }
}

private struct CommuteSettings: View {
    @EnvironmentObject private var store: Store
    @Binding var place: Workplace
    @StateObject private var locator = WorkplaceLocator()
    @State private var route: MKDirections?
    @State private var message: String?

    var body: some View {
        Toggle("Travel time alert", isOn: Binding(get: { place.commuteMinutes != nil }, set: { enabled in
            if enabled {
                Task { if await store.enableReminders() { place.commuteMinutes = 30 } }
            } else {
                cancel()
                place.commuteMinutes = nil
            }
        }))
        if let minutes = place.commuteMinutes {
            Stepper(value: Binding(get: { minutes }, set: { place.commuteMinutes = $0 }), in: 1...720) {
                LabeledContent("Travel time", value: duration(minutes))
            }
            Stepper(value: $place.bufferMinutes, in: 0...120, step: 5) {
                LabeledContent("Extra time", value: duration(place.bufferMinutes))
            }
            if locator.busy || route != nil {
                HStack { ProgressView(); Button("Cancel") { cancel() } }
            } else {
                Menu("Estimate from current location") {
                    Button("Driving") { estimate(.automobile) }
                    Button("Walking") { estimate(.walking) }
                    Button("Transit") { estimate(.transit) }
                }
            }
            if let error = locator.error ?? message { Text(error).font(.footnote).foregroundStyle(.secondary) }
            Text("Apple Maps uses your current location and workplace for a one-time estimate. The saved time plus extra time replaces the general leave reminder for this site.")
                .font(.footnote).foregroundStyle(.secondary)
                .onDisappear { cancel() }
        }
    }

    private func duration(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private func cancel() {
        locator.cancel()
        route?.cancel()
        route = nil
        message = nil
    }

    private func estimate(_ mode: MKDirectionsTransportType) {
        message = nil
        locator.locate { origin in
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
            request.transportType = mode
            let directions = MKDirections(request: request)
            route = directions
            Task {
                let response = try? await directions.calculateETA()
                guard route === directions else { return }
                route = nil
                guard let seconds = response?.expectedTravelTime, seconds > 0, seconds <= 43200 else {
                    message = String(localized: "No estimate available. Set the travel time manually.")
                    return
                }
                place.commuteMinutes = Int(ceil(seconds / 60))
            }
        }
    }
}

extension Workplace {
    var displayName: String {
        name.isEmpty ? String(format: "%.5f, %.5f", latitude, longitude) : name
    }
}

private struct WorkplacePicker: View {
    @Binding var workplace: Workplace?
    @Environment(\.dismiss) private var dismiss
    @State private var pin: Workplace?
    @State private var position: MapCameraPosition = .automatic
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var search: MKLocalSearch?
    @State private var message: String?
    @StateObject private var locator = WorkplaceLocator()
    @FocusState private var searching: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    TextField("Search for a place or address", text: $query)
                        .textFieldStyle(.roundedBorder).focused($searching)
                        .submitLabel(.search).onSubmit(find)
                    if search != nil { ProgressView() }
                    Button("Search", action: find).disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(.horizontal)
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if results.isEmpty {
                    map
                    Button {
                        searching = false
                        locator.locate { coordinate in select(coordinate) }
                    } label: {
                        if locator.busy { ProgressView() }
                        else { Label("Use current location", systemImage: "location.fill") }
                    }.disabled(locator.busy)
                    if let error = locator.error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    Text("Tap the map to place or move the pin.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    List {
                        Button("Back to map") { results = [] }
                        ForEach(results, id: \.self) { item in
                            Button {
                                select(item.placemark.coordinate, name: item.placemark.title ?? item.name ?? "")
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(item.name ?? "").font(.headline)
                                    Text(item.placemark.title ?? "").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }.listStyle(.plain)
                }
            }
            .padding(.vertical)
            .navigationTitle("Workplace").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { workplace = pin; dismiss() }.disabled(pin == nil || !results.isEmpty)
                }
            }
            .onAppear {
                pin = workplace
                if let pin { center(on: pin.coordinate) }
            }
            .onDisappear { search?.cancel(); locator.cancel() }
        }
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                if let pin {
                    MapCircle(center: pin.coordinate, radius: Double(pin.radius))
                        .foregroundStyle(.teal.opacity(0.16)).stroke(.teal, lineWidth: 1)
                    Marker(pin.displayName, coordinate: pin.coordinate).tint(.teal)
                }
            }
            .onTapGesture { point in
                guard let coordinate = proxy.convert(point, from: .local) else { return }
                select(coordinate, zoom: false)
            }
        }
    }

    private func select(_ coordinate: CLLocationCoordinate2D, name: String = "", zoom: Bool = true) {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return }
        searching = false
        locator.cancel()
        search?.cancel()
        search = nil
        results = []
        message = nil
        var selected = workplace ?? Workplace(latitude: coordinate.latitude, longitude: coordinate.longitude)
        selected.latitude = coordinate.latitude
        selected.longitude = coordinate.longitude
        selected.name = String(name.prefix(256))
        pin = selected
        if zoom { center(on: coordinate) }
    }

    private func center(on coordinate: CLLocationCoordinate2D) {
        position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 900, longitudinalMeters: 900))
    }

    private func find() {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        searching = false
        locator.cancel()
        search?.cancel()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let lookup = MKLocalSearch(request: request)
        search = lookup
        message = nil
        Task {
            let response = try? await lookup.start()
            guard search === lookup else { return }
            search = nil
            results = response?.mapItems ?? []
            if results.isEmpty { message = String(localized: "No results. Try another search or tap the map.") }
        }
    }
}

@MainActor
private final class WorkplaceLocator: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var error: String?
    @Published var busy = false
    private var completion: ((CLLocationCoordinate2D) -> Void)?

    func locate(_ completion: @escaping (CLLocationCoordinate2D) -> Void) {
        self.completion = completion
        error = nil
        busy = true
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        else { locationManagerDidChangeAuthorization(manager) }
    }

    func cancel() {
        manager.stopUpdatingLocation()
        completion = nil
        busy = false
        error = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard busy else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        case .notDetermined: break
        default: fail()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard busy else { return }
        guard let location = locations.last, location.horizontalAccuracy >= 0 else { fail(); return }
        busy = false
        completion?(location.coordinate)
        completion = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { if busy { fail() } }

    private func fail() {
        busy = false
        completion = nil
        error = String(localized: "Current location unavailable. Search or tap the map instead.")
    }
}
