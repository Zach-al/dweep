import AppKit
import Carbon

@MainActor
final class DweepAppDelegate: NSObject, NSApplicationDelegate {
    private var state: AppState!
    private var windowController: NotchWindowController!
    private var statusItem: NSStatusItem!
    private var privacyMenuItem: NSMenuItem!
    private var hotKeyRef: EventHotKeyRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        self.state = AppState()
        self.windowController = NotchWindowController(state: state)
        windowController.show()

        setupMenuBar()
        installGlobalHotKey()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "capsule.tophalf.filled", accessibilityDescription: "Dweep")
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Toggle Dweep (⌃⌥D)", action: #selector(toggleNotch), keyEquivalent: "")
        privacyMenuItem = NSMenuItem(title: "Privacy Shield", action: #selector(togglePrivacy), keyEquivalent: "")
        menu.addItem(privacyMenuItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Dweep", action: #selector(quitApp), keyEquivalent: "q")
        statusItem.menu = menu
    }

    @objc private func toggleNotch() {
        state.toggleExpanded()
    }

    @objc private func togglePrivacy() {
        let next = !state.privacyShield
        state.setPrivacy(next)
        privacyMenuItem.state = next ? .on : .off
    }

    @objc private func quitApp() {
        RustCore.stopFileDrop()
        NSApp.terminate(nil)
    }

    private func installGlobalHotKey() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let delegate = Unmanaged<DweepAppDelegate>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    delegate.state.toggleExpanded()
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            nil
        )
        let hotKeyID = EventHotKeyID(signature: 0x44574550, id: 1) // 'DWEP'
        // keyCode 2 = 'D', controlKey | optionKey
        RegisterEventHotKey(2, UInt32(controlKey | optionKey), hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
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
