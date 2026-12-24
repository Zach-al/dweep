import AppKit
import SwiftUI

final class NotchHostingContainer: NSView {
    var onHoverChange: ((Bool) -> Void)?
    var onDragHoverChange: ((Bool) -> Void)?
    var onFilesDropped: (([URL]) -> Void)?
    var onHorizontalSwipe: ((Int) -> Void)?
    var onVerticalSwipe: ((Bool) -> Void)?

    var stemHitRect: CGRect = .zero
    var bodyHitRect: CGRect = .zero {
        didSet {
            if bodyHitRect != oldValue {
                updateTrackingAreas()
            }
        }
    }

    private var stemTrack: NSTrackingArea?
    private var bodyTrack: NSTrackingArea?
    private var accumX: CGFloat = 0
    private var accumY: CGFloat = 0
    private var lastSwipeTriggerTime: TimeInterval = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let inStem = stemHitRect.insetBy(dx: -2, dy: -4).contains(point)
        let inBody = bodyHitRect.insetBy(dx: -4, dy: -4).contains(point)
        guard inStem || inBody else { return nil }
        return super.hitTest(point)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let stemTrack { removeTrackingArea(stemTrack) }
        if let bodyTrack { removeTrackingArea(bodyTrack) }

        if !stemHitRect.isEmpty {
            let area = NSTrackingArea(
                rect: stemHitRect.insetBy(dx: -2, dy: -6).intersection(bounds),
                options: [.mouseEnteredAndExited, .activeAlways],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            stemTrack = area
        }
        if !bodyHitRect.isEmpty && bodyHitRect != stemHitRect {
            let area = NSTrackingArea(
                rect: bodyHitRect.insetBy(dx: -4, dy: -4).intersection(bounds),
                options: [.mouseEnteredAndExited, .activeAlways],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            bodyTrack = area
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if event.phase == .began || event.phase == .mayBegin {
            accumX = 0
            accumY = 0
        }
        accumX += event.scrollingDeltaX
        accumY += event.scrollingDeltaY

        let now = Date().timeIntervalSinceReferenceDate
        let absX = abs(accumX)
        let absY = abs(accumY)

        if now - lastSwipeTriggerTime > 0.28 {
            if absX > 24 && absX > absY * 1.35 {
                lastSwipeTriggerTime = now
                let dir = accumX < 0 ? 1 : -1
                accumX = 0
                accumY = 0
                onHorizontalSwipe?(dir)
                return
            }
            // Only intercept fast upward collapse flick on bezel/peek area; preserve vertical ScrollView inside expanded lists
            let inStem = stemHitRect.insetBy(dx: -4, dy: -12).contains(convert(event.locationInWindow, from: nil))
            if inStem && absY > 24 && absY > absX * 1.5 {
                lastSwipeTriggerTime = now
                let swipeUp = accumY < 0
                accumX = 0
                accumY = 0
                onVerticalSwipe?(swipeUp)
                return
            }
        }
        super.scrollWheel(with: event)
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragHoverChange?(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragHoverChange?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragHoverChange?(false)
        let pb = sender.draggingPasteboard
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else {
            return false
        }
        onFilesDropped?(urls)
        return true
    }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchWindowController {
    private let panel: NotchPanel
    private let container: NotchHostingContainer
    private let state: AppState

    init(state: AppState) {
        self.state = state
        let initialFrame = state.metrics.envelopePanelFrame()

        self.panel = NotchPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 8)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.isMovable = false
        panel.hidesOnDeactivate = false

        self.container = NotchHostingContainer(frame: CGRect(origin: .zero, size: initialFrame.size))
        container.autoresizingMask = [.width, .height]
        container.stemHitRect = state.metrics.activeLocalStemRect(for: state.displayState)
        container.bodyHitRect = state.metrics.activeLocalBodyRect(for: state.displayState, extraExpandedHeight: state.extraExpandedHeight)

        let rootView = NotchView(state: state)
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        panel.contentView = container

        container.onHoverChange = { [weak state] inside in
            Task { @MainActor in
                state?.setHovering(inside)
            }
        }
        container.onDragHoverChange = { [weak state] targeted in
            Task { @MainActor in
                state?.handleDragHover(targeted)
            }
        }
        container.onFilesDropped = { [weak state] urls in
            Task { @MainActor in
                state?.handleDroppedFiles(urls)
            }
        }
        container.onHorizontalSwipe = { [weak state] dir in
            Task { @MainActor in
                state?.handleHorizontalSwipe(direction: dir)
            }
        }
        container.onVerticalSwipe = { [weak state] up in
            Task { @MainActor in
                state?.handleVerticalSwipe(up: up)
            }
        }

        state.onWindowLayoutNeeded = { [weak self] in
            self?.syncLayout()
        }
        state.onPrivacyChanged = { [weak self] isPrivate in
            self?.panel.sharingType = isPrivate ? .none : .readOnly
        }
        state.onNeedKeyFocus = { [weak self] in
            guard let self else { return }
            NSApp.activate(ignoringOtherApps: true)
            self.panel.makeKey()
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.state.metrics = NotchMetrics.measure()
                self?.syncLayout()
            }
        }
    }

    func show() {
        panel.orderFrontRegardless()
        syncLayout()
    }

    func syncLayout() {
        let targetFrame = state.metrics.envelopePanelFrame()
        if panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: true)
        }
        container.stemHitRect = state.metrics.activeLocalStemRect(for: state.displayState)
        container.bodyHitRect = state.metrics.activeLocalBodyRect(for: state.displayState, extraExpandedHeight: state.extraExpandedHeight)
    }
}
