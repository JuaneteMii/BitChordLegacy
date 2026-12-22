# BitChord Legacy (iOS 12.0+)
A native **UIKit (Swift)** music client inspired by BitChord and Apple Music, built from the ground up to run on **iOS 12.0 and later** (compatible with **AppSync**, **TrollStore**, and Sideloadly).

<img width="4721" height="2851" alt="banner" src="https://github.com/user-attachments/assets/af7f7bed-4930-4729-b10e-d2aba54d86b2" />


## Features
- **True iOS 12.0+ support (arm64):** 100% UIKit with zero SwiftUI or iOS 13–18-only APIs.
- **High-quality YouTube Music:** Home & Explore feeds, filtered search (Songs, Albums, Artists, Playlists), album/playlist detail screens, automatic Up Next radio queue, and multi-client high-bitrate AAC (`audio/mp4`) stream resolution.
- **Lossless Addon & Custom Servers (BitChord-style):** Configure and test external servers in **Settings → Servidores y Addons**:
  - BitChord-compatible Addons (`manifest.json`)
  - **Subsonic / Navidrome** servers (direct FLAC / Lossless streaming)
  - Custom JSON / HTTP audio servers
  - Enabled lossless/addon sources are tried first, with automatic fallback to YouTube Music.
- **Full-featured player:** Background audio playback, Lock Screen / Control Center / AirPlay controls, dynamic blurred artwork backdrop, audio quality badges (`LOSSLESS` / `HIGH · AAC`), time-synced lyrics via LRCLIB, editable queue, favorites, custom local playlists, and offline downloads.

## Building the `.ipa` without Xcode (GitHub Actions)
1. Push to `main` (or trigger **Build iOS 12+ IPA** manually from the **Actions** tab).
2. GitHub Actions compiles the unsigned Release app on `macos-15` using **Xcode 16** (`IPHONEOS_DEPLOYMENT_TARGET=12.0`).
3. Download **`BitChordLegacy-iOS12-IPA`** from the workflow run's **Artifacts** section.
4. Install `BitChordLegacy-iOS12-unsigned.ipa` on your device with **TrollStore**, **AppSync** (Filza/Sileo), or **Sideloadly**.
