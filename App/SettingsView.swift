import SwiftUI
import UniformTypeIdentifiers
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: Store
    @EnvironmentObject var ads: Ads
    @AppStorage("showHomeEarnings") private var showHomeEarnings = true
    @State private var share: SharedFile?
    @State private var importing = false
    @State private var pending: Archive?
    @State private var restore = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Home") {
                    Toggle("Show earnings on Home", isOn: $showHomeEarnings)
                        .accessibilityIdentifier("showHomeEarnings")
                }
                IntegrationSettings()
                Section("Assistants") {
                    Text("Ask Siri “When is my next shift in ShiftFree?” or use Shortcuts.")
                    NavigationLink("Live assistants") { AgentSessionView() }
                }
                DriveSettings(sync: store.drive)
                Section("Your data") {
                    Button("Export calendar (.ics)") { export("ShiftFree.ics", data: Data(Exchange.calendar(archive: store.archive).utf8)) }
                    Button("Export backup") { do { export("ShiftFree-backup.json", data: try store.backupData()) } catch { store.error = error.localizedDescription } }
                    Button("Restore backup") { importing = true }
                    Text("Back up to Files or iCloud Drive; restore on another device. Backups include private pay and schedule data.").font(.caption)
                    if store.archive.jobs.contains(where: { !$0.workplaces.isEmpty }) {
                        Text("Backups include workplace locations and travel times. After restoring, turn arrival and departure reminders back on in Jobs.").font(.caption)
                    }
                }
                Section("Language") {
                    Button("Language and notifications") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    Text("Uses your iPhone language, region, number format and calendar preferences.").font(.caption)
                }
                Section("Privacy") {
                    Text("No account. Schedules stay on-device unless shared with an assistant, exported or synced to Calendar or a folder. Roster photos are processed locally and not saved.")
                    Text("Google ads may process device and interaction data.").font(.caption)
                    Link("Privacy policy", destination: URL(string: "https://github.com/lesnerd/shiftfree/blob/main/PRIVACY.md")!)
                    Button("Ad privacy choices") { Task { await ads.privacyOptions() } }
                    Button("Report an ad") { ads.reportAd() }
                    #if DEBUG
                    Text("All features are free. Ads never unlock features. Test ads only in this development build.").font(.caption)
                    #endif
                }
                Section("About estimates") {
                    Text("Gross estimates, before tax. Daily, weekly and monthly overtime never stack. Monthly overtime is optional and counts regular hours only. Premiums are additive. Unpaid breaks are deducted from the end. Default weekend: Saturday and Sunday. A raise keeps earlier shifts at the earlier rate. Other rule changes recalculate history.")
                    Text("Reminders depend on iOS permissions and Focus. Up to 60 upcoming reminders are refreshed when the app opens or data changes.").font(.caption)
                }
            }.navigationTitle("Settings")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .sheet(item: $share) { ShareSheet(url: $0.url) }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                    do {
                        let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                        guard size <= 30_000_000 else { throw DataError.invalid }
                        var restored = try Archive.decode(Data(contentsOf: url))
                        // Importing a file must never opt this device into monitoring.
                        for index in restored.jobs.indices {
                            for site in restored.jobs[index].workplaces.indices {
                                restored.jobs[index].workplaces[site].remindOnArrival = false
                                restored.jobs[index].workplaces[site].remindOnDeparture = false
                            }
                        }
                        pending = restored
                        restore = true
                    } catch { store.error = error.localizedDescription }
                }
                .confirmationDialog("Replace current data with this backup?", isPresented: $restore, titleVisibility: .visible) {
                    Button("Replace data", role: .destructive) { if let pending { _ = store.commit(pending, recovering: true) }; pending = nil }
                    Button("Cancel", role: .cancel) { pending = nil }
                } message: { Text("Export a backup first. The previous local file is retained for recovery.") }
        }
    }
    func export(_ name: String, data: Data) { do { share = SharedFile(url: try store.exported(name, data: data)) } catch { store.error = error.localizedDescription } }
}
