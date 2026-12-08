import SwiftUI

struct TaxPlannerView: View {
    @StateObject private var data = TaxDataStore()
    @State private var country = ""
    @State private var tableID = ""
    @State private var income: Decimal = 0
    @State private var credit: Decimal = 0
    private var countries: [String] { Array(Set(data.catalog?.tables.map(\.country) ?? [])).sorted { countryName($0) < countryName($1) } }
    private var tables: [TaxTable] { (data.catalog?.tables ?? []).filter { $0.country == country }.sorted { $0.name < $1.name } }
    private var selected: TaxTable? { tables.first { $0.id == tableID } }

    var body: some View {
        Form {
            Section {
                Text("Annual income-tax planner").font(.headline)
                Text("Enter taxable income for the full tax year across all jobs, after applicable deductions and allowances. Gross shift earnings are not taxable income. This estimates the selected income-tax component, not payroll withholding or take-home pay.").font(.caption)
            }
            Section("Tax rules") {
                Picker("Country", selection: $country) {
                    Text("Choose country").tag("")
                    ForEach(countries, id: \.self) { Text(countryName($0)).tag($0) }
                }
                Picker("Table and tax year", selection: $tableID) {
                    Text("Choose table").tag("")
                    ForEach(tables) { Text($0.name).tag($0.id) }
                }
                Text("Only verified source tables are listed. Other countries and scenarios can use the manual tax percentage in Jobs.").font(.caption)
            }
            if let table = selected {
                Section("Coverage") {
                    Text(table.incomeBasis)
                    Text(table.exclusions).font(.caption).foregroundStyle(.secondary)
                    LabeledContent("Income period", value: "\(day(table.periodStart)) – \(day(table.periodEnd))")
                    Link("Official tax authority source", destination: table.sourceURL)
                    LabeledContent("Source checked", value: table.verifiedAt.formatted(date: .abbreviated, time: .shortened))
                    if !table.isFresh(at: Date()) { Text("These tables need an update before you can calculate an estimate.").foregroundStyle(.orange) }
                }
                Section("Annual amounts") {
                    amount("Taxable income", value: $income, currency: table.currency)
                    amount("Nonrefundable tax credit", value: $credit, currency: table.currency)
                    Text("Enter only credits applicable to this tax component. Credits and allowances are not calculated automatically.").font(.caption)
                }
                if let estimate = try? table.estimate(taxableIncome: income, nonrefundableCredit: credit) {
                    Section("Income-tax estimate") {
                        LabeledContent("Before credits", value: estimate.beforeCredits.formatted(.currency(code: table.currency)))
                        LabeledContent("After entered credit", value: estimate.afterEnteredCredit.formatted(.currency(code: table.currency)))
                        LabeledContent("Marginal bracket rate", value: estimate.marginalRate.formatted(.percent))
                        Text("Planning estimate using continuous marginal brackets. Official rounding and special tax rules may differ. See the coverage above.").font(.caption)
                    }
                }
            }
            Section("Online updates") {
                Button { Task { await data.refresh(force: true) } } label: {
                    if data.refreshing { ProgressView() } else { Text("Refresh official-source tables") }
                }.disabled(data.refreshing)
                if let message = data.message { Text(message).font(.caption).foregroundStyle(.secondary) }
                Text("Checks for updates when you open this planner. Downloads public tax rules; your income and credits stay on this device.").font(.caption)
            }
        }
        .navigationTitle("Tax planner")
        .task { await data.refresh() }
        .onChange(of: country) { _, _ in tableID = ""; income = 0; credit = 0 }
        .onChange(of: tableID) { _, _ in income = 0; credit = 0 }
    }
    private func countryName(_ code: String) -> String { Locale.current.localizedString(forRegionCode: code) ?? code }
    private func day(_ value: LocalDay) -> String { String(format: "%04d-%02d-%02d", value.year, value.month, value.day) }
    private func amount(_ title: LocalizedStringKey, value: Binding<Decimal>, currency: String) -> some View {
        HStack { Text(title); Spacer(); TextField(title, value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing); Text(currency).foregroundStyle(.secondary) }
    }
}
