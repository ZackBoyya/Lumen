# Lumen

**Lumen** is a cross-platform (Android & iOS), ad-free YouTube Music client built with Flutter, inspired by BitChord and featuring an Apple Music-inspired UI/UX.

---

## Features

- **YouTube Music Discovery & Streaming:** Browse home feed recommendations and search songs, albums, artists, and playlists via the YouTube Music InnerTube API (`dio`), with direct audio-only stream resolution (`Opus` / `AAC-LC`) through `youtube_explode_dart` and automatic URL refresh when streams expire.
- **Background Audio Engine:** Powered by `just_audio`, `audio_service`, and `audio_session` for lock-screen/Control Center controls, Bluetooth metadata, audio focus handling, gapless playback (`ConcatenatingAudioSource`), configurable crossfade (0–12s), playback speed (0.5x–2.0x), and a sleep timer.
- **Apple Music-Inspired UI/UX:**
  - Frosted-glass bottom navigation bar and floating mini-player (`BackdropFilter` + `ImageFilter.blur`) with swipe left/right to skip tracks.
  - Expandable Now Playing sheet with swipe-down to minimize and an animated 3-blob blurred mesh gradient driven by dynamic album artwork colors (`palette_generator`).
- **Time-Synced Lyrics:** Fetches LRC lyrics from [LRCLIB](https://lrclib.net/) with active-line spring scaling, softly blurred inactive lines, auto-scroll, and tap-to-seek.
- **Interactive Queue & Telemetry:** Drag-to-reorder and swipe-to-remove queue management, plus a **Stats for Nerds** modal showing live codec, bitrate, sample rate, stream source, and buffer health.
- **Offline Library & Local Storage:** Persists liked songs, custom playlists, listening history, and offline audio downloads in SQLite via `drift`, with `shared_preferences` for playback settings.

---

## Project Structure

```text
lib/
├── core/
│   ├── models/          # Track, PlaylistModel, HomeSection, SearchResults
│   ├── network/         # Dio HTTP clients & InnerTube context
│   ├── router/          # go_router 3-tab shell + NowPlaying overlay
│   ├── theme/           # Design tokens & palette_generator extractor
│   └── widgets/         # Frosted-glass containers & cached artwork
├── data/
│   ├── innertube/       # InnerTube API service, parsers & stream resolver
│   ├── local/           # Drift SQLite database & SharedPreferences settings
│   ├── lyrics/          # LRCLIB API client & LRC timestamp parser
│   └── repositories/    # MusicRepository, LibraryRepository & Riverpod providers
├── features/
│   ├── home/            # Listen Now feed & carousels
│   ├── library/         # Playlists, Liked Songs, Downloads, History & Local Files
│   ├── player/          # FloatingMiniPlayer, NowPlayingScreen, Lyrics, Queue & Stats
│   └── search/          # Instant search & browse categories
└── player/              # AudioPlayerHandler (audio_service + just_audio)
```

---

## Prerequisites

- **Flutter SDK** (`>= 3.50.1` / Dart `>= 3.14.0`)
- **Android:** Android Studio / Android SDK (minSdk `23`, target/compile SDK configured by Flutter)
- **iOS (macOS only):** Xcode + CocoaPods

---

## How to Run

1. **Install dependencies:**
   ```bash
   flutter pub get
   ```

2. **Generate Drift database code (if you modify `lib/data/local/database.dart`):**
   ```bash
   dart run build_runner build --delete-conflicting-outputs
   ```

3. **Verify static analysis and tests:**
   ```bash
   flutter analyze
   flutter test
   ```

4. **Run on a connected device or emulator:**
   - **Android:**
     ```bash
     flutter run -d android
     ```
   - **iOS (macOS):**
     ```bash
     cd ios && pod install && cd ..
     flutter run -d ios
     ```

5. **Build release binaries:**
   - **Android APK:**
     ```bash
     flutter build apk --release
     ```
   - **iOS IPA (macOS):**
     ```bash
     flutter build ios --release
     ```
