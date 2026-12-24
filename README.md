# Dweep

A native, open-source macOS Dynamic Island crafted in **SwiftUI + AppKit**, **Apple `NaturalLanguage`**, and a zero-dependency **Rust static library** (`rust_core`).

**[Landing Page & 60fps Video Demo →](https://zach-al.github.io/dweep/)** · **[Download v1.0.0 (.dmg) →](https://github.com/Zach-al/dweep/releases/latest)**

## Features

- **Hardware-Aligned Concave Island:** Rests invisibly inside the MacBook camera notch (`185 × 32 pt`), expands compact beside-camera ears (`32 pt` height) so your left `Help` menu and status icons stay clear, and blooms beneath on hover with click-through transparency outside the island.
- **Now:**
  - Continuous background playback indicator (YouTube in Chrome/Safari/Arc/Brave/Edge via `IOKit` playback assertions + Apple Events, Spotify, Apple Music) with thumbnails, controls, and animated waveform bars.
  - **Upcoming Calendar Meetings (`EventKit`):** Shows upcoming meeting countdowns right inside **Now** (and compact right-ear badges within 15 minutes) with 1-tap **Join** links.
  - Live CoreAudio Volume slider, Focus Timer (`5m` / `15m` / `25m`), and Mac + connected Bluetooth/HID accessory battery indicators.
- **Volume & Brightness HUD Ears:** Pressing macOS hardware volume or brightness keys surfaces a subtle `1.4s` visual bar neatly beside the camera notch.
- **Trackpad Gestures & Hotkeys:** Two-finger horizontal swipe over the notch switches tabs (or skips tracks in peek mode). Global shortcuts: `⌃⌥D` (Toggle), `⌃⌥V` (Clips), `⌃⌥F` (Drop).
- **Drop:** Drag-and-drop file tray or non-blocking file picker with instant Wi-Fi QR phone transfer (embedded pure-Rust HTTP server) and offline PDF merging (`PDFKit`).
- **Clips:** Semantic clipboard history (`NLEmbedding` + pure-Rust BM25 ranker) supporting text, links (`Open ↗` + tracker stripping for `utm_*`/`fbclid`/`gclid`/`si=`), screenshots/images (with thumbnails & 1-tap `Send to Drop`), `#Hex` color swatches, automatic credential masking (Secret Shield), and optional **Auto-Paste**.
- **Privacy & Preferences:** Launch at Login (`SMAppService`), Preferences sheet inside the notch, and automatic Privacy Shield (`NSWindow.SharingType`) when Zoom, Teams, FaceTime, OBS Studio, or Loom is active.

## Requirements

- macOS 14.0+ (Apple Silicon `arm64`)
- Xcode (for `swiftc` & macOS SDK frameworks)
- Rust & Cargo (`rustc` / `cargo`)

## Install Pre-built DMG

1. Download `Dweep-macOS-arm64.dmg` from [GitHub Releases](https://github.com/Zach-al/dweep/releases/latest) and drag **Dweep** to **Applications**.
2. Since release builds are ad-hoc signed without a paid Apple Developer ID certificate yet, remove the Gatekeeper quarantine flag on first run:

```zsh
xattr -cr /Applications/Dweep.app
open /Applications/Dweep.app
```

## Build & Package DMG

```zsh
git clone https://github.com/Zach-al/dweep.git
cd dweep
./build.sh          # Installs ~/Applications/Dweep.app
./build.sh --dmg    # Also creates build/Dweep-macOS-arm64.dmg
open ~/Applications/Dweep.app
```

CI builds & release `.dmg` artifacts are automated via [GitHub Actions](.github/workflows/release.yml).

## License

[MIT](LICENSE)
