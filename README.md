# BitChord Legacy (iOS 12.0+)

A native **UIKit (Swift)** music client inspired by [BitChord](https://github.com/bagumamartin/BitChord) and classic **Apple Music (iOS 12 / iOS 13)**, built from the ground up to run smoothly on **iOS 12.0 through iOS 18+** on both **iPhone** and **iPad** (compatible with **TrollStore**, **AppSync**, and **Sideloadly**).

<img width="4721" height="2851" alt="BitchordLegacy" src="https://github.com/user-attachments/assets/4a18ba41-e3ef-4807-b524-deb742bd3075" />

---

## Highlights & Features

### Classic Apple Music (iOS 12 / 13) Interface — iPhone & iPad
- **True iOS 12.0+ support (`arm64`):** 100% pure UIKit with zero SwiftUI, Combine, or iOS 13–18-only APIs, plus bundled Apple SF Symbols (`@3x`) so it looks like an Apple-made app.
- **Native iPad Layout:** Dedicated left navigation sidebar + two-column Apple Music Now Playing screen (album artwork & playback controls on the left, full-height synced lyrics or queue on the right).
- **Clean Apple Music Library:** Minimalist category links (*Playlists*, *Artists*, *Albums*, *Songs*, *History*, *Downloaded*) with cover art inside every section and a 2-column (4-column on iPad) **Recently Added** artwork grid.
- **Light, Dark & Automatic (System) Themes** + **Bilingual UI (English & Spanish)**.
- **HD Artwork Everywhere:** Automatically upgrades YouTube Music, JioSaavn, and album/artist thumbnails to crisp high-resolution (`1000×1000`) artwork.

### Choose between different iOS player styles
<img width="1481" height="1080" alt="players" src="https://github.com/user-attachments/assets/ac1edc33-3da2-428d-8dbd-4db137acf543" />


### High-Quality Streaming & iOS 12 Native HLS Engine
- **YouTube Music Integration:**
  - Personalized **Listen Now / Home** feed, mood shelves (*Relax*, *Energize*, *Focus*), filtered **Search** (*Songs*, *Albums*, *Artists*, *Playlists*), full **Artist Profiles** (hero banner, Top Songs, Albums, Singles & Related Artists), and Album/Playlist pages.
  - **YouTube Music Account Sign-In:** Syncs your personalized Home feed, Liked Music, History, Saved Albums, Subscribed Artists, and YouTube Music playlists. Uses Google's lightweight `WebLiteSignIn` flow on iOS 12–14 (plus manual Cookie import).
  - **Instant iOS 12–14 Playback (Zero 1-Minute Cutoffs):** Converts YouTube DASH `audio/mp4` streams into an in-memory **Apple fMP4 HLS (`.m3u8`)** playlist from the ~300-byte `sidx` index box, letting CoreMedia start playback immediately with exact duration, instant seeking, and zero connection drops.
- **Built-in JioSaavn 320 kbps AAC Addon:**
  - Automatically upgrades matching tracks to **320 kbps AAC** (resolved in parallel with YouTube Music so there is zero extra startup delay).
  - **Per-Song Permanent Override:** Tap the quality badge or `...` menu on any track to **"Ignore JioSaavn for This Song (Always)"** (or re-enable it anytime).
- **Custom Lossless Addons & Self-Hosted Servers:**
  - Configure and test external sources in **Settings → Addons & Lossless Servers**:
    - BitChord-compatible Addons (`manifest.json`)
    - **Subsonic / Navidrome** servers (direct FLAC / Lossless streaming)
    - Custom JSON / HTTP audio servers

### Apple Music-Inspired Now Playing & Lyrics
- **Dynamic Ambient Mesh Backdrop** sampled from the current album cover (with **Reduce Animations** toggle for older devices).
- **Apple Music Animated Covers:** Plays looping motion album artwork in Now Playing with strict album matching (toggleable in Settings).
- **Fluid Synced Lyrics (`FluidAppleLyricsView`):**
  - Powered by LRCLIB with smooth 60fps top-anchored spring scrolling, active-line glow, and real optical **Gaussian blur** (`CIGaussianBlur`) on upcoming/distant lines.
  - Bottom controls smoothly fade out after 3.5 seconds in Lyrics view (tap the bottom area or the top-left mini artwork to bring them back); manual scrolling temporarily clears blur for easy reading and re-syncs automatically.
- **Playing Next Queue & Infinite Autoplay (`∞`):**
  - Classic Apple Music queue header with **Shuffle**, **Repeat**, and **Infinity Autoplay (`∞`)** pills, optional **Queue History**, and **Don't Repeat Songs in Session**.
  - **Swipe Right on Songs:** Swipe right on any track row to **Play Next** or **Add to Queue** (configurable in Settings).
- **Sleep Timer:** Set a 5 / 15 / 30 / 45 / 60-minute timer or stop at the end of the current track from the player `...` menu.
- **Customizable Player UI:** Toggle technical codec/bitrate badge (*Show Technical Details*), *Hide Volume Bar*, *Dim Inactive Lyrics*, and *Reduce Animations*.

### Stats, Offline & Backups
- **Annual Summary / Replay (*Resumen anual*):** Tracks total listening time, play counts, Top Songs (tap to play), and Top Artists.
- **Offline Downloads & Local Playlists:** Download tracks for offline listening and organize custom local playlists.
- **JSON Backup Export & Import:** Export or restore all settings, favorites, local playlists, listening stats, and per-track JioSaavn overrides as a JSON file.
- **Artwork Cache Management:** View live cache size in MB and clear cached artwork anytime.

---

## Screenshots

<img width="1216" height="1080" alt="screenshots" src="https://github.com/user-attachments/assets/0c68420b-854a-4ae0-b0e5-7f2f1e40f918" />

---

## Installation

1. Download the latest `BitChordLegacy-iOS12-unsigned.ipa` from the [**Releases**](https://github.com/JuaneteMii/BitChordLegacy/releases/latest) page.
2. Install it on your iPhone or iPad (iOS 12.0+) using:
   - **TrollStore** (iOS 14.0 – 17.0)
   - **AppSync Unified** via Filza / Sileo (jailbroken iOS 12+)
   - **Sideloadly** / **AltStore** / **SideStore** / **Signulous** / Any other method you prefer

---

## Building the `.ipa` without Xcode (GitHub Actions)

1. Push to `main` (or trigger **Build iOS 12+ IPA** manually from the **Actions** tab).
2. GitHub Actions generates the Xcode project with **XcodeGen**, compiles the unsigned Release app (`IPHONEOS_DEPLOYMENT_TARGET=12.0`, `arm64`) using **Xcode 16**, ad-hoc signs the binary, and packages `BitChordLegacy-iOS12-unsigned.ipa`.
3. Download **`BitChordLegacy-iOS12-IPA`** from the workflow run's **Artifacts** section.
