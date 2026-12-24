import SwiftUI

// MARK: - Alcove-Aligned Concave Hardware Notch & Under-Notch Card Shape
struct DynamicNotchIslandShape: Shape {
    var topStemWidth: CGFloat
    var topStemHeight: CGFloat
    var earRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topStemWidth, bottomRadius) }
        set {
            topStemWidth = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let isPureTopStrip = topStemHeight <= 1 || h <= topStemHeight + 4

        if isPureTopStrip {
            let ear = min(earRadius, w * 0.14, h * 0.45)
            let br = min(bottomRadius, (w - ear * 2) * 0.45, h * 0.48)
            var p = Path()
            if ear > 0.5 {
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: w, y: 0))
                p.addCurve(to: CGPoint(x: w - ear, y: ear), control1: CGPoint(x: w - ear * 0.58, y: 0), control2: CGPoint(x: w - ear, y: ear * 0.42))
                p.addLine(to: CGPoint(x: w - ear, y: h - br))
                p.addQuadCurve(to: CGPoint(x: w - ear - br, y: h), control: CGPoint(x: w - ear, y: h))
                p.addLine(to: CGPoint(x: ear + br, y: h))
                p.addQuadCurve(to: CGPoint(x: ear, y: h - br), control: CGPoint(x: ear, y: h))
                p.addLine(to: CGPoint(x: ear, y: ear))
                p.addCurve(to: CGPoint(x: 0, y: 0), control1: CGPoint(x: ear, y: ear * 0.42), control2: CGPoint(x: ear * 0.58, y: 0))
                p.closeSubpath()
            } else {
                p.addRoundedRect(in: rect, cornerSize: CGSize(width: br, height: br), style: .continuous)
            }
            return p
        }

        let sw = min(topStemWidth, w)
        let stemL = (w - sw) / 2.0
        let stemR = (w + sw) / 2.0
        let neckY = topStemHeight
        let excessSide = (w - sw) / 2.0
        let ear = min(earRadius, max(0, excessSide * 0.45))
        let shoulderR = min(18, excessSide * 0.55, (h - neckY) * 0.42)
        let br = min(bottomRadius, w * 0.42, (h - neckY) * 0.48)

        var p = Path()
        p.move(to: CGPoint(x: stemL, y: 0))
        p.addLine(to: CGPoint(x: stemR, y: 0))
        p.addCurve(to: CGPoint(x: stemR - ear, y: ear), control1: CGPoint(x: stemR - ear * 0.58, y: 0), control2: CGPoint(x: stemR - ear, y: ear * 0.42))
        p.addLine(to: CGPoint(x: stemR - ear, y: max(ear, neckY - 6)))
        p.addQuadCurve(to: CGPoint(x: min(w - shoulderR, stemR + 10), y: neckY), control: CGPoint(x: stemR - ear, y: neckY))
        p.addLine(to: CGPoint(x: w - shoulderR, y: neckY))
        p.addQuadCurve(to: CGPoint(x: w, y: neckY + shoulderR), control: CGPoint(x: w, y: neckY))
        p.addLine(to: CGPoint(x: w, y: h - br))
        p.addQuadCurve(to: CGPoint(x: w - br, y: h), control: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: br, y: h))
        p.addQuadCurve(to: CGPoint(x: 0, y: h - br), control: CGPoint(x: 0, y: h))
        p.addLine(to: CGPoint(x: 0, y: neckY + shoulderR))
        p.addQuadCurve(to: CGPoint(x: shoulderR, y: neckY), control: CGPoint(x: 0, y: neckY))
        p.addLine(to: CGPoint(x: max(shoulderR, stemL - 10), y: neckY))
        p.addQuadCurve(to: CGPoint(x: stemL + ear, y: max(ear, neckY - 6)), control: CGPoint(x: stemL + ear, y: neckY))
        p.addLine(to: CGPoint(x: stemL + ear, y: ear))
        p.addCurve(to: CGPoint(x: stemL, y: 0), control1: CGPoint(x: stemL + ear, y: ear * 0.42), control2: CGPoint(x: stemL + ear * 0.58, y: 0))
        p.closeSubpath()
        return p
    }
}

// MARK: - Live Spectrum Bars
struct EqualizerBarsView: View {
    let isPlaying: Bool
    let tint: Color
    let barCount: Int
    let height: CGFloat

    init(isPlaying: Bool, tint: Color = .white, barCount: Int = 4, height: CGFloat = 13) {
        self.isPlaying = isPlaying
        self.tint = tint
        self.barCount = barCount
        self.height = height
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isPlaying)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.0) {
                ForEach(0..<barCount, id: \.self) { idx in
                    let phase = Double(idx) * 1.18 + 0.4
                    let wave = isPlaying
                        ? (0.28 + 0.72 * abs(sin(t * (3.6 + Double(idx % 3) * 0.9) + phase)))
                        : 0.22
                    Capsule(style: .continuous)
                        .fill(tint.gradient)
                        .frame(width: 2.4, height: max(3, height * wave))
                }
            }
            .frame(height: height)
        }
    }
}

// MARK: - Apple-Clean Translucent Slider
struct CapsuleSliderView: View {
    let value: Double
    let tint: Color
    let onChanged: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let clamped = min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(tint.gradient).frame(width: max(5, w * clamped))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        onChanged(min(1, max(0, drag.location.x / w)))
                    }
            )
        }
        .frame(height: 5)
    }
}

// MARK: - Main Apple Dynamic Island Surface
struct NotchView: View {
    @ObservedObject var state: AppState
    @Namespace private var tabNS
    @FocusState private var searchFocused: Bool

    private var metrics: NotchMetrics { state.metrics }

    private var currentSize: CGSize {
        metrics.islandSize(for: state.displayState, extraExpandedHeight: state.extraExpandedHeight)
    }

    private var earRadius: CGFloat {
        guard metrics.hasHardwareNotch else { return 0 }
        return (state.displayState == .dormant) ? 0 : 7
    }

    private var bottomRadius: CGFloat {
        switch state.displayState {
        case .dormant: return metrics.hasHardwareNotch ? 8 : 14
        case .peek: return 11
        case .expanded: return 22
        }
    }

    private var mediaTint: Color {
        if let np = state.nowPlaying, np.sourceLabel.contains("YouTube") {
            return Color(red: 1.0, green: 0.28, blue: 0.34)
        }
        if state.nowPlaying?.appName == "Spotify" {
            return Color(red: 0.18, green: 0.86, blue: 0.45)
        }
        return Color(red: 0.34, green: 0.82, blue: 0.98)
    }

    private var bezelRimTint: Color {
        if state.activeHUD != nil { return .white }
        if state.isDropTargeted || state.dropURLString != nil { return .cyan }
        if state.privacyShield { return .purple }
        if state.nowPlaying?.isPlaying == true { return mediaTint }
        return .white
    }

    var body: some View {
        let sz = currentSize
        let stemWidth = (state.displayState == .dormant) ? metrics.notchWidth : metrics.peekTotalWidth
        let stemHeight = metrics.hasHardwareNotch ? metrics.collapsedHeight : 0

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                DynamicNotchIslandShape(
                    topStemWidth: stemWidth,
                    topStemHeight: stemHeight,
                    earRadius: earRadius,
                    bottomRadius: bottomRadius
                )
                .fill(Color.black)
                .overlay(
                    DynamicNotchIslandShape(
                        topStemWidth: stemWidth,
                        topStemHeight: stemHeight,
                        earRadius: earRadius,
                        bottomRadius: bottomRadius
                    )
                    .stroke(
                        LinearGradient(
                            colors: [
                                bezelRimTint.opacity(state.displayState == .dormant ? 0.0 : (state.displayState == .expanded ? 0.28 : 0.18)),
                                Color.white.opacity(state.displayState == .dormant ? 0.0 : 0.06)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: state.displayState == .dormant ? 0 : 0.6
                    )
                )
                .shadow(
                    color: Color.black.opacity(state.displayState == .expanded ? 0.58 : 0),
                    radius: state.displayState == .expanded ? 20 : 0,
                    y: state.displayState == .expanded ? 9 : 0
                )

                VStack(spacing: 0) {
                    if state.displayState == .dormant {
                        dormantSurface
                            .frame(height: metrics.collapsedHeight)
                    } else if state.displayState == .peek {
                        cameraEarsRow
                            .frame(width: metrics.peekTotalWidth, height: metrics.collapsedHeight)
                    } else {
                        if metrics.hasHardwareNotch {
                            cameraEarsRow
                                .frame(width: metrics.peekTotalWidth, height: metrics.collapsedHeight)
                        }
                        expandedBody
                            .padding(.horizontal, 14)
                    }
                }
            }
            .frame(width: sz.width, height: sz.height)
            .clipped()

            Spacer(minLength: 0)
        }
        .frame(width: NotchMetrics.envelopeWidth, height: NotchMetrics.envelopeHeight, alignment: .top)
        .animation(.spring(response: 0.34, dampingFraction: 0.80), value: state.displayState)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: state.activeTab)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: state.showingSettings)
        .animation(.spring(response: 0.28, dampingFraction: 0.80), value: state.dropQRImage != nil)
        .onChange(of: searchFocused) { _, focused in
            state.isSearchFocused = focused
            if focused {
                state.onNeedKeyFocus?()
            }
        }
        .onChange(of: state.displayState) { _, newState in
            if newState != .expanded {
                searchFocused = false
                state.isSearchFocused = false
            }
        }
    }

    // MARK: - 1. Dormant
    private var dormantSurface: some View {
        ZStack {
            if !metrics.hasHardwareNotch {
                HStack(spacing: 6) {
                    Circle().fill(statusDotColor).frame(width: 6, height: 6)
                    Text("Dweep")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private var statusDotColor: Color {
        if state.dropURLString != nil { return .cyan }
        if state.nowPlaying?.isPlaying == true { return mediaTint }
        if state.timerRunning { return .mint }
        return .white.opacity(0.45)
    }

    // MARK: - 2. Beside-Camera Ears (32pt bezel height, supports Volume/Brightness HUD, Media, Timer, Meeting)
    private var cameraEarsRow: some View {
        let earInner = max(24, NotchMetrics.peekWingWidth - 8)
        return HStack(spacing: 0) {
            ZStack {
                if let hud = state.activeHUD {
                    switch hud {
                    case .volume(let val, let muted):
                        Image(systemName: muted || val < 0.02 ? "speaker.slash.fill" : (val < 0.45 ? "speaker.wave.1.fill" : "speaker.wave.3.fill"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(muted ? .red : .white)
                    case .brightness:
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.yellow)
                    }
                } else if let art = state.albumArt {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 19, height: 19)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                } else if let np = state.nowPlaying {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(mediaTint.opacity(0.26))
                        .frame(width: 19, height: 19)
                        .overlay(
                            Image(systemName: np.sourceLabel.contains("YouTube") ? "play.fill" : "music.note")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(mediaTint)
                        )
                } else if state.timerRunning {
                    Image(systemName: "timer")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.cyan)
                        .symbolEffect(.pulse)
                } else if state.meetingBadgeUrgent {
                    Image(systemName: "calendar")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.orange)
                } else {
                    Circle().fill(statusDotColor).frame(width: 7, height: 7)
                }
            }
            .frame(width: earInner, height: metrics.collapsedHeight, alignment: .center)
            .padding(.leading, 8)

            Color.clear
                .frame(width: metrics.notchWidth, height: metrics.collapsedHeight)

            ZStack {
                if let hud = state.activeHUD {
                    let frac: Double = {
                        switch hud {
                        case .volume(let v, let m): return m ? 0 : Double(v)
                        case .brightness(let b): return Double(b)
                        }
                    }()
                    let barTint: Color = {
                        switch hud {
                        case .volume(_, let m): return m ? .red : .white
                        case .brightness: return .yellow
                        }
                    }()
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.2)).frame(width: 28, height: 4)
                        Capsule().fill(barTint).frame(width: max(3, 28 * min(1, max(0, frac))), height: 4)
                    }
                } else if let np = state.nowPlaying, np.isPlaying {
                    EqualizerBarsView(isPlaying: true, tint: mediaTint, barCount: 4, height: 13)
                } else if state.timerRunning {
                    Text(formatTime(state.timerRemaining))
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.cyan)
                        .contentTransition(.numericText())
                } else if state.meetingBadgeUrgent, let m = state.nextMeeting {
                    Text(m.shortBadgeText)
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.orange)
                } else {
                    Image(systemName: state.battery.isCharging ? "bolt.fill" : "battery.75")
                        .font(.system(size: 10))
                        .foregroundStyle(state.battery.isCharging ? .green : .white.opacity(0.8))
                }
            }
            .frame(width: earInner, height: metrics.collapsedHeight, alignment: .center)
            .padding(.trailing, 8)
        }
        .contentShape(Rectangle())
    }

    // MARK: - 3. Expanded Body
    private var expandedBody: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(NotchTab.allCases) { tab in
                        let isSelected = !state.showingSettings && state.activeTab == tab
                        Button {
                            searchFocused = false
                            state.selectTab(tab)
                        } label: {
                            HStack(spacing: 4.5) {
                                Image(systemName: tab.symbol)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .symbolEffect(.bounce, value: isSelected ? tab : nil)
                                Text(tab.rawValue)
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                if tab == .shelf && !state.droppedFiles.isEmpty {
                                    Circle().fill(.cyan).frame(width: 4, height: 4)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .foregroundStyle(isSelected ? .white : .white.opacity(0.55))
                            .background {
                                if isSelected {
                                    Capsule(style: .continuous)
                                        .fill(Color.white.opacity(0.16))
                                        .matchedGeometryEffect(id: "ACTIVE_TAB_PILL", in: tabNS)
                                }
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .onHover { state.hoverSwitchTab(tab, inside: $0) }
                    }
                }
                .padding(2)
                .background(Color.white.opacity(0.06))
                .clipShape(Capsule(style: .continuous))

                Spacer()

                HStack(spacing: 4) {
                    Button { state.isPinnedOpen.toggle() } label: {
                        Image(systemName: state.isPinnedOpen ? "pin.fill" : "pin")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(state.isPinnedOpen ? .white : .white.opacity(0.55))
                            .frame(width: 22, height: 20)
                            .background(state.isPinnedOpen ? Color.white.opacity(0.22) : Color.white.opacity(0.07))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Keep open")

                    Button {
                        searchFocused = false
                        state.toggleSettings()
                    } label: {
                        Image(systemName: state.showingSettings ? "gearshape.fill" : "gearshape")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(state.showingSettings ? .cyan : .white.opacity(0.55))
                            .frame(width: 22, height: 20)
                            .background(state.showingSettings ? Color.cyan.opacity(0.22) : Color.white.opacity(0.07))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Preferences")

                    Button { state.setPrivacy(!state.privacyShield) } label: {
                        Image(systemName: state.privacyShield ? "eye.slash.fill" : "eye.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(state.privacyShield ? .purple : .white.opacity(0.55))
                            .frame(width: 22, height: 20)
                            .background(state.privacyShield ? Color.purple.opacity(0.24) : Color.white.opacity(0.07))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Hide from Screen Sharing")

                    Button {
                        searchFocused = false
                        state.forceCollapse()
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.62))
                            .frame(width: 22, height: 20)
                            .background(Color.white.opacity(0.07))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 7)

            ZStack {
                if state.showingSettings {
                    settingsView
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)), removal: .opacity))
                } else {
                    switch state.activeTab {
                    case .now:
                        nowTab
                            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)), removal: .opacity))
                    case .shelf:
                        shelfTab
                            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)), removal: .opacity))
                    case .clip:
                        clipTab
                            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)), removal: .opacity))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.bottom, 10)
    }

    // MARK: - Settings View
    private var settingsView: some View {
        ScrollView {
            VStack(spacing: 5.5) {
                settingToggleRow(
                    icon: "power",
                    title: "Launch at Login",
                    isOn: Binding(get: { state.launchAtLogin }, set: { _ in state.toggleLaunchAtLogin() })
                )
                settingToggleRow(
                    icon: "cursorarrow.motionlines",
                    title: "Expand Island on Hover",
                    isOn: $state.expandOnHover
                )
                settingToggleRow(
                    icon: "speaker.wave.2.fill",
                    title: "Volume & Brightness Notch HUD",
                    isOn: $state.hudPopupsEnabled
                )
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 16)
                    Text("Auto-Paste Clicked Clips")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    if state.autoPasteClips && !state.accessibilityTrusted {
                        Button("Enable Access") {
                            _ = SystemSensors.isAccessibilityTrusted(prompt: true)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.orange.opacity(0.24))
                        .foregroundStyle(.orange)
                        .clipShape(Capsule())
                    }
                    Toggle("", isOn: Binding(get: { state.autoPasteClips }, set: { _ in state.toggleAutoPaste() }))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 16)
                    Text("Calendar Meetings")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    if state.calendarAuthorized {
                        Label("Connected", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.green)
                    } else {
                        Button("Connect") { state.connectCalendar() }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.14))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func settingToggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 16)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Now Tab
    private var nowTab: some View {
        VStack(spacing: 6.5) {
            HStack(spacing: 10) {
                let isVideo = state.nowPlaying?.isVideo == true
                let artW: CGFloat = (isVideo && state.albumArt != nil) ? 64 : 44
                ZStack {
                    if let art = state.albumArt {
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: artW, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(mediaTint.opacity(0.22))
                            .frame(width: 44, height: 44)
                        Image(systemName: isVideo ? "play.rectangle.fill" : "music.note")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(mediaTint)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(state.nowPlaying?.title ?? "Nothing Playing")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let bid = state.nowPlaying?.needsAutomationPermissionForBundle {
                        Button {
                            state.requestBrowserPermission(bundleID: bid)
                        } label: {
                            Text("Enable video title access →")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(mediaTint)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(state.nowPlaying?.subtitle ?? "Play YouTube, Music, or Spotify")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if let np = state.nowPlaying {
                    HStack(spacing: 9) {
                        Button { state.controlMedia("prev") } label: {
                            Image(systemName: "backward.fill").font(.system(size: 11.5))
                        }.buttonStyle(.plain)

                        Button { state.controlMedia("toggle") } label: {
                            Image(systemName: np.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 22))
                                .contentTransition(.symbolEffect(.replace))
                        }.buttonStyle(.plain)

                        Button { state.controlMedia("next") } label: {
                            Image(systemName: "forward.fill").font(.system(size: 11.5))
                        }.buttonStyle(.plain)
                    }
                    .foregroundStyle(.white)
                }
            }
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.075)))

            // Optional Upcoming Calendar Duo Strip
            if let meeting = state.nextMeeting {
                HStack(spacing: 7) {
                    Image(systemName: "calendar")
                        .font(.system(size: 10))
                        .foregroundStyle(state.meetingBadgeUrgent ? .orange : .cyan)
                    Text(meeting.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    Text("· \(meeting.statusLabel())")
                        .font(.system(size: 10))
                        .foregroundStyle(state.meetingBadgeUrgent ? .orange : .white.opacity(0.55))
                    Spacer()
                    if let joinURL = meeting.joinURL {
                        Button {
                            NSWorkspace.shared.open(joinURL)
                        } label: {
                            Label("Join", systemImage: "video.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(Color.green.opacity(0.28))
                                .foregroundStyle(.green)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)))
            }

            HStack(spacing: 7) {
                HStack(spacing: 6) {
                    if let np = state.nowPlaying, np.duration > 0 {
                        Text(formatTime(Int(np.position)))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.5))
                        CapsuleSliderView(value: np.progress, tint: mediaTint) { frac in
                            state.seekMediaFraction(frac)
                        }
                        Text(formatTime(Int(np.duration)))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.5))
                    } else {
                        Button { state.toggleMute() } label: {
                            Image(systemName: volumeIcon)
                                .font(.system(size: 10.5))
                                .foregroundStyle(state.isMuted ? .red : .white.opacity(0.8))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.plain)

                        CapsuleSliderView(value: state.isMuted ? 0 : Double(state.systemVolume), tint: .white) { frac in
                            state.setSystemVolume(Float(frac))
                        }

                        Text("\(state.isMuted ? 0 : Int(round(state.systemVolume * 100)))%")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: 36)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.07)))

                HStack(spacing: 4) {
                    Button { state.timerRunning.toggle() } label: {
                        Image(systemName: state.timerRunning ? "pause.fill" : "timer")
                            .font(.system(size: 10))
                            .foregroundStyle(state.timerRunning ? .cyan : .white.opacity(0.75))
                    }.buttonStyle(.plain)

                    Text(formatTime(state.timerRemaining))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())

                    ForEach([5, 15, 25], id: \.self) { m in
                        Button("\(m)") { state.setSprintMinutes(m) }
                            .buttonStyle(.plain)
                            .font(.system(size: 8.5, weight: .semibold))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 2)
                            .background(state.timerTotalSeconds == m * 60 ? Color.white.opacity(0.22) : Color.white.opacity(0.07))
                            .foregroundStyle(.white.opacity(0.85))
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.07)))

                HStack(spacing: 4) {
                    Image(systemName: state.battery.isCharging ? "bolt.fill" : "battery.100")
                        .font(.system(size: 9.5))
                        .foregroundStyle(state.battery.isCharging ? .green : .white.opacity(0.8))
                    Text("\(state.battery.percent)%")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    if let bt = state.peripheralBattery {
                        Text("· \(bt.percent)%")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.cyan.opacity(0.85))
                            .help("\(bt.name): \(bt.percent)%")
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.07)))
            }
        }
    }

    private var volumeIcon: String {
        if state.isMuted || state.systemVolume < 0.02 { return "speaker.slash.fill" }
        if state.systemVolume < 0.35 { return "speaker.wave.1.fill" }
        if state.systemVolume < 0.72 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    // MARK: - Drop Tab
    private var shelfTab: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button { state.openFilePicker() } label: {
                    Label("Add Files", systemImage: "plus")
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.15))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }.buttonStyle(.plain)

                Button {
                    if state.dropURLString == nil { state.startQRShare() } else { state.stopQRShare() }
                } label: {
                    Label(state.dropURLString == nil ? "Share to Phone" : "Stop", systemImage: "qrcode")
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(state.dropURLString != nil ? Color.cyan.opacity(0.28) : Color.white.opacity(0.10))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(state.droppedFiles.isEmpty && state.dropURLString == nil)

                if state.droppedFiles.filter({ $0.pathExtension.lowercased() == "pdf" }).count >= 2 {
                    Button { state.mergeDroppedPDFs() } label: {
                        Label("Combine PDFs", systemImage: "doc.on.doc")
                            .font(.system(size: 10.5, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.10))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }.buttonStyle(.plain)
                }

                Spacer()

                if let banner = state.shelfBanner {
                    Text(banner)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.cyan)
                        .lineLimit(1)
                }

                if !state.droppedFiles.isEmpty {
                    Button { state.clearShelf() } label: {
                        Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                    }.buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                ScrollView {
                    if state.droppedFiles.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: state.isDropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                                .font(.system(size: 16))
                                .foregroundStyle(state.isDropTargeted ? .cyan : .white.opacity(0.42))
                            Text("Drop files here or click Add Files to hold or send to phone")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.58))
                        }
                        .frame(maxWidth: .infinity, minHeight: 88)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(state.isDropTargeted ? Color.cyan : Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        )
                    } else {
                        VStack(spacing: 4) {
                            ForEach(state.droppedFiles, id: \.self) { url in
                                HStack(spacing: 6) {
                                    Image(systemName: url.pathExtension.lowercased() == "pdf" ? "doc.richtext.fill" : "doc.fill")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.white.opacity(0.75))
                                    Text(url.lastPathComponent)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        NSWorkspace.shared.activateFileViewerSelecting([url])
                                    } label: {
                                        Image(systemName: "folder").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                                    }.buttonStyle(.plain)
                                    Button { state.removeShelfFile(url) } label: {
                                        Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))
                                    }.buttonStyle(.plain)
                                }
                                .padding(.vertical, 4.5)
                                .padding(.horizontal, 8)
                                .background(Color.white.opacity(0.07))
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let qr = state.dropQRImage, let url = state.dropURLString {
                    VStack(spacing: 3) {
                        Image(nsImage: qr)
                            .resizable()
                            .interpolation(.none)
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        Button("Copy Link") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(url, forType: .string)
                            state.shelfBanner = "Link copied"
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(.cyan)
                    }
                    .padding(5)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    // MARK: - Clips Tab
    private var clipTab: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                    TextField("Search clipboard…", text: $state.clipQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.white)
                        .focused($searchFocused)
                    if !state.clipQuery.isEmpty {
                        Button { state.clipQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.09))
                .clipShape(Capsule())
                .contentShape(Capsule())
                .onTapGesture {
                    searchFocused = true
                    state.onNeedKeyFocus?()
                }

                Button { state.ingestCurrentClipboard() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 22, height: 22)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Capture current clipboard")

                Button { state.clearUnpinnedClips() } label: {
                    Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                        .frame(width: 22, height: 22).background(Color.white.opacity(0.08)).clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Clear unpinned items")
            }

            if state.privacyShield {
                Text("Clipboard hidden while screen sharing is active.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.purple)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.purple.opacity(0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if state.visibleClips.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: state.clipQuery.isEmpty ? "doc.on.clipboard" : "magnifyingglass")
                        .font(.system(size: 17))
                        .foregroundStyle(.white.opacity(0.35))
                    Text(state.clipQuery.isEmpty ? "Copy any text, link, screenshot, or #color to see it here." : "No matching clipboard items.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(state.visibleClips.prefix(20)) { item in
                            let isCopied = state.copiedClipID == item.id
                            HStack(spacing: 7) {
                                HStack(spacing: 7) {
                                    if let thumb = state.thumbnailForClip(item) {
                                        Image(nsImage: thumb)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 24, height: 24)
                                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    } else if item.classification.kind == "color", let hexCol = colorFromHex(item.text) {
                                        Circle()
                                            .fill(hexCol)
                                            .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.7))
                                            .frame(width: 14, height: 14)
                                    } else {
                                        Text(friendlyKindLabel(item.classification))
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(item.classification.is_secret ? Color.purple.opacity(0.32) : Color.white.opacity(0.12))
                                            .foregroundStyle(.white.opacity(0.92))
                                            .clipShape(Capsule())
                                    }

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.classification.is_secret ? "Private credential hidden" : item.text)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(.white.opacity(item.classification.is_secret ? 0.65 : 0.94))
                                            .lineLimit(1)
                                        Text(relativeTime(item.ts))
                                            .font(.system(size: 8.5))
                                            .foregroundStyle(.white.opacity(0.40))
                                    }

                                    Spacer(minLength: 2)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    state.copyClipToPasteboard(item)
                                }

                                if isCopied {
                                    Label(state.autoPasteClips ? "Pasted" : "Copied", systemImage: "checkmark")
                                        .font(.system(size: 9, weight: .semibold))
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 2.5)
                                        .background(Color.green.opacity(0.28))
                                        .foregroundStyle(.green)
                                        .clipShape(Capsule())
                                } else {
                                    if item.classification.kind == "url" {
                                        Button { state.openClipURL(item) } label: {
                                            Image(systemName: "arrow.up.right")
                                                .font(.system(size: 9, weight: .semibold))
                                                .padding(4.5)
                                                .background(Color.white.opacity(0.11))
                                                .foregroundStyle(.white)
                                                .clipShape(Circle())
                                        }.buttonStyle(.plain)
                                        .help("Open link")
                                    }

                                    if item.imagePath != nil || item.classification.kind == "path" {
                                        Button { state.sendClipToDrop(item) } label: {
                                            Image(systemName: "qrcode")
                                                .font(.system(size: 9, weight: .medium))
                                                .padding(4.5)
                                                .background(Color.cyan.opacity(0.22))
                                                .foregroundStyle(.cyan)
                                                .clipShape(Circle())
                                        }.buttonStyle(.plain)
                                        .help("Send to Drop")
                                    }

                                    if let firstAct = item.classification.actions.first {
                                        Button(friendlyActionLabel(firstAct.label)) {
                                            state.applyClipAction(firstAct.id, on: item)
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 9, weight: .medium))
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 2.5)
                                        .background(Color.white.opacity(0.10))
                                        .foregroundStyle(.white.opacity(0.9))
                                        .clipShape(Capsule())
                                    }
                                }

                                Button { state.togglePin(item) } label: {
                                    Image(systemName: item.pinned ? "pin.fill" : "pin")
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(item.pinned ? .yellow : .white.opacity(0.32))
                                }.buttonStyle(.plain)

                                Button { state.deleteClip(item) } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(.white.opacity(0.38))
                                }.buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(isCopied ? Color.green.opacity(0.10) : Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let fb = state.actionFeedback {
                Text(fb)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.green)
                    .lineLimit(1)
            }
        }
    }

    private func friendlyKindLabel(_ cls: PayloadClassification) -> String {
        if cls.is_secret { return "Protected" }
        switch cls.kind {
        case "url": return "Link"
        case "image": return "Image"
        case "color": return "Color"
        case "json": return "Data"
        case "dna", "protein", "smiles": return "Sequence"
        case "path": return "Path"
        default: return "Note"
        }
    }

    private func colorFromHex(_ raw: String) -> Color? {
        let hex = raw.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard let int = UInt64(hex, radix: 16) else { return nil }
        let r, g, b: Double
        if hex.count == 6 {
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        } else if hex.count == 3 {
            r = Double(((int >> 8) & 0xF) * 17) / 255.0
            g = Double(((int >> 4) & 0xF) * 17) / 255.0
            b = Double((int & 0xF) * 17) / 255.0
        } else {
            return nil
        }
        return Color(red: r, green: g, blue: b)
    }

    private func relativeTime(_ ts: Int64) -> String {
        let diff = max(0, Int(Date().timeIntervalSince1970) - Int(ts))
        if diff < 60 { return "Just now" }
        if diff < 3600 { return "\(diff / 60)m ago" }
        if diff < 86400 { return "\(diff / 3600)h ago" }
        return "\(diff / 86400)d ago"
    }

    private func friendlyActionLabel(_ raw: String) -> String {
        raw.replacingOccurrences(of: "Clean Trackers", with: "Clean Link")
            .replacingOccurrences(of: "Format JSON", with: "Format")
    }

    private func formatTime(_ secs: Int) -> String {
        String(format: "%02d:%02d", secs / 60, secs % 60)
    }
}
