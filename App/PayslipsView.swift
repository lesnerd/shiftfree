import SwiftUI

struct PayslipsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Payslip?
    var body: some View {
        List {
            if store.archive.payslips.isEmpty {
                ContentUnavailableView("No payslips yet", systemImage: "doc.text", description: Text("Compare a payslip with the estimate for that period."))
            }
            ForEach(store.archive.jobs) { job in
                let slips = store.archive.payslips.filter { $0.jobID == job.id }.sorted { $0.end > $1.end }
                if !slips.isEmpty {
                    Section(job.name) {
                        ForEach(slips) { slip in
                            Button { editing = slip } label: { payslipRow(slip, job: job) }
                                .foregroundStyle(.primary)
                                .swipeActions { Button("Delete", role: .destructive) { store.delete(slip) } }
                        }
                    }
                }
            }
        }
        .navigationTitle("Payslips")
        .toolbar { Button { if let job = store.archive.jobs.first { editing = Payslip.draft(job: job) } } label: { Label("Add payslip", systemImage: "plus") }.disabled(store.archive.jobs.isEmpty) }
        .sheet(item: $editing) { PayslipEditor(payslip: $0) }
    }
    @ViewBuilder func payslipRow(_ slip: Payslip, job: Job) -> some View {
        let check = Earnings.reconcile(payslip: slip, job: job, archive: store.archive)
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(display(slip.start)) – \(display(slip.end))").font(.headline)
                if let check {
                    LabeledContent("Expected", value: check.expectedGross.formatted(.currency(code: job.currency)))
                    LabeledContent("Paid", value: slip.gross.formatted(.currency(code: job.currency)))
                    LabeledContent("Difference", value: check.grossDifference.formatted(.currency(code: job.currency)))
                }
            }
            if check?.grossMismatch == true || check?.netMismatch == true {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityLabel("Difference")
            }
        }
    }
    func display(_ day: LocalDay) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))?.formatted(date: .abbreviated, time: .omitted) ?? ""
    }
}

struct PayslipEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var payslip: Payslip
    var isNew: Bool { !store.archive.payslips.contains { $0.id == payslip.id } }
    var job: Job? { store.archive.jobs.first { $0.id == payslip.jobID } }
    var body: some View {
        NavigationStack {
            Form {
                Picker("Job", selection: $payslip.jobID) { ForEach(store.archive.jobs) { Text($0.name).tag($0.id) } }
                DatePicker("From", selection: day($payslip.start), displayedComponents: .date)
                DatePicker("Through", selection: day($payslip.end), displayedComponents: .date)
                decimal("Gross paid", value: $payslip.gross)
                Toggle("Compare net", isOn: Binding(get: { payslip.net != nil }, set: { payslip.net = $0 ? (payslip.net ?? 0) : nil }))
                if payslip.net != nil { decimal("Net paid", value: Binding(get: { payslip.net ?? 0 }, set: { payslip.net = $0 })) }
                TextField("Notes", text: $payslip.note, axis: .vertical)
                if let job, let check = Earnings.reconcile(payslip: payslip, job: job, archive: store.archive) {
                    LabeledContent("Expected", value: check.expectedGross.formatted(.currency(code: job.currency)))
                    LabeledContent("Difference", value: check.grossDifference.formatted(.currency(code: job.currency)))
                    if let netDifference = check.netDifference, let net = payslip.net {
                        LabeledContent("Estimated net", value: check.expectedNet.formatted(.currency(code: job.currency)))
                        LabeledContent("Net paid", value: net.formatted(.currency(code: job.currency)))
                        LabeledContent("Difference", value: netDifference.formatted(.currency(code: job.currency)))
                    }
                    if check.grossMismatch || check.netMismatch {
                        Label("Outside tolerance", systemImage: "exclamationmark.triangle.fill")
                    }
                }
                if !payslip.isValid { Text("Use a period of at most 366 days and a net that does not exceed gross.").foregroundStyle(.red) }
                Text("Compare a payslip with the estimate for that period.").font(.caption).foregroundStyle(.secondary)
            }
            .navigationTitle("Payslips")
            .onChange(of: payslip.jobID) { _, id in
                guard isNew, let job = store.archive.jobs.first(where: { $0.id == id }) else { return }
                let draft = Payslip.draft(job: job)
                payslip.start = draft.start
                payslip.end = draft.end
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if store.save(payslip: payslip) { dismiss() } }.disabled(!payslip.isValid || job == nil) }
            }
        }
    }
    func day(_ value: Binding<LocalDay>) -> Binding<Date> {
        Binding(get: {
            var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
            return calendar.date(from: DateComponents(year: value.wrappedValue.year, month: value.wrappedValue.month, day: value.wrappedValue.day)) ?? Date()
        }, set: { value.wrappedValue = LocalDay($0) })
    }
    func decimal(_ title: LocalizedStringKey, value: Binding<Decimal>) -> some View {
        HStack { Text(title); Spacer(); TextField(title, value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
    }
}

extension Payslip {
    static func draft(job: Job, now: Date = Date()) -> Payslip {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: job.timeZone) ?? .gmt
        let today = LocalDay(now, calendar: calendar)
        var start = today, end = today
        if let period = job.payday?.period(containing: today), let exclusive = period.endExclusive.date {
            var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
            if let inclusive = utc.date(byAdding: .day, value: -1, to: exclusive) {
                start = period.start
                end = LocalDay(inclusive, calendar: utc)
            }
        }
        return Payslip(jobID: job.id, start: start, end: end, gross: 0)
    }
}
