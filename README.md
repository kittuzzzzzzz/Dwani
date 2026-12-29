<div align="center">

<img src="assets/images/dwani_logo.png" alt="Spotune logo" width="120" />

# Spotune

*Formerly Dwani — same app, new name and icon. Your library, downloads, and settings carry over.*

**Your music, from everywhere — one beautiful player.**

A cross-platform music player built with Flutter that brings YouTube Music,
JioSaavn, and Spotify together with crossfade, offline downloads, lyrics,
and listening stats.

[![Latest release](https://img.shields.io/github/v/release/kittuzzzzzzz/Dwani)](https://github.com/kittuzzzzzzz/Dwani/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/kittuzzzzzzz/Dwani/total)](https://github.com/kittuzzzzzzz/Dwani/releases)

</div>

## Download

Get the latest version from **[GitHub Releases](https://github.com/kittuzzzzzzz/Dwani/releases/latest)**:

| Platform | File |
| --- | --- |
| Android (most phones) | `spotune-vX.Y.Z-arm64-v8a.apk` |
| Android (older 32-bit) | `spotune-vX.Y.Z-armeabi-v7a.apk` |
| Android (any) | `spotune-vX.Y.Z-universal.apk` |
| Windows | `Spotune-X.Y.Z-x64-Setup.exe` (installer) or `spotune-vX.Y.Z-windows-x64.zip` (portable) |
| iOS | `spotune-vX.Y.Z-ios-unsigned.ipa` (unsigned — sideload with AltStore/Sideloadly or similar) |

Every release includes `SHA256SUMS.txt` so you can verify your download.

## Features

### Sources
- **YouTube Music** — search, home feed, playlists, and your library (sign in optional)
- **JioSaavn** — browse and play with your JioSaavn account
- **Spotify** — connect with OAuth (PKCE) to access your Spotify library and playlists (read-only; playback streams via matched sources)
- **Lossless module support** — plug in a user-configured lossless source

### Playback
- **Live Radio** — internet FM via the public [Radio Browser](https://www.radio-browser.info) directory: Malayalam FM first, popular Indian stations, search by name/language/country, favorites and recently played, ICY now-playing titles where stations send them, and a LIVE badge with no seeking (your queue is restored when you stop)
- **Autoplay & radio** — the music keeps going with related tracks
- **Automix & crossfade** — smooth, equal-power transitions between songs
- **Audio Pipeline** — the whole signal chain in one screen: normalization, equalizer presets (incl. Malayalam Melody and Wide) with custom bands, Spatial / 3D Audio (Android Virtualizer, per player session) and loudness enhancer on Android, per-artist EQ memory, crossfade/automix, and sleep fade
- **Loudness normalization** — loud and quiet tracks balanced automatically (Quiet / Balanced / Loud targets)
- **Sleep timer** — fade out gently over 10/30/60 seconds, or stop at the end of the current song
- **Lyrics** — synced lyrics from multiple providers, with animated cover art
- **Karaoke mode** — full-screen sing-along from the lyrics view: word/line-synced highlighting with auto-scroll and tap-a-line seek, Manglish (romanized Malayalam) script modes, plain-lyrics fallback, and an EQ-based Vocal Reduce toggle on Android (cuts the vocal mids; not true vocal removal). No microphone needed
- **Background playback** with lock-screen / notification controls, plus home-screen widgets

### Downloads & offline
- Download songs for offline listening, with integrity-checked transfers
- **Smart Downloads** — automatically keeps your liked songs downloaded (Wi-Fi only option, storage limit, least-recently-played cleanup)
- **Offline Mode** — browse and play your downloads with no connection, automatically or manually

### Insights & polish
- **Listening Stats** — top songs and artists, listening time, and when you listen, month by month
- **In-app updater** — updates are fetched over HTTPS and verified with SHA-256 before installing
- **Private by design** — sign-in tokens and cookies are kept in secure storage (Keychain / Keystore), never in plain text, and excluded from backups

## Build from source

Requirements: [Flutter](https://docs.flutter.dev/get-started/install) (stable channel, Dart SDK `^3.14.2`) and, for Android, Java 21.

```bash
git clone https://github.com/kittuzzzzzzz/Dwani.git
cd Dwani
flutter pub get
flutter run
```

Release builds:

```bash
flutter build apk --release --split-per-abi   # Android
flutter build windows --release               # Windows (on Windows)
flutter build ios --release --no-codesign     # iOS unsigned (on macOS)
```

Run the tests with `flutter test` and static analysis with `flutter analyze`.

## Tech stack

- **Flutter / Dart** with Provider for state management
- **just_audio** + **audioplayers** playback engines, **audio_service** / **audio_session** for background audio
- **flutter_secure_storage** for credentials, **connectivity_plus** for offline detection
- GitHub Actions builds Android APKs, the Windows installer/portable zip, and the unsigned iOS IPA for every release

## Project structure

```
lib/
  main.dart        App entry point
  models/          Data models
  providers/       Playback and app state (Provider)
  screens/         Home, search, library, now playing, stats, sign-in…
  services/        Source integrations, downloads, lyrics, updater…
  theme/           App theming
  widgets/         Shared UI components
test/              Unit and widget tests
```

## Notes

- Spotune is an unofficial client and is not affiliated with YouTube, JioSaavn, or Spotify. You need your own accounts to sign in; streaming availability depends on those services.
- Sign-in uses each service's own login page inside the app. For security, only the services' real sign-in hosts are allowed, so "Continue with Google/Facebook" buttons inside the JioSaavn/Spotify sign-in pages are blocked — use email/password or OTP there.
- The iOS build is unsigned, so it must be sideloaded; it is not available on the App Store.

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.
