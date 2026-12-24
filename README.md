# Dweep

A native, open-source macOS Dynamic Island crafted in **SwiftUI + AppKit**, **Apple `NaturalLanguage`**, and a zero-dependency **Rust static library** (`rust_core`).

## Why Dweep?

- **Zero-overhang hardware notch alignment:** Rests invisibly inside the MacBook hardware camera notch (`safeAreaInsets.top`), expands tight beside-camera ears (`32 pt` height) so your left-side `Help` menu and right-side menu bar icons stay completely clear, and drops cleanly below on hover with click-through transparency outside the island.
- **100% On-Device & Zero Telemetry:** No external LLM API calls, no analytics, and zero third-party Cargo crates.
- **Instant Hover Interaction:** Glide your cursor onto the notch to expand smoothly across **Now**, **Drop**, and **Clips**.

## Modules

- **Now**: Continuous media & browser playback indicator (YouTube in Chrome/Safari/Arc/Brave/Edge via `IOKit` playback assertions + Apple Events, Spotify, Apple Music) with animated waveform bars, live CoreAudio volume/mute bar, inline focus timer, and battery ring.
- **Drop**: Drag-and-drop file tray or non-blocking file picker with instant Wi-Fi QR phone sharing (embedded pure-Rust HTTP server + `CIQRCodeGenerator`) and offline PDF merging (`PDFKit`).
- **Clips**: Semantic clipboard history (`NLEmbedding` + pure-Rust BM25 ranker) supporting text, links (`Open ↗` and automatic tracker cleaning for `utm_*`/`fbclid`/`gclid`/`si=`), copied screenshots/images (with thumbnail previews and 1-tap `Send to Drop`), `#Hex` color swatches, and automatic masking of API keys/tokens via Shannon-entropy Secret Shield.
- **Privacy Shield**: Automatically masks sensitive views and hides from screen sharing (`NSWindow.SharingType`) when Zoom, Microsoft Teams, FaceTime, OBS Studio, or Loom is open.

## Requirements

- macOS 14.0+ (Apple Silicon `arm64`)
- Xcode (for `swiftc` & macOS SDK frameworks)
- Rust & Cargo (`rustc` / `cargo`)

## Build & Run

```zsh
git clone https://github.com/Zach-al/dweep.git
cd dweep
./build.sh
open ~/Applications/Dweep.app
```

`build.sh` runs Rust tests, compiles `libdweep_core.a`, links the native arm64 Swift binary (`AppKit`, `SwiftUI`, `NaturalLanguage`, `CoreImage`, `PDFKit`, `IOKit`, `Carbon`, `CoreAudio`, `AudioToolbox`), ad-hoc codesigns in a clean temp staging folder (avoiding iCloud Desktop FileProvider xattrs), and installs to `~/Applications/Dweep.app`.

## License

[MIT](LICENSE)
