import AppKit

struct NotchMetrics: Equatable {
    let hasHardwareNotch: Bool
    let notchWidth: CGFloat
    let collapsedHeight: CGFloat
    let screenFrame: CGRect

    static let envelopeWidth: CGFloat = 492
    static let envelopeHeight: CGFloat = 272
    static let peekWingWidth: CGFloat = 42 // Keeps top strip tucked tight beside camera; never overlaps menu bar Help
    static let expandedBodyWidth: CGFloat = 452
    static let expandedBodyHeight: CGFloat = 188

    var peekTotalWidth: CGFloat {
        notchWidth + (Self.peekWingWidth * 2)
    }

    static func targetScreen(preferred: NSScreen? = nil) -> NSScreen? {
        if let preferred { return preferred }
        if let hovered = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) {
            if hovered.safeAreaInsets.top > 0 { return hovered }
        }
        return NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    static func measure(for screen: NSScreen? = nil) -> NotchMetrics {
        guard let target = targetScreen(preferred: screen) else {
            return NotchMetrics(
                hasHardwareNotch: false,
                notchWidth: 185,
                collapsedHeight: 32,
                screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
            )
        }
        let safeTop = target.safeAreaInsets.top
        if safeTop > 0,
           let left = target.auxiliaryTopLeftArea,
           let right = target.auxiliaryTopRightArea {
            let cutWidth = max(160, target.frame.width - left.width - right.width)
            return NotchMetrics(
                hasHardwareNotch: true,
                notchWidth: cutWidth,
                collapsedHeight: safeTop,
                screenFrame: target.frame
            )
        }
        return NotchMetrics(
            hasHardwareNotch: false,
            notchWidth: 176,
            collapsedHeight: 30,
            screenFrame: target.frame
        )
    }

    func islandSize(for state: NotchDisplayState, extraExpandedHeight: CGFloat = 0) -> CGSize {
        switch state {
        case .dormant:
            return hasHardwareNotch
                ? CGSize(width: notchWidth, height: collapsedHeight)
                : CGSize(width: 168, height: 28)
        case .peek:
            // Lives strictly inside the 32pt notch bezel row — 0 px below onto full-screen apps!
            return CGSize(width: peekTotalWidth, height: collapsedHeight)
        case .expanded:
            let topStem = hasHardwareNotch ? collapsedHeight : 0
            return CGSize(width: Self.expandedBodyWidth, height: topStem + Self.expandedBodyHeight + extraExpandedHeight)
        }
    }

    /// Screen rect of top bezel strip (dormant: 185×32 hardware cutout; peek/expanded: 269×32 hugging camera).
    func topBezelScreenRect(for state: NotchDisplayState) -> CGRect {
        let w = (state == .dormant) ? (hasHardwareNotch ? notchWidth : 168) : peekTotalWidth
        let h = hasHardwareNotch ? collapsedHeight : 30
        let topOffset: CGFloat = hasHardwareNotch ? 0 : 6
        return CGRect(x: screenFrame.midX - (w / 2.0), y: screenFrame.maxY - h - topOffset, width: w, height: h)
    }

    /// Screen rect of the expanded body strictly beneath the menu bar.
    func expandedBodyScreenRect(extraExpandedHeight: CGFloat = 0) -> CGRect {
        let h = Self.expandedBodyHeight + extraExpandedHeight
        let topEdge = hasHardwareNotch ? (screenFrame.maxY - collapsedHeight) : (screenFrame.maxY - 6)
        return CGRect(x: screenFrame.midX - (Self.expandedBodyWidth / 2.0), y: topEdge - h, width: Self.expandedBodyWidth, height: h)
    }

    func activeLocalStemRect(for state: NotchDisplayState) -> CGRect {
        let w = (state == .dormant) ? (hasHardwareNotch ? notchWidth : 168) : peekTotalWidth
        let h = hasHardwareNotch ? collapsedHeight : 30
        return CGRect(x: (Self.envelopeWidth - w) / 2.0, y: Self.envelopeHeight - h, width: w, height: h)
    }

    func activeLocalBodyRect(for state: NotchDisplayState, extraExpandedHeight: CGFloat = 0) -> CGRect {
        guard state == .expanded else { return activeLocalStemRect(for: state) }
        let w = Self.expandedBodyWidth
        let h = Self.expandedBodyHeight + extraExpandedHeight
        let topY = hasHardwareNotch ? (Self.envelopeHeight - collapsedHeight) : Self.envelopeHeight
        return CGRect(x: (Self.envelopeWidth - w) / 2.0, y: topY - h, width: w, height: h)
    }

    func envelopePanelFrame() -> CGRect {
        let x = screenFrame.midX - (Self.envelopeWidth / 2.0)
        let topOffset: CGFloat = hasHardwareNotch ? 0 : 6
        let y = screenFrame.maxY - Self.envelopeHeight - topOffset
        return CGRect(x: round(x), y: round(y), width: Self.envelopeWidth, height: Self.envelopeHeight)
    }
}
