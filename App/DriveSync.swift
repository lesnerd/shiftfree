import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class DriveSync: ObservableObject {
    private let key = "driveSyncFolder"
    private var bookmark: Data? { UserDefaults.standard.data(forKey: key) }
    private var baseline: URL { Store.archiveURL.deletingLastPathComponent().appendingPathComponent("last-sync.json") }
    @Published private(set) var connected = false
    @Published private(set) var busy = false
    @Published private(set) var conflict: DriveFile.Conflict?
    @Published var message = ""
    @Published var last: Date?
    private var pending = false

    init() {
        connected = bookmark != nil && !ProcessInfo.processInfo.arguments.contains("-ShiftFreeUITesting")
    }

    func connect(_ url: URL, store: Store) {
        guard !busy, !connected else { return }
        do {
            guard url.startAccessingSecurityScopedResource() else { throw ArchiveSync.Failure.access }
            defer { url.stopAccessingSecurityScopedResource() }
            let data = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            if FileManager.default.fileExists(atPath: baseline.path) { try FileManager.default.removeItem(at: baseline) }
            UserDefaults.standard.set(data, forKey: key)
            connected = true
            request(store)
        } catch { message = error.localizedDescription }
    }

    func disconnect() {
        guard !busy else { return }
        UserDefaults.standard.removeObject(forKey: key)
        connected = false
        conflict = nil
        last = nil
        message = ""
        try? FileManager.default.removeItem(at: baseline)
    }

    func request(_ store: Store, choice: DriveFile.Choice? = nil) {
        guard connected, !store.readOnly, let bookmark, conflict == nil || choice != nil else { return }
        if busy { pending = true; return }
        busy = true
        let device = store.archive
        let resolving = conflict
        let cache = baseline
        Task {
            defer {
                busy = false
                if pending { pending = false; request(store) }
            }
            do {
                let updated = try await Task.detached(priority: .utility) {
                    var stale = false
                    let folder = try URL(resolvingBookmarkData: bookmark, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &stale)
                    guard !stale, folder.startAccessingSecurityScopedResource() else { throw ArchiveSync.Failure.access }
                    defer { folder.stopAccessingSecurityScopedResource() }
                    return try DriveFile(folder: folder, baseline: cache).exchange(device: device, resolving: resolving, choice: choice)
                }.value
                guard store.archive == device else { pending = true; throw ArchiveSync.Failure.changed }
                if updated.archive != device, !store.commit(updated.archive, syncing: true) { throw DataError.invalid }
                if let data = updated.baselineData {
                    try data.write(to: cache, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                }
                last = Date()
                conflict = nil
                message = ""
            } catch let issue as DriveFile.Conflict {
                conflict = issue
                message = ArchiveSync.Failure.conflict.localizedDescription
            } catch {
                conflict = nil
                message = error.localizedDescription
            }
        }
    }
}

struct DriveSettings: View {
    @EnvironmentObject private var store: Store
    @ObservedObject var sync: DriveSync
    @State private var choosing = false
    @State private var resolve = false

    var body: some View {
        Section("iCloud Drive sync") {
            Text("Choose the same private iCloud Drive folder on every device. ShiftFree merges changes after edits, on opening and while active. A local folder will not sync across devices.").font(.caption)
            Text("The file includes pay, notes, shifts and workplace locations. Anyone with folder access can read or change it. Timers and location alerts stay on this device.").font(.caption)
            if sync.connected {
                if let last = sync.last { LabeledContent("Last checked", value: last.formatted()) }
                if sync.busy { ProgressView() }
                if sync.conflict != nil {
                    Button("Resolve conflict") { resolve = true }
                } else {
                    Button("Sync now") { sync.request(store) }.disabled(sync.busy)
                }
                Button("Disconnect folder", role: .destructive) { sync.disconnect() }.disabled(sync.busy)
                Text("Disconnecting leaves ShiftFree-sync.json in the folder.").font(.caption)
            } else {
                Button("Choose iCloud Drive folder") { choosing = true }.disabled(store.readOnly)
            }
            if !sync.message.isEmpty { Text(sync.message).font(.caption).foregroundStyle(.orange) }
        }.fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            do { sync.connect(try result.get(), store: store) } catch { sync.message = error.localizedDescription }
        }.confirmationDialog("Which complete copy should replace the other?", isPresented: $resolve, titleVisibility: .visible) {
            Button("Replace folder with this device", role: .destructive) { sync.request(store, choice: .device) }
            Button("Replace this device with folder", role: .destructive) { sync.request(store, choice: .folder) }
            Button("Cancel", role: .cancel) {}
        }
    }
}
