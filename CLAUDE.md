# How we work on Animate

These rules are the same in every Capricorn Labs app repo (Drippy, Roomy, Vector, Inspector, Convertor,
Verbatim, Saltglass, FOREX hub, Animate). Only the app name and paths differ.

## Where things live

- The repo is checked out in René's iCloud project folder:
  `~/Library/Mobile Documents/com~apple~CloudDocs/Projects/Project 028 Animate/Animate/`.
  Never clone or build copies in `~/`, `~/Developer` or `Downloads`.
- Git's database is **outside iCloud** in `~/.animate.git`. The repo's `.git` is a one-line file pointing there
  (`gitdir: /Users/rnessler/.animate.git`). Don't replace it with a `.git` folder. A new clone is moved out with
  `git init --separate-git-dir ~/.animate.git` run in the repo folder.
- Next to the repo, in the project folder: `Builds/` (release zips), `Branding/`, `Docs/` (material not in the repo,
  e.g. `Docs/Samples/` with sample USD files) and `Inbox/` (screenshots and files for René). Build output never goes
  into iCloud.

## Getting code to the Mac

- Work reaches the Mac only as GitHub branches and pull requests. No patch files, no zips.
- René uses GitHub Desktop (Fetch origin, Pull, switch branch).

## Building, testing, running (on the Mac, not on GitHub)

- `scripts/mac.sh build | test | run | install | release | doctor` (see the top of the script).
- René builds in Xcode: open `Animate.xcodeproj`, scheme **Animate**, **My Mac**, ⌘R.
- A pull request is merged after `scripts/mac.sh build` and `scripts/mac.sh test` pass on the Mac with 0 warnings.
- No GitHub Actions for builds or releases. The one GitHub Action (`.github/workflows/test.yml`) runs the
  AnimateKit tests on Linux, so cloud sessions (which have no Swift) can see test results. It does not build the app.

## Animate specifics

- A personal tool: one edition, no App Sandbox. Debug and Release; `scripts/mac.sh install` builds Release.
- Apple silicon, macOS 15 or later (RealityKit's `RealityRenderer` needs macOS 15).
- `Animate/`: the app's sources (a synchronized folder: new files join the target by themselves). Files in
  `Animate/Resources` land flat in `Contents/Resources`, so names must be unique. Built-in music tracks
  (three, royalty-free, source and license noted) go in `Animate/Resources/Music`.
- `AnimateKit/`: local Swift package with the motion paths, export settings and timing. Foundation only (vectors
  are the standard library's `SIMD3<Float>`), so it also builds and tests on Linux; `scripts/mac.sh test` runs it.
- Pipeline: `ModelLoader` (RealityKit, normalizes to radius 1) → `FrameRenderer` (RealityRenderer into a Metal
  texture, copied into the encoder's pixel buffer) → `VideoExporter` (AVAssetWriter, HEVC/H.264) with
  `MusicWriter` (AAC, trimmed and faded). The preview uses the same `FrameRenderer`.
- The plan: https://claude.ai/artifact/DrrQ3jhXCWLT1edKkFcLPU
- App text is US English (Center, Color, Gray).
