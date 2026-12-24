import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio
import CoreImage
import Darwin
import EventKit
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import PDFKit
import ServiceManagement

struct BatterySnapshot: Equatable {
    let percent: Int
    let isCharging: Bool
    let powerSource: String
}

struct PeripheralBatterySnapshot: Equatable {
    let name: String
    let percent: Int
}

struct UpcomingMeeting: Equatable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let joinURL: URL?

    func statusLabel(now: Date = Date()) -> String {
        let mins = Int(round(startDate.timeIntervalSince(now) / 60.0))
        if mins <= 0 { return "Now" }
        if mins < 60 { return "in \(mins)m" }
        let hrs = mins / 60
        let rem = mins % 60
        return rem > 0 ? "in \(hrs)h \(rem)m" : "in \(hrs)h"
    }

    var shortBadgeText: String {
        let mins = Int(round(startDate.timeIntervalSinceNow / 60.0))
        if mins <= 0 { return "Now" }
        return "\(mins)m"
    }
}

struct NowPlayingSnapshot: Equatable {
    let appName: String
    let sourceLabel: String
    let bundleID: String
    let title: String
    let subtitle: String
    let isPlaying: Bool
    let isVideo: Bool
    let position: Double
    let duration: Double
    let artworkURL: String?
    let needsAutomationPermissionForBundle: String?

    var trackKey: String { "\(bundleID)|\(title)|\(artworkURL ?? "")" }
    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1.0, max(0.0, position / duration))
    }
}

// MARK: - CoreAudio Listener for Instant Hardware Volume HUD
final class VolumeChangeMonitor {
    private var devID: AudioDeviceID = kAudioObjectUnknown
    private var listenerBlock: AudioObjectPropertyListenerBlock?
    private let onChange: (Float, Bool) -> Void

    init(onChange: @escaping (Float, Bool) -> Void) {
        self.onChange = onChange
        attach()
    }

    private func attach() {
        let dev = SystemSensors.defaultOutputDeviceID()
        guard dev != kAudioObjectUnknown else { return }
        self.devID = dev

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            let v = SystemSensors.readVolume()
            let m = SystemSensors.isMuted()
            DispatchQueue.main.async {
                self.onChange(v, m)
            }
        }
        self.listenerBlock = block

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(dev, &volAddr, DispatchQueue.global(qos: .userInteractive), block)

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(dev, &muteAddr, DispatchQueue.global(qos: .userInteractive), block)
    }

    deinit {
        guard devID != kAudioObjectUnknown, let block = listenerBlock else { return }
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(devID, &volAddr, DispatchQueue.global(qos: .userInteractive), block)
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(devID, &muteAddr, DispatchQueue.global(qos: .userInteractive), block)
    }
}

enum SystemSensors {
    // MARK: - CoreAudio Volume & Mute
    static func defaultOutputDeviceID() -> AudioDeviceID {
        var devID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID)
        return devID
    }

    static func readVolume() -> Float {
        let dev = defaultOutputDeviceID()
        guard dev != kAudioObjectUnknown else { return 0.5 }
        var vol: Float32 = 0.5
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol)
        return min(1.0, max(0.0, Float(vol)))
    }

    static func setVolume(_ value: Float) {
        let dev = defaultOutputDeviceID()
        guard dev != kAudioObjectUnknown else { return }
        var clamped: Float32 = min(1.0, max(0.0, value))
        let size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &clamped)
    }

    static func isMuted() -> Bool {
        let dev = defaultOutputDeviceID()
        guard dev != kAudioObjectUnknown else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &muted)
        return muted != 0
    }

    static func setMuted(_ muted: Bool) {
        let dev = defaultOutputDeviceID()
        guard dev != kAudioObjectUnknown else { return }
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &val)
    }

    // MARK: - Display Brightness (Gracefully optional on external displays)
    private static let displayServicesHandle: UnsafeMutableRawPointer? = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private typealias DSGetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias DSSetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    static func readBrightness() -> Float? {
        guard let h = displayServicesHandle,
              let sym = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        let fn = unsafeBitCast(sym, to: DSGetBrightnessFn.self)
        var val: Float = -1
        let rc = fn(CGMainDisplayID(), &val)
        return (rc == 0 && val >= 0) ? min(1.0, max(0.0, val)) : nil
    }

    static func setBrightness(_ value: Float) {
        guard let h = displayServicesHandle,
              let sym = dlsym(h, "DisplayServicesSetBrightness") else { return }
        let fn = unsafeBitCast(sym, to: DSSetBrightnessFn.self)
        _ = fn(CGMainDisplayID(), min(1.0, max(0.0, value)))
    }

    // MARK: - Power, Battery & Bluetooth HID Peripherals
    static func readBattery() -> BatterySnapshot {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let desc = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any] else {
            return BatterySnapshot(percent: 100, isCharging: true, powerSource: "AC Power")
        }
        let cur = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 100
        let maxCap = max(1, desc[kIOPSMaxCapacityKey as String] as? Int ?? 100)
        let pct = min(100, max(0, Int((Double(cur) / Double(maxCap)) * 100.0)))
        let charging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
        let src = (desc[kIOPSPowerSourceStateKey as String] as? String) ?? "Battery"
        let shortSrc = src.contains("AC") ? "Charging" : "On Battery"
        return BatterySnapshot(percent: pct, isCharging: charging, powerSource: charging ? "Charging" : shortSrc)
    }

    static func readConnectedPeripheralBattery() -> PeripheralBatterySnapshot? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iter) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iter) }
        var svc = IOIteratorNext(iter)
        while svc != 0 {
            defer {
                IOObjectRelease(svc)
                svc = IOIteratorNext(iter)
            }
            if let num = IORegistryEntryCreateCFProperty(svc, "BatteryPercent" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber {
                let name = (IORegistryEntryCreateCFProperty(svc, "Product" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? "Accessory"
                return PeripheralBatterySnapshot(name: name, percent: num.intValue)
            }
        }
        return nil
    }

    static func activeAudioPlaybackPIDs() -> Set<pid_t> {
        var result = Set<pid_t>()
        var dictRef: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&dictRef) == kIOReturnSuccess,
              let dict = dictRef?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else {
            return result
        }
        for (pidNum, assertions) in dict {
            for item in assertions {
                let name = (item["AssertName"] as? String ?? "").lowercased()
                let type = (item["AssertType"] as? String ?? "").lowercased()
                if name.contains("playing audio") || name.contains("playing video") || name.contains("video wake lock") || (type.contains("noidlesleep") && name.contains("audio")) {
                    result.insert(pid_t(pidNum.intValue))
                }
            }
        }
        return result
    }

    // MARK: - Launch at Login (SMAppService)
    static func isLaunchAtLoginEnabled() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setLaunchAtLogin(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return SMAppService.mainApp.status == .enabled
        } catch {
            return SMAppService.mainApp.status == .enabled
        }
    }

    // MARK: - Apple Calendar / EventKit Upcoming Meeting
    private static let sharedEventStore = EKEventStore()

    static func isCalendarAuthorized() -> Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    static func requestCalendarAccess(completion: @escaping (Bool) -> Void) {
        sharedEventStore.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                completion(granted)
            }
        }
    }

    static func fetchNextMeeting() -> UpcomingMeeting? {
        guard isCalendarAuthorized() else { return nil }
        let now = Date()
        let startSearch = now.addingTimeInterval(-5 * 60)
        let endSearch = now.addingTimeInterval(6 * 3600)
        let pred = sharedEventStore.predicateForEvents(withStart: startSearch, end: endSearch, calendars: nil)
        let events = sharedEventStore.events(matching: pred)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }

        guard let ev = events.first else { return nil }
        let joinURL = extractMeetingLink(from: ev)
        return UpcomingMeeting(
            id: ev.eventIdentifier ?? "\(ev.title ?? "evt")-\(ev.startDate.timeIntervalSince1970)",
            title: (ev.title?.isEmpty == false ? ev.title! : "Calendar Event"),
            startDate: ev.startDate,
            endDate: ev.endDate,
            joinURL: joinURL
        )
    }

    private static func extractMeetingLink(from event: EKEvent) -> URL? {
        if let u = event.url, isMeetingHost(u) { return u }
        let candidates = [event.location, event.notes].compactMap { $0 }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        for text in candidates {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = detector?.matches(in: text, options: [], range: range) ?? []
            for m in matches {
                if let u = m.url, isMeetingHost(u) {
                    return u
                }
            }
            if let firstURL = matches.first?.url {
                return firstURL
            }
        }
        return event.url
    }

    private static func isMeetingHost(_ url: URL) -> Bool {
        let s = url.absoluteString.lowercased()
        return s.contains("meet.google.") || s.contains("zoom.us") || s.contains("teams.microsoft.") || s.contains("webex.") || s.contains("facetime.apple.") || s.contains("whereby.") || s.contains("discord.gg")
    }

    // MARK: - Auto-Paste Helper (Requires optional Accessibility approval)
    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    static func pasteIntoApp(_ app: NSRunningApplication?) {
        guard isAccessibilityTrusted(prompt: false) else { return }
        if let app, app.bundleIdentifier != Bundle.main.bundleIdentifier {
            app.activate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            let src = CGEventSource(stateID: .hidSystemState)
            // virtualKey 9 = 'v'
            let down = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true)
            let up = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cgSessionEventTap)
            up?.post(tap: .cgSessionEventTap)
        }
    }

    // MARK: - Networking & QR
    static func primaryWiFiIPv4() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "127.0.0.1" }
        defer { freeifaddrs(ifaddr) }

        var fallback = "127.0.0.1"
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0
            if isUp, let sa = cur.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let name = String(cString: cur.pointee.ifa_name)
                    if name == "en0" { return ip }
                    if name.hasPrefix("en") { fallback = ip }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        return fallback
    }

    static func generateQRCode(for urlString: String) -> NSImage? {
        guard let data = urlString.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let rep = NSCIImageRep(ciImage: scaled)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }

    static func isMeetingOrCaptureAppActive() -> String? {
        let watched: [String: String] = [
            "us.zoom.xos": "Zoom",
            "com.microsoft.teams2": "Microsoft Teams",
            "com.microsoft.teams": "Teams",
            "com.obsproject.obs-studio": "OBS Studio",
            "com.apple.FaceTime": "FaceTime",
            "com.loom.desktop": "Loom",
        ]
        for app in NSWorkspace.shared.runningApplications {
            if let bid = app.bundleIdentifier, let name = watched[bid] {
                return name
            }
        }
        return nil
    }

    // MARK: - Non-Blocking Automation Preflight
    static func checkAutomationPermission(bundleID: String, askUserIfNeeded: Bool = false) -> OSStatus {
        var desc = AEAddressDesc()
        let createErr = bundleID.withCString { ptr in
            AECreateDesc(DescType(typeApplicationBundleID), ptr, strlen(ptr), &desc)
        }
        guard createErr == noErr else { return OSStatus(createErr) }
        defer { AEDisposeDesc(&desc) }
        return AEDeterminePermissionToAutomateTarget(&desc, typeWildCard, typeWildCard, askUserIfNeeded)
    }

    // MARK: - Now Playing (Spotify, Music, Chrome/Safari/Arc/Brave/Edge YouTube)
    private static let chromiumBrowsers: [(bundleID: String, appName: String)] = [
        ("com.google.Chrome", "Google Chrome"),
        ("company.thebrowser.Browser", "Arc"),
        ("com.brave.Browser", "Brave Browser"),
        ("com.microsoft.edgemac", "Microsoft Edge"),
    ]

    static func fetchNowPlaying() -> NowPlayingSnapshot? {
        let runningApps = NSWorkspace.shared.runningApplications
        let runningByBundle: [String: NSRunningApplication] = Dictionary(
            runningApps.compactMap { app in
                guard let bid = app.bundleIdentifier else { return nil }
                return (bid, app)
            },
            uniquingKeysWith: { first, _ in first }
        )

        let audioPIDs = activeAudioPlaybackPIDs()

        let spotifySnap = fetchSpotify(runningByBundle["com.spotify.client"] != nil)
        if let sp = spotifySnap, sp.isPlaying { return sp }
        let musicSnap = fetchAppleMusic(runningByBundle["com.apple.Music"] != nil)
        if let mu = musicSnap, mu.isPlaying { return mu }

        for (bid, appName) in chromiumBrowsers {
            guard let app = runningByBundle[bid] else { continue }
            let isAudioActive = audioPIDs.contains(app.processIdentifier)
            let perm = checkAutomationPermission(bundleID: bid, askUserIfNeeded: false)
            if perm == noErr, let snap = fetchChromiumMediaTab(appName: appName, bundleID: bid, isPlaying: isAudioActive) {
                return snap
            }
            if isAudioActive {
                let shortName = appName.replacingOccurrences(of: "Google ", with: "").replacingOccurrences(of: " Browser", with: "")
                return NowPlayingSnapshot(
                    appName: appName,
                    sourceLabel: shortName,
                    bundleID: bid,
                    title: "Playing in \(shortName)",
                    subtitle: perm == noErr ? "\(shortName) Media" : "Tap to allow \(shortName) video title",
                    isPlaying: true,
                    isVideo: true,
                    position: 0,
                    duration: 0,
                    artworkURL: nil,
                    needsAutomationPermissionForBundle: perm == noErr ? nil : bid
                )
            }
        }

        if let safariApp = runningByBundle["com.apple.Safari"] {
            let isAudioActive = audioPIDs.contains(safariApp.processIdentifier)
            let perm = checkAutomationPermission(bundleID: "com.apple.Safari", askUserIfNeeded: false)
            if perm == noErr, let snap = fetchSafariMediaTab(isPlaying: isAudioActive) {
                return snap
            }
            if isAudioActive {
                return NowPlayingSnapshot(
                    appName: "Safari",
                    sourceLabel: "Safari",
                    bundleID: "com.apple.Safari",
                    title: "Playing in Safari",
                    subtitle: perm == noErr ? "Safari Media" : "Tap to allow Safari video title",
                    isPlaying: true,
                    isVideo: true,
                    position: 0,
                    duration: 0,
                    artworkURL: nil,
                    needsAutomationPermissionForBundle: perm == noErr ? nil : "com.apple.Safari"
                )
            }
        }

        return spotifySnap ?? musicSnap
    }

    private static func fetchSpotify(_ isRunning: Bool) -> NowPlayingSnapshot? {
        guard isRunning, checkAutomationPermission(bundleID: "com.spotify.client", askUserIfNeeded: false) == noErr else { return nil }
        let scpt = """
        tell application "Spotify"
            if player state is playing or player state is paused then
                set st to (player state as string)
                set nm to name of current track
                set ar to artist of current track
                set dur to (duration of current track) / 1000
                set pos to player position
                set art to artwork url of current track
                return st & "|" & nm & "|" & ar & "|" & dur & "|" & pos & "|" & art
            end if
        end tell
        """
        guard let out = runAppleScript(scpt) else { return nil }
        let parts = out.components(separatedBy: "|")
        guard parts.count >= 5 else { return nil }
        return NowPlayingSnapshot(
            appName: "Spotify",
            sourceLabel: "Spotify",
            bundleID: "com.spotify.client",
            title: parts[1],
            subtitle: parts[2],
            isPlaying: parts[0].lowercased() == "playing",
            isVideo: false,
            position: Double(parts[4]) ?? 0,
            duration: Double(parts[3]) ?? 0,
            artworkURL: parts.count >= 6 ? parts[5] : nil,
            needsAutomationPermissionForBundle: nil
        )
    }

    private static func fetchAppleMusic(_ isRunning: Bool) -> NowPlayingSnapshot? {
        guard isRunning, checkAutomationPermission(bundleID: "com.apple.Music", askUserIfNeeded: false) == noErr else { return nil }
        let scpt = """
        tell application "Music"
            if player state is playing or player state is paused then
                set st to (player state as string)
                set nm to name of current track
                set ar to artist of current track
                set dur to duration of current track
                set pos to player position
                return st & "|" & nm & "|" & ar & "|" & dur & "|" & pos
            end if
        end tell
        """
        guard let out = runAppleScript(scpt) else { return nil }
        let parts = out.components(separatedBy: "|")
        guard parts.count >= 5 else { return nil }
        return NowPlayingSnapshot(
            appName: "Music",
            sourceLabel: "Music",
            bundleID: "com.apple.Music",
            title: parts[1],
            subtitle: parts[2],
            isPlaying: parts[0].lowercased() == "playing",
            isVideo: false,
            position: Double(parts[4]) ?? 0,
            duration: Double(parts[3]) ?? 0,
            artworkURL: nil,
            needsAutomationPermissionForBundle: nil
        )
    }

    private static func fetchChromiumMediaTab(appName: String, bundleID: String, isPlaying: Bool) -> NowPlayingSnapshot? {
        let scpt = """
        tell application "\(appName)"
            if (count of windows) > 0 then
                try
                    set activeT to active tab of front window
                    set u0 to URL of activeT
                    if u0 contains "youtube.com/watch" or u0 contains "youtube.com/live" or u0 contains "youtu.be/" or u0 contains "youtube.com/shorts/" or u0 contains "music.youtube.com/watch" or u0 contains "open.spotify.com" or u0 contains "soundcloud.com" or u0 contains "twitch.tv/" then
                        return (title of activeT) & "|||" & u0
                    end if
                end try
                repeat with w in windows
                    try
                        set aw to active tab of w
                        set u1 to URL of aw
                        if u1 contains "youtube.com/watch" or u1 contains "youtube.com/live" or u1 contains "youtu.be/" or u1 contains "youtube.com/shorts/" or u1 contains "music.youtube.com/watch" or u1 contains "open.spotify.com" or u1 contains "soundcloud.com" or u1 contains "twitch.tv/" then
                            return (title of aw) & "|||" & u1
                        end if
                    end try
                end repeat
                repeat with w in windows
                    repeat with t in tabs of w
                        set u to URL of t
                        if u contains "youtube.com/watch" or u contains "youtube.com/live" or u contains "youtu.be/" or u contains "youtube.com/shorts/" or u contains "music.youtube.com/watch" or u contains "open.spotify.com" or u contains "soundcloud.com" or u contains "twitch.tv/" then
                            return (title of t) & "|||" & u
                        end if
                    end repeat
                end repeat
            end if
        end tell
        """
        guard let out = runAppleScript(scpt) else { return nil }
        let parts = out.components(separatedBy: "|||")
        guard parts.count == 2 else { return nil }
        return parseBrowserMedia(rawTitle: parts[0], rawURL: parts[1], appName: appName, bundleID: bundleID, isPlaying: isPlaying)
    }

    private static func fetchSafariMediaTab(isPlaying: Bool) -> NowPlayingSnapshot? {
        let scpt = """
        tell application "Safari"
            if (count of windows) > 0 then
                try
                    set curT to current tab of front window
                    set u0 to URL of curT
                    if u0 contains "youtube.com/watch" or u0 contains "youtube.com/live" or u0 contains "youtu.be/" or u0 contains "youtube.com/shorts/" or u0 contains "music.youtube.com/watch" or u0 contains "open.spotify.com" or u0 contains "soundcloud.com" or u0 contains "twitch.tv/" then
                        return (name of curT) & "|||" & u0
                    end if
                end try
                repeat with w in windows
                    repeat with t in tabs of w
                        set u to URL of t
                        if u contains "youtube.com/watch" or u contains "youtube.com/live" or u contains "youtu.be/" or u contains "youtube.com/shorts/" or u contains "music.youtube.com/watch" or u contains "open.spotify.com" or u contains "soundcloud.com" or u contains "twitch.tv/" then
                            return (name of t) & "|||" & u
                        end if
                    end repeat
                end repeat
            end if
        end tell
        """
        guard let out = runAppleScript(scpt) else { return nil }
        let parts = out.components(separatedBy: "|||")
        guard parts.count == 2 else { return nil }
        return parseBrowserMedia(rawTitle: parts[0], rawURL: parts[1], appName: "Safari", bundleID: "com.apple.Safari", isPlaying: isPlaying)
    }

    private static func parseBrowserMedia(rawTitle: String, rawURL: String, appName: String, bundleID: String, isPlaying: Bool) -> NowPlayingSnapshot {
        var cleanTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" - YouTube Music", " - YouTube", " - Google Chrome", " - Twitch", " - Spotify"] {
            if cleanTitle.hasSuffix(suffix) {
                cleanTitle = String(cleanTitle.dropLast(suffix.count))
            }
        }
        if cleanTitle.hasPrefix("("), let closeIdx = cleanTitle.firstIndex(of: ")") {
            let inside = cleanTitle[cleanTitle.index(after: cleanTitle.startIndex)..<closeIdx]
            if inside.allSatisfy(\.isNumber) {
                cleanTitle = String(cleanTitle[cleanTitle.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
            }
        }

        let shortBrowser = appName.replacingOccurrences(of: "Google ", with: "").replacingOccurrences(of: " Browser", with: "")
        let isYTMusic = rawURL.contains("music.youtube.com")
        let source = isYTMusic ? "YouTube Music · \(shortBrowser)" : (rawURL.contains("youtube") || rawURL.contains("youtu.be") ? "YouTube · \(shortBrowser)" : shortBrowser)

        var thumbURL: String? = nil
        if let vid = extractYouTubeVideoID(from: rawURL) {
            thumbURL = "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
        }

        return NowPlayingSnapshot(
            appName: appName,
            sourceLabel: source,
            bundleID: bundleID,
            title: cleanTitle.isEmpty ? "Playing Video" : cleanTitle,
            subtitle: source,
            isPlaying: isPlaying,
            isVideo: !isYTMusic,
            position: 0,
            duration: 0,
            artworkURL: thumbURL,
            needsAutomationPermissionForBundle: nil
        )
    }

    private static func extractYouTubeVideoID(from urlStr: String) -> String? {
        guard let comps = URLComponents(string: urlStr) else { return nil }
        if let qv = comps.queryItems?.first(where: { $0.name == "v" })?.value, !qv.isEmpty {
            return qv
        }
        if comps.host?.contains("youtu.be") == true {
            let id = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return id.isEmpty ? nil : id
        }
        if comps.path.contains("/shorts/") {
            let parts = comps.path.components(separatedBy: "/shorts/")
            if let last = parts.last?.components(separatedBy: "/").first, !last.isEmpty {
                return last
            }
        }
        return nil
    }

    static func controlMedia(_ command: String, appName: String) {
        if appName == "Spotify" || appName == "Music" {
            let verb: String
            switch command {
            case "toggle": verb = "playpause"
            case "next": verb = "next track"
            case "prev": verb = "previous track"
            default: return
            }
            _ = runAppleScript("tell application \"\(appName)\" to \(verb)")
            return
        }
        let keyCode: Int32
        switch command {
        case "toggle": keyCode = 16
        case "next": keyCode = 17
        case "prev": keyCode = 18
        default: return
        }
        postSystemMediaKey(keyCode)
    }

    private static func postSystemMediaKey(_ key: Int32) {
        func send(flags: Int, keyDown: Bool) {
            let stateBits = keyDown ? 0x0a00 : 0x0b00
            let data1 = Int((key << 16) | Int32(stateBits))
            if let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) {
                ev.cgEvent?.post(tap: .cgSessionEventTap)
            }
        }
        send(flags: 0x0a00, keyDown: true)
        send(flags: 0x0b00, keyDown: false)
    }

    static func seekMedia(to seconds: Double, appName: String) {
        guard appName == "Spotify" || appName == "Music" else { return }
        let clamped = max(0, seconds)
        _ = runAppleScript("tell application \"\(appName)\" to set player position to \(clamped)")
    }

    private static func runAppleScript(_ source: String) -> String? {
        var err: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let res = script.executeAndReturnError(&err)
        return res.stringValue
    }

    static func mergePDFs(urls: [URL]) -> URL? {
        let pdfURLs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
        guard pdfURLs.count >= 2 else { return nil }
        let outDoc = PDFDocument()
        for u in pdfURLs {
            guard let doc = PDFDocument(url: u) else { continue }
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i) {
                    outDoc.insert(page, at: outDoc.pageCount)
                }
            }
        }
        guard outDoc.pageCount > 0 else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let outURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop")
            .appendingPathComponent("Combined_\(formatter.string(from: Date())).pdf")
        return outDoc.write(to: outURL) ? outURL : nil
    }
}
