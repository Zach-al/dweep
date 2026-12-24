import AppKit
import Combine
import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case now = "Now"
    case shelf = "Drop"
    case clip = "Clips"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .now: return "play.circle.fill"
        case .shelf: return "tray.and.arrow.down.fill"
        case .clip: return "doc.on.clipboard"
        }
    }
}

enum NotchDisplayState: Equatable {
    case dormant
    case peek
    case expanded
}

enum HardwareHUD: Equatable {
    case volume(Float, muted: Bool)
    case brightness(Float)
}

struct ClipItem: Identifiable, Codable, Equatable {
    let id: String
    let text: String
    let classification: PayloadClassification
    let language: String
    let tags: [String]
    let vector: [Float]
    var pinned: Bool
    let ts: Int64
    var imagePath: String? = nil
}

@MainActor
final class AppState: ObservableObject {
    @Published var displayState: NotchDisplayState = .dormant
    @Published var activeTab: NotchTab = .now
    @Published var showingSettings: Bool = false
    @Published var privacyShield: Bool = false
    @Published var autoMeetingPrivacy: String? = nil
    @Published var isPinnedOpen: Bool = false
    @Published var isDropTargeted: Bool = false
    @Published var isModalOpen: Bool = false
    @Published var isSearchFocused: Bool = false
    @Published var metrics: NotchMetrics = NotchMetrics.measure()

    // User Preferences (UserDefaults)
    @Published var expandOnHover: Bool {
        didSet { UserDefaults.standard.set(expandOnHover, forKey: "dweep.expandOnHover") }
    }
    @Published var hudPopupsEnabled: Bool {
        didSet { UserDefaults.standard.set(hudPopupsEnabled, forKey: "dweep.hudPopupsEnabled") }
    }
    @Published var autoPasteClips: Bool {
        didSet { UserDefaults.standard.set(autoPasteClips, forKey: "dweep.autoPasteClips") }
    }
    @Published var launchAtLogin: Bool = SystemSensors.isLaunchAtLoginEnabled()
    @Published var accessibilityTrusted: Bool = SystemSensors.isAccessibilityTrusted(prompt: false)

    // Sensors, Audio, Display, Bluetooth & Calendar
    @Published var battery: BatterySnapshot = SystemSensors.readBattery()
    @Published var peripheralBattery: PeripheralBatterySnapshot? = SystemSensors.readConnectedPeripheralBattery()
    @Published var nowPlaying: NowPlayingSnapshot? = nil
    @Published var albumArt: NSImage? = nil
    @Published var systemVolume: Float = SystemSensors.readVolume()
    @Published var isMuted: Bool = SystemSensors.isMuted()
    @Published var systemBrightness: Float? = SystemSensors.readBrightness()
    @Published var activeHUD: HardwareHUD? = nil
    @Published var nextMeeting: UpcomingMeeting? = nil
    @Published var calendarAuthorized: Bool = SystemSensors.isCalendarAuthorized()

    // Focus Timer
    @Published var timerTotalSeconds: Int = 25 * 60
    @Published var timerRemaining: Int = 25 * 60
    @Published var timerRunning: Bool = false

    // File Drop & Phone Share
    @Published var droppedFiles: [URL] = []
    @Published var dropURLString: String? = nil
    @Published var dropQRImage: NSImage? = nil
    @Published var shelfBanner: String? = nil

    // Smart Clipboard
    @Published var clips: [ClipItem] = [] {
        didSet { recomputeVisibleClips() }
    }
    @Published var clipQuery: String = "" {
        didSet { recomputeVisibleClips() }
    }
    @Published private(set) var visibleClips: [ClipItem] = []
    @Published var copiedClipID: String? = nil
    @Published var actionFeedback: String? = nil

    private var lastPasteCount: Int = -1
    private var sensorTickCount: Int = 0
    private var timer: Timer?
    private var hoverPollTimer: Timer?
    private var collapseWorkItem: DispatchWorkItem?
    private var hoverExpandWorkItem: DispatchWorkItem?
    private var tabHoverWorkItem: DispatchWorkItem?
    private var feedbackWorkItem: DispatchWorkItem?
    private var copiedFlashWorkItem: DispatchWorkItem?
    private var hudHideWorkItem: DispatchWorkItem?
    private var openedViaHover: Bool = false
    private var lastCursorInside: Bool = false
    private var isFetchingMedia: Bool = false
    private var suppressNextVolumeHUDUntil: TimeInterval = 0
    private var suppressNextBrightnessHUDUntil: TimeInterval = 0
    private var promptedBundles = Set<String>()
    private var volumeMonitor: VolumeChangeMonitor?
    private var appObserver: NSObjectProtocol?
    private weak var previousFrontApp: NSRunningApplication?
    private let clipsStorageURL: URL
    private let clipImagesDir: URL
    private var artworkCache: [String: NSImage] = [:]
    private var clipThumbCache: [String: NSImage] = [:]
    private var lastTrackKey: String? = nil

    var onWindowLayoutNeeded: (() -> Void)?
    var onPrivacyChanged: ((Bool) -> Void)?
    var onNeedKeyFocus: (() -> Void)?

    init() {
        let defs = UserDefaults.standard
        self.expandOnHover = defs.object(forKey: "dweep.expandOnHover") as? Bool ?? true
        self.hudPopupsEnabled = defs.object(forKey: "dweep.hudPopupsEnabled") as? Bool ?? true
        self.autoPasteClips = defs.object(forKey: "dweep.autoPasteClips") as? Bool ?? false

        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".dweep", isDirectory: true)
        let imgDir = support.appendingPathComponent("clip_images", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: imgDir, withIntermediateDirectories: true)
        self.clipsStorageURL = support.appendingPathComponent("clips_v1.json")
        self.clipImagesDir = imgDir

        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            self.previousFrontApp = front
        }

        loadPersistedClips()
        recomputeVisibleClips()
        ingestCurrentClipboard()
        lastPasteCount = NSPasteboard.general.changeCount
        refreshMediaAsync()
        refreshCalendar()
        startObserversAndLoops()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.displayState == .dormant else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) {
                self.displayState = .peek
            }
            self.onWindowLayoutNeeded?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self, self.displayState == .peek, !self.hasActiveEvent, !self.isPinnedOpen, !self.openedViaHover, !self.isModalOpen else { return }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    self.displayState = .dormant
                }
                self.onWindowLayoutNeeded?()
            }
        }
    }

    var meetingBadgeUrgent: Bool {
        guard let m = nextMeeting else { return false }
        let secs = m.startDate.timeIntervalSinceNow
        return secs <= 15 * 60 && m.endDate.timeIntervalSinceNow > 0
    }

    var hasActiveEvent: Bool {
        timerRunning || (nowPlaying?.isPlaying == true) || dropURLString != nil || activeHUD != nil || meetingBadgeUrgent
    }

    var extraExpandedHeight: CGFloat {
        var extra: CGFloat = 0
        if activeTab == .shelf && dropQRImage != nil && !showingSettings { extra += 18 }
        if activeTab == .now && nextMeeting != nil && !showingSettings { extra += 24 }
        return extra
    }

    var activeLocalRect: CGRect {
        metrics.activeLocalBodyRect(for: displayState, extraExpandedHeight: extraExpandedHeight)
    }

    func recomputeVisibleClips() {
        let q = clipQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            visibleClips = clips.sorted { ($0.pinned ? 1 : 0, $0.ts) > ($1.pinned ? 1 : 0, $1.ts) }
            return
        }
        let qVec = SemanticEngine.shared.embedText(q)
        let payload = clips.map { c -> [String: Any] in
            [
                "id": c.id,
                "text": c.classification.is_secret ? c.classification.masked_preview : c.text,
                "pinned": c.pinned,
                "ts": c.ts,
                "vec": c.vector,
            ]
        }
        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload),
              let jsonStr = String(data: jsonData, encoding: .utf8) else {
            visibleClips = clips
            return
        }
        let ranked = RustCore.rankClips(query: q, queryVec: qVec, clipsJSON: jsonStr)
        let byId = Dictionary(uniqueKeysWithValues: clips.map { ($0.id, $0) })
        visibleClips = ranked.compactMap { byId[$0.id] }
    }

    // MARK: - Preferences Actions
    func toggleLaunchAtLogin() {
        launchAtLogin = SystemSensors.setLaunchAtLogin(!launchAtLogin)
    }

    func toggleAutoPaste() {
        if !autoPasteClips {
            let trusted = SystemSensors.isAccessibilityTrusted(prompt: true)
            accessibilityTrusted = trusted
            autoPasteClips = true
        } else {
            autoPasteClips = false
        }
    }

    func connectCalendar() {
        NSApp.activate(ignoringOtherApps: true)
        SystemSensors.requestCalendarAccess { [weak self] granted in
            guard let self else { return }
            self.calendarAuthorized = granted
            self.refreshCalendar()
        }
    }

    func refreshCalendar() {
        calendarAuthorized = SystemSensors.isCalendarAuthorized()
        guard calendarAuthorized else {
            nextMeeting = nil
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let ev = SystemSensors.fetchNextMeeting()
            Task { @MainActor [weak self] in
                self?.nextMeeting = ev
                self?.onWindowLayoutNeeded?()
            }
        }
    }

    // MARK: - Navigation & Trackpad Gestures
    func selectTab(_ tab: NotchTab) {
        showingSettings = false
        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
            activeTab = tab
        }
        if tab == .clip {
            ingestCurrentClipboard()
        }
        onWindowLayoutNeeded?()
    }

    func toggleSettings() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            showingSettings.toggle()
        }
        onWindowLayoutNeeded?()
    }

    func toggleExpanded(tab: NotchTab? = nil) {
        collapseWorkItem?.cancel()
        hoverExpandWorkItem?.cancel()
        metrics = NotchMetrics.measure()
        withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
            if let tab {
                showingSettings = false
                activeTab = tab
                displayState = .expanded
                openedViaHover = false
            } else if displayState == .expanded {
                isPinnedOpen = false
                openedViaHover = false
                isSearchFocused = false
                showingSettings = false
                displayState = hasActiveEvent ? .peek : .dormant
            } else {
                displayState = .expanded
                openedViaHover = false
            }
        }
        if displayState == .expanded && activeTab == .clip {
            ingestCurrentClipboard()
        }
        onWindowLayoutNeeded?()
    }

    func handleHorizontalSwipe(direction: Int) {
        if displayState == .expanded && !showingSettings {
            let tabs = NotchTab.allCases
            guard let idx = tabs.firstIndex(of: activeTab) else { return }
            let nextIdx = (idx + direction + tabs.count) % tabs.count
            selectTab(tabs[nextIdx])
        } else if displayState == .peek, nowPlaying != nil {
            controlMedia(direction > 0 ? "next" : "prev")
        }
    }

    func handleVerticalSwipe(up: Bool) {
        if up {
            forceCollapse()
        } else if displayState != .expanded {
            openedViaHover = true
            withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                displayState = .expanded
            }
            onWindowLayoutNeeded?()
        }
    }

    private func isCursorInActiveZone() -> Bool {
        let pt = NSEvent.mouseLocation
        let inBezel = metrics.topBezelScreenRect(for: displayState).insetBy(dx: -3, dy: -6).contains(pt)
        if displayState != .expanded {
            return inBezel
        }
        let inBody = metrics.expandedBodyScreenRect(extraExpandedHeight: extraExpandedHeight)
            .insetBy(dx: -10, dy: -10)
            .contains(pt)
        return inBezel || inBody
    }

    private var preventAutoCollapse: Bool {
        isPinnedOpen || isDropTargeted || isModalOpen || isSearchFocused
    }

    func setHovering(_ inside: Bool) {
        collapseWorkItem?.cancel()
        hoverExpandWorkItem?.cancel()

        if inside {
            if displayState == .dormant {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                    displayState = .peek
                }
                onWindowLayoutNeeded?()
            }
            if expandOnHover && displayState != .expanded {
                let expand = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.hoverExpandWorkItem = nil
                    guard self.expandOnHover, self.isCursorInActiveZone() else { return }
                    self.openedViaHover = true
                    self.metrics = NotchMetrics.measure()
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                        self.displayState = .expanded
                    }
                    if self.activeTab == .clip {
                        self.ingestCurrentClipboard()
                    }
                    self.onWindowLayoutNeeded?()
                }
                hoverExpandWorkItem = expand
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.07, execute: expand)
            }
        } else if !preventAutoCollapse {
            let delay: TimeInterval = (displayState == .expanded) ? 0.36 : 0.16
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.preventAutoCollapse else { return }
                self.collapseWorkItem = nil
                if self.isCursorInActiveZone() { return }
                self.openedViaHover = false
                self.showingSettings = false
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    self.displayState = self.hasActiveEvent ? .peek : .dormant
                }
                self.onWindowLayoutNeeded?()
            }
            collapseWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    func hoverSwitchTab(_ tab: NotchTab, inside: Bool) {
        tabHoverWorkItem?.cancel()
        guard inside, (activeTab != tab || showingSettings) else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.displayState == .expanded, !self.isSearchFocused else { return }
            self.selectTab(tab)
        }
        tabHoverWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10, execute: work)
    }

    func forceCollapse() {
        collapseWorkItem?.cancel()
        hoverExpandWorkItem?.cancel()
        isPinnedOpen = false
        openedViaHover = false
        isSearchFocused = false
        showingSettings = false
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            displayState = hasActiveEvent ? .peek : .dormant
        }
        onWindowLayoutNeeded?()
    }

    func handleDragHover(_ targeted: Bool) {
        isDropTargeted = targeted
        if targeted && displayState != .expanded {
            openedViaHover = false
            showingSettings = false
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                activeTab = .shelf
                displayState = .expanded
            }
            onWindowLayoutNeeded?()
        }
    }

    func setPrivacy(_ enabled: Bool) {
        privacyShield = enabled
        onPrivacyChanged?(enabled)
    }

    // MARK: - Audio, Brightness & Media Controls + Hardware HUD Ears
    func setSystemVolume(_ value: Float) {
        suppressNextVolumeHUDUntil = Date().timeIntervalSinceReferenceDate + 0.45
        systemVolume = min(1.0, max(0.0, value))
        if systemVolume > 0.01 && isMuted {
            isMuted = false
            SystemSensors.setMuted(false)
        }
        SystemSensors.setVolume(systemVolume)
    }

    func toggleMute() {
        suppressNextVolumeHUDUntil = Date().timeIntervalSinceReferenceDate + 0.45
        let next = !isMuted
        isMuted = next
        SystemSensors.setMuted(next)
    }

    func setSystemBrightness(_ value: Float) {
        suppressNextBrightnessHUDUntil = Date().timeIntervalSinceReferenceDate + 0.45
        let clamped = min(1.0, max(0.05, value))
        systemBrightness = clamped
        SystemSensors.setBrightness(clamped)
    }

    private func triggerHardwareHUD(_ hud: HardwareHUD) {
        guard hudPopupsEnabled, displayState != .expanded else { return }
        hudHideWorkItem?.cancel()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
            activeHUD = hud
            if displayState == .dormant {
                displayState = .peek
            }
        }
        onWindowLayoutNeeded?()

        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                self.activeHUD = nil
                if self.displayState == .peek && !self.hasActiveEvent && !self.openedViaHover && !self.isCursorInActiveZone() {
                    self.displayState = .dormant
                }
            }
            self.onWindowLayoutNeeded?()
        }
        hudHideWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: w)
    }

    func setSprintMinutes(_ minutes: Int) {
        timerRunning = false
        timerTotalSeconds = minutes * 60
        timerRemaining = minutes * 60
    }

    func resetTimer() {
        timerRunning = false
        timerRemaining = timerTotalSeconds
    }

    func controlMedia(_ cmd: String) {
        let app = nowPlaying?.appName ?? "Music"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            SystemSensors.controlMedia(cmd, appName: app)
            usleep(180_000)
            Task { @MainActor in
                self?.refreshMediaAsync()
            }
        }
    }

    func seekMediaFraction(_ fraction: Double) {
        guard let np = nowPlaying, np.duration > 0 else { return }
        let secs = min(np.duration, max(0, np.duration * fraction))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            SystemSensors.seekMedia(to: secs, appName: np.appName)
            usleep(180_000)
            Task { @MainActor in
                self?.refreshMediaAsync()
            }
        }
    }

    // MARK: - Observers & Event Loops
    private func startObserversAndLoops() {
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            Task { @MainActor [weak self] in
                self?.previousFrontApp = app
            }
        }

        volumeMonitor = VolumeChangeMonitor { [weak self] vol, muted in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let changed = abs(vol - self.systemVolume) > 0.015 || muted != self.isMuted
                self.systemVolume = vol
                self.isMuted = muted
                if changed && Date().timeIntervalSinceReferenceDate > self.suppressNextVolumeHUDUntil {
                    self.triggerHardwareHUD(.volume(vol, muted: muted))
                }
            }
        }

        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        hoverPollTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollHoverState()
            }
        }
    }

    private func pollHoverState() {
        guard !isModalOpen else { return }
        let inside = isCursorInActiveZone()
        if inside != lastCursorInside {
            lastCursorInside = inside
            setHovering(inside)
        } else if inside && expandOnHover && displayState != .expanded && hoverExpandWorkItem == nil {
            setHovering(true)
        } else if !inside && displayState == .expanded && openedViaHover && !preventAutoCollapse && collapseWorkItem == nil {
            setHovering(false)
        }
    }

    private func tick() {
        sensorTickCount += 1

        if sensorTickCount % 2 == 0 && timerRunning && timerRemaining > 0 {
            timerRemaining -= 1
            if timerRemaining == 0 {
                timerRunning = false
                NSSound.beep()
            }
        }

        let curPB = NSPasteboard.general.changeCount
        if curPB != lastPasteCount {
            lastPasteCount = curPB
            ingestCurrentClipboard()
        }

        // Fast external brightness hardware key diff detection
        if let br = SystemSensors.readBrightness() {
            if let prev = systemBrightness, abs(br - prev) > 0.015,
               Date().timeIntervalSinceReferenceDate > suppressNextBrightnessHUDUntil {
                systemBrightness = br
                triggerHardwareHUD(.brightness(br))
            } else {
                systemBrightness = br
            }
        }

        if sensorTickCount % 2 == 0 {
            refreshMediaAsync()
        }

        if sensorTickCount % 6 == 0 {
            battery = SystemSensors.readBattery()
            peripheralBattery = SystemSensors.readConnectedPeripheralBattery()
            accessibilityTrusted = SystemSensors.isAccessibilityTrusted(prompt: false)

            let meeting = SystemSensors.isMeetingOrCaptureAppActive()
            if meeting != autoMeetingPrivacy {
                autoMeetingPrivacy = meeting
                setPrivacy(meeting != nil)
            }
        }

        if sensorTickCount % 30 == 1 {
            refreshCalendar()
        }
    }

    func refreshMediaAsync() {
        guard !isFetchingMedia else { return }
        isFetchingMedia = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let snap = SystemSensors.fetchNowPlaying()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isFetchingMedia = false
                let wasPlaying = self.nowPlaying?.isPlaying ?? false
                self.nowPlaying = snap

                if let snap {
                    self.loadArtworkIfNeeded(for: snap)
                    if let bid = snap.needsAutomationPermissionForBundle, !self.promptedBundles.contains(bid) {
                        self.promptedBundles.insert(bid)
                        self.requestBrowserPermission(bundleID: bid)
                    }
                    if snap.isPlaying && self.displayState == .dormant {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                            self.displayState = .peek
                        }
                        self.onWindowLayoutNeeded?()
                    } else if wasPlaying && !snap.isPlaying && !self.preventAutoCollapse && !self.openedViaHover && self.displayState == .peek && !self.hasActiveEvent {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                            self.displayState = .dormant
                        }
                        self.onWindowLayoutNeeded?()
                    }
                } else {
                    self.lastTrackKey = nil
                    self.albumArt = nil
                }
            }
        }
    }

    func requestBrowserPermission(bundleID: String) {
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = SystemSensors.checkAutomationPermission(bundleID: bundleID, askUserIfNeeded: true)
            if res == noErr {
                Task { @MainActor in
                    self?.refreshMediaAsync()
                }
            } else if res == errAEEventNotPermitted {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    Task { @MainActor in
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }

    private func loadArtworkIfNeeded(for snap: NowPlayingSnapshot) {
        if snap.trackKey == lastTrackKey && albumArt != nil {
            return
        }
        if snap.trackKey != lastTrackKey {
            lastTrackKey = snap.trackKey
            albumArt = nil
        }
        if let cached = artworkCache[snap.trackKey] {
            albumArt = cached
            return
        }
        guard let urlStr = snap.artworkURL, let url = URL(string: urlStr) else { return }
        let key = snap.trackKey
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let img = NSImage(data: data) else { return }
            Task { @MainActor [weak self] in
                self?.artworkCache[key] = img
                if self?.lastTrackKey == key {
                    self?.albumArt = img
                }
            }
        }.resume()
    }

    // MARK: - Smart Clipboard Ingestion & Auto-Paste
    func ingestCurrentClipboard() {
        let pb = NSPasteboard.general
        var rawText: String? = pb.string(forType: .string)

        if (rawText == nil || rawText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true),
           let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let first = urls.first {
            rawText = first.isFileURL ? first.path : first.absoluteString
        }

        if let text = rawText {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, trimmed.count <= 25_000 {
                let cls = RustCore.classify(trimmed)
                let id = RustCore.sha256(trimmed)
                if clips.first?.id == id { return }

                let storedText = cls.is_secret ? cls.masked_preview : trimmed
                let nl = SemanticEngine.shared.analyze(storedText, allowEmbedding: !cls.is_secret)
                let item = ClipItem(
                    id: id,
                    text: storedText,
                    classification: cls,
                    language: nl.language,
                    tags: cls.is_secret ? ["Protected"] : nl.tags,
                    vector: nl.vector,
                    pinned: false,
                    ts: Int64(Date().timeIntervalSince1970),
                    imagePath: nil
                )
                insertClipItem(item)
                return
            }
        }

        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let id = RustCore.sha256(String(png.count) + ":" + png.prefix(512).base64EncodedString())
            if clips.first?.id == id { return }

            let fileURL = clipImagesDir.appendingPathComponent("\(String(id.prefix(16))).png")
            if (try? png.write(to: fileURL, options: .atomic)) != nil {
                clipThumbCache[id] = img
                let w = Int(img.size.width)
                let h = Int(img.size.height)
                let cls = PayloadClassification(
                    kind: "image",
                    is_secret: false,
                    masked_preview: "Image \(w)x\(h)",
                    summary: "Copied Image (\(w)×\(h))",
                    actions: []
                )
                let item = ClipItem(
                    id: id,
                    text: "Screenshot / Image (\(w)×\(h))",
                    classification: cls,
                    language: "EN",
                    tags: ["Image"],
                    vector: SemanticEngine.shared.embedText("screenshot photo image picture"),
                    pinned: false,
                    ts: Int64(Date().timeIntervalSince1970),
                    imagePath: fileURL.path
                )
                insertClipItem(item)
            }
        }
    }

    private func insertClipItem(_ item: ClipItem) {
        var updated = clips.filter { $0.id != item.id }
        updated.insert(item, at: 0)
        if updated.count > 80 {
            if let dropIdx = updated.lastIndex(where: { !$0.pinned }) {
                let removed = updated.remove(at: dropIdx)
                if let p = removed.imagePath {
                    try? FileManager.default.removeItem(atPath: p)
                }
            }
        }
        clips = updated
        saveClips()
    }

    func thumbnailForClip(_ item: ClipItem) -> NSImage? {
        guard let path = item.imagePath else { return nil }
        if let cached = clipThumbCache[item.id] { return cached }
        if let img = NSImage(contentsOfFile: path) {
            clipThumbCache[item.id] = img
            return img
        }
        return nil
    }

    func copyClipToPasteboard(_ item: ClipItem) {
        if item.classification.is_secret {
            showFeedback("Protected credential cannot be copied")
            return
        }
        if let path = item.imagePath, let img = NSImage(contentsOfFile: path) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([img])
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.text, forType: .string)
        }
        lastPasteCount = NSPasteboard.general.changeCount
        flashCopied(item.id)

        if autoPasteClips && SystemSensors.isAccessibilityTrusted(prompt: false) {
            showFeedback("Pasted ✓")
            let target = previousFrontApp
            forceCollapse()
            SystemSensors.pasteIntoApp(target)
        } else {
            showFeedback("Copied to clipboard")
        }
    }

    func openClipURL(_ item: ClipItem) {
        guard let u = URL(string: item.text) else { return }
        NSWorkspace.shared.open(u)
    }

    func sendClipToDrop(_ item: ClipItem) {
        if let p = item.imagePath {
            handleDroppedFiles([URL(fileURLWithPath: p)])
            return
        }
        if item.classification.kind == "path" {
            handleDroppedFiles([URL(fileURLWithPath: item.text)])
        }
    }

    func applyClipAction(_ actionId: String, on item: ClipItem) {
        let out = RustCore.runAction(actionId, text: item.text)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(out, forType: .string)
        lastPasteCount = NSPasteboard.general.changeCount
        flashCopied(item.id)
        showFeedback("Cleaned & copied")
    }

    func togglePin(_ item: ClipItem) {
        if let idx = clips.firstIndex(where: { $0.id == item.id }) {
            clips[idx].pinned.toggle()
            saveClips()
        }
    }

    func deleteClip(_ item: ClipItem) {
        if let p = item.imagePath {
            try? FileManager.default.removeItem(atPath: p)
        }
        clips.removeAll { $0.id == item.id }
        saveClips()
    }

    func clearUnpinnedClips() {
        for c in clips where !c.pinned {
            if let p = c.imagePath {
                try? FileManager.default.removeItem(atPath: p)
            }
        }
        clips.removeAll { !$0.pinned }
        saveClips()
    }

    private func flashCopied(_ id: String) {
        copiedFlashWorkItem?.cancel()
        copiedClipID = id
        let w = DispatchWorkItem { [weak self] in
            self?.copiedClipID = nil
        }
        copiedFlashWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: w)
    }

    private func showFeedback(_ msg: String) {
        feedbackWorkItem?.cancel()
        actionFeedback = msg
        let w = DispatchWorkItem { [weak self] in
            self?.actionFeedback = nil
        }
        feedbackWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: w)
    }

    // MARK: - Non-Blocking Drop File Picker & Sharing
    func openFilePicker() {
        guard !isModalOpen else { return }
        isModalOpen = true
        collapseWorkItem?.cancel()
        hoverExpandWorkItem?.cancel()

        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Select Files for Dweep Drop"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 20)

        panel.begin { [weak self] response in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isModalOpen = false
                if response == .OK && !panel.urls.isEmpty {
                    self.handleDroppedFiles(panel.urls)
                }
            }
        }
    }

    func handleDroppedFiles(_ urls: [URL]) {
        isDropTargeted = false
        let existing = Set(droppedFiles)
        for u in urls where !existing.contains(u) {
            droppedFiles.append(u)
        }
        showingSettings = false
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            activeTab = .shelf
            displayState = .expanded
        }
        shelfBanner = "\(droppedFiles.count) file\(droppedFiles.count == 1 ? "" : "s") ready"
        onWindowLayoutNeeded?()
    }

    func removeShelfFile(_ url: URL) {
        droppedFiles.removeAll { $0 == url }
        if droppedFiles.isEmpty && dropURLString != nil {
            stopQRShare()
        } else if droppedFiles.isEmpty {
            shelfBanner = nil
        }
    }

    func startQRShare() {
        let paths = droppedFiles.map { $0.path }
        guard !paths.isEmpty else {
            shelfBanner = "Add files first"
            return
        }
        shelfBanner = "Starting share…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let info = RustCore.startFileDrop(paths: paths)
            let ip = SystemSensors.primaryWiFiIPv4()
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let info, let port = info.port, let token = info.token else {
                    self.shelfBanner = "Could not start Wi-Fi share"
                    return
                }
                let url = "http://\(ip):\(port)/drop/\(token)"
                self.dropURLString = url
                self.dropQRImage = SystemSensors.generateQRCode(for: url)
                self.shelfBanner = "Scan with your phone camera"
                self.onWindowLayoutNeeded?()
            }
        }
    }

    func stopQRShare() {
        RustCore.stopFileDrop()
        dropURLString = nil
        dropQRImage = nil
        shelfBanner = droppedFiles.isEmpty ? nil : "\(droppedFiles.count) file\(droppedFiles.count == 1 ? "" : "s") ready"
        onWindowLayoutNeeded?()
    }

    func mergeDroppedPDFs() {
        let urls = droppedFiles
        shelfBanner = "Combining PDFs…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outURL = SystemSensors.mergePDFs(urls: urls)
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let outURL {
                    self.shelfBanner = "Saved \(outURL.lastPathComponent)"
                    NSWorkspace.shared.activateFileViewerSelecting([outURL])
                } else {
                    self.shelfBanner = "Select at least 2 valid PDFs"
                }
            }
        }
    }

    func clearShelf() {
        stopQRShare()
        droppedFiles.removeAll()
        shelfBanner = nil
        onWindowLayoutNeeded?()
    }

    // MARK: - Persistence
    private func saveClips() {
        let snapshot = clips
        let url = clipsStorageURL
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private func loadPersistedClips() {
        guard let data = try? Data(contentsOf: clipsStorageURL),
              let saved = try? JSONDecoder().decode([ClipItem].self, from: data) else { return }
        clips = saved
    }
}
