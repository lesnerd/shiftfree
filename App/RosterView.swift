import SwiftUI
import PhotosUI
import Vision
struct RosterView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var text = ""
    @FocusState private var editingRoster: Bool
    @State private var starter = Job.starter()
    @State private var jobID: UUID?
    @State private var candidates: [RosterCandidate] = []
    @State private var words: [RosterWord] = []
    @State private var reference = Date()
    @State private var monthFirst = false
    @State private var busy = false
    var body: some View {
        NavigationStack {
            Form {
                if store.archive.jobs.isEmpty {
                    StarterJobFields(job: $starter)
                } else {
                    Picker("Job", selection: $jobID) { ForEach(store.archive.jobs) { Text($0.name).tag(Optional($0.id)) } }
                }
                Section {
                    PhotosPicker(selection: $photo, matching: .images) { Label("Read roster photo", systemImage: "text.viewfinder") }.disabled(busy)
                    if busy { ProgressView() }
                    Text("On-device recognition. Review and select each row before importing.").font(.caption)
                    if !words.isEmpty {
                        Picker("Numeric dates", selection: $monthFirst) {
                            Text("Day / Month").tag(false)
                            Text("Month / Day").tag(true)
                        }
                        DatePicker("Month and year for partial dates", selection: $reference, displayedComponents: .date)
                        Button("Rebuild rows from photo") { rebuild() }
                        Text("Check the date order and employee name. Rebuilding replaces edited text.").font(.caption)
                    }
                    TextEditor(text: $text).focused($editingRoster).frame(minHeight: 130).accessibilityLabel("Roster text")
                    Text("Use YYYY-MM-DD HH:MM-HH:MM (24-hour time) in the job’s time zone.").font(.caption)
                    Button("Review rows") {
                        editingRoster = false
                        parse()
                    }.disabled(text.isEmpty)
                }
                Section("Review") {
                    ForEach($candidates) { $candidate in
                        VStack(alignment: .leading) {
                            Text(candidate.source).font(.caption).textSelection(.enabled)
                            if let start = candidate.start, let end = candidate.end {
                                Toggle("Include shift", isOn: $candidate.selected)
                                DatePicker("Starts", selection: Binding(get: { candidate.start ?? start }, set: { candidate.start = $0 }))
                                DatePicker("Ends", selection: Binding(get: { candidate.end ?? end }, set: { candidate.end = $0 }))
                            } else { Text("Unrecognized row. Correct the text and review again.").foregroundStyle(.orange) }
                        }
                    }
                }.environment(\.timeZone, TimeZone(identifier: store.archive.jobs.first { $0.id == jobID }?.timeZone ?? "") ?? .current)
            }.navigationTitle("Import roster")
                .onAppear { jobID = store.archive.jobs.first?.id ?? starter.id }
                .onChange(of: jobID) { _, _ in candidates = [] }
                .onChange(of: text) { _, _ in candidates = [] }
                .onChange(of: photo) { _, item in Task { await recognize(item) } }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Add selected") {
                        guard let jobID else { return }
                        let shifts = candidates.filter(\.selected).compactMap { row -> Shift? in guard let start = row.start, let end = row.end else { return nil }; return Shift(jobID: jobID, start: start, end: end) }
                        var archive = store.archive
                        if archive.jobs.isEmpty { archive.jobs.append(starter) }
                        archive.shifts += shifts
                        if store.commit(archive) {
                            store.scheduleFocus = shifts.first?.start
                            dismiss()
                        }
                    }.disabled(!candidates.contains(where: \.selected)) }
                }
        }
    }
    func parse() { candidates = RosterParser.parse(text, timeZone: TimeZone(identifier: store.archive.jobs.first { $0.id == jobID }?.timeZone ?? "") ?? .current) }
    func rebuild() {
        text = RosterTable.lines(words, reference: LocalDay(reference), monthFirst: monthFirst).joined(separator: "\n")
        candidates = []
    }
    func recognize(_ item: PhotosPickerItem?) async {
        guard let item else { return }; busy = true
        defer { busy = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw DataError.invalid }
            let recognized = try await Task.detached(priority: .userInitiated) {
                try RosterRecognition.words(in: data)
            }.value
            words = recognized
            monthFirst = Locale.current.region?.identifier == "US"
            rebuild()
            if text.isEmpty { store.error = String(localized: "No readable shifts. Try a clearer photo or enter the rows manually.") }
        } catch { store.error = error.localizedDescription }
    }
}
