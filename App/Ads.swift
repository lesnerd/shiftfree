import SwiftUI
import GoogleMobileAds
import UserMessagingPlatform

@MainActor final class Ads: NSObject, ObservableObject, FullScreenContentDelegate {
    @Published private(set) var ready = false
    static let openID = "ca-app-pub-3940256099942544/5575463023"
    private var cachedOpen: (ad: AppOpenAd, loaded: Date)?
    private var loadingOpen = false
    @Published private var backgrounded: Date?
    private var showingOpen = false
    @Published private var suppressBanners = false
    var showBanner: Bool { ready && !suppressBanners && backgrounded == nil }

    private func preloadOpen() async {
        guard ready, ConsentInformation.shared.canRequestAds, !loadingOpen,
              !showingOpen, cachedOpen == nil, !Self.openID.isEmpty,
              policy.allowsOpen(now: Date(), consent: true) else { return }
        loadingOpen = true
        defer { loadingOpen = false }
        let token = generation
        guard let ad = try? await AppOpenAd.load(with: Self.openID, request: Self.request()),
              token == generation, ready, ConsentInformation.shared.canRequestAds else { return }
        ad.fullScreenContentDelegate = self
        cachedOpen = (ad, Date())
    }

    func sceneChanged(_ phase: ScenePhase) {
        if phase == .background {
            backgrounded = Date()
            return
        }
        guard phase == .active, let away = backgrounded else { return }
        backgrounded = nil
        let now = Date()
        if let cachedOpen, now.timeIntervalSince(cachedOpen.loaded) >= 14400 { self.cachedOpen = nil }
        guard now.timeIntervalSince(away) >= 60, !suppressBanners,
              policy.allowsOpen(now: now, consent: ready && ConsentInformation.shared.canRequestAds),
              let cachedOpen, now >= cachedOpen.loaded,
              let root = (UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController,
              root.presentedViewController == nil else {
            Task { await preloadOpen() }
            return
        }
        self.cachedOpen = nil
        showingOpen = true
        suppressBanners = true
        policy.recordOpen(now: now)
        persist()
        cachedOpen.ad.present(from: root)
    }

    private func finishOpen() {
        showingOpen = false
        Task {
            try? await Task.sleep(for: .seconds(30))
            suppressBanners = false
        }
    }

    private var interstitial: InterstitialAd?
    private var loadedAt: Date?
    private var generation = 0
    private var started = false
    private var policy: AdPolicy
    private let defaults = UserDefaults.standard
    static let bannerID = "ca-app-pub-3940256099942544/2435281174"
    static let interstitialID = "ca-app-pub-3940256099942544/4411468910"
    override init() {
        if let data = UserDefaults.standard.data(forKey: "adPolicy"), let saved = try? JSONDecoder().decode(AdPolicy.self, from: data) { policy = saved } else { policy = AdPolicy() }
        super.init(); persist()
    }
    private func persist() { if let data = try? JSONEncoder().encode(policy) { defaults.set(data, forKey: "adPolicy") } }
    static func request() -> Request {
        let request = Request(); let extras = Extras(); extras.additionalParameters = ["npa": "1"]; request.register(extras)
        return request
    }
    func prepare() async {
        guard !started, !ProcessInfo.processInfo.arguments.contains("-ShiftFreeUITesting") else { return }; started = true
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            try await ConsentForm.loadAndPresentIfRequired(from: nil)
            await enableIfAllowed()
        } catch { ready = false } // Fail closed. Core app remains fully available.
    }
    private func enableIfAllowed() async {
        guard ConsentInformation.shared.canRequestAds else { ready = false; return }
        MobileAds.shared.requestConfiguration.maxAdContentRating = .general
        MobileAds.shared.requestConfiguration.setPublisherFirstPartyIDEnabled(false)
        await MobileAds.shared.start()
        ready = ConsentInformation.shared.canRequestAds
        if ready { Task { await preloadOpen() }; await loadInterstitial() }
    }
    private func loadInterstitial() async {
        guard ready, ConsentInformation.shared.canRequestAds else { return }
        let current = generation
        do {
            let ad = try await InterstitialAd.load(with: Self.interstitialID, request: Self.request())
            guard current == generation, ready, ConsentInformation.shared.canRequestAds else { return }
            interstitial = ad; loadedAt = Date(); ad.fullScreenContentDelegate = self
        } catch { interstitial = nil }
    }
    func privacyOptions() async {
        generation += 1; cachedOpen = nil; ready = false; interstitial = nil
        do {
            if ConsentInformation.shared.privacyOptionsRequirementStatus == .required { try await ConsentForm.presentPrivacyOptionsForm(from: nil) }
            await enableIfAllowed()
        } catch { ready = false }
    }
    func completedReport() {
        let now = Date()
        guard UIApplication.shared.applicationState == .active,
              policy.eligible(now: now, consent: ready && ConsentInformation.shared.canRequestAds, completedReport: true),
              let ad = interstitial, let loadedAt, now.timeIntervalSince(loadedAt) < 3500 else { return }
        // Reserve the cap before presenting; failures conservatively consume the opportunity.
        policy.record(now: now); persist(); interstitial = nil
        ad.present(from: nil)
    }
    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        if ad is AppOpenAd { finishOpen() } else { Task { await loadInterstitial() } }
    }
    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        if ad is AppOpenAd { finishOpen() } else { interstitial = nil }
    }
    func reportAd() { UIApplication.shared.open(URL(string: "https://support.google.com/ads/troubleshooter/4578507")!) }
}
struct AdPlacement: View {
    @State private var height: CGFloat = 0
    var body: some View {
        GeometryReader { geometry in AdBanner(width: geometry.size.width, height: $height) }.frame(height: height)
    }
}
struct AdBanner: UIViewRepresentable {
    let width: CGFloat
    @Binding var height: CGFloat
    final class Coordinator: NSObject, BannerViewDelegate {
        var width: CGFloat = 0
        var parent: AdBanner
        init(_ parent: AdBanner) { self.parent = parent }
        func bannerViewDidReceiveAd(_ bannerView: BannerView) { parent.height = bannerView.adSize.size.height }
        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) { parent.height = 0 }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(); banner.adUnitID = Ads.bannerID; banner.delegate = context.coordinator
        banner.accessibilityLabel = String(localized: "Advertisement"); return banner
    }
    func updateUIView(_ view: BannerView, context: Context) {
        context.coordinator.parent = self
        guard ConsentInformation.shared.canRequestAds, width > 0, abs(context.coordinator.width - width) > 1 else { return }
        context.coordinator.width = width
        view.adSize = currentOrientationAnchoredAdaptiveBanner(width: width)
        view.load(Ads.request())
    }
}
