# Amek Music Slayer

A skinnable music player for Windows and iOS built with Flutter and libmpv (media_kit). It has synced lyrics that you can control the song from, 10-star ratings with Rank-off battles, playlists, a 10-band EQ, a bit-perfect mode, and wacky skins.

## Build on Windows

```
flutter pub get
flutter test
flutter build windows --release
```

The app is at `build\windows\x64\runner\Release\amek_music_slayer.exe`.

## iPhone build (free, through GitHub Actions)

1. On GitHub, open **Actions › iOS build (unsigned .ipa) › Run workflow**. Pushing a tag like `v1.0` also starts it.
2. When it finishes, about 10 to 15 minutes later, download the **AmekMusicSlayer-ios-unsigned** artifact and unzip it to get `AmekMusicSlayer-unsigned.ipa`.
3. Install it with [Sideloadly](https://sideloadly.io) on Windows:
   - Install iTunes and iCloud from Apple's website (not the Microsoft Store versions), then plug in the iPhone and tap **Trust**.
   - Drag the `.ipa` into Sideloadly, enter your Apple ID and press **Start**.
   - On the iPhone, open **Settings › General › VPN & Device Management**, then trust your Apple ID.
   - On iOS 16 and later, turn on **Settings › Privacy & Security › Developer Mode** and restart.
4. With a free Apple ID the app expires after **7 days**. Re-sign it with Sideloadly, which keeps your data. A free Apple ID can have up to 3 sideloaded apps.

## Lyrics and song info sources

Lyrics come from LRCLIB (synced), AZLyrics and lyrics.ovh. Genius, Lyrics.com and SongLyrics are included too, but those sites currently block apps. Song info comes from MusicBrainz and Deezer. The musical key comes from GetSongBPM.com, which needs your own free API key; enter it in Settings and never commit it.
