import SwiftUI

@MainActor final class TaxDataStore: ObservableObject {
    @Published private(set) var catalog: TaxCatalog?
    @Published private(set) var refreshing = false
    @Published private(set) var message: String?
    @Published private(set) var lastChecked: Date?
    private let cacheURL: URL
    private var lastAttempt: Date?
    // Published by the repository's official-source refresh workflow. No financial data is sent.
    static let feedURL = URL(string: "https://raw.githubusercontent.com/lesnerd/shiftfree/tax-data/catalog.json")!

    init() {
        cacheURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ShiftFree/tax-catalog.json")
        if let data = try? Data(contentsOf: cacheURL), let cached = try? TaxCatalog.decode(data) { catalog = cached }
        if let url = Bundle.main.url(forResource: "tax-catalog", withExtension: "json"),
           let data = try? Data(contentsOf: url), let bundled = try? TaxCatalog.decode(data),
           catalog == nil || bundled.generatedAt > catalog!.generatedAt { catalog = bundled }
    }

    func refresh(force: Bool = false) async {
        guard !refreshing, force || lastAttempt.map({ Date().timeIntervalSince($0) >= 6 * 3600 }) ?? true else { return }
        refreshing = true; lastAttempt = Date()
        defer { refreshing = false }
        do {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 20
            configuration.timeoutIntervalForResource = 30
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            var request = URLRequest(url: Self.feedURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  response.url?.scheme == "https", response.url?.host == Self.feedURL.host,
                  response.expectedContentLength <= Int64(TaxCatalog.maximumBytes) else { throw TaxError.downloadFailed }
            var data = Data()
            for try await byte in bytes {
                guard data.count < TaxCatalog.maximumBytes else { throw TaxError.invalidFeed }
                data.append(byte)
            }
            let incoming = try TaxCatalog.decode(data)
            guard catalog == nil || incoming.generatedAt >= catalog!.generatedAt else { throw TaxError.invalidFeed }
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: cacheURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            catalog = incoming; lastChecked = Date(); message = nil
        } catch {
            message = "Could not refresh tax tables. Cached tables are available for 14 days after source verification."
        }
    }
}
