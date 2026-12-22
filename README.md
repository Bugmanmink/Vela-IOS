# Vela

A native music player for iPhone, written in SwiftUI (Swift 6, iOS 26 or later). It plays files you import. A later step adds your own Navidrome or Subsonic server.

## Build `Vela.ipa` from Windows

1. Create a new, empty repository on GitHub, with `main` as its default branch.
2. Extract the zip, open the extracted folder and select everything in it, including `.github`, `.gitignore` and `.gitattributes`.
3. On the repository page choose **uploading an existing file**, drag the selection in and commit.
4. Open the **Actions** tab. **Build Vela.ipa** starts by itself.
5. When it finishes, open the run and download **Vela.ipa** under **Artifacts**. It is a plain `.ipa`, not a zip.
6. Import it into ESign, sign it and install it.

If a run fails, download **build-logs** from the same page.

### Runners

| Runner | SDK | When it is used |
| --- | --- | --- |
| `xcode-27` | iOS 27 | Every push |
| `macos-26` | iOS 26 | By itself, if the first runner has no usable Xcode |

GitHub never starts a job whose runner label doesn't exist; it stays queued. If that happens, choose **Actions → Build Vela.ipa → Run workflow** and pick `macos-26`.

## Check it on the phone

Tap the checklist button at the top left of the Songs screen. **Device Checks** reads the app as ESign installed it and reports on background audio, alternate icons and storage. You can switch the icon there too. Then try:

- importing an MP3, M4A, WAV and FLAC
- locking the screen while a song plays, and using the Lock Screen controls
- pulling out an AirPod, and taking a call
- closing and reopening the app
- opening Now Playing from the mini-player, then swiping down to close it
- opening the lyrics, tapping a line, scrolling away and waiting for them to come back
- setting a crossfade in the queue and letting one song run into the next, also with the screen locked
- turning Sing on while a stereo song plays
- making a playlist, adding songs, dragging them into a new order and exporting it

The volume slider only appears on a real iPhone. The Simulator doesn't show it.

## Where your music is

Everything is in the Files app under **On My iPhone → Vela**:

| Item | Contents |
| --- | --- |
| `Library.json` | Songs, playlists, favorites and settings |
| `Library.previous.json` | The save before that, used if the main file is damaged |
| `Audio` | Imported files |
| `Artwork` | Cover art |
| `Lyrics` | Lyrics that have been looked up, so each song is only looked up once |

**Deleting the app deletes this folder.** Copy it somewhere else first if you need to reinstall under a different certificate. Backup and restore inside the app come in step 6.

## Lyrics and the internet

Vela uses lyrics saved inside the audio file if they are synced. Otherwise it asks [LRCLIB](https://lrclib.net), a free lyrics service, and sends the song's title, artist, album and length. That is the only time Vela goes online, and it only happens while the lyrics are open. Your audio never leaves the phone.

Songs with real word timings light up word by word on the beat. For the rest, Vela estimates each word from the time of its line.

## Playback options

These are at the bottom of the queue.

- **AutoPlay** adds songs from your library when the queue runs out. It leans towards the same artist and your favorites, and waits while repeat is on.
- **Crossfade** blends the end of one song into the next, over 2 to 12 seconds.

The **Sing** button in the lyrics turns down whatever is in the center of a stereo mix, which is usually the lead vocal. Other centered instruments get quieter too, and mono songs can't be changed.

## Playlists

Playlists are saved in `Library.json` along with the songs, so they survive a restart. Each one can have a name, an emoji and a cover from your photos. Without a cover, Vela makes one from the songs in it.

The export button makes one zip with the playlist's audio files, numbered in order, and an `.m3u8` playlist that most music apps can open.

## Mindcorpus rules

- Assistant-built playlists need a `ProvenanceReceipt`, and a receipt is only valid for the `vela` space. One from `personal` is rejected, both when it is created and when the library is loaded.
- A receipt holds an entry ID, hashes, a date and an author. It has no field for note text or credentials.
- `Library.json` can be read by anyone with access to the phone's files, so server passwords and tokens must go in the Keychain and never in `AppSettings`.

The app itself never connects to Mindcorpus.

## Layout

```
project.yml               XcodeGen project
.github/workflows         CI
scripts                   Xcode selection, IPA build, tests
tools/make_icons.py       draws the three app icons
Vela/App                  entry point and wiring
Vela/Models               tracks, playlists, receipts, settings
Vela/Storage              library file, library in memory, artwork
Vela/Audio                player, queue, crossfade, AutoPlay, Sing, Lock Screen, audio session
Vela/Services             file import, tags, song matching, playlist export, lyrics
Vela/Features/Library     songs, file picker, cover art
Vela/Features/Player      mini-player, Now Playing, lyrics, queue
Vela/Features/Playlists   playlists, playlist page, editor
Vela/Features/Settings    device checks and app icon
VelaTests                 unit tests
```
