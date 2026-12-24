# Separatron

[Version française plus bas](#francais) · **Website: [tleveque23.github.io/separatron](https://tleveque23.github.io/separatron/)**

> **On Windows or Linux?** Separatron is also available for Windows and Linux (and macOS), rewritten in Rust: [Separatron (Rust)](https://github.com/tleveque23/separatronRust).

A native macOS app that splits a song into tracks (vocals, backing vocals, drums, bass, guitar, piano…), then plays them back together with a waveform, volume, pan, and an on/off switch for each track.

Everything runs on your Mac, with no online service: the AI models run locally on the Apple Silicon GPU.

The app is in English and French. It follows the system language, and you can change it in Settings > General.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img alt="Fast Car by Tracy Chapman split into 6 tracks: the play bar on top with the tempo (104 BPM), then each track with its switch, solo button, volume, pan, and waveform, the Metronome track under them, the level meter at the right, and the chord lane at the bottom" src="docs/screenshot-light.png">
</picture>

## What it does

- **Library**: import audio files (MP3, WAV, AIFF, M4A, FLAC, CAF) from the menu or by dragging them into the window. A sheet asks for the title, the artist (with the library's artists suggested as you type), and the separation preset, then the separation starts. Edit a song's title and artist (Edit Song, with the library's artists suggested as you type), edit notes in the inspector, search, sort, and delete (with undo). The + button over the list offers a file or a YouTube link; the sort button (or View > Sort By) sorts the songs by date added, title, artist, or duration, and Recent always shows the newest first. On import, a CD track number in front of the file name ("01 Song") is left out.
- **Import from YouTube** (File > Import from YouTube, ⇧⌘O): paste the link of a song on YouTube Music or YouTube, and Separatron downloads the best audio YouTube offers with [yt-dlp](https://github.com/yt-dlp/yt-dlp), then imports and separates it. AAC is kept as it is; Opus becomes a FLAC file, with no quality lost. To get Premium quality and songs that need an account, choose in Settings > Engine the browser where you're signed in to YouTube. yt-dlp is installed in the engine at the first download and updates itself once a day. Downloading is for your personal use only, as YouTube's terms require.
- **Playlists**: make your own lists in the sidebar, and add songs from a song's menu, by dragging them onto a list, or with the + button of a list, which offers the library songs not in it yet. A song can be in several lists; taking it out of a list keeps it in the library.
- **Separation** with three presets, chosen at import, one song at a time, with progress for each step and cancel. Separate a song again with another preset from the toolbar.
- **Multitrack player**, in sync, with the play bar above the tracks (Space plays and pauses; click or drag in the time ruler or a waveform to move the playhead): volume, pan, an on/off switch (M) and a solo button (S) for each track, all tracks on or off in one click, a master volume under the speaker button that goes up to 200 % for a song recorded too softly (a limiter keeps it from crackling, and a double-click puts it back at 100 %), a level meter at the right of the tracks (green, yellow near the top, red when it is too loud, with a light that stays red two seconds), loop, seeking, and playback speed from 50 % to 150 % with the same pitch. Double-click the pan slider to center it. The drum parts (kick, snare…) fold under one Drums row with its own switch. Right-click a track to rename it (or double-click its name; exports use the name too), or to take it out of its group and put it back.
- **Split the guitars**: once a song is separated, the icon beside the Guitar track (⌥⇧⌘G) makes an acoustic track and an electric track of it, and a remainder for what belongs to neither, so nothing is lost. The song stays playable meanwhile, and the guitars can be joined again at any time.
- **Chords** under the tracks, as the song plays (View > Show Chords, or Settings > General): a lane of chords that scrolls with the playhead, the one playing lit, and a click on a chord jumps to it. Every box shows its whole name: a short chord with a long name, like Cmaj7, gets a wider box. They are found on your Mac by [lv-chordia](https://github.com/openmirlab/lv-chordia) in the tracks without vocals and drums, after each separation (a few seconds a song).
- **Chord diagrams** under the tracks, with the chords shown (View > Show Chord Diagrams, or their checkbox): how to play each chord on the guitar, live, the chord playing in the middle and the ones before and after fading on each side. Drag the top edge to make them bigger; with a capo, the shapes you play. The shapes come from [chords-db](https://github.com/tombatossals/chords-db) (MIT).
- **Change a chord**: double-click it to pick the right one, go through its positions on the neck, or draw your own, barre included (see below).
- **Tempo, loop, and metronome**: the song's tempo in BPM in the player bar, found on your Mac by [Beat This!](https://github.com/CPJKU/beat_this) after each separation; click it to set another one (typed, halved, doubled, or tapped). Drag on the time ruler to loop a part, on the beats; I and O set its ends. The **Loop** checkbox in the play bar turns it off and on: the part stays on the ruler, dimmed, until Clear Loop (⇧⌘L, or a right-click on the ruler). A Metronome track under the others clicks on the beats, with its volume and its sound, in time at any speed.
- **Change the key**: play a song up to 6 semitones higher or lower at the same speed, live, with the drums as they were; the chords follow everywhere (see below).
- **Count-in** (its checkbox right of the playhead slider, or ⌥⇧⌘B): 4, 3, 2, 1 with drumsticks before the song starts, a large number over the page, one bar or two at the song's tempo and the speed you play it.
- **Chord grid** (⌘3): the chords in a grid of beats and bars, with the song's sections (Intro, Verse, Chorus…) that you can split, merge, move, and rename, and a PDF to print (see below).
- **Lyrics with chords**, timed on the Mac's GPU, in a mode of their own (see below), with a **capo** for each song: the chords then show the shapes to play.
- **Tuner** (Tools > Tuner, ⇧⌘T, or the tuning fork in the toolbar) for guitar and ukulele, from [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428): 16 tunings, finds the string you play, a needle in cents, and a bell when it is in tune. It listens to the microphone or an audio interface only while its window is open.
- **Waveforms** for each track, with zoom (pinch or ⌘+/⌘-) and scrolling.
- **Export** the tracks one by one, or the mix as you hear it, as 24-bit WAV, FLAC, or AAC. Or open them in another audio app: an **Audacity** project (.aup3 for Audacity 3 and 4, or .aup4) or a **SoundCraft** session, a track for each with the mixer's volume and pan, and the chords and lyrics as labels or markers.
- **What’s New** opens by itself the first time a newer version starts (Help > What’s New in Separatron), and the app tells you at launch when a new version is out, with the list of what it brings.
- **Settings**: language, show the chords, look for the lyrics online, default preset, export format, engine status, downloaded models and the space they use, accent color.

## Change the key

The **Key** button in the toolbar (or Song > Raise Key and Lower Key, ⌥⇧⌘↑ and ⌥⇧⌘↓) plays the song up to 6 semitones higher or lower, at the same speed, as it plays: to sing it in your range, or to play it with easier chords. The menu names the key when the chords tell it, and ⌥⇧⌘0 goes back to the original one. The drums keep their pitch, so they still sound like drums.

Every chord you see is then the one you hear: in the chord lane, the diagrams, the grid, the lyrics, the editor and the PDFs, which print the change under the title. It works with a capo too: the chords show the shapes to play. Exports are in the new key, or in the original one if you untick the box. Each song keeps its own key, and its files don't change.

<img alt="Fast Car played two semitones higher: the Key button in the toolbar shows the change, and the chords and their diagrams are those of the new key" src="docs/key-dark.png">

## Split the guitars

Once a song is separated, click the icon beside the **Guitar** track (or Track > Split the Guitars…, ⌥⇧⌘G). It becomes a group, **Guitars**, with an **Acoustic** track and an **Electric** track, and a **Remainder** for what belongs to neither when it can be heard: together they are exactly the Guitar track again. The song stays playable while it works: about two minutes for a 5-minute song on a recent Mac, longer on a computer without a graphics card. The first time, the model is downloaded (about 100 MB). The icon beside **Guitars** joins them again.

It tells the sort of guitar, not who plays: two electric guitars stay together, and when only one sort is found, Separatron says so and leaves the track as it is.

<img alt="Mother by Pink Floyd with its guitars split: the Guitars row, open, with an Acoustic, an Electric and a Remainder track under it, each with its switch, solo button, volume, pan and waveform" src="docs/guitars-dark.png">

**Names and groups.** Right-click any track to rename it (exports use the name), or to take it out of its group, Drums or Guitars: it gets its own row under the group, and the same menu puts it back. Groups can be renamed too.

## Chord diagrams

Show the chords (⇧⌘K), then tick **Chord Diagrams** under the tracks (or View > Show Chord Diagrams, ⇧⌘G): each chord's guitar diagram, live. The chord playing is in the middle; the ones before and after fade on each side, and the row slides to the next chord as it starts. Drag the top edge to make the diagrams bigger, and click one to go to that chord. With a capo, they show the shapes you play.

<img alt="Chord diagrams on Fast Car, in dark mode: under the tracks, the Chord Diagrams checkbox, then the guitar diagrams of the chords, the one playing in the middle and the others fading on each side, above the chord lane" src="docs/chord-diagrams-dark.png">

### Change a chord

Not the right chord, or another way to play it? **Double-click a chord** in the lane at the bottom (or Song > Change Chord…, ⌥⌘G). Search for it (Am7, F#m, D/F#) or choose its root, its kind and its bass, then go through its positions on the neck with ← and →. Save changes the chord there, or every one like it in the song, and keeps the position you chose.

<img alt="Change Chord open on F♯m in Fast Car: the search, the root notes, the kinds of chord, the bass, and the chord's guitar diagram with a barre, position 1 of 3, between two arrows" src="docs/change-chord-dark.png" width="600">

**New Position** and **Edit Position** draw your own: click a string at a fret to put a finger there, click again to number it, click over the nut to open or mute a string, and tick **Barre** to hold the strings of a fret with one finger. Your positions are kept for every song. Song > Revert to Original Lyrics and Chords… puts back the chords as they were found, and Find Chords Again (⌥⌘K) asks before it replaces the ones you changed.

<img alt="A new position for F♯m being drawn: a barre on fret 2 with the Barre checkbox ticked, fingers 3 and 4 on fret 4, the first fret and the notes of the six strings" src="docs/new-position-dark.png" width="600">

## Chord grid

Chord Grid in the toolbar (View > Chord Grid, ⌘3) shows the chords as a musician writes them: a box for each beat, a line between bars, and each chord in the box where it starts (N.C. when nothing is played). The beat playing is lit and the grid follows the song; click a beat to play from there, or drag over beats to loop them. The beats are the metronome's, so a tempo you set moves the grid too, and with a capo it shows the shapes you play.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/chord-grid-dark.png">
  <img alt="The chord grid of Fast Car: each section's name in a label at the left of its bars, four bars of four beats in a row, the chord written in the box where it starts, the beat playing lit, and the player on top" src="docs/chord-grid-light.png">
</picture>

**Sections.** The parts of the song (Intro, Verse, Chorus…) are guessed from the lyrics: the words sung again and again make the chorus, and the chords help where the words don't repeat. You have the last word: right-click a bar (or use Song > Sections) to split its section there, change its kind, rename it, or merge it with the section before or after. Click a section's label for the same in a panel, or drag the label to the bar the section should start on. Edit > Undo takes a change back, and Guess Sections Again asks before it forgets your changes.

**Chords in the grid.** Double-click a box to change its chord, or to add one on an empty box: the new chord plays until the next one. Right-click a box to remove its chord; the one before goes on in its place.

**The grid as a PDF.** File > Export Chord Grid as PDF… (⌥⌘P, or PDF in the toolbar of the grid) shows the pages beside their options: one or two columns, the text size (from 8 to 24 pt), and the top and bottom margins. The grid grows with the text, a row holds as many bars as fit, and a section stays in one column when it fits; a longer one goes on in the next column with its name again. The title, the artist, the capo, and the tempo are on top, black on white, ready to print or to import into [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428?l=fr-CA).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/chord-grid-pdf-dark.png">
  <img alt="The Export Chord Grid as PDF window: the columns, the text size, and the top and bottom margins on the left, and the preview of the first page on the right with the title, the artist, the tempo, and the sections of the grid" src="docs/chord-grid-pdf-light.png">
</picture>

## Export to Audacity or SoundCraft

Export (⌘E) also makes a project for your audio editor. Choose **Audacity** for one project file: .aup3, which Audacity 3 and 4 open, or .aup4, Audacity 4's own. Choose **SoundCraft** for a session in a new folder, with the tracks in 32-bit WAV beside it. Pick the tracks; each one keeps the mixer's volume and pan, the muted ones stay muted, and the chords (as shapes with a capo) and the lyrics come along as label tracks in Audacity or markers in SoundCraft. The tempo goes with them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/export-daw-dark.png">
  <img alt="The Export window over Fast Car with Audacity chosen: the version of the project, the tracks to export, and the chords and lyrics as label tracks" src="docs/export-daw-light.png">
</picture>

## Lyrics and chords

Switch between the tracks and the lyrics with the buttons in the toolbar, or View > Tracks (⌘1) and View > Lyrics (⌘2).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/lyrics-dark.png">
  <img alt="Lyrics mode on Fast Car: each line of the lyrics with its chords above the words, the line being sung lit word by word, the chords of the instrumental parts after the line they follow, the player on top, and at the bottom the Tracks button beside the chord lane" src="docs/lyrics-light.png">
</picture>

- **The lyrics take the whole view**, in large type, with each chord above the word sung when it starts. The chords of an intro sit on their own row; the chords played after a line, before the next one (a pause, a solo, the outro), follow its last word.
- **They follow the song**: the line being sung lights up word by word and stays a third of the way down. A click on a line plays from it.
- **At the top**, the same player as over the tracks: back to start, play or pause, loop, the playhead, the volume, and the speed stay in the same place in both views.
- **At the bottom**, the Tracks button sits left of the chord lane. Click a chord in the lane to jump to it.
- **The Tracks button** (⌘T) opens every track with its switch, solo button, and volume, all tracks on or off, and the drum parts under their group.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/lyrics-tracks-dark.png">
  <img alt="The Tracks popover above the player in lyrics mode: each track with its switch, solo button, and volume, and the All Off and All On buttons" src="docs/lyrics-tracks-light.png">
</picture>

**Where the lyrics come from.** The first time you open the lyrics of a song, the app looks for the text on [LRCLIB](https://lrclib.net), a free lyrics database, with the song's title and artist (nothing else is sent; turn it off in Settings > General). It then times each word on the vocals with [stable-ts](https://github.com/jianfch/stable-ts). When LRCLIB doesn't have the song, Whisper hears the words in the vocals, on your Mac; some words may then be wrong. The first time downloads the Whisper turbo model (1.6 GB); then, on the Mac's GPU, it takes about 6 s for a 4-minute song. Song > Find Lyrics Again (⌥⌘L) starts over, for example after you correct the title or the artist.

**Correct the lyrics and chords.** Click Edit in the toolbar (Song > Edit Lyrics and Chords, ⌥⌘E). Click a chord to rename or delete it, or drag it over any letter of a word, or past the end of a line, to move it (over a letter halfway through a word, it starts halfway through that word's singing) (its popover also has Move Left and Move Right, ⌥⌘← and ⌥⌘→); + above a word, after a line, or before the first line adds one (C, Am7, G/B, F♯m7♭5…). Click a line to change its words (a click elsewhere ends it). As in a text editor, Return cuts a line in two at the caret, Delete at the start of a line joins it to the line above, and Forward Delete at its end joins the line below; the chords go with their words. The line's context menu inserts or deletes lines. Save (⌘S) keeps the changes at once, Cancel (⌥⌘.) drops them. Saving never listens to the vocals again: the words you kept keep their times, a corrected word takes the time of the word it replaces, and every chord stays exactly where you see it. Revert to Original (⇧⌥⌘E, also in the … menu while editing) asks what to put back as it was found: the words, the chord positions, or both.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/lyrics-edit-dark.png">
  <img alt="The lyrics of Fast Car being edited: a hint on clicking, dragging, Return, and Delete, each chord in a small button above its letter, + after each line, and Cancel and Save in the toolbar" src="docs/lyrics-edit-light.png">
</picture>

**Capo.** Play with a capo: the Capo button in the toolbar (or Song > Capo) puts one on fret 1 to 11, and Song > Raise Capo and Lower Capo (⌥⌘↑ and ⌥⌘↓) move it a fret at a time. Every chord you see, over the lyrics, in the chord lane, in the editor, and in the PDF, is then the shape you play: with a capo on 3, an E♭ shows as C. Values below 0, down to -4, are for a guitar tuned lower: at -1, tuned a half step down, an E♭ shows as E. The shapes are spelled in the key they make, the PDF prints "Capo 3" under the title, and each song keeps its own capo. The chords found in the song don't change, so taking the capo off brings them back as they sound. In the editor, a chord you type is read as a shape too.

**Paragraphs.** Lyrics found on LRCLIB keep their blank lines between verses and choruses. In the editor, Return at the end of a line adds an empty line: it stays after Save, as a space between two paragraphs in the lyrics, the editor, and the PDF.

**Lyrics and chords as a PDF or a Word document.** File > Export Lyrics as PDF or Word… (⇧⌘E, or PDF in the toolbar of the lyrics) shows the pages beside their options: one or two columns, the font size (a slider and a stepper, from 8 to 24 pt), bold chords (on at first), and the top and bottom margins (in millimetres or inches, as your Mac measures). The preview changes as you go, and says whether it fits on one page. Under it, − and + zoom out and in (⌘- and ⌘+), and Whole Page (⌘0) shows a whole page at once; Page Width goes back to pages as wide as the preview. The PDF is black on white, on the Mac's paper size, with the title and artist on top; every chord is over its letter, the lines and paragraphs are those of the lyrics, a paragraph stays in one column when it fits, and a line too wide for a column goes on at a word with its chords. Export… saves it. Choose Word in Format for a .docx to edit in Word, Pages, LibreOffice, or Google Docs, with the same options: its letters are all as wide (Courier New), so each chord stays exactly over its letter in any word processor, and the preview shows them so. The PDF or the document can then be imported into an app like [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428?l=fr-CA), a digital binder for scores, tabs, and chord charts.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/lyrics-pdf-dark.png">
  <img alt="The Export Lyrics as PDF window: the columns, font size, bold chords, and top and bottom margins on the left, a whole page of the PDF on the right with the title, the artist, and each chord over its word in two columns, and under it the zoom buttons and Page Width" src="docs/lyrics-pdf-light.png">
</picture>

## Tuner

Tools > Tuner (⇧⌘T, or the tuning fork in the toolbar) tunes a guitar or a ukulele, with the computer's microphone or an audio interface. Choose one of 16 tunings (standard, drop D, DADGAD, open tunings, a half step down… and four for the ukulele) and play a string: the needle shows how far it is, in cents, and says whether to tighten or loosen it. Hold the note, and a bell rings when it is in tune. With **Auto**, it finds the string you play. The song pauses, and the microphone is on only while the tuner is open: nothing is recorded. It comes from [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428), by the same developer.

<img alt="The tuner on a guitar in standard tuning: the headstock with its six strings, the note heard, and the needle that shows how far it is from the right pitch" src="docs/tuner-dark.png" width="360">

## Presets

| Preset | Tracks | Models | Download on first use |
|---|---|---|---|
| Fast | 6: vocals, drums, bass, guitar, piano, other | HTDemucs 6s | 55 MB |
| Standard | 6: the same, with better vocals | BS-RoFormer, then HTDemucs 6s on the instrumental | 695 MB |
| Maximum | 12: lead vocals, backing vocals, kick, snare, toms, hi-hat, ride, crash, bass, guitar, piano, other | BS-RoFormer, Mel-RoFormer Karaoke, HTDemucs 6s, MDX23C DrumSep | 2 GB |

On an M2 Max, a 4-minute song takes about 30 seconds with Fast. For 5 minutes of music, Standard took just under 7 minutes, and Maximum takes longer still (RoFormer is the slowest model).

## Requirements

- macOS 26 or later, on an Apple Silicon Mac.
- An internet connection the first time, and about 1 GB for the engine, plus the size of the models you use (and 1.6 GB for Whisper, if you use the lyrics).

Nothing else to install: the app brings [uv](https://github.com/astral-sh/uv), which installs its Python, and the engine comes with its own FFmpeg.

## Install

1. Download `Separatron-<version>.dmg` from the [latest release](https://github.com/tleveque23/separatron/releases/latest).
2. Open it and drag Separatron to Applications.
3. Open Separatron. The app is signed with a Developer ID and notarized by Apple, so it opens like any other app.

On the first separation, the app installs its engine (Python 3.12, PyTorch, [audio-separator](https://github.com/nomadkaraoke/python-audio-separator), lv-chordia, Beat This!, stable-ts, and FFmpeg, about 1 GB, with `uv`), then downloads the models the preset needs. It can take a few minutes. You can also install it ahead of time in Settings > Engine.

## Build from source

You need Xcode 26 or later (or its command line tools) and `uv`, which the build puts inside the app:

```bash
brew install uv
git clone git@github.com:tleveque23/separatron.git
cd separatron
./build.sh --open
```

`build.sh` builds the app, signs it (with your Apple Development certificate if you have one, otherwise for this Mac only), and installs it in `~/Applications/Separatron.app`.

### Make a release

`tools/release.sh` builds `Separatron-<version>.dmg`: signed with a Developer ID, with the hardened runtime, notarized by Apple, and stapled. The version is `CFBundleShortVersionString` in `Info.plist.in`. Once per Mac, it needs a Developer ID Application certificate (Xcode > Settings > Accounts > Manage Certificates) and the notary credentials:

```bash
xcrun notarytool store-credentials separatron-notary --apple-id <Apple ID> --team-id <Team ID> --password <app-specific password>
```

`tools/release.sh --publish` also uploads the image to a GitHub release `v<version>`, with `docs/release-notes/v<version>.md` as its notes when that file exists.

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

Help > Keyboard Shortcuts (⌘/) shows them in the app, and Help > Separatron Help (⌘?) explains every feature, in English and in French.

| Action | Shortcut |
|---|---|
| Import | ⌘O |
| Import from YouTube | ⇧⌘O |
| New playlist | ⌘N |
| Add songs to the playlist | ⇧⌘A |
| Remove from playlist | ⌥⌘⌫ |
| Find songs | ⌘F |
| Edit song (title and artist) | ⌘I or Return |
| Export | ⌘E |
| Export the lyrics as a PDF or a Word document | ⇧⌘E |
| Export the chord grid as a PDF | ⌥⌘P |
| Delete song | ⌘⌫ |
| Show in Finder | ⇧⌘R |
| Separate / cancel separation | ⌘↩ / ⌘. |
| Play / pause | Space |
| Go to start | ⌘← |
| Back / forward 5 seconds | ⌥⌘← / ⌥⌘→ |
| Loop | ⌘L |
| Loop start / end / clear | I / O / ⇧⌘L |
| Metronome | ⌘B |
| Count-in | ⌥⇧⌘B |
| Set tempo / find the tempo again | ⇧⌘B / ⌥⌘B |
| Slower / faster / normal speed | ⌘[ / ⌘] / ⌥⌘0 |
| Previous / next track | ⌥↑ / ⌥↓ |
| Turn the chosen track on or off | M |
| Solo the chosen track (again for all) | S |
| Louder / softer | ⌘↑ / ⌘↓ |
| Turn all tracks off | ⌥⇧⌘M |
| Turn all tracks on | ⇧⌘M |
| Rename the chosen track | ⌥⌘N |
| Take the chosen track out of its group, or put it back | ⌥⇧⌘J |
| Split or join the guitars | ⌥⇧⌘G |
| Show / hide the guitar tracks | ⇧⌘J |
| Show / hide the drum tracks | ⇧⌘D |
| Turn the drum tracks on or off | ⌥⇧⌘D |
| Zoom in / out / whole song | ⌘+ / ⌘- / ⌘0 |
| Show / hide the chords | ⇧⌘K |
| Show / hide the chord diagrams | ⇧⌘G |
| Change the chord | ⌥⌘G |
| Find the chords again | ⌥⌘K |
| Tracks / lyrics / chord grid | ⌘1 / ⌘2 / ⌘3 |
| Track controls (lyrics) | ⌘T |
| Find the lyrics again | ⌥⌘L |
| Raise / lower the capo | ⌥⌘↑ / ⌥⌘↓ |
| Raise / lower the key / original key | ⌥⇧⌘↑ / ⌥⇧⌘↓ / ⌥⇧⌘0 |
| Edit the lyrics and chords / save / cancel | ⌥⌘E / ⌘S / ⌥⌘. |
| Revert to the original lyrics and chords | ⇧⌥⌘E |
| Show inspector | ⌥⌘I |
| Tuner | ⇧⌘T |
| Help / keyboard shortcuts | ⌘? / ⌘/ |

## Where the data lives

Everything is in `~/Library/Application Support/Separatron/`:

- `Separatron.store`: the library (SwiftData).
- `songs/<id>/`: the original file, the tracks as FLAC, the waveform cache, the chords (`chords.json`), and the lyrics (`lyrics.json`).
- `runtime/`: the Python engine.
- `models/`: the downloaded models (delete them in Settings > Engine), with Whisper in `models/whisper/`.

A deleted song goes to the Trash with its tracks.

## Development

```text
Sources/Separatron/          the SwiftUI app (window, menus, player, engine, export)
Sources/SeparatronKit/       rules and logic with no SwiftUI, tested on their own
Tests/SeparatronKitTests/    unit tests (Swift Testing)
Localization/                the String Catalog (English source, French translations)
Worker/                      the Python scripts: separation, chords, and lyrics
Icon/AppIcon.icon            the icon (Icon Composer)
tools/                       self-test, screenshots, layout checks
```

The app runs `Worker/separatron_worker.py` with the job as JSON. The script runs each step in its own Python process and answers with JSON events, one per line (`Sources/SeparatronKit/WorkerProtocol.swift`). If a step crashes on the GPU, it runs again on the CPU. `Worker/separatron_chords.py` and `Worker/separatron_lyrics.py` work the same way, one song at a time, after the separations.

```bash
swift test --scratch-path ~/Library/Developer/Separatron/test-build   # unit tests
tools/selftest.sh                                                    # the app's self-test, on a store in /tmp
SEPARATRON_TEST_AUDIO=song.flac tools/selftest.sh                    # with a real separation
tools/snap.sh                                                        # light and dark screenshots
APP_LANGUAGE=fr tools/snap.sh                                        # the same, in French
APP_SEED_CHORDS=on APP_SEED_LYRICS=on tools/snap.sh                 # lyrics mode, with sample chords
```

Tests, the self-test, and screenshots never touch the real library.

## Model licenses

Separatron builds on audio-separator, Demucs, lv-chordia, Beat This!, stable-ts, and OpenAI Whisper (MIT license), and on MVSep Mega 53 Stems by Roman Solovyev for the guitars. Lyrics from LRCLIB belong to their authors and are for personal use. Some community models, such as the RoFormer and DrumSep models from Ultimate Vocal Remover, have their own terms: check them before any use other than personal.

Songs are downloaded with [yt-dlp](https://github.com/yt-dlp/yt-dlp) (Unlicense) and [Deno](https://deno.com) (MIT), installed in the engine from PyPI.

The app includes [uv](https://github.com/astral-sh/uv) (MIT or Apache 2.0). The engine installs FFmpeg on your Mac from PyPI with [imageio-ffmpeg](https://github.com/imageio/imageio-ffmpeg); FFmpeg is under the LGPL or GPL, and is not part of the app. The engine also installs [diffq](https://github.com/facebookresearch/diffq) (CC BY-NC 4.0) from a wheel built for Apple silicon in `Worker/wheels`, so no compiler is needed.

## License

Separatron is under the [MIT license](LICENSE). [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) lists what it includes from others and their licenses.

---

<a id="francais"></a>

# Separatron (français)

[English version above](#separatron) · **Site web : [tleveque23.github.io/separatron](https://tleveque23.github.io/separatron/?lang=fr)**

> **Sous Windows ou Linux ?** Separatron existe aussi pour Windows et Linux (et macOS), réécrit en Rust : [Separatron (Rust)](https://github.com/tleveque23/separatronRust).

Une app macOS native qui sépare un morceau en pistes (voix, chœurs, batterie, basse, guitare, piano…), puis les fait jouer ensemble avec, pour chaque piste, sa forme d'onde, son volume, son panoramique et un interrupteur.

Tout se passe sur votre Mac, sans service en ligne : les modèles d'IA tournent en local sur le processeur graphique Apple Silicon.

L'app est en anglais et en français. Elle suit la langue du système, et on peut la changer dans Réglages > Général.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/fr/screenshot-dark.png">
  <img alt="Fast Car de Tracy Chapman séparé en 6 pistes : la barre de lecture en haut avec le tempo (104 BPM), puis chaque piste avec son interrupteur, son bouton solo, son volume, son panoramique et sa forme d'onde, la piste Métronome dessous, le vumètre à droite, et la bande d'accords en bas" src="docs/fr/screenshot-light.png">
</picture>

## Ce que fait l'app

- **Bibliothèque** : importez des fichiers audio (MP3, WAV, AIFF, M4A, FLAC, CAF) depuis le menu ou en les glissant dans la fenêtre. Une feuille demande le titre, l'artiste (les artistes de la bibliothèque sont proposés pendant la frappe) et le préréglage de séparation, puis la séparation commence. On peut modifier le titre et l'artiste d'un morceau (Modifier le morceau), écrire des notes dans l'inspecteur, chercher, trier, et supprimer (avec annulation). Le bouton + au-dessus de la liste propose un fichier ou un lien YouTube ; le bouton de tri (ou Présentation > Trier par) trie les morceaux par date d'ajout, titre, artiste ou durée, et Récents montre toujours les derniers en premier. À l'importation, le numéro de piste d'un CD au début du nom du fichier (« 01 Titre ») est retiré.
- **Importer depuis YouTube** (Fichier > Importer depuis YouTube, ⇧⌘O) : collez le lien d'un morceau sur YouTube Music ou YouTube, et Separatron télécharge le meilleur son proposé par YouTube avec [yt-dlp](https://github.com/yt-dlp/yt-dlp), puis l'importe et le sépare. L'AAC est gardé tel quel ; l'Opus devient un fichier FLAC, sans perte de qualité. Pour la qualité Premium et les morceaux qui demandent un compte, choisissez dans Réglages > Moteur le navigateur où vous êtes connecté à YouTube. yt-dlp s'installe dans le moteur au premier téléchargement et se met à jour une fois par jour. Le téléchargement est réservé à votre usage personnel, comme l'exigent les conditions de YouTube.
- **Listes de lecture** : créez vos propres listes dans la barre latérale, et ajoutez-y des morceaux depuis le menu d'un morceau, en les glissant sur une liste, ou avec le bouton + d'une liste, qui propose les morceaux de la bibliothèque qui n'y sont pas encore. Un morceau peut être dans plusieurs listes ; le retirer d'une liste le garde dans la bibliothèque.
- **Séparation** avec trois préréglages, choisis à l'importation, un morceau à la fois, avec la progression de chaque étape et un bouton pour annuler. On peut séparer de nouveau un morceau avec un autre préréglage depuis la barre d'outils.
- **Lecteur multipiste** synchronisé, avec la barre de lecture au-dessus des pistes (Espace lance et met en pause ; un clic ou un glissement dans la règle du temps ou dans une forme d'onde déplace la tête de lecture). Pour chaque piste : volume, panoramique, interrupteur (M) et bouton solo (S). Aussi : toutes les pistes activées ou désactivées d'un clic, un volume général sous le bouton du haut-parleur qui va jusqu'à 200 % pour un morceau enregistré trop bas (un limiteur l'empêche de grésiller, et un double-clic le remet à 100 %), un vumètre à droite des pistes (vert, jaune près du haut, rouge quand c'est trop fort, avec un voyant qui reste rouge deux secondes), la lecture en boucle, la navigation dans le morceau, et une vitesse de 50 % à 150 % sans changer la hauteur. Un double-clic sur le panoramique le recentre. Les parties de batterie (grosse caisse, caisse claire…) se replient dans une rangée Batterie qui a son propre interrupteur. Un clic droit sur une piste permet de la renommer (un double-clic sur son nom aussi ; les exportations utilisent ce nom), ou de la sortir de son groupe et de l'y remettre.
- **Séparer les guitares** : une fois le morceau séparé, l'icône à côté de la piste Guitare (⌥⇧⌘G) en fait une piste acoustique et une piste électrique, et un reste pour ce qui n'appartient à aucune des deux : rien n'est perdu. Le morceau reste écoutable pendant ce temps, et les guitares peuvent être réunies à tout moment.
- **Accords** sous les pistes, pendant la lecture (Présentation > Afficher les accords, ou Réglages > Général) : une bande d'accords qui défile avec la tête de lecture, l'accord joué en surbrillance ; un clic sur un accord y amène la lecture. Chaque case montre le nom complet de l'accord : un accord court au nom long, comme Cmaj7, a une case plus large. Ils sont trouvés sur votre Mac par [lv-chordia](https://github.com/openmirlab/lv-chordia), dans les pistes sans voix ni batterie, après chaque séparation (quelques secondes par morceau).
- **Diagrammes d'accords** sous les pistes, avec les accords affichés (Présentation > Afficher les diagrammes d'accords, ou leur case à cocher) : comment jouer chaque accord à la guitare, en direct, l'accord joué au milieu, les précédents et les suivants qui s'estompent de chaque côté. Tirez le bord du haut pour les agrandir ; avec un capo, les formes à jouer. Les formes viennent de [chords-db](https://github.com/tombatossals/chords-db) (MIT).
- **Changer un accord** : double-cliquez dessus pour choisir le bon, parcourir ses positions sur le manche, ou dessiner les vôtres, barré compris (voir plus bas).
- **Tempo, boucle et métronome** : le tempo du morceau en BPM dans la barre du lecteur, trouvé sur votre Mac par [Beat This!](https://github.com/CPJKU/beat_this) après chaque séparation ; un clic permet d'en choisir un autre (tapé, divisé, doublé ou battu). Glissez sur la règle du temps pour boucler une partie, sur les temps ; I et O placent ses bords. La case **Lire en boucle** de la barre de lecture l'arrête et la reprend : la partie reste sur la règle, estompée, jusqu'à Effacer la boucle (⇧⌘L, ou un clic droit sur la règle). Une piste Métronome sous les autres bat les temps, avec son volume et son son, en mesure à toutes les vitesses.
- **Changer la tonalité** : jouez un morceau jusqu'à 6 demi-tons plus haut ou plus bas à la même vitesse, en direct, avec la batterie telle quelle ; les accords suivent partout (voir plus bas).
- **Décompte** (sa case à droite de la ligne de temps, ou ⌥⇧⌘B) : 4, 3, 2, 1 aux baguettes avant le départ du morceau, un grand chiffre sur la page, une ou deux mesures au tempo du morceau et à la vitesse choisie.
- **Accordeur** (Outils > Accordeur, ⇧⌘T, ou le diapason dans la barre d'outils) pour guitare et ukulélé, venu de [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428) : 16 accordages, il trouve la corde jouée, une aiguille en cents, et une cloche quand elle est juste. Il n'écoute le micro ou l'interface audio que pendant que sa fenêtre est ouverte.
- **Grille d'accords** (⌘3) : les accords dans une grille de temps et de mesures, avec les sections du morceau (Intro, Couplet, Refrain…) que vous pouvez diviser, regrouper, déplacer et renommer, et un PDF à imprimer (voir plus bas).
- **Paroles avec les accords**, synchronisées par le processeur graphique du Mac, dans un mode à part (voir plus bas), avec un **capo** pour chaque morceau : les accords montrent alors les formes à jouer.
- **Formes d'onde** pour chaque piste, avec zoom (pincement ou ⌘+/⌘-) et défilement.
- **Exportation** des pistes une par une, ou du mélange tel qu'on l'entend, en WAV 24 bits, FLAC ou AAC. Ou ouvrez-les dans une autre app audio : un projet **Audacity** (.aup3 pour Audacity 3 et 4, ou .aup4) ou une session **SoundCraft**, une piste pour chacune avec le volume et le panoramique du mélangeur, et les accords et les paroles en étiquettes ou en marqueurs.
- **Nouveautés** s'ouvre de lui-même au premier lancement d'une version plus récente (Aide > Nouveautés de la version), et l'app vous prévient au lancement quand une nouvelle version est sortie, avec la liste de ses nouveautés.
- **Réglages** : langue, affichage des accords, recherche des paroles en ligne, préréglage par défaut, format d'exportation, état du moteur, modèles téléchargés et leur taille, couleur d'accent.

## Changer la tonalité

Le bouton **Tonalité** de la barre d'outils (ou Morceau > Monter la tonalité et Baisser la tonalité, ⌥⇧⌘↑ et ⌥⇧⌘↓) joue le morceau jusqu'à 6 demi-tons plus haut ou plus bas, à la même vitesse, pendant la lecture : pour le chanter dans votre registre, ou le jouer avec des accords plus faciles. Le menu nomme la tonalité quand les accords la donnent, et ⌥⇧⌘0 revient à celle d'origine. La batterie garde sa hauteur : elle sonne toujours comme une batterie.

Chaque accord affiché est alors celui que vous entendez : dans la bande d'accords, les diagrammes, la grille, les paroles, l'éditeur et les PDF, qui indiquent le changement sous le titre. Le capo fonctionne aussi : les accords montrent les formes à jouer. Les exportations sont dans la nouvelle tonalité, ou dans celle d'origine si vous décochez la case. Chaque morceau garde sa tonalité, et ses fichiers ne changent pas.

<img alt="Fast Car joué deux demi-tons plus haut : le bouton Tonalité de la barre d'outils montre le changement, et les accords et leurs diagrammes sont ceux de la nouvelle tonalité" src="docs/fr/key-dark.png">

## Séparer les guitares

Une fois un morceau séparé, cliquez sur l'icône à côté de la piste **Guitare** (ou Piste > Séparer les guitares…, ⌥⇧⌘G). Elle devient un groupe, **Guitares**, avec une piste **Acoustique** et une piste **Électrique**, et un **Reste** pour ce qui n'appartient à aucune des deux quand il s'entend : ensemble, elles redonnent exactement la piste Guitare. Le morceau reste écoutable pendant ce temps : environ deux minutes pour un morceau de 5 minutes sur un Mac récent, plus longtemps sur un ordinateur sans carte graphique. La première fois, le modèle est téléchargé (environ 100 Mo). L'icône à côté de **Guitares** les réunit.

L'app distingue les sortes de guitare, pas les musiciens : deux guitares électriques restent ensemble, et quand il n'y a qu'une sorte, Separatron le dit et laisse la piste telle quelle.

<img alt="Mother de Pink Floyd avec ses guitares séparées : la rangée Guitares, ouverte, avec les pistes Acoustique, Électrique et Reste dessous, chacune avec son interrupteur, son bouton solo, son volume, son panoramique et sa forme d'onde" src="docs/fr/guitars-dark.png">

**Noms et groupes.** Un clic droit sur une piste permet de la renommer (les exportations utilisent ce nom), ou de la sortir de son groupe, Batterie ou Guitares : elle a alors sa propre rangée sous le groupe, et le même menu l'y remet. Les groupes peuvent aussi être renommés.

## Diagrammes d'accords

Affichez les accords (⇧⌘K), puis cochez **Diagrammes d'accords** sous les pistes (ou Présentation > Afficher les diagrammes d'accords, ⇧⌘G) : le diagramme de guitare de chaque accord, en direct. L'accord joué est au milieu ; les précédents et les suivants s'estompent de chaque côté, et la rangée glisse vers l'accord suivant quand il commence. Tirez le bord du haut pour agrandir les diagrammes, et cliquez sur l'un d'eux pour aller à cet accord. Avec un capo, ils montrent les formes à jouer.

<img alt="Les diagrammes d'accords sur Fast Car, en mode sombre : sous les pistes, la case Diagrammes d'accords, puis les diagrammes de guitare des accords, celui qui joue au milieu et les autres qui s'estompent de chaque côté, au-dessus de la bande d'accords" src="docs/fr/chord-diagrams-dark.png">

### Changer un accord

Ce n'est pas le bon accord, ou vous le jouez autrement ? **Double-cliquez sur un accord** dans la bande du bas (ou Morceau > Changer l'accord…, ⌥⌘G). Cherchez-le (Am7, F#m, D/F#) ou choisissez sa note, sa sorte et sa basse, puis parcourez ses positions sur le manche avec ← et →. Enregistrer change l'accord à cet endroit, ou tous les mêmes accords du morceau, et garde la position choisie.

<img alt="Changer l'accord ouvert sur le F♯m de Fast Car : la recherche, les notes, les sortes d'accords, la basse, et le diagramme de guitare de l'accord avec un barré, position 1 sur 3, entre deux flèches" src="docs/fr/change-chord-dark.png" width="600">

**Nouvelle position** et **Modifier la position** permettent de dessiner les vôtres : cliquez sur une corde à une case pour y poser un doigt, cliquez encore pour le numéroter, cliquez au-dessus du sillet pour laisser une corde à vide ou la rendre muette, et cochez **Barré** pour tenir les cordes d'une case avec un seul doigt. Vos positions sont gardées pour tous les morceaux. Morceau > Revenir aux paroles et accords d'origine… remet les accords trouvés, et Trouver les accords de nouveau (⌥⌘K) demande avant de remplacer ceux que vous avez changés.

<img alt="Une nouvelle position de F♯m en cours de dessin : un barré à la case 2 avec la case Barré cochée, les doigts 3 et 4 à la case 4, la première case et les notes des six cordes" src="docs/fr/new-position-dark.png" width="600">

## Grille d'accords

Grille d'accords dans la barre d'outils (Présentation > Grille d'accords, ⌘3) montre les accords comme les écrit un musicien : une case par temps, une ligne entre les mesures, et chaque accord dans la case où il commence (N.C. quand rien n'est joué). Le temps joué est en surbrillance et la grille suit le morceau ; un clic sur un temps y amène la lecture, et un glissement sur des temps les met en boucle. Les temps sont ceux du métronome, donc un tempo que vous choisissez déplace aussi la grille, et avec un capo elle montre les formes à jouer.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/fr/chord-grid-dark.png">
  <img alt="La grille d'accords de Fast Car : le nom de chaque section dans une étiquette à gauche de ses mesures, quatre mesures de quatre temps par rangée, l'accord écrit dans la case où il commence, le temps joué en surbrillance, et le lecteur en haut" src="docs/fr/chord-grid-light.png">
</picture>

**Sections.** Les parties du morceau (Intro, Couplet, Refrain…) sont devinées à partir des paroles : les mots chantés plusieurs fois font le refrain, et les accords aident là où les mots ne se répètent pas. Vous avez le dernier mot : un clic droit sur une mesure (ou Morceau > Sections) y divise sa section, change son type, la renomme ou la regroupe avec la précédente ou la suivante. Un clic sur l'étiquette d'une section fait de même dans un panneau, et on peut faire glisser l'étiquette jusqu'à la mesure où la section doit commencer. Édition > Annuler reprend un changement, et Deviner les sections à nouveau demande avant d'oublier vos changements.

**Les accords dans la grille.** Double-cliquez sur une case pour changer son accord, ou pour en ajouter un dans une case vide : le nouvel accord joue jusqu'au suivant. Un clic droit sur une case supprime son accord ; celui d'avant continue à sa place.

**La grille en PDF.** Fichier > Exporter la grille d'accords en PDF… (⌥⌘P, ou PDF dans la barre d'outils de la grille) montre les pages à côté de leurs options : une ou deux colonnes, la taille du texte (de 8 à 24 pt), et les marges du haut et du bas. La grille grandit avec le texte, une rangée contient autant de mesures qu'il en tient, et une section reste dans une seule colonne quand elle y tient ; une plus longue continue dans la colonne suivante avec son nom répété. Le titre, l'artiste, le capo et le tempo sont en haut, en noir sur blanc, prêts à imprimer ou à importer dans [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428?l=fr-CA).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/fr/chord-grid-pdf-dark.png">
  <img alt="La fenêtre Exporter la grille d'accords en PDF : les colonnes, la taille du texte et les marges du haut et du bas à gauche, et l'aperçu de la première page à droite avec le titre, l'artiste, le tempo et les sections de la grille" src="docs/fr/chord-grid-pdf-light.png">
</picture>

## Exporter vers Audacity ou SoundCraft

Exporter (⌘E) fait aussi un projet pour votre logiciel audio. Choisissez **Audacity** pour un seul fichier de projet : .aup3, qu'Audacity 3 et 4 ouvrent, ou .aup4, le format d'Audacity 4. Choisissez **SoundCraft** pour une session dans un nouveau dossier, avec les pistes en WAV 32 bits à côté. Choisissez les pistes ; chacune garde le volume et le panoramique du mélangeur, les pistes coupées restent coupées, et les accords (en formes avec un capo) et les paroles suivent en pistes d'étiquettes dans Audacity ou en marqueurs dans SoundCraft. Le tempo suit aussi.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/fr/export-daw-dark.png">
  <img alt="La fenêtre Exporter sur Fast Car avec Audacity choisi : la version du projet, les pistes à exporter, et les accords et les paroles en pistes d'étiquettes" src="docs/fr/export-daw-light.png">
</picture>

## Paroles et accords

On passe des pistes aux paroles avec les boutons de la barre d'outils, ou avec Présentation > Pistes (⌘1) et Présentation > Paroles (⌘2).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/fr/lyrics-dark.png">
  <img alt="Le mode paroles sur Fast Car : chaque ligne des paroles avec ses accords au-dessus des mots, la ligne chantée qui s'allume mot par mot, les accords des passages instrumentaux après la ligne qu'ils suivent, le lecteur en haut, et en bas le bouton Pistes à côté de la bande d'accords" src="docs/fr/lyrics-light.png">
</picture>

- **Les paroles prennent toute la vue**, en grand, avec chaque accord au-dessus du mot chanté quand il commence. Les accords de l'intro ont leur propre rangée ; les accords joués après une ligne, avant la suivante (une pause, un solo, la fin), suivent son dernier mot.
- **Elles suivent le morceau** : la ligne chantée s'allume mot par mot et reste au tiers du haut de la vue. Un clic sur une ligne lance la lecture à cet endroit.
- **En haut**, le même lecteur qu'au-dessus des pistes : retour au début, lecture ou pause, boucle, tête de lecture, volume et vitesse restent à la même place dans les deux vues.
- **En bas**, le bouton Pistes est à gauche de la bande d'accords. Un clic sur un accord de la bande y amène la lecture.
- **Le bouton Pistes** (⌘T) montre chaque piste avec son interrupteur, son bouton solo et son volume, les boutons Tout désactiver et Tout activer, et les parties de batterie dans leur groupe.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/fr/lyrics-tracks-dark.png">
  <img alt="Le panneau Pistes au-dessus du lecteur, en mode paroles : chaque piste avec son interrupteur, son bouton solo et son volume, et les boutons Tout désactiver et Tout activer" src="docs/fr/lyrics-tracks-light.png">
</picture>

**D'où viennent les paroles.** La première fois qu'on ouvre les paroles d'un morceau, l'app cherche le texte sur [LRCLIB](https://lrclib.net), une base de paroles gratuite, avec le titre et l'artiste du morceau (rien d'autre n'est envoyé ; on peut couper cette recherche dans Réglages > Général). Elle cale ensuite chaque mot sur la piste de voix avec [stable-ts](https://github.com/jianfch/stable-ts). Quand LRCLIB n'a pas le morceau, Whisper reconnaît les mots dans la voix, sur votre Mac ; certains mots peuvent alors être faux. La première fois, l'app télécharge le modèle Whisper turbo (1,6 Go) ; ensuite, sur le processeur graphique du Mac, il faut environ 6 s pour un morceau de 4 minutes. Morceau > Trouver les paroles de nouveau (⌥⌘L) recommence, par exemple après avoir corrigé le titre ou l'artiste.

**Corriger les paroles et les accords.** Cliquez sur Modifier dans la barre d'outils (Morceau > Modifier les paroles et les accords, ⌥⌘E). Cliquez sur un accord pour le renommer ou le supprimer, ou faites-le glisser au-dessus de n'importe quelle lettre d'un mot, ou après la fin d'une ligne, pour le déplacer (au-dessus d'une lettre au milieu d'un mot, il commence au milieu du chant de ce mot) (sa fenêtre offre aussi Vers la gauche et Vers la droite, ⌥⌘← et ⌥⌘→) ; le + au-dessus d'un mot, après une ligne ou avant la première ligne en ajoute un (C, Am7, G/B, F♯m7♭5…). Cliquez sur une ligne pour changer ses mots (un clic ailleurs termine). Comme dans un éditeur de texte, Retour coupe une ligne en deux au curseur, Supprimer au début d'une ligne la joint à la ligne du dessus, et Supprimer vers l'avant à sa fin y joint la ligne du dessous ; les accords suivent leurs mots. Le menu contextuel de la ligne insère ou supprime des lignes. Enregistrer (⌘S) garde les modifications tout de suite, Annuler (⌥⌘.) les abandonne. L'enregistrement n'écoute jamais la voix de nouveau : les mots gardés gardent leur temps, un mot corrigé prend le temps du mot qu'il remplace, et chaque accord reste exactement là où vous le voyez. Revenir à l'original (⇧⌥⌘E, aussi dans le menu … pendant la modification) demande quoi remettre tel que trouvé : les paroles, la position des accords, ou les deux.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/fr/lyrics-edit-dark.png">
  <img alt="Les paroles de Fast Car en cours de modification : une aide sur les clics, le glisser, Retour et Supprimer, chaque accord dans un petit bouton au-dessus de sa lettre, un + après chaque ligne, et Annuler et Enregistrer dans la barre d'outils" src="docs/fr/lyrics-edit-light.png">
</picture>

**Capo.** Pour jouer avec un capo : le bouton Capo de la barre d'outils (ou Morceau > Capo) en met un sur la case 1 à 11, et Morceau > Monter le capo et Descendre le capo (⌥⌘↑ et ⌥⌘↓) le déplacent d'une case à la fois. Chaque accord affiché, au-dessus des paroles, dans la bande d'accords, dans l'éditeur et dans le PDF, est alors la forme à jouer : avec un capo sur la case 3, un E♭ s'affiche C. Les valeurs sous 0, jusqu'à -4, sont pour une guitare accordée plus bas : à -1, accordée un demi-ton plus bas, un E♭ s'affiche E. Les formes sont écrites dans la tonalité qu'elles donnent, le PDF indique « Capo 3 » sous le titre, et chaque morceau garde son propre capo. Les accords trouvés dans le morceau ne changent pas : sans capo, ils reviennent tels qu'ils sonnent. Dans l'éditeur, un accord tapé est lu comme une forme lui aussi.

**Paragraphes.** Les paroles trouvées sur LRCLIB gardent leurs lignes vides entre les couplets et les refrains. Dans l'éditeur, Retour à la fin d'une ligne ajoute une ligne vide : elle reste après l'enregistrement, comme un espace entre deux paragraphes dans les paroles, l'éditeur et le PDF.

**Les paroles et les accords en PDF ou en document Word.** Fichier > Exporter les paroles en PDF ou Word… (⇧⌘E, ou PDF dans la barre d'outils des paroles) montre les pages à côté de leurs options : une ou deux colonnes, la taille de la police (un curseur et des flèches, de 8 à 24 pt) les accords en gras (cochés au départ), et les marges du haut et du bas (en millimètres ou en pouces, selon les unités du Mac). L'aperçu change à mesure, et dit si tout tient sur une page. Sous l'aperçu, − et + font un zoom arrière et avant (⌘- et ⌘+), et Page entière (⌘0) montre une page complète ; Largeur de la page revient aux pages aussi larges que l'aperçu. Le PDF est noir sur blanc, au format de papier du Mac, avec le titre et l'artiste en haut ; chaque accord est au-dessus de sa lettre, les lignes et les paragraphes sont ceux des paroles, un paragraphe reste dans une seule colonne quand il y tient, et une ligne trop large pour une colonne continue à un mot avec ses accords. Exporter… l'enregistre. Choisissez Word dans Format pour un .docx à modifier dans Word, Pages, LibreOffice ou Google Docs, avec les mêmes options : toutes ses lettres ont la même largeur (Courier New), donc chaque accord reste exactement au-dessus de sa lettre dans n'importe quel traitement de texte, et l'aperçu les montre ainsi. Le PDF ou le document peut ensuite être importé dans une application comme [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428?l=fr-CA), un cartable numérique pour partitions, tablatures et grilles d'accords.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/fr/lyrics-pdf-dark.png">
  <img alt="La fenêtre Exporter les paroles en PDF : les colonnes, la taille de la police, les accords en gras et les marges du haut et du bas à gauche, une page entière du PDF à droite avec le titre, l'artiste et chaque accord au-dessus de son mot sur deux colonnes, et dessous les boutons de zoom et Largeur de la page" src="docs/fr/lyrics-pdf-light.png">
</picture>

## Accordeur

Outils > Accordeur (⇧⌘T, ou le diapason dans la barre d'outils) accorde une guitare ou un ukulélé, avec le micro de l'ordinateur ou une interface audio. Choisissez l'un des 16 accordages (standard, drop D, DADGAD, accordages ouverts, un demi-ton plus bas… et quatre pour le ukulélé) et jouez une corde : l'aiguille montre l'écart, en cents, et dit s'il faut tendre ou détendre la corde. Tenez la note, et une cloche sonne quand elle est juste. Avec **Auto**, il trouve la corde que vous jouez. Le morceau se met en pause, et le micro n'est ouvert que pendant que l'accordeur est affiché : rien n'est enregistré. Il vient de [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428), du même développeur.

<img alt="L'accordeur sur une guitare en accordage standard : la tête avec ses six cordes, la note entendue, et l'aiguille qui montre l'écart avec la note juste" src="docs/fr/tuner-dark.png" width="360">

## Préréglages

| Préréglage | Pistes | Modèles | Téléchargement au premier usage |
|---|---|---|---|
| Rapide | 6 : voix, batterie, basse, guitare, piano, autres | HTDemucs 6s | 55 Mo |
| Standard | 6 : les mêmes, avec une meilleure voix | BS-RoFormer, puis HTDemucs 6s sur l'instrumental | 695 Mo |
| Maximum | 12 : voix principale, chœurs, grosse caisse, caisse claire, toms, charleston, ride, crash, basse, guitare, piano, autres | BS-RoFormer, Mel-RoFormer Karaoke, HTDemucs 6s, MDX23C DrumSep | 2 Go |

Sur un M2 Max, un morceau de 4 minutes prend environ 30 secondes en Rapide. Pour 5 minutes de musique, Standard a pris un peu moins de 7 minutes, et Maximum prend encore plus de temps (RoFormer est le modèle le plus lent).

## Configuration requise

- macOS 26 ou plus récent, sur un Mac Apple Silicon.
- Une connexion Internet la première fois, et environ 1 Go pour le moteur, plus la taille des modèles utilisés (et 1,6 Go pour Whisper, si vous utilisez les paroles).

Rien d'autre à installer : l'app contient [uv](https://github.com/astral-sh/uv), qui installe son Python, et le moteur vient avec son propre FFmpeg.

## Installation

1. Téléchargez `Separatron-<version>.dmg` depuis la [dernière version](https://github.com/tleveque23/separatron/releases/latest).
2. Ouvrez-le et glissez Separatron dans Applications.
3. Ouvrez Separatron. L'app est signée avec un Developer ID et notarisée par Apple : elle s'ouvre comme n'importe quelle autre app.

À la première séparation, l'app installe son moteur (Python 3.12, PyTorch, [audio-separator](https://github.com/nomadkaraoke/python-audio-separator), lv-chordia, Beat This!, stable-ts et FFmpeg, environ 1 Go, avec `uv`), puis télécharge les modèles dont le préréglage a besoin. Ça peut prendre quelques minutes. On peut aussi l'installer à l'avance dans Réglages > Moteur.

## Compiler à partir des sources

Il faut Xcode 26 ou plus récent (ou ses outils en ligne de commande) et `uv`, que la compilation place dans l'app :

```bash
brew install uv
git clone git@github.com:tleveque23/separatron.git
cd separatron
./build.sh --open
```

`build.sh` compile l'app, la signe (avec votre certificat Apple Development si vous en avez un, sinon pour ce Mac seulement) et l'installe dans `~/Applications/Separatron.app`.

### Publier une version

`tools/release.sh` crée `Separatron-<version>.dmg` : signée avec un Developer ID, avec le runtime renforcé, notarisée par Apple et agrafée. La version est `CFBundleShortVersionString` dans `Info.plist.in`. Une fois par Mac, il faut un certificat Developer ID Application (Xcode > Réglages > Comptes > Gérer les certificats) et les identifiants de notarisation :

```bash
xcrun notarytool store-credentials separatron-notary --apple-id <identifiant Apple> --team-id <Team ID> --password <mot de passe pour app>
```

`tools/release.sh --publish` envoie aussi l'image dans une version GitHub `v<version>`, avec `docs/release-notes/v<version>.md` comme notes quand ce fichier existe.

### Avec Xcode

```bash
open Separatron.xcodeproj
```

Le projet est généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) à partir de `project.yml`. Après avoir ajouté, déplacé ou supprimé des fichiers :

```bash
brew install xcodegen
xcodegen generate
```

Le schéma désactive la validation de l'API Metal : elle bloque PyTorch sur le processeur graphique.

## Raccourcis clavier

Aide > Raccourcis clavier (⌘/) les présente dans l'app, et Aide > Aide de Separatron (⌘?) explique chaque fonction, en français et en anglais.

| Action | Raccourci |
|---|---|
| Importer | ⌘O |
| Importer depuis YouTube | ⇧⌘O |
| Nouvelle liste de lecture | ⌘N |
| Ajouter des morceaux à la liste | ⇧⌘A |
| Retirer de la liste | ⌥⌘⌫ |
| Rechercher des morceaux | ⌘F |
| Modifier le morceau (titre et artiste) | ⌘I ou Retour |
| Exporter | ⌘E |
| Exporter les paroles en PDF ou en document Word | ⇧⌘E |
| Exporter la grille d'accords en PDF | ⌥⌘P |
| Supprimer le morceau | ⌘⌫ |
| Afficher dans le Finder | ⇧⌘R |
| Séparer / annuler la séparation | ⌘↩ / ⌘. |
| Lecture / pause | Espace |
| Retour au début | ⌘← |
| Reculer / avancer de 5 secondes | ⌥⌘← / ⌥⌘→ |
| Lire en boucle | ⌘L |
| Début / fin / effacer la boucle | I / O / ⇧⌘L |
| Métronome | ⌘B |
| Décompte | ⌥⇧⌘B |
| Choisir le tempo / trouver le tempo de nouveau | ⇧⌘B / ⌥⌘B |
| Plus lent / plus rapide / vitesse normale | ⌘[ / ⌘] / ⌥⌘0 |
| Piste précédente / suivante | ⌥↑ / ⌥↓ |
| Activer ou désactiver la piste choisie | M |
| Mettre la piste choisie en solo (de nouveau pour toutes) | S |
| Plus fort / moins fort | ⌘↑ / ⌘↓ |
| Désactiver toutes les pistes | ⌥⇧⌘M |
| Activer toutes les pistes | ⇧⌘M |
| Renommer la piste choisie | ⌥⌘N |
| Sortir la piste choisie de son groupe, ou l'y remettre | ⌥⇧⌘J |
| Accordeur | ⇧⌘T |
| Séparer ou réunir les guitares | ⌥⇧⌘G |
| Afficher / masquer les pistes de guitare | ⇧⌘J |
| Afficher / masquer les pistes de batterie | ⇧⌘D |
| Activer ou désactiver les pistes de batterie | ⌥⇧⌘D |
| Zoom avant / arrière / morceau entier | ⌘+ / ⌘- / ⌘0 |
| Afficher / masquer les accords | ⇧⌘K |
| Afficher / masquer les diagrammes d’accords | ⇧⌘G |
| Changer l’accord | ⌥⌘G |
| Trouver les accords de nouveau | ⌥⌘K |
| Pistes / paroles / grille d'accords | ⌘1 / ⌘2 / ⌘3 |
| Contrôle des pistes (paroles) | ⌘T |
| Trouver les paroles de nouveau | ⌥⌘L |
| Monter / descendre le capo | ⌥⌘↑ / ⌥⌘↓ |
| Monter / baisser la tonalité / tonalité d'origine | ⌥⇧⌘↑ / ⌥⇧⌘↓ / ⌥⇧⌘0 |
| Modifier les paroles et les accords / enregistrer / annuler | ⌥⌘E / ⌘S / ⌥⌘. |
| Revenir aux paroles et accords d'origine | ⇧⌥⌘E |
| Afficher l'inspecteur | ⌥⌘I |
| Aide / raccourcis clavier | ⌘? / ⌘/ |

## Où sont les données

Tout est dans `~/Library/Application Support/Separatron/` :

- `Separatron.store` : la bibliothèque (SwiftData).
- `songs/<id>/` : le fichier d'origine, les pistes en FLAC, le cache des formes d'onde, les accords (`chords.json`) et les paroles (`lyrics.json`).
- `runtime/` : le moteur Python.
- `models/` : les modèles téléchargés (on les supprime dans Réglages > Moteur), avec Whisper dans `models/whisper/`.

Un morceau supprimé va à la Corbeille avec ses pistes.

## Développement

```text
Sources/Separatron/          l'app SwiftUI (fenêtre, menus, lecteur, moteur, exportation)
Sources/SeparatronKit/       les règles et la logique sans SwiftUI, testées à part
Tests/SeparatronKitTests/    les tests unitaires (Swift Testing)
Localization/                le catalogue de chaînes (anglais d'origine, traductions françaises)
Worker/                      les scripts Python : séparation, accords et paroles
Icon/AppIcon.icon            l'icône (Icon Composer)
tools/                       auto-test, captures d'écran, vérifications de la mise en page
```

L'app lance `Worker/separatron_worker.py` avec la tâche en JSON. Le script exécute chaque étape dans son propre processus Python et répond par des événements JSON, un par ligne (`Sources/SeparatronKit/WorkerProtocol.swift`). Si une étape plante sur le processeur graphique, elle est relancée sur le processeur central. `Worker/separatron_chords.py` et `Worker/separatron_lyrics.py` fonctionnent de la même façon, un morceau à la fois, après les séparations.

```bash
swift test --scratch-path ~/Library/Developer/Separatron/test-build   # tests unitaires
tools/selftest.sh                                                    # l'auto-test de l'app, sur une bibliothèque dans /tmp
SEPARATRON_TEST_AUDIO=song.flac tools/selftest.sh                    # avec une vraie séparation
tools/snap.sh                                                        # captures en mode clair et sombre
APP_LANGUAGE=fr tools/snap.sh                                        # les mêmes, en français
APP_SEED_CHORDS=on APP_SEED_LYRICS=on tools/snap.sh                 # le mode paroles, avec des accords d'exemple
```

Les tests, l'auto-test et les captures ne touchent jamais la vraie bibliothèque.

## Licences des modèles

Separatron s'appuie sur audio-separator, Demucs, lv-chordia, Beat This!, stable-ts et OpenAI Whisper (licence MIT), et sur MVSep Mega 53 Stems de Roman Solovyev pour les guitares. Les paroles de LRCLIB appartiennent à leurs auteurs et sont pour un usage personnel. Certains modèles de la communauté, comme les modèles RoFormer et DrumSep d'Ultimate Vocal Remover, ont leurs propres conditions : vérifiez-les avant tout usage autre que personnel.

Les morceaux sont téléchargés avec [yt-dlp](https://github.com/yt-dlp/yt-dlp) (Unlicense) et [Deno](https://deno.com) (MIT), installés dans le moteur depuis PyPI.

L'app contient [uv](https://github.com/astral-sh/uv) (MIT ou Apache 2.0). Le moteur installe FFmpeg sur votre Mac depuis PyPI avec [imageio-ffmpeg](https://github.com/imageio/imageio-ffmpeg) ; FFmpeg est sous licence LGPL ou GPL et ne fait pas partie de l'app. Le moteur installe aussi [diffq](https://github.com/facebookresearch/diffq) (CC BY-NC 4.0) à partir d'un wheel compilé pour Apple Silicon dans `Worker/wheels` : aucun compilateur n'est nécessaire.

## Licence

Separatron est sous [licence MIT](LICENSE). [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) liste ce qu'elle contient d'autres auteurs et leurs licences.
