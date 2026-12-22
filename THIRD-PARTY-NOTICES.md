# Third-party notices

Separatron is under the MIT license (`LICENSE`). It includes the work of others, each under its own
license. The app carries these files in `Separatron.app/Contents/Resources/Licenses`.

## Bundled with the app

| What | Used for | License | File |
|---|---|---|---|
| [chords-db](https://github.com/tombatossals/chords-db) | Guitar chord shapes | MIT | `Licenses/chords-db.txt` |
| [uv](https://github.com/astral-sh/uv) | Installs the separation engine | MIT or Apache 2.0 | `Licenses/uv-MIT.txt` |

The app is otherwise built with Apple's frameworks only, and has no other dependency.

## Installed by the engine, not part of the app

The engine downloads these from PyPI or their own sites when it is installed, each under its own license:
Python, PyTorch, audio-separator, Demucs, lv-chordia, Beat This!, stable-ts and OpenAI Whisper (MIT or BSD),
FFmpeg (LGPL or GPL, from imageio-ffmpeg), yt-dlp (Unlicense) and Deno (MIT). The guitars are split with
MVSep Mega 53 Stems by Roman Solovyev (ZFTurbo), downloaded from the releases of
[Music-Source-Separation-Training](https://github.com/ZFTurbo/Music-Source-Separation-Training) (MIT; the model's
own terms aren't stated). Some separation models, such as
the RoFormer and DrumSep models from Ultimate Vocal Remover, have their own terms: check them before any use
other than personal.

## Formats written by the app

The Audacity export writes the project format of [Audacity](https://www.audacityteam.org) (GPL), and the
SoundCraft export the session format of [SoundCraft](https://github.com/storytold/soundcraft) (MIT or
Apache 2.0). Separatron writes them with its own code; no code of either app is included. Audacity is a
trademark of Muse Group, named here only to say which files the app writes.
