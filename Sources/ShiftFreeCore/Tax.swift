import Foundation

/// Annual marginal brackets applied to taxable income, not gross salary or payroll withholding.
public struct TaxBracket: Codable, Equatable, Sendable {
    public var upperBound: Decimal?
    public var rate: Decimal
    public init(upperBound: Decimal?, rate: Decimal) { self.upperBound = upperBound; self.rate = rate }
}

public struct TaxTable: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var country: String
    public var currency: String
    public var name: String
    public var periodStart: LocalDay
    public var periodEnd: LocalDay
    public var incomeBasis: String
    public var exclusions: String
    public var sourceURL: URL
    public var sourceSHA256: String
    public var verifiedAt: Date
    public var brackets: [TaxBracket]

    public var isValid: Bool {
        guard !id.isEmpty, id.count <= 120, country.count == 2, currency.count == 3,
              !name.isEmpty, name.count <= 200, !incomeBasis.isEmpty, incomeBasis.count <= 1000,
              !exclusions.isEmpty, exclusions.count <= 2000,
              let first = periodStart.date, let last = periodEnd.date,
              last > first, last.timeIntervalSince(first) <= 366 * 86400,
              sourceURL.scheme == "https", sourceURL.user == nil, sourceURL.password == nil,
              Self.officialHosts.contains(sourceURL.host ?? ""),
              sourceSHA256.count == 64, sourceSHA256.allSatisfy({ $0.isHexDigit }),
              verifiedAt.timeIntervalSince1970.isFinite,
              !brackets.isEmpty, brackets.count <= 30, brackets.last?.upperBound == nil else { return false }
        var previous: Decimal = 0
        for (index, bracket) in brackets.enumerated() {
            guard bracket.rate >= 0, bracket.rate <= 1 else { return false }
            if let upper = bracket.upperBound {
                guard upper > previous, upper <= 1_000_000_000_000 else { return false }
                previous = upper
            } else if index != brackets.count - 1 { return false }
        }
        return true
    }

    public static let officialHosts: Set<String> = [
        "www.irs.gov", "www.canada.ca", "www.gov.uk", "www.ird.govt.nz", "www.ato.gov.au",
        "www.iras.gov.sg", "www.gov.br", "www.sars.gov.za", "www.impots.gouv.fr",
        "www.bmf.gv.at", "www.service-public.gouv.fr", "fin.belgium.be", "www.gov.il"
    ]

    /// Expired data remains visible for inspection but cannot generate a new estimate.
    public func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(verifiedAt)
        return age >= -300 && age <= 14 * 86400
    }

    public func estimate(taxableIncome: Decimal, nonrefundableCredit: Decimal = 0, at now: Date = Date()) throws -> TaxEstimate {
        guard isValid, isFresh(at: now), taxableIncome >= 0, taxableIncome <= 1_000_000_000_000,
              nonrefundableCredit >= 0, nonrefundableCredit <= 1_000_000_000_000 else { throw TaxError.unavailable }
        var lower: Decimal = 0
        var total: Decimal = 0
        var marginal: Decimal = 0
        for bracket in brackets {
            let amount = max(0, min(taxableIncome, bracket.upperBound ?? taxableIncome) - lower)
            total += amount * bracket.rate
            if taxableIncome > lower { marginal = bracket.rate }
            if let upper = bracket.upperBound { lower = upper }
        }
        return TaxEstimate(beforeCredits: total, afterEnteredCredit: max(0, total - nonrefundableCredit), marginalRate: marginal)
    }
}

public struct TaxEstimate: Equatable, Sendable {
    public let beforeCredits: Decimal
    public let afterEnteredCredit: Decimal
    public let marginalRate: Decimal
}

public struct TaxCatalog: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var generatedAt: Date
    public var tables: [TaxTable]
    public static let maximumBytes = 2_000_000
    public static func decode(_ data: Data, now: Date = Date()) throws -> TaxCatalog {
        guard data.count <= maximumBytes else { throw TaxError.invalidFeed }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let catalog = try decoder.decode(Self.self, from: data)
        guard catalog.schemaVersion == 1, !catalog.tables.isEmpty, catalog.tables.count <= 2000,
              Set(catalog.tables.map(\.id)).count == catalog.tables.count,
              catalog.generatedAt <= now.addingTimeInterval(300),
              catalog.tables.allSatisfy({ $0.isValid && $0.verifiedAt <= catalog.generatedAt }) else { throw TaxError.invalidFeed }
        return catalog
    }
}

public enum TaxError: Error, LocalizedError {
    case invalidFeed, unavailable, downloadFailed
    public var errorDescription: String? {
        switch self {
        case .invalidFeed: return "The tax update could not be validated. Previously downloaded tables were retained."
        case .unavailable: return "A current verified table and valid income are required for this estimate."
        case .downloadFailed: return "Tax updates are unavailable. Check your connection and try again."
        }
    }
}
