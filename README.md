# Finamp Glass (Android Fork)

> **Notice:** This fork and all of its custom additions are **100% AI built**.

Finamp Glass is an Android-focused fork of [Finamp](https://github.com/finamp-app/finamp), the Jellyfin music client. For the core player features, architecture and documentation, see the original repository at [finamp-app/finamp](https://github.com/finamp-app/finamp).

---

## What this fork adds

- **Glass home screen widget:** a frosted, translucent widget with three layouts: a 1x5 compact pill, a 2x5 full player with recents, and a 2x2 square player without recents. Colours come from the current album art, and the widget resizes smoothly between layouts.
- **Queue source recents:** recent albums, artists and playlists appear in the 2x5 widget. Tapping one starts playback from your Jellyfin server.
- **In-album and playlist search:** filter tracks by title or artist, case-insensitive and debounced.
- **Lyrics fetch fix:** online, lyrics are requested even when Jellyfin reports no lyric stream, and enabled if the server returns any. Offline behaviour is unchanged.
- **Built-in updater:** checks GitHub Releases when the app opens or returns to the foreground, downloads the APK and opens the Android installer. A dismissed banner returns the next time you open the app. Settings has a manual check, and old downloaded APKs are cleaned up after updating.
- **Separate identity:** package `com.unicornsonlsd.finamp.glass`, so it installs alongside regular Finamp.

## Installing and updating

Download `finamp-widget.apk` from the latest release. After the first install, the app updates itself from new releases. Releases are tagged in lowercase, for example `v0.1.4`.

## Status and upstream

Many changes have not been fully tested. Branding, the updater and the widget are specific to this fork. The lyrics fix and in-album search could be offered upstream as separate pull requests.
