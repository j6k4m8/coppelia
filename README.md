<h1 align=center>Coppelia</h1>
<p align="center">
  A native macOS, iOS, Android, and Linux app for Jellyfin music libraries (Windows coming soon).
</p>
<p align="center">
  <img src="https://img.shields.io/badge/Platform-macOS-333333?style=for-the-badge&logo=apple&logoColor=white" alt="macOS Platform"/> &nbsp;
  <img src="https://img.shields.io/badge/Platform-Android-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Android Platform"/> &nbsp;
  <img src="https://img.shields.io/badge/Platform-iOS-000000?style=for-the-badge&logo=ios&logoColor=white" alt="iOS Platform"/> &nbsp;
  <img src="https://img.shields.io/badge/Platform-Linux-FCC624?style=for-the-badge&logo=linux&logoColor=black" alt="Linux Platform"/> &nbsp;
  <br />
  <img alt="GitHub Downloads (all assets, all releases)" src="https://img.shields.io/github/downloads/j6k4m8/coppelia/total?style=for-the-badge&logo=github"> &nbsp;
  <img src="https://img.shields.io/badge/Framework-Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter Framework"/>&nbsp;
</p>

---

> [!IMPORTANT]
> **I'm looking for users who are interested in testing the app for Android so I can list it on the Play Store. If you're interested, please reach out to coppelia-android-test@matelsky.com :)**

---

Coppelia is a cross-platform app designed for Jellyfin music libraries. I built it because I couldn't find an app that was:

-   native / low-resource
-   beautiful
-   open source

If you desire other bulletpoints than these, please share and help make Coppelia better!

## Screenshots

For more screenshots and info about themes, see [the wiki](https://github.com/j6k4m8/coppelia/wiki/Themes).

### macOS

<img width="512"  alt="themes" src="https://github.com/user-attachments/assets/4fd0ced0-f558-4cdb-81c6-1fc27e76b2be" />

### Mobile (iOS + Android)

|                             |                            |                                                                                      |                                                                                      |
| --------------------------- | -------------------------- | ------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------ |
| ![](docs/iPhone-Auth.png)   | ![](docs/iPhone-Cache.png) | ![](https://github.com/user-attachments/assets/ca1209c1-5a98-4280-a71a-3f0618c2a234) | ![](https://github.com/user-attachments/assets/201e392a-bb47-47a2-997b-29fc17a0fc06) |
| ![](docs/iPhone-Tracks.png) | ![](docs/Android-Home.png) | ![](docs/Android-Tracks.png)                                                         | ![](https://github.com/user-attachments/assets/c90fcac9-9b07-4de7-bbac-95a381fce5bf) |

## Features

-   Jellyfin authentication with support for multiple servers and accounts
-   Fast library browsing and search (albums, artists, genres, playlists)
-   Playlist management with create, rename, delete, add/remove tracks, and drag reordering
-   Audio playback with queue controls, play-next, and clear-queue
    -   macOS Now Playing integration + media key shortcuts
-   Gapless playback between tracks
-   Repeat playback (track or queue)
-   Android lockscreen + notification media controls with artwork
-   Linux desktop support (GTK)
-   Chromecast audio casting on Android (Google build), iOS, macOS, Linux, and Windows
    -   Local cached audio is served through a desktop HTTP media proxy
    -   Playback position, seeking, queue controls, and local handoff are supported
-   Favorite and unfavorite tracks/albums/artists
-   Playback resume that restores your last track and position when you reopen the app
-   Configurable home shelves, sidebar sections, and layout choices
-   Appearance controls: theme mode, font family, font scale, and layout density
-   Accent color presets, custom hex, and now playing palette theming
-   A–Z track browsing with quick alphabet jump
-   Shuffle playback for albums, artists, genres, and playlists
-   Jump in random picks with auto-refresh
-   Full-screen Now Playing view with immersive artwork
-   Mobile gestures: Now Playing swipes + edge-swipe sidebar
-   Cached playlists/tracks/audio with size reporting and cache management
-   Pin tracks, albums, and artists for offline playback via context menus
-   Download manager with per-item progress, prioritization, and Wi-Fi rules
-   Offline library sections for pinned albums, artists, playlists, and tracks
-   Offline mode toggle that switches the UI to cached-only content
-   Album/artist header actions for favorites and offline pinning
-   Optional auto-download of favorited items for offline playback (Wi-Fi only toggle)
-   Artwork fallbacks and rich detail views with context actions
-   Smart Lists (self-updating local playlists)
-   **NO ELECTRON 🫦**

## Downloads & Installation

For macOS 12+, the iOS 15+ Simulator, Linux, and Android, you can download Coppelia from [the Releases page](https://github.com/j6k4m8/coppelia/releases).

### macOS

You will need to allow Coppelia to run from _System Preferences > Security & Privacy > General_, as it is not yet notarized by Apple. Alternatively from the terminal, you can run:

```bash
xattr -d com.apple.quarantine /path/to/Coppelia.app
```

### Android

Install [Coppelia from F-Droid](https://f-droid.org/packages/com.matelsky.coppelia/) or download an APK from [GitHub Releases](https://github.com/j6k4m8/coppelia/releases). Most phones use `arm64-v8a`.

-   The standard APKs match the F-Droid builds and run without Google Play services.
-   For Chromecast, choose `Coppelia-android-google-<architecture>.apk` (available starting with 0.2.0). These builds require Google Play services.

To build locally, `flutter build apk --release --split-per-abi` produces the standard APKs. For the Google build, use a disposable checkout because the following commands change the pubspec and lockfile.

```sh
flutter pub get --enforce-lockfile
flutter pub remove --offline android_no_cast
flutter build apk --release --flavor google --split-per-abi
```

### iOS

You will need to sideload the app using Xcode or a tool like AltStore for now...

### Linux

#### Arch Linux & Derivatives (AUR)

> [!info]
> This section covers the `-bin` package. For the most up-to-date version, you can also use the `-git` package, which compiles directly from the source.
> Please note that some Linux-specific quirks may occur, as I do not currently have access to a physical machine for testing.

Using **yay**:

```bash
yay -S coppelia-bin
```

Using **paru**

```
paru -S coppelia-bin
```

Other Distributions

You can download Coppelia directly from the official Releases page.

## Keyboard Shortcuts

All shortcuts are configurable in the Settings screen. `^` indicates the Cmd key on macOS, and the Ctrl key on Windows/Linux.

| Action               | Keyboard Shortcut             |
| -------------------- | ----------------------------- |
| Play / Pause         | Media Play/Pause Key/Spacebar |
| Next Track           | Media Next Track Key          |
| Previous Track       | Media Previous Track Key      |
| Focus Search Field   | `^` + `K`                     |
| Clear Search Field   | `Esc`                         |
| Open Settings Screen | `^` + `,`                     |

## Roadmap

-   Windows support (**can you help test**??)
-   AirPlay support
-   Your idea here?

## Smart Lists

Smart Lists are self-updating, local playlists powered by rules.
See [`docs/Smart-Lists.md`](docs/Smart-Lists.md) for the full guide and query language.

<img width="954" height="942" alt="image" src="https://github.com/user-attachments/assets/f7738de4-ce38-4c22-a4f4-2619ea1ecb49" />

## Track List Styles

| Default Track Card                                                                   | Table Row Item                                                                       |
| ------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------ |
| ![](https://github.com/user-attachments/assets/387a5e10-0a83-474e-a5b5-84cfdd580c83) | ![](https://github.com/user-attachments/assets/2a121f2a-ad77-4c11-8459-d351d1a6f3e7) |

---

## Developing

-   macOS: `docs/Developing-macOS.md`
-   iOS (Simulator): `docs/Developing-iOS.md`
-   Android (Emulator/Device): `docs/Developing-Android.md`
-   Linux: `docs/Developing-Linux.md`

## Notes

-   The Jellyfin server URL should be your base URL (for example `https://jellyfin.example.com`).
-   Cached audio is stored using Flutter's cache manager to speed up repeat playback.
