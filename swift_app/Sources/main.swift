import AppKit
import Carbon

@MainActor
final class DweepAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var state: AppState!
    private var windowController: NotchWindowController!
    private var statusItem: NSStatusItem!
    private var privacyMenuItem: NSMenuItem!
    private var loginMenuItem: NSMenuItem!
    private var hotKeyRefs: [EventHotKeyRef?] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        self.state = AppState()
        self.windowController = NotchWindowController(state: state)
        windowController.show()

        setupMenuBar()
        installGlobalHotKeys()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "capsule.tophalf.filled", accessibilityDescription: "Dweep")
        }
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Toggle Dweep (⌃⌥D)", action: #selector(toggleNotch), keyEquivalent: "")
        menu.addItem(withTitle: "Open Clips (⌃⌥V)", action: #selector(openClips), keyEquivalent: "")
        menu.addItem(withTitle: "Open Drop (⌃⌥F)", action: #selector(openDrop), keyEquivalent: "")
        menu.addItem(.separator())

        loginMenuItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(loginMenuItem)

        privacyMenuItem = NSMenuItem(title: "Privacy Shield", action: #selector(togglePrivacy), keyEquivalent: "")
        menu.addItem(privacyMenuItem)

        menu.addItem(withTitle: "Preferences…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Dweep", action: #selector(quitApp), keyEquivalent: "q")
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        loginMenuItem.state = state.launchAtLogin ? .on : .off
        privacyMenuItem.state = state.privacyShield ? .on : .off
    }

    @objc private func toggleNotch() { state.toggleExpanded() }
    @objc private func openClips() { state.toggleExpanded(tab: .clip) }
    @objc private func openDrop() { state.toggleExpanded(tab: .shelf) }
    @objc private func openSettings() {
        state.toggleExpanded(tab: .now)
        state.showingSettings = true
    }

    @objc private func toggleLogin() {
        state.toggleLaunchAtLogin()
    }

    @objc private func togglePrivacy() {
        state.setPrivacy(!state.privacyShield)
    }

    @objc private func quitApp() {
        RustCore.stopFileDrop()
        NSApp.terminate(nil)
    }

    private func installGlobalHotKeys() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else { return noErr }
                var hkID = EventHotKeyID()
                GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                let delegate = Unmanaged<DweepAppDelegate>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    switch hkID.id {
                    case 1: delegate.state.toggleExpanded()
                    case 2: delegate.state.toggleExpanded(tab: .clip)
                    case 3: delegate.state.toggleExpanded(tab: .shelf)
                    default: break
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            nil
        )

        let bindings: [(id: UInt32, keyCode: UInt32)] = [
            (1, 2), // Ctrl+Opt+D
            (2, 9), // Ctrl+Opt+V -> Clips
            (3, 3), // Ctrl+Opt+F -> Drop
        ]
        let mods = UInt32(controlKey | optionKey)
        for item in bindings {
            var ref: EventHotKeyRef?
            let hk = EventHotKeyID(signature: 0x44574550, id: item.id)
            RegisterEventHotKey(item.keyCode, mods, hk, GetApplicationEventTarget(), 0, &ref)
            hotKeyRefs.append(ref)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = DweepAppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
