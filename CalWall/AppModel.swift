import Photos
import StoreKit
import SwiftUI
import UIKit

enum Sheet: String, Identifiable {
    case guide, share, paywall, settings, history
    var id: String { rawValue }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var state: StoredState
    @Published var sheet: Sheet?
    @Published var notice: String?
    @Published var milestone: Int?
    @Published private(set) var photo: UIImage?
    @Published private(set) var events: [WallEvent] = []
    @Published private(set) var eventDays: Set<Date> = []
    @Published var now: Date = .now
    @Published var checkingFirstOffer: Bool
    @Published var firstOffer = false
    @Published var showPremiumPaywall = false
    @Published var showSamplePrompt = false
    @Published private(set) var sampleGeneration = 0
    @Published private var sampleFeatures: Set<PremiumFeature> = []
    @Published private var sampleConfig: WallConfig?
    @Published private var samplePhoto: UIImage?
    private var pendingSample: (() -> Void)?
    private var savingToPhotos = false
    let purchases = Purchases()

    init() {
        let reset = Launch.testFlag("-reset")
        let existingInstall = !reset && LocalStore.hasStoredState
        let anchor = Launch.uiTesting ? nil : TrialAnchor.read()
        var s = reset ? StoredState() : LocalStore.load()
        if reset { LocalStore.resetPremiumFlags() }
        if let anchor {
            if !existingInstall {
                s.entitlement = Entitlement(firstOpen: anchor, trialDays: Entitlement.legacyTrialDays)
            } else if s.entitlement.trialDays > 0 {
                s.entitlement.firstOpen = min(anchor, s.entitlement.firstOpen)
            }
        }
        if Launch.testFlag("-legacy") || Launch.testFlag("-expired") {
            let age: TimeInterval = Launch.testFlag("-expired") ? 40 : 1
            s.entitlement = Entitlement(firstOpen: Date().addingTimeInterval(-age * 86_400), trialDays: Entitlement.legacyTrialDays)
        }
        checkingFirstOffer = !Launch.freePeriod && !s.entitlement.purchasedPro && anchor == nil
            && !LocalStore.hasSeenPremiumOffer && s.entitlement.trialDays == 0
            && !Launch.testFlag("-skip-first-paywall") && !Launch.testFlag("-sheet-guide")
            && !Launch.testFlag("-sheet-share") && !Launch.testFlag("-sheet-paywall")
        if Launch.testFlag("-pro") { s.entitlement.purchasedPro = true; checkingFirstOffer = false }
        if Launch.testFlag("-fake-events") { s.config.showEvents = true }
        if Launch.testFlag("-streak") {
            let cal = Calendar.current
            s.runDays = (0..<12).compactMap { cal.date(byAdding: .day, value: -$0, to: cal.startOfDay(for: .now)) }.sorted()
            s.lastRun = cal.date(bySettingHour: 0, minute: 5, second: 0, of: .now)
            if !Launch.testFlag("-milestone") { s.milestonesShown = [7] }
        }
        state = s
        if Launch.uiTesting { LocalStore.save(s) }
        now = .now
        photo = s.config.usePhoto ? LocalStore.loadPhoto() : nil
        if Launch.testFlag("-demo-photo") { photo = DemoPhoto.make(); state.config.usePhoto = true }
        if Launch.testFlag("-demo-memo") { state.config.memo = L.t("memo.demo") }
        recordScreen()
        reloadEvents()
        if Launch.testFlag("-sheet-guide") { sheet = .guide }
        if Launch.testFlag("-sheet-share") { sheet = .share }
        if Launch.testFlag("-sheet-paywall") { sheet = .paywall }
    }

    var hasPro: Bool { state.entitlement.hasPro(at: .now) }
    var legacyDaysLeft: Int {
        guard !Launch.freePeriod, !entitlement.purchasedPro else { return 0 }
        return entitlement.remainingDays(at: .now)
    }

    func finishFirstOfferCheck() {
        guard checkingFirstOffer else { return }
        firstOffer = !hasPro && entitlement.trialDays == 0
        if firstOffer { LocalStore.markPremiumOfferSeen() }
        checkingFirstOffer = false
    }
    var entitlement: Entitlement { state.entitlement }
    var effectiveConfig: WallConfig { hasPro ? state.config : (sampleConfig ?? state.config.limitedToFree()) }
    var streak: Int { RunStats.streak(state.runDays, now: now) }

    var input: WallInput {
        let c = effectiveConfig
        return WallInput(config: c, today: now, events: c.showEvents ? events : [],
                         eventDays: c.showEvents ? (hasPro
                            ? eventDays : Set(FreeTier.recentDates(eventDays, now: now))) : [],
                         photo: c.usePhoto ? (hasPro ? photo : samplePhoto) : nil)
    }
    var screenPoints: CGSize { WallpaperMaker.screen(state).0 }

    func updateEntitlement(_ e: Entitlement) {
        guard e != entitlement else { return }
        mutate { $0.entitlement = e }
        Task {
            guard let reminder = state.reminder, reminder.enabled, reminder.lead > 0 else { return }
            try? await WallpaperNotifications.schedule(reminder, entitlement: entitlement)
        }
    }

    private func mutate(_ change: (inout StoredState) -> Void) {
        var next = state
        let latest = LocalStore.load()
        next.runDays = latest.runDays
        next.lastRun = latest.lastRun
        change(&next)
        state = next
        LocalStore.save(next)
    }

    func recordScreen() {
        let b = UIScreen.main.bounds.size
        guard b.width > 0 else { return }
        mutate { $0.screenPoints = b; $0.screenScale = UIScreen.main.scale }
    }

    func refresh() {
        now = .now
        let latest = LocalStore.load()
        if latest.runDays != state.runDays || latest.lastRun != state.lastRun {
            state.runDays = latest.runDays
            state.lastRun = latest.lastRun
        }
        reloadEvents()
        checkMilestone()
    }

    func reloadEvents() {
        let loaded = state.config.showEvents ? EventSource.load(for: now) : ([], [])
        events = loaded.0; eventDays = loaded.1
    }

    func requestPremium(_ feature: PremiumFeature, _ action: @escaping () -> Void) {
        if hasPro { action(); return }
        guard !LocalStore.usedSamples.contains(feature) else { showPremiumPaywall = true; return }
        pendingSample = action
        showSamplePrompt = true
    }

    func confirmSample() {
        let action = pendingSample
        pendingSample = nil
        showSamplePrompt = false
        action?()
    }

    func cancelSample() {
        pendingSample = nil
        showSamplePrompt = false
    }

    func consumeSample(_ feature: PremiumFeature) {
        guard !hasPro else { return }
        LocalStore.recordSample(feature)
        sampleFeatures.insert(feature)
    }

    func clearSamples() {
        sampleConfig = nil
        samplePhoto = nil
        sampleFeatures = []
        sampleGeneration += 1
    }

    private func sample(_ feature: PremiumFeature, change: (inout WallConfig) -> Void) {
        var config = effectiveConfig
        change(&config)
        sampleConfig = config
        consumeSample(feature)
    }

    func choose(_ style: WallStyle) {
        if hasPro || !style.isPro {
            mutate { $0.config.style = style }
            sampleConfig?.style = style
            return
        }
        let feature: PremiumFeature = style == .year ? .year : .today
        requestPremium(feature) { [weak self] in
            guard let self else { return }
            if hasPro { mutate { $0.config.style = style } }
            else { sample(feature) { $0.style = style } }
        }
    }

    func openLayout(_ open: @escaping () -> Void) {
        requestPremium(.layout) { [weak self] in
            self?.consumeSample(.layout)
            open()
        }
    }

    func editLayout(_ change: (inout WallConfig) -> Void) {
        if hasPro { mutate { change(&$0.config) } }
        else if sampleFeatures.contains(.layout) {
            var config = effectiveConfig
            change(&config)
            sampleConfig = config
        }
    }

    func setMemo(_ raw: String) {
        let memo = WallConfig.cleanMemo(raw)
        mutate { $0.config.memo = memo }
        sampleConfig?.memo = memo
    }

    func toggleEvents() async {
        let show = !effectiveConfig.showEvents
        if show && !EventSource.authorized {
            guard await EventSource.requestAccess() else { notice = L.t("events.denied"); return }
        }
        mutate { $0.config.showEvents = show }
        sampleConfig?.showEvents = show
        reloadEvents()
    }

    func setPhoto(_ image: UIImage) {
        if hasPro {
            guard LocalStore.savePhoto(image) else { notice = L.t("photo.failed"); return }
            photo = LocalStore.loadPhoto()
            mutate { $0.config.usePhoto = true }
            placeAwayFromSubject(image)
        } else if !LocalStore.usedSamples.contains(.photo) {
            samplePhoto = image.limited(to: 2400)
            sample(.photo) { $0.usePhoto = true }
        }
    }

    func placeAwayFromSubject(_ image: UIImage? = nil) {
        guard effectiveConfig.avoidSubject != false, let source = image ?? photo ?? samplePhoto else { return }
        Task.detached(priority: .userInitiated) {
            guard let position = SubjectPlacement.position(for: source) else { return }
            await MainActor.run {
                if self.hasPro { self.mutate { $0.config.position = position } }
                else { self.sampleConfig?.position = position }
            }
        }
    }

    func setCustomColor(_ hex: String?) {
        editLayout { $0.customHex = hex; if hex != nil { $0.usePhoto = false } }
    }

    func useSolid(_ tint: WallTint) {
        if hasPro || tint == .ink {
            mutate { $0.config.usePhoto = false; $0.config.tint = tint; $0.config.customHex = nil }
            sampleConfig?.usePhoto = false
            sampleConfig?.tint = tint
        } else {
            requestPremium(.theme) { [weak self] in
                guard let self else { return }
                if hasPro { useSolid(tint) }
                else { sample(.theme) { $0.usePhoto = false; $0.tint = tint } }
            }
        }
    }

    func saveToPhotos() {
        requestPremium(.saveImage) { [weak self] in
            guard let self, !self.savingToPhotos else { return }
            let (points, scale) = WallpaperMaker.screen(self.state)
            guard let image = WallRenderer.render(self.input, points: points, scale: scale) else {
                self.notice = L.t("intent.failed")
                return
            }
            self.savingToPhotos = true
            Task { [self] in
                defer { self.savingToPhotos = false }
                let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                guard permission == .authorized || permission == .limited else {
                    self.notice = L.t("export.failed")
                    return
                }
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        PHAssetChangeRequest.creationRequestForAsset(from: image)
                    }
                    self.consumeSample(.saveImage)
                    self.notice = L.t("saved.photos")
                } catch { self.notice = L.t("export.failed") }
            }
        }
    }

    func copyStyleCode() {
        requestPremium(.copyCode) { [weak self] in
            guard let self else { return }
            UIPasteboard.general.string = L.t("code.caption") + "\n" + StyleCode.encode(effectiveConfig)
            consumeSample(.copyCode)
            notice = L.t("code.copied")
        }
    }

    func importStyleCode(_ text: String) -> String? {
        do {
            let config = try StyleCode.decode(text, into: effectiveConfig)
            requestPremium(.importCode) { [weak self] in
                guard let self else { return }
                if hasPro {
                    mutate { $0.config = config }
                } else {
                    sample(.importCode) { $0 = config }
                }
                notice = L.t("code.imported")
            }
            return nil
        } catch {
            return L.t("code.invalid")
        }
    }

    var presets: [WallpaperPreset] { state.presets ?? [] }

    func addPreset(name: String) {
        guard hasPro || presets.count < FreeTier.presetLimit else { showPremiumPaywall = true; return }
        let preset = WallpaperPreset(name: name, config: hasPro ? state.config : state.config.limitedToFree())
        if preset.config.usePhoto, !LocalStore.savePresetPhoto(preset.id) {
            notice = L.t("photo.failed")
            return
        }
        let updated = presets + [preset]
        mutate { $0.presets = updated }
    }

    func renamePreset(_ preset: WallpaperPreset, to name: String) {
        var updated = presets
        guard let index = updated.firstIndex(where: { $0.id == preset.id }) else { return }
        updated[index].name = name
        mutate { $0.presets = updated }
    }

    func updatePreset(_ preset: WallpaperPreset) {
        var updated = presets
        guard let index = updated.firstIndex(where: { $0.id == preset.id }) else { return }
        if hasPro {
            if state.config.usePhoto, !LocalStore.savePresetPhoto(preset.id) {
                notice = L.t("photo.failed")
                return
            }
            updated[index].config = state.config
            if !state.config.usePhoto { LocalStore.removePresetPhoto(preset.id) }
        } else {
            updated[index].config.showEvents = state.config.showEvents
        }
        mutate { $0.presets = updated }
    }

    func deletePreset(_ preset: WallpaperPreset) {
        let updated = presets.filter { $0.id != preset.id }
        mutate { $0.presets = updated }
        LocalStore.removePresetPhoto(preset.id)
    }

    func applyPreset(_ preset: WallpaperPreset) {
        if preset.config.usePhoto, !LocalStore.restorePresetPhoto(preset.id) {
            notice = L.t("photo.failed")
            return
        }
        mutate { $0.config = preset.config }
        photo = preset.config.usePhoto ? LocalStore.loadPhoto() : nil
        clearSamples()
        reloadEvents()
    }

    func saveReminder(_ reminder: WallpaperReminder) {
        mutate { $0.reminder = reminder }
    }

    func checkMilestone() {
        let s = streak
        guard let m = RunStats.milestones.last(where: { s >= $0 }), !state.milestonesShown.contains(m) else { return }
        mutate { $0.milestonesShown.append(m) }
        milestone = m
    }

    func maybeAskReview(_ request: () -> Void) {
        guard !state.reviewAsked, state.runDays.count >= 3, sheet == nil, milestone == nil,
              !checkingFirstOffer, !firstOffer, !showPremiumPaywall, !showSamplePrompt, !Launch.uiTesting else { return }
        mutate { $0.reviewAsked = true }
        request()
    }
}

enum DemoPhoto {
    static func make() -> UIImage {
        let size = CGSize(width: 1179, height: 2556)
        let format = UIGraphicsImageRendererFormat.default(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let colors = [UIColor(red: 0.85, green: 0.62, blue: 0.48, alpha: 1).cgColor,
                          UIColor(red: 0.24, green: 0.35, blue: 0.33, alpha: 1).cgColor,
                          UIColor(red: 0.08, green: 0.1, blue: 0.09, alpha: 1).cgColor]
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.55, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            UIColor(red: 0.16, green: 0.24, blue: 0.22, alpha: 1).setFill()
            let hill = UIBezierPath()
            hill.move(to: CGPoint(x: 0, y: size.height * 0.62))
            hill.addCurve(to: CGPoint(x: size.width, y: size.height * 0.58), controlPoint1: CGPoint(x: size.width * 0.3, y: size.height * 0.48),
                          controlPoint2: CGPoint(x: size.width * 0.7, y: size.height * 0.7))
            hill.addLine(to: CGPoint(x: size.width, y: size.height)); hill.addLine(to: CGPoint(x: 0, y: size.height)); hill.close()
            hill.fill()
        }
    }
}
