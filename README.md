# Animate

A personal macOS app (Swift/SwiftUI) that turns a USD model, such as a PCB exported from Inspector or an
enclosure, into a short product video. Drop a `.usdz`, `.usd`, `.usda` or `.usdc` file, pick the duration,
motion path, music and output format, and export. Default output: HEVC (H.265) 4K (3840 × 2160) at 30 fps.

Frames are rendered offline, one at a time, with RealityKit and fed straight into the hardware HEVC encoder,
so every frame is clean however fast the Mac is.

## Layout

- `Animate.xcodeproj`: the Mac app project (open it in Xcode, scheme Animate, ⌘R).
- `Animate/`: the SwiftUI app: drop zone, preview, settings, renderer and exporter.
- `AnimateKit/`: a Swift package with the motion paths (turntable, orbit, pendulum, fly-over, hero reveal, top-down tilt, spiral rise), export settings and
  timing, with tests. Foundation only, so it also builds on Linux.
- `Support/Info.plist`: Info.plist additions (USD document types).

```sh
cd AnimateKit
swift test
```

## Using the app

- Drop a USD file on the window or the Dock icon, or File › Open (⌘O).
- Settings on the right: duration (3 to 60 s), motion path, Loop (on: the movie ends where it starts and repeats seamlessly; off: the path plays once), music (none, a built-in track, a track from the
  music folder set in Settings, or any file), format (HEVC (H.265) 4K, HEVC (H.265) 1080p, or the older H.264 1080p), frame rate (30 or
  60 fps), background color, and "File is Z-up" for CAD files that lie on their back.
- Container: .mp4 (plays everywhere) or .mov (QuickTime, best for Final Cut Pro and Keynote). With
  "Transparent background" on (HEVC only), the movie is always a .mov, because only .mov keeps HEVC's
  transparency.
- Metadata: a Logo switch (pick a PNG, PDF or SVG; it sits in the lower right corner) and a Copyright
  switch with its text (lower left corner, also written into the movie's copyright field).
- Animate opens with the settings you used last. If the music file is gone, Track goes back to None.
- The preview on the left renders with the same renderer as the export; drag the slider or press Play.
- Export Movie… (⌘E) asks where to save, renders every frame and shows the movie in Finder.

## Built-in music

The files in `Animate/Resources/Music` are listed in the Track menu under Built-in, by file name. To add or replace
a track, change the files there and this table.

| Track | Composer | Source | License |
|---|---|---|---|
| Infinite Wonder | Kevin MacLeod | FreePD.com | CC0 1.0 |
| Inventing Flight | Bryan Teoh | FreePD.com | CC0 1.0 |
| Patron Saint of Heists | Bryan Teoh | FreePD.com | CC0 1.0 |

FreePD.com closed in 2025; the files come from the copy at https://github.com/SoundSafari/cc0-1.0-music. Its FAQ
([copy](https://a.ocv.me/pub/stuff/music/freepd/README.md)) allows use in software, including apps that make movies.
Each file is the first 62 seconds of the track (a movie is at most 60), set to about -16 LUFS so the tracks are
equally loud. The 2 seconds of silence at the start of Infinite Wonder are removed.

## Building on the Mac

From Terminal, in the repo folder, the same commands as in every Capricorn Labs app:

| Command | What it does |
|---|---|
| `scripts/mac.sh build` | Debug build, prints the warning count |
| `scripts/mac.sh test` | unit tests (AnimateKit) |
| `scripts/mac.sh run` | Debug build, then opens the app |
| `scripts/mac.sh install` | Release build, copied to `/Applications` |
| `scripts/mac.sh release` | signed archive, zip into `Builds/` next to the repo |
| `scripts/mac.sh doctor` | checks the folder layout |

Build output goes to `~/Library/Developer/Xcode/DerivedData/Animate-mac`, never into iCloud. How the repo is
set up on the Mac (iCloud project folder, Git database in `~/.animate.git`, GitHub Desktop) is in `CLAUDE.md`.
