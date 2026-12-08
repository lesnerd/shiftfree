import XCTest
#if SWIFT_PACKAGE
@testable import ShiftFreeCore
#endif

final class TaxTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-08T12:00:00Z")!
    func table() -> TaxTable {
        TaxTable(id: "test", country: "US", currency: "USD", name: "Test federal table",
                 periodStart: LocalDay(year: 2026, month: 1, day: 1), periodEnd: LocalDay(year: 2026, month: 12, day: 31),
                 incomeBasis: "Annual taxable income", exclusions: "No credits or payroll contributions",
                 sourceURL: URL(string: "https://www.irs.gov/publications/p505")!, sourceSHA256: String(repeating: "a", count: 64),
                 verifiedAt: now, brackets: [.init(upperBound: 10_000, rate: 0.1), .init(upperBound: 30_000, rate: 0.2), .init(upperBound: nil, rate: 0.3)])
    }
    func testProgressiveBracketsAndCredits() throws {
        let value = table()
        XCTAssertEqual(try value.estimate(taxableIncome: 0, at: now).beforeCredits, 0)
        XCTAssertEqual(try value.estimate(taxableIncome: 10_000, at: now).beforeCredits, 1000)
        XCTAssertEqual(try value.estimate(taxableIncome: 10_001, at: now).beforeCredits, Decimal(string: "1000.2"))
        XCTAssertEqual(try value.estimate(taxableIncome: 40_000, at: now).beforeCredits, 8000)
        XCTAssertEqual(try value.estimate(taxableIncome: 40_000, nonrefundableCredit: 9000, at: now).afterEnteredCredit, 0)
        XCTAssertEqual(try value.estimate(taxableIncome: 40_000, at: now).marginalRate, Decimal(string: "0.3"))
    }
    func testStaleFutureAndInvalidInputsCannotCalculate() {
        XCTAssertThrowsError(try table().estimate(taxableIncome: 1000, at: now.addingTimeInterval(14 * 86400 + 1)))
        XCTAssertThrowsError(try table().estimate(taxableIncome: 1000, at: now.addingTimeInterval(-301)))
        XCTAssertThrowsError(try table().estimate(taxableIncome: -1, at: now))
        XCTAssertThrowsError(try table().estimate(taxableIncome: .nan, at: now))
        XCTAssertThrowsError(try table().estimate(taxableIncome: 1000, nonrefundableCredit: -1, at: now))
    }
    func testMalformedTablesAreRejected() {
        var value = table()
        value.brackets[1].upperBound = 5000; XCTAssertFalse(value.isValid)
        value = table(); value.brackets[0].upperBound = nil; XCTAssertFalse(value.isValid)
        value = table(); value.brackets[2].upperBound = 50000; XCTAssertFalse(value.isValid)
        value = table(); value.brackets[1].rate = 1.1; XCTAssertFalse(value.isValid)
        value = table(); value.sourceURL = URL(string: "https://www.irs.gov.evil.example/data")!; XCTAssertFalse(value.isValid)
        value = table(); value.sourceURL = URL(string: "http://www.irs.gov/data")!; XCTAssertFalse(value.isValid)
        value = table(); value.periodEnd = LocalDay(year: 2026, month: 2, day: 30); XCTAssertFalse(value.isValid)
    }
    func encoded(_ catalog: TaxCatalog) throws -> Data {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(catalog)
    }
    func testCatalogRejectsDuplicateIDsUnknownSchemaAndFutureVerification() throws {
        var catalog = TaxCatalog(schemaVersion: 1, generatedAt: now, tables: [table()])
        XCTAssertEqual(try TaxCatalog.decode(encoded(catalog), now: now), catalog)
        catalog.tables.append(table())
        XCTAssertThrowsError(try TaxCatalog.decode(encoded(catalog), now: now))
        catalog.tables = [table()]; catalog.schemaVersion = 2
        XCTAssertThrowsError(try TaxCatalog.decode(encoded(catalog), now: now))
        catalog.schemaVersion = 1; catalog.tables[0].verifiedAt = now.addingTimeInterval(1)
        XCTAssertThrowsError(try TaxCatalog.decode(encoded(catalog), now: now))
        XCTAssertThrowsError(try TaxCatalog.decode(Data(repeating: 0, count: TaxCatalog.maximumBytes + 1), now: now))
    }
    #if SWIFT_PACKAGE
    func testPublishedCatalogDecodesAndAllTablesCalculate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let path = ProcessInfo.processInfo.environment["SHIFT_FREE_TAX_CATALOG"].map { URL(fileURLWithPath: $0) }
            ?? root.appendingPathComponent("Resources/tax-catalog.json")
        let catalog = try TaxCatalog.decode(Data(contentsOf: path))
        XCTAssertGreaterThanOrEqual(Set(catalog.tables.map(\.country)).count, 11)
        for table in catalog.tables {
            let zero = try table.estimate(taxableIncome: 0, at: table.verifiedAt)
            XCTAssertEqual(zero.beforeCredits, 0, table.id)
            let result = try table.estimate(taxableIncome: 100_000, at: table.verifiedAt)
            XCTAssertGreaterThanOrEqual(result.beforeCredits, 0, table.id)
            XCTAssertLessThanOrEqual(result.beforeCredits, 100_000, table.id)
        }
    }
    #endif
}
