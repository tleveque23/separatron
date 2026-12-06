# Separatron

A native macOS app that splits a song into tracks (vocals, backing vocals, drums, bass, guitar, piano…), then plays them back together with a waveform, volume, pan, and an on/off switch for each track.

Everything runs on your Mac, with no online service: the AI models run locally on the Apple Silicon GPU.

The app is in English and French. It follows the system language, and you can change it in Settings > General.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img alt="A song split into 12 tracks: the play bar on top, then each track with its switch, volume, pan, and waveform, the drum parts under a Drums group" src="docs/screenshot-light.png">
</picture>

## What it does

- **Library**: import audio files (MP3, WAV, AIFF, M4A, FLAC, CAF) from the menu or by dragging them into the window. A sheet asks for the title, the artist (with the library's artists suggested as you type), and the separation preset, then the separation starts. Edit a song's title and artist (Edit Song, with the library's artists suggested as you type), edit notes in the inspector, search, and delete (with undo).
- **Playlists**: make your own lists in the sidebar, and add songs from a song's menu, by dragging them onto a list, or with the + button of a list, which offers the library songs not in it yet. A song can be in several lists; taking it out of a list keeps it in the library.
- **Separation** with three presets, chosen at import, one song at a time, with progress for each step and cancel. Separate a song again with another preset from the toolbar.
- **Multitrack player**, in sync, with the play bar above the tracks (Space plays and pauses; click or drag in the time ruler or a waveform to move the playhead): volume, pan, an on/off switch (M) and a solo button (S) for each track, all tracks on or off in one click, a master volume under the speaker button, loop, seeking, and playback speed from 50 % to 150 % with the same pitch. Double-click the pan slider to center it. The drum parts (kick, snare…) fold under one Drums row with its own switch.
- **Chords** under the tracks, as the song plays (View > Show Chords, or Settings > General): a lane of chords that scrolls with the playhead, the one playing lit, and a click on a chord jumps to it. They are found on your Mac by [lv-chordia](https://github.com/openmirlab/lv-chordia) in the tracks without vocals and drums, after each separation (a few seconds a song).
- **Lyrics** with their chords above the right words (View > Lyrics, ⌘2): the line being sung lights up word by word and stays in view, and a click on a line plays from it. A small player sits at the bottom, left of the chords: play or pause, the song, the master volume, and the tracks (on, off, solo, volume; ⌘T). The text comes from [LRCLIB](https://lrclib.net) when the song is there (only the title and artist are sent; turn it off in Settings > General), timed on the vocals by [stable-ts](https://github.com/jianfch/stable-ts); otherwise the words are heard in the vocals by Whisper, on your Mac. The first time downloads the Whisper turbo model (1.6 GB); then about 30 s for a 4-minute song.
- **Waveforms** for each track, with zoom (pinch or ⌘+/⌘-) and scrolling.
- **Export** the tracks one by one, or the mix as you hear it, as 24-bit WAV, FLAC, or AAC.
- **Settings**: language, default preset, export format, engine status, downloaded models and the space they use, accent color.

## Presets

| Preset | Tracks | Models | Download on first use |
|---|---|---|---|
| Fast | 6: vocals, drums, bass, guitar, piano, other | HTDemucs 6s | 55 MB |
| Standard | 6: the same, with better vocals | BS-RoFormer, then HTDemucs 6s on the instrumental | 695 MB |
| Maximum | 12: lead vocals, backing vocals, kick, snare, toms, hi-hat, ride, crash, bass, guitar, piano, other | BS-RoFormer, Mel-RoFormer Karaoke, HTDemucs 6s, MDX23C DrumSep | 2 GB |

On an M2 Max, a 4-minute song takes about 30 seconds with Fast. For 5 minutes of music, Standard took just under 7 minutes, and Maximum takes longer still (RoFormer is the slowest model).

## Requirements

- macOS 26 or later, on an Apple Silicon Mac.
- [Homebrew](https://brew.sh) with `uv` and `ffmpeg`:

  ```bash
  brew install uv ffmpeg
  ```

- Xcode 26 or later (or its command line tools) to build.
- About 1 GB for the engine, plus the size of the models you use.

## Install

```bash
git clone git@github.com:tleveque23/separatron.git
cd separatron
./build.sh --open
```

`build.sh` builds the app, signs it (with your Apple Development certificate if you have one, otherwise for this Mac only), and installs it in `~/Applications/Separatron.app`.

On the first separation, the app installs its engine (Python 3.12, PyTorch, and [audio-separator](https://github.com/nomadkaraoke/python-audio-separator), about 1 GB, with `uv`), then downloads the models the preset needs. You can also install it ahead of time in Settings > Engine.

### With Xcode

```bash
open Separatron.xcodeproj
```

The project is generated by [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`. After you add, move, or remove files:

```bash
brew install xcodegen
xcodegen generate
```

The scheme turns off Metal API validation: it stops PyTorch on the GPU.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Import | ⌘O |
| New playlist | ⌘N |
| Add songs to the playlist | ⇧⌘A |
| Remove from playlist | ⌥⌘⌫ |
| Edit song (title and artist) | ⌘I or Return |
| Export | ⌘E |
| Delete song | ⌘⌫ |
| Show in Finder | ⇧⌘R |
| Separate / cancel separation | ⌘↩ / ⌘. |
| Play / pause | Space |
| Go to start | ⌘← |
| Back / forward 5 seconds | ⌥⌘← / ⌥⌘→ |
| Loop | ⌘L |
| Slower / faster / normal speed | ⌘[ / ⌘] / ⌥⌘0 |
| Previous / next track | ⌥↑ / ⌥↓ |
| Turn the chosen track on or off | M |
| Solo the chosen track (again for all) | S |
| Louder / softer | ⌘↑ / ⌘↓ |
| Turn all tracks off | ⌥⇧⌘M |
| Turn all tracks on | ⇧⌘M |
| Show / hide the drum tracks | ⇧⌘D |
| Turn the drum tracks on or off | ⌥⇧⌘D |
| Zoom in / out / whole song | ⌘+ / ⌘- / ⌘0 |
| Show / hide the chords | ⇧⌘K |
| Find the chords again | ⌥⌘K |
| Tracks / lyrics | ⌘1 / ⌘2 |
| Track controls (lyrics) | ⌘T |
| Find the lyrics again | ⌥⌘L |
| Show inspector | ⌥⌘I |

## Where the data lives

Everything is in `~/Library/Application Support/Separatron/`:

- `Separatron.store`: the library (SwiftData).
- `songs/<id>/`: the original file, the tracks as FLAC, and the waveform cache.
- `runtime/`: the Python engine.
- `models/`: the downloaded models (delete them in Settings > Engine).

A deleted song goes to the Trash with its tracks.

## Development

```text
Sources/Separatron/          the SwiftUI app (window, menus, player, engine, export)
Sources/SeparatronKit/       rules and logic with no SwiftUI, tested on their own
Tests/SeparatronKitTests/    unit tests (Swift Testing)
Localization/                the String Catalog (English source, French translations)
Worker/                      the Python script that runs the models
Icon/AppIcon.icon            the icon (Icon Composer)
tools/                       self-test, screenshots, layout checks
```

The app runs `Worker/separatron_worker.py` with the job as JSON. The script runs each step in its own Python process and answers with JSON events, one per line (`Sources/SeparatronKit/WorkerProtocol.swift`). If a step crashes on the GPU, it runs again on the CPU.

```bash
swift test --scratch-path ~/Library/Developer/Separatron/test-build   # unit tests
tools/selftest.sh                                                    # the app's self-test, on a store in /tmp
SEPARATRON_TEST_AUDIO=song.flac tools/selftest.sh                    # with a real separation
tools/snap.sh                                                        # light and dark screenshots
APP_LANGUAGE=fr tools/snap.sh                                        # the same, in French
```

Tests, the self-test, and screenshots never touch the real library.

## Model licenses

Separatron builds on audio-separator, Demucs, lv-chordia, stable-ts, and OpenAI Whisper (MIT license). Lyrics from LRCLIB belong to their authors and are for personal use. Some community models, such as the RoFormer and DrumSep models from Ultimate Vocal Remover, have their own terms: check them before any use other than personal.
