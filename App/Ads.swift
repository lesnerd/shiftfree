import SwiftUI
import GoogleMobileAds
import UserMessagingPlatform

@MainActor final class Ads: NSObject, ObservableObject, FullScreenContentDelegate {
    static let openID = "ca-app-pub-3940256099942544/5575463023"
    static let bannerID = "ca-app-pub-3940256099942544/2435281174"
    static let interstitialID = "ca-app-pub-3940256099942544/4411468910"

    private weak var store: Store?
    private let testing = ProcessInfo.processInfo.arguments.contains("-ShiftFreeUITesting")
    private let defaults = UserDefaults.standard
    private var policy: AdPolicy
    private var consent = ConsentRecovery()
    private var sdkStarted = false
    private var consentBusy = false
    private var open = AdCache<AppOpenAd>(lifetime: 14_400)
    private var report = AdCache<InterstitialAd>(lifetime: 3_500)
    private var reportsVisible = false
    private var sharingReport = false
    private var shareInterrupted = false
    private var backgrounded: Date?
    private var boundaryTask: Task<Void, Never>?

    @Published private(set) var ready = false
    @Published private var active = false
    @Published private var working = true
    @Published private var presenting = false
    @Published private var suppressBanners = false

    override init() {
        let saved = UserDefaults.standard.data(forKey: "adPolicy")
        policy = saved.flatMap { try? JSONDecoder().decode(AdPolicy.self, from: $0) } ?? AdPolicy()
        super.init()
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(policy) { defaults.set(data, forKey: "adPolicy") }
    }

    static func request() -> Request {
        let request = Request()
        let extras = Extras()
        extras.additionalParameters = ["npa": "1"]
        request.register(extras)
        return request
    }

    // Recheck live state too, in case the SwiftUI change notification hasn't arrived yet.
    private var available: Bool {
        guard !testing, active, !working, !presenting, let store, !store.readOnly else { return false }
        return !store.archive.protectsShift(at: Date())
    }

    private var canLoad: Bool {
        available && ready && !consentBusy && ConsentInformation.shared.canRequestAds
    }

    var showBanner: Bool { canLoad && !suppressBanners }

    private var presenter: UIViewController? {
        guard UIApplication.shared.applicationState == .active,
              let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController,
              root.presentedViewController == nil, root.viewIfLoaded?.window != nil,
              !root.isBeingDismissed, root.transitionCoordinator == nil else { return nil }
        return root
    }

    private func invalidateAds() {
        open.invalidate()
        report.invalidate()
        backgrounded = nil
        if sharingReport { shareInterrupted = true }
    }

    func scheduleChanged() {
        boundaryTask?.cancel()
        guard !testing, let store else { return }
        let now = Date()
        working = store.readOnly || store.archive.protectsShift(at: now)
        if working { invalidateAds() }
        guard active, let next = store.archive.nextShiftBoundary(after: now) else { return }
        boundaryTask = Task { [weak self] in
            // Re-evaluate when a scheduled shift starts or ends even if the app stays open.
            try? await Task.sleep(for: .seconds(min(86_400, max(0, next.timeIntervalSinceNow))))
            guard !Task.isCancelled else { return }
            self?.scheduleChanged()
        }
    }

    func sceneChanged(_ phase: ScenePhase, store: Store) {
        guard !testing else { return }
        self.store = store
        active = phase == .active
        if phase == .background {
            boundaryTask?.cancel()
            if sharingReport { shareInterrupted = true }
            backgrounded = working || sharingReport || consentBusy || presenting ? nil : Date()
            return
        }
        guard active else { return }
        scheduleChanged()
        let away = backgrounded
        backgrounded = nil
        let now = Date()
        open.discardExpired(at: now)
        report.discardExpired(at: now)
        guard available else { return }
        if let away, now.timeIntervalSince(away) >= 60, !sharingReport, !suppressBanners,
           policy.allowsOpen(now: now, consent: canLoad),
           let root = presenter, let ad = open.take(at: now) {
            presenting = true
            policy.recordOpen(now: now)
            persist()
            ad.present(from: root)
            return
        }
        // A cache miss skips this opportunity. Loads never present on completion.
        Task { await prepare() }
    }

    private func prepare() async {
        guard available, !consentBusy, !sharingReport else { return }
        if consent.canAttempt(at: Date()) {
            consentBusy = true
            ready = false
            invalidateAds()
            do {
                try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
                if ConsentInformation.shared.consentStatus == .required {
                    let form = try await ConsentForm.load()
                    guard available, !sharingReport, let root = presenter else {
                        consentBusy = false
                        return
                    }
                    try await form.present(from: root)
                }
                consent.complete()
            } catch {
                // UMP may still authorize requests from a previous session.
                consent.failed(at: Date())
            }
            consentBusy = false
        }
        await enableIfAllowed()
    }

    private func enableIfAllowed() async {
        guard available, !consentBusy else { return }
        guard ConsentInformation.shared.canRequestAds else {
            ready = false
            invalidateAds()
            return
        }
        if !sdkStarted {
            consentBusy = true
            MobileAds.shared.requestConfiguration.maxAdContentRating = .general
            MobileAds.shared.requestConfiguration.setPublisherFirstPartyIDEnabled(false)
            await MobileAds.shared.start()
            sdkStarted = true
            consentBusy = false
        }
        ready = ConsentInformation.shared.canRequestAds
        preloadOpen()
        preloadReport()
    }

    func privacyOptions() async {
        guard !testing, !consentBusy, !presenting else { return }
        consentBusy = true
        ready = false
        invalidateAds()
        do {
            // A user may explicitly request privacy choices even while clocked in.
            if !consent.finished {
                try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            }
            if ConsentInformation.shared.privacyOptionsRequirementStatus == .required {
                try await ConsentForm.presentPrivacyOptionsForm(from: nil)
            }
            if ConsentInformation.shared.consentStatus != .required { consent.complete() }
        } catch {
            consent.failed(at: Date())
        }
        consentBusy = false
        await enableIfAllowed()
    }

    private func preloadOpen() {
        let now = Date()
        guard policy.allowsOpen(now: now, consent: canLoad), let token = open.begin(at: now) else { return }
        Task {
            guard canLoad else { open.finish(token, ad: nil, at: Date()); return }
            let ad = try? await AppOpenAd.load(with: Self.openID, request: Self.request())
            ad?.fullScreenContentDelegate = self
            open.finish(token, ad: canLoad ? ad : nil, at: Date())
        }
    }

    func reportsChanged(visible: Bool) {
        reportsVisible = visible
        if visible { preloadReport() }
    }

    private func preloadReport() {
        let now = Date()
        guard reportsVisible, !sharingReport,
              policy.eligible(now: now, consent: canLoad, completedReport: true),
              let token = report.begin(at: now) else { return }
        Task {
            guard canLoad else { report.finish(token, ad: nil, at: Date()); return }
            let ad = try? await InterstitialAd.load(with: Self.interstitialID, request: Self.request())
            ad?.fullScreenContentDelegate = self
            report.finish(token, ad: canLoad ? ad : nil, at: Date())
        }
    }

    func beganReportShare() {
        preloadReport()
        sharingReport = true
        shareInterrupted = !available
        backgrounded = nil
    }

    func endedReportShare(completed: Bool) {
        guard sharingReport else { return }
        sharingReport = false
        let now = Date()
        guard !shareInterrupted, reportsVisible, policy.eligible(now: now, consent: canLoad, completedReport: completed),
              let root = presenter else { return }
        guard let ad = report.take(at: now) else {
            preloadReport()
            return
        }
        // Reserve before presentation, including failures, with no intervening await.
        presenting = true
        policy.record(now: now)
        persist()
        ad.present(from: root)
    }

    private func finishedPresentation(_ ad: FullScreenPresentingAd) {
        if ad is AppOpenAd {
            suppressBanners = true
            Task {
                try? await Task.sleep(for: .seconds(30))
                suppressBanners = false
            }
        }
        presenting = false
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        finishedPresentation(ad)
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        finishedPresentation(ad)
    }

    func reportAd() { UIApplication.shared.open(URL(string: "https://support.google.com/ads/troubleshooter/4578507")!) }
}

struct AdPlacement: View {
    @State private var width: CGFloat = 0
    @State private var visible = false

    var body: some View {
        // Preserve the slot during SDK-managed refresh, even after a load failure.
        let size = width > 0 ? currentOrientationAnchoredAdaptiveBanner(width: width) : nil
        Color.clear
            .frame(height: size?.size.height ?? 0)
            .onGeometryChange(for: CGFloat.self) { floor($0.size.width) } action: { width = $0 }
            .overlay {
                if visible, let size {
                    AdBanner(size: size)
                        .frame(width: size.size.width, height: size.size.height)
                        .id([size.size.width, size.size.height])
                }
            }
            .onAppear { visible = true }
            .onDisappear { visible = false }
    }
}

private struct AdBanner: UIViewRepresentable {
    @EnvironmentObject var ads: Ads
    let size: AdSize

    func makeUIView(context: Context) -> BannerView {
        // A size change creates a new view. Mutating a loaded banner's size can
        // trigger its own SDK request in addition to an explicit load.
        let banner = BannerView(adSize: size)
        banner.isAutoloadEnabled = false
        banner.accessibilityLabel = String(localized: "Advertisement")
        return banner
    }

    func updateUIView(_ view: BannerView, context: Context) {
        guard ads.showBanner, view.adUnitID == nil else { return }
        view.adUnitID = Ads.bannerID
        view.load(Ads.request())
    }
}
