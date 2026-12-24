import AppKit
import AVFoundation
import PDFKit
import SQLite3
import SwiftData
import SeparatronKit

/// Self-test for agents: runs the app's real functions on a test store,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   APP_STORE=/tmp/Separatron-self.store ~/Applications/Separatron.app/Contents/MacOS/Separatron --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            let context = model.container.mainContext
            func songs() -> [Song] { (try? context.fetch(FetchDescriptor<Song>())) ?? [] }
            func stems() -> [Stem] { (try? context.fetch(FetchDescriptor<Stem>())) ?? [] }

            // APP_SELFTEST_ONLY=key: the key change alone. It plays nothing.
            if ProcessInfo.processInfo.environment["APP_SELFTEST_ONLY"] == "key" {
                await keyChecks(model: model)
                finish(code: failures == 0 ? 0 : 1)
                return
            }

            let missing = StemKind.allCases.filter { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) == nil }
            check("every track kind has an SF Symbol", missing.isEmpty, missing.map(\.symbol).joined(separator: ", "))

            check("the library root is outside the real Application Support", Store.libraryRoot.path.hasPrefix("/tmp") || Store.libraryRoot.path.hasPrefix("/private/tmp"), Store.libraryRoot.path)

            let songsBefore = songs().count
            let stemsBefore = stems().count
            let song = Song(title: "Test")
            context.insert(song)
            for kind in SeparationPreset.maximum.finalStems {
                let stem = Stem(kind: kind)
                context.insert(stem)
                stem.song = song
            }
            song.state = .separated
            try? context.save()
            check("a song keeps its 12 tracks", song.stems.count == 12)
            check("tracks come in mixer order", song.orderedStems.compactMap(\.kind) == SeparationPreset.maximum.finalStems)
            check("the Recent filter shows a new song", SidebarItem.recent.includes(song))

            model.selection = song.id
            check("the selected song is found", model.selectedSong?.uuid == song.uuid)

            model.delete(song)
            check("deleting the selected song clears the selection", model.selection == nil && model.selectedSong == nil)
            check("deleting a song removes it", songs().count == songsBefore)
            check("deleting a song removes its tracks", stems().count == stemsBefore)

            await libraryChecks(model: model)
            await separationChecks(model: model)
            tunerChecks(model: model)
            await youTubeChecks(model: model)
            await playerChecks(model: model)

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// Phase 2: import, rename, search, and delete with real files in /tmp.
    private static func libraryChecks(model: AppModel) async {
        let inbox = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "separatron-selftest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: inbox.appending(path: "album"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: inbox) }
        let wav = inbox.appending(path: "Ma_chanson  test.wav")
        let nested = inbox.appending(path: "album/Piste 2.wav")
        let broken = inbox.appending(path: "Cassé.mp3")
        let text = inbox.appending(path: "notes.txt")
        do {
            try writeTone(to: wav, seconds: 1)
            try writeTone(to: nested, seconds: 2)
            try Data("pas de l'audio".utf8).write(to: broken)
            try Data("texte".utf8).write(to: text)
        } catch {
            check("test audio files are written", false, "\(error)")
            return
        }

        model.detailMode = .lyrics
        let added = await model.importFiles([wav])
        let song = added.first
        check("an imported song opens on its tracks, even from the Lyrics page", model.detailMode == .tracks)
        check("importing a WAV adds one song", added.count == 1)
        check("the title comes from the file name", song?.title == "Ma chanson test", song?.title ?? "nil")
        check("the duration is read", abs((song?.duration ?? 0) - 1) < 0.05, "\(song?.duration ?? 0)")
        if let song {
            let copy = song.folder.original(extension: "wav")
            check("the file is copied into the library", FileManager.default.fileExists(atPath: copy.path), copy.path)
            check("the new song is selected", model.selectedSong?.uuid == song.uuid)
        }

        let fromFolder = await model.importFiles([inbox.appending(path: "album")])
        check("importing a folder finds the audio inside", fromFolder.map(\.title) == ["Piste 2"], fromFolder.map(\.title).joined(separator: ", "))

        let rejected = await model.importFiles([broken, text])
        check("unreadable and non-audio files are not added", rejected.isEmpty)
        check("both are reported", Set(model.importFailures) == ["Cassé.mp3", "notes.txt"], model.importFailures.joined(separator: ", "))
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: Store.libraryRoot.appending(path: "songs").path)) ?? []
        check("a failed import leaves no folder", leftovers.count == 2, "\(leftovers.count) folders")
        model.importFailures = []

        // Import sheet: a draft per file, filled from it; the person's title, artist, and preset win.
        let (drafts, draftFailures) = await model.makeDrafts([wav, text])
        check("the import sheet gets a draft per audio file", drafts.map(\.title) == ["Ma chanson test"] && draftFailures == ["notes.txt"])
        if var draft = drafts.first {
            draft.title = "  Mon   titre "
            draft.artist = " Les Cowboys  Fringants "
            let edited = await model.importFiles([draft], preset: .fast).first
            check("the title and artist typed in the sheet are kept", edited?.title == "Mon titre" && edited?.artist == "Les Cowboys Fringants", "\(edited?.title ?? "") / \(edited?.artist ?? "")")
            check("the preset chosen in the sheet is kept", edited?.preset == .fast)
            if let edited { model.delete(edited) }
        }
        await model.requestImport([wav])
        check("importing opens the sheet with the default preset", model.importDrafts.count == 1 && model.importPreset == model.defaultPreset)
        model.cancelImport()
        check("Cancel closes the sheet", model.importDrafts.isEmpty && model.importFailures.isEmpty)

        // Playlists.
        let first = model.newPlaylist()
        check("a new playlist is shown, ready to name", model.selectedPlaylist === first && model.renamingPlaylist == first.persistentModelID && first.name == "Untitled Playlist")
        let second = model.newPlaylist()
        check("a second new playlist gets a number", second.name == "Untitled Playlist 2")
        model.rename(first, to: "  Pratique   du soir ")
        check("renaming a playlist cleans the name", first.name == "Pratique du soir" && model.renamingPlaylist == nil)
        model.rename(first, to: "   ")
        check("a blank name keeps the old one", first.name == "Pratique du soir")
        if let song {
            model.add([song, song], to: first)
            model.add([song], to: first)
            check("a song joins a playlist once", first.songs.count == 1)
            let total = (try? model.container.mainContext.fetchCount(FetchDescriptor<Song>())) ?? 0
            let missing = model.songsMissing(from: first)
            check("Add Songs offers the library songs not in the playlist", !missing.contains { $0 === song } && missing.count == total - 1, "\(missing.count) of \(total)")
            check("Add Songs lists them by title", missing.map(\.title) == missing.map(\.title).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
            check("the playlist page shows its songs only", SidebarItem.playlist(first.persistentModelID).includes(song) && !SidebarItem.playlist(second.persistentModelID).includes(song))
            check("a dragged song is found by its id", model.songs(withIDs: [song.uuid.uuidString]).first === song)
            model.sidebar = .playlist(first.persistentModelID)
            let joined = await model.importFiles([wav]).first
            check("a song imported in a playlist joins it", first.songs.contains { $0 === joined })
            model.remove(song, from: first)
            check("removing a song from a playlist keeps it in the library", !first.songs.contains { $0 === song } && model.songs(withIDs: [song.uuid.uuidString]).count == 1)
            if let joined {
                let saved = DeletedSong(joined)
                model.delete(joined)
                check("a deleted song leaves its playlists", first.songs.isEmpty)
                model.restore(saved, from: nil)
                check("undoing the deletion puts it back in its playlists", first.songs.count == 1 && first.songs.first?.uuid == saved.uuid)
                if let back = model.selectedSong { model.delete(back) }
            }
        }
        model.delete(second)
        model.delete(first)
        check("deleting the playlist on screen goes back to All", model.sidebar == .all && model.playlists.isEmpty)
        check("deleting a playlist keeps its songs", song.map { model.songs(withIDs: [$0.uuid.uuidString]).count == 1 } ?? false)

        guard let song else { return }
        // Edit Song: title and artist, cleaned; the sheet closes on save.
        model.editingSong = song
        model.edit(song, title: "   Nouveau   titre ", artist: "  Les   Cowboys Fringants ")
        check("editing a song cleans its title and artist", song.title == "Nouveau titre" && song.artist == "Les Cowboys Fringants", "\(song.title) / \(song.artist)")
        check("saving closes the Edit Song sheet", model.editingSong == nil)
        model.edit(song, title: "  ", artist: "  ")
        check("an empty name becomes Untitled and a blank artist stays empty", song.title == "Untitled" && song.artist.isEmpty, "\(song.title) / \(song.artist)")
        // The artist field suggests the library's artists that match what is typed.
        song.artist = "Les Cowboys Fringants"
        let suggested = LibraryRules.artistSuggestions(for: "cow", among: model.artists)
        check("the artist field suggests the library's artists", suggested == ["Les Cowboys Fringants"], "\(suggested)")

        model.searchText = "piste"
        check("search finds the folder song", LibraryRules.matches(model.searchText, title: "Piste 2", artist: ""))
        model.searchText = ""

        let folder = song.folder.url
        model.requestDelete(song)
        let confirms = UserDefaults.standard.object(forKey: "confirmDelete") as? Bool ?? true
        if confirms {
            check("delete asks first", model.pendingDeletion?.uuid == song.uuid)
            model.delete(song)
        }
        check("deleting removes the song folder", !FileManager.default.fileExists(atPath: folder.path))
        check("deleting clears the pending question", model.pendingDeletion == nil)

        // Edit > Undo puts the song, its fields, and its folder back; Redo deletes it again.
        let undo = UndoManager()
        model.undoManager = undo
        if let victim = fromFolder.first {
            victim.artist = "Artiste test"
            let (uuid, victimFolder) = (victim.uuid, victim.folder.url)
            model.delete(victim)
            check("delete can be undone", undo.canUndo && !FileManager.default.fileExists(atPath: victimFolder.path))
            undo.undo()
            let all = (try? model.container.mainContext.fetch(FetchDescriptor<Song>())) ?? []
            let back = all.first { $0.uuid == uuid }
            check("undo brings the song back", back?.artist == "Artiste test" && model.selectedSong?.uuid == uuid)
            check("undo brings its folder back", FileManager.default.fileExists(atPath: victimFolder.path))
            undo.redo()
            let after = (try? model.container.mainContext.fetch(FetchDescriptor<Song>())) ?? []
            check("redo deletes it again", !after.contains { $0.uuid == uuid } && !FileManager.default.fileExists(atPath: victimFolder.path))
        }
        model.undoManager = nil
        for other in fromFolder.dropFirst() { model.delete(other) }
        for other in fromFolder { model.delete(other) }
    }

    /// Phase 3: the queue. With SEPARATRON_TEST_AUDIO=<file>, also a real
    /// separation with the Fast preset (needs the runtime; slow the first time).
    private static func separationChecks(model: AppModel) async {
        let context = model.container.mainContext
        check("the worker script is in the app", Bundle.main.url(forResource: "separatron_worker", withExtension: "py") != nil)
        check("the guitar script is in the app", Bundle.main.url(forResource: "separatron_guitar", withExtension: "py") != nil)
        check("the chord script is in the app", Bundle.main.url(forResource: "separatron_chords", withExtension: "py") != nil)
        check("the lyrics script is in the app", Bundle.main.url(forResource: "separatron_lyrics", withExtension: "py") != nil)
        check("uv is in the app", FileManager.default.isExecutableFile(atPath: Bundle.main.bundleURL.appending(path: "Contents/Helpers/uv").path))
        check("the stand-in for install_name_tool is in the app", FileManager.default.isExecutableFile(atPath: Bundle.main.bundleURL.appending(path: "Contents/Resources/bin/install_name_tool").path))
        check("the tracks show by default", model.detailMode == .tracks)

        // Show Chords: off by default in tests; a song with its chords file finds nothing again.
        check("chords are hidden by default", !model.showsChords)
        let charted = Song(title: "Accords")
        charted.state = .separated
        context.insert(charted)
        // Saved like an import, so its id stays the same when Song > Capo saves.
        try? context.save()
        SeedData.writeSampleChords(seconds: 10, to: charted.folder.chords)
        model.selection = charted.id
        model.showsChords = true
        check("a song with chords is not analyzed again", !model.separation.isFindingChords(charted))
        let read = ChordRules.load(from: charted.folder.chords).map { ChordRules.clean($0) } ?? []
        check("the chords file is read and named", read.first?.name == "C" && read.dropFirst().first?.name == "G/B")
        check("the chord playing is found", read.indices.contains(ChordRules.index(at: 3, in: read) ?? -1) && read[ChordRules.index(at: 3, in: read)!].name == "G/B")

        // Song > Capo: the chords show the shapes played with it; the file keeps them as they sound.
        check("a song has no capo at first", charted.capo == 0 && model.canMoveCapo(by: 1) && model.canMoveCapo(by: -1))
        model.setCapo(3)
        check("the capo is kept with the song", charted.capo == 3)
        let shapes = charted.shownChords() ?? []
        check("with the capo on 3, C is played as A and G/B as E/G♯", shapes.first?.name == "A" && shapes.dropFirst().first?.name == "E/G♯")
        check("the chords file keeps the chords as they sound", charted.chords()?.first?.name == "C")
        model.moveCapo(by: 1)
        check("Raise Capo moves it up a fret", charted.capo == 4)
        model.moveCapo(by: -1)
        check("Lower Capo moves it down a fret", charted.capo == 3)
        model.setCapo(40)
        check("the capo stays on the neck", charted.capo == ChordRules.capoFrets.upperBound && !model.canMoveCapo(by: 1))
        model.setCapo(-2)
        check("with the capo on -2 (a guitar tuned a step lower), C is played as D", charted.capo == -2 && charted.shownChords()?.first?.name == "D")
        model.setCapo(-40)
        check("the capo goes down to -4", charted.capo == -4 && !model.canMoveCapo(by: -1))
        // View > Show Chord Diagrams: the shapes played, with the capo too.
        model.setCapo(3)
        check("chord diagrams are hidden by default", !model.showsChordDiagrams)
        model.showsChordDiagrams = true
        let played = ChordDiagramStrip.chords(charted.shownChords() ?? [])
        check("with the capo on 3, the first diagram is A, open", played.first.flatMap { GuitarChords.chord(for: $0.chord) }?.frets == [-1, 0, 2, 2, 2, 0])
        check("the row is on the chord playing", ChordDiagramStrip.focus(at: 3, in: played) == Double(ChordRules.index(at: 3, in: read) ?? -1))
        check("a chord clicked in the lane has its diagram in the middle at once",
              played.indices.allSatisfy { ChordDiagramStrip.focus(at: played[$0].start, in: played) == Double($0) })
        model.showsChordDiagrams = false
        model.setCapo(0)
        check("without the capo, the chords are as they sound", charted.shownChords()?.first?.name == "C")

        // Change Chord: a double click in the chord lane changes the chord there or everywhere, and keeps a position.
        model.showsChordDiagrams = true
        check("Change Chord can open with the chords shown", model.canChangeChord(charted))
        model.changeChord(at: 0)
        if let change = model.changingChord {
            check("Change Chord opens on the chord clicked", change.chord == read.first?.chord && change.same >= 1, "\(change.chord) \(change.same)")
            let barre = GuitarChords.positions(for: "D:min")[1]
            model.saveChordChange(change, chord: "D:min", shape: barre, everywhere: false)
            let changed = charted.chords() ?? []
            check("the chord is changed in the song, the others stay", changed.first?.name == "Dm" && changed.dropFirst().first?.name == "G/B")
            check("the chords as found are kept", model.separation.hasOriginal(charted, .chords))
            check("the position chosen is kept with the song", SongGuitarChords.load(from: charted.folder.guitar).chosen("D:min") == barre)
            model.findChordsAgain(charted)
            check("Find Chords Again asks first when chords were changed", model.pendingFindChords?.id == charted.id && !model.separation.isFindingChords(charted))
            model.pendingFindChords = nil
            model.revertLyrics(charted, [.chords])
            check("Revert to Original puts back the chords and forgets the positions",
                  charted.chords()?.first?.name == "C" && !FileManager.default.fileExists(atPath: charted.folder.guitar.path)
                  && !model.separation.hasOriginal(charted))
            model.changingChord = nil
        } else {
            check("Change Chord opens on the chord clicked", false)
        }
        // Your own positions, beside the songs in the test library.
        let before = model.guitarLibrary
        model.guitarLibrary.save(GuitarChord(firstFret: 9, frets: [-1, -1, 3, 1, 1, -1], fingers: [0, 0, 3, 1, 1, 0], barres: [1]), for: "A:maj", editing: nil)
        model.saveGuitarLibrary()
        let file = Store.libraryRoot.appending(path: GuitarChordLibrary.fileName)
        check("your positions are saved beside the songs", GuitarChordLibrary.load(from: file).positions(for: "A:maj").last?.origin == .mine)
        model.guitarLibrary = before
        model.saveGuitarLibrary()
        model.showsChordDiagrams = false
        model.showsChords = false
        model.selection = nil
        model.delete(charted)

        // The editor with a capo: it shows the shapes, and a typed chord is saved as it sounds.
        let capoed = Song(title: "Capo")
        capoed.state = .separated
        context.insert(capoed)
        try? context.save()
        SeedData.writeSampleLyrics(seconds: 60, to: capoed.folder.lyrics)
        SeedData.writeSampleChords(seconds: 60, to: capoed.folder.chords)
        model.selection = capoed.id
        model.setCapo(2)
        model.startEditingLyrics()
        check("the capo can't move while the lyrics are edited", !model.canSetCapo(capoed) && !model.canMoveCapo(by: 1))
        let sounding = capoed.chords() ?? []
        if var draft = model.lyricsDraft, let chord = draft.lines.first(where: { !$0.chords.isEmpty })?.chords.first, let span = chord.span {
            check("the editor shows the shapes", chord.name == ChordRules.shapes([span], capo: 2).first?.name && chord.name != span.name)
            draft.rename(chord.id, to: "Dmaj7")
            model.lyricsDraft = draft
            model.saveLyricsEdit()
            let saved = ChordRules.load(from: capoed.folder.chords) ?? []
            check("a chord typed with the capo is saved as it sounds", saved.contains { $0.chord == "E:maj7" && $0.start == span.start })
            check("the other chords keep their names", saved.filter { $0.start != span.start }.allSatisfy { item in
                sounding.contains { $0.start == item.start && $0.chord == item.chord } || item.chord == "N" })
        } else {
            check("the sample lyrics have chords on their words", false)
        }
        model.cancelLyricsEdit()
        model.selection = nil
        model.delete(capoed)

        // Editing the lyrics and chords: Save keeps the original, Revert puts it back.
        let edited = Song(title: "Paroles")
        edited.state = .separated
        context.insert(edited)
        SeedData.writeSampleLyrics(seconds: 60, to: edited.folder.lyrics)
        SeedData.writeSampleChords(seconds: 60, to: edited.folder.chords)
        let foundChords = try? Data(contentsOf: edited.folder.chords)
        model.selection = edited.id
        model.startEditingLyrics()
        check("the lyrics can be edited", model.isEditingLyrics && model.detailMode == .lyrics)
        if var draft = model.lyricsDraft, let chord = draft.lines.first(where: { !$0.chords.isEmpty })?.chords.first {
            draft.rename(chord.id, to: "Cmaj7")
            model.lyricsDraft = draft
            model.saveLyricsEdit()
            let saved = ChordRules.load(from: edited.folder.chords) ?? []
            check("a renamed chord is saved at its time", saved.contains { $0.chord == "C:maj7" && $0.start == chord.span?.start })
            check("the chords and lyrics as found are kept", model.separation.hasOriginal(edited))
        } else {
            check("the sample lyrics have chords on their words", false)
        }
        check("saving ends the edit", !model.isEditingLyrics)
        model.revertLyrics(edited)
        check("Revert to Original puts the chords back", (try? Data(contentsOf: edited.folder.chords)) == foundChords && !model.separation.hasOriginal(edited))
        // Song > Move Chord Right: the chord starts on the next word once saved.
        model.startEditingLyrics()
        let sung = (LyricsFile.load(from: edited.folder.lyrics)?.lines ?? []).filter { !$0.words.isEmpty }
        // A chord with a word after it on its line.
        var movable: (line: Int, chord: DraftChord)?
        for (index, item) in (model.lyricsDraft?.lines ?? []).enumerated() where movable == nil {
            if let chord = item.chords.first(where: { chord in chord.word + 1 < item.words.count }) { movable = (index, chord) }
        }
        if let (line, chord) = movable, let next = sung[safe: line]?.words[safe: chord.word + 1] {
            model.openDraftChord = chord.id
            model.moveOpenChord(by: 1)
            check("Move Chord Right puts the chord on the next word", model.lyricsDraft?.place(of: chord.id) == .word(line: line, word: chord.word + 1))
            model.openDraftChord = nil
            model.saveLyricsEdit()
            let saved = ChordRules.load(from: edited.folder.chords) ?? []
            check("a moved chord is saved at its new word's time", saved.contains { span in span.start == next.start && span.name == chord.name })
            model.revertLyrics(edited)
            // Over the second letter of that word: there again once saved and opened.
            model.startEditingLyrics()
            let moved = model.lyricsDraft?.lines[line].chords.first { $0.word == chord.word }
            if let moved, next.text.count > 1 {
                model.lyricsDraft?.move(moved.id, to: .word(line: line, word: chord.word + 1, letter: 1))
                model.saveLyricsEdit()
                model.startEditingLyrics()
                check("a chord saved over a letter is there again when opened",
                      model.lyricsDraft?.lines[line].chords.contains { $0.name == moved.name && $0.word == chord.word + 1 && $0.letter == 1 } == true)
                model.cancelLyricsEdit()
                model.revertLyrics(edited)
            } else {
                check("the next word has more than one letter", false)
            }
        } else {
            check("the sample lyrics have a chord with a word after it", false)
        }
        model.startEditingLyrics()
        if var draft = model.lyricsDraft, let first = draft.lines.first?.chords.first {
            draft.remove(first.id)
            model.lyricsDraft = draft
        }
        model.selection = nil
        check("leaving an edit with changes asks to save it", model.askingToSaveLyricsEdit)
        model.askingToSaveLyricsEdit = false
        model.returnToLyricsEdit()
        check("Cancel in that question goes back to the edit", model.selection == edited.id && model.isEditingLyrics)
        model.cancelLyricsEdit()
        check("Cancel leaves the files alone", (try? Data(contentsOf: edited.folder.chords)) == foundChords && !model.separation.hasOriginal(edited))
        // A corrected line with a chord on its new word: saved at once, the other words and chords where they were.
        let foundLyrics = LyricsFile.load(from: edited.folder.lyrics)
        model.startEditingLyrics()
        if var draft = model.lyricsDraft, draft.lines.count > 1 {
            let places = draft.lines.map { $0.chords.map { [$0.word, $0.letter] } }
            draft.setText(draft.lines[0].text + " yeah", ofLine: 0)
            let added = draft.addChord(line: 0, word: draft.lines[0].words.count - 1)
            draft.rename(added, to: "D/F#")
            model.lyricsDraft = draft
            model.saveLyricsEdit()
            let corrected = LyricsFile.load(from: edited.folder.lyrics)
            let oldWords = (foundLyrics?.lines ?? []).flatMap(\.words)
            let newWords = (corrected?.lines ?? []).flatMap(\.words)
            check("corrected words are saved at once", !model.isEditingLyrics && corrected?.source == .edited
                  && corrected?.lines.first?.text.hasSuffix("yeah") == true)
            check("the other words keep their times", newWords.filter { $0.text != "yeah" } == oldWords)
            let saved = ChordRules.load(from: edited.folder.chords) ?? []
            let yeah = corrected?.lines.first?.words.last
            check("the added chord starts on its word", saved.contains { $0.chord == "D:maj/3" && $0.start == yeah?.start })
            let found = ChordRules.clean(ChordRules.load(from: edited.folder.chordsOriginal) ?? []).filter { $0.name != nil }
            check("the other chords keep their times", found.allSatisfy { chord in saved.contains { $0.start == chord.start && $0.chord == chord.chord } })
            model.startEditingLyrics()
            let again = model.lyricsDraft?.lines.map { $0.chords.filter { $0.name != "D/F♯" }.map { [$0.word, $0.letter] } }
            check("the chords show where they were", again == places, "\(again ?? []) vs \(places)")
            model.cancelLyricsEdit()
            check("both changed parts can be reverted", model.separation.hasOriginal(edited, .words) && model.separation.hasOriginal(edited, .chords))
            model.revertLyrics(edited, [.words])
            check("Revert Words Only keeps the chords", LyricsFile.load(from: edited.folder.lyrics) == foundLyrics
                  && ChordRules.load(from: edited.folder.chords)?.contains { $0.chord == "D:maj/3" } == true
                  && !model.separation.hasOriginal(edited, .words))
            model.revertLyrics(edited, [.chords])
            check("Revert Chords Only puts the chords back", (try? Data(contentsOf: edited.folder.chords)) == foundChords && !model.separation.hasOriginal(edited))
        } else {
            check("the sample lyrics have two lines", false)
        }
        // Two lines joined, then cut again: the chords never move.
        model.startEditingLyrics()
        if var draft = model.lyricsDraft, draft.lines.count > 1 {
            let texts = draft.lines.map(\.text)
            let names = draft.lines[0].chords.map(\.name) + draft.lines[0].trailing.map(\.name) + draft.lines[1].chords.map(\.name)
            let cut = draft.joinLine(1) ?? 0
            check("Delete at a line's start joins it, its chords with it", draft.lines[0].chords.map(\.name) == names)
            model.lyricsDraft = draft
            model.saveLyricsEdit()
            check("joined lines keep every chord in its place", model.separation.hasOriginal(edited, .words) && !model.separation.hasOriginal(edited, .chords))
            model.startEditingLyrics()
            if var joined = model.lyricsDraft {
                check("joined lines are saved", joined.lines.first?.chords.map(\.name) == names)
                joined.splitLine(0, text: joined.lines[0].text, at: cut)
                model.lyricsDraft = joined
                model.saveLyricsEdit()
            }
            check("Return cuts the line again", LyricsFile.load(from: edited.folder.lyrics)?.lines.map(\.text) == texts.filter { !$0.isEmpty }
                  && (try? Data(contentsOf: edited.folder.chords)) == foundChords)
            model.revertLyrics(edited)
            check("Revert puts the words and chords back", LyricsFile.load(from: edited.folder.lyrics) == foundLyrics && !model.separation.hasOriginal(edited))
        }
        // Return at the end of a line: an empty line between two verses, kept by Save.
        model.startEditingLyrics()
        if var draft = model.lyricsDraft, draft.lines.count > 2 {
            draft.splitLine(1, text: draft.lines[1].text, at: draft.lines[1].text.count)
            model.lyricsDraft = draft
            model.saveLyricsEdit()
            let saved = LyricsFile.load(from: edited.folder.lyrics)?.lines ?? []
            check("a blank line between verses is saved", saved.count == (foundLyrics?.lines.count ?? 0) + 1 && saved[safe: 2]?.words.isEmpty == true)
            check("a paragraph moves no chord", !model.separation.hasOriginal(edited, .chords))
            model.startEditingLyrics()
            check("the paragraph is there when edited again", model.lyricsDraft?.lines[safe: 2]?.text.isEmpty == true && model.lyricsDraft?.isChanged == false)
            model.cancelLyricsEdit()
            let rows = LyricsLayout.rows(lines: saved, chords: ChordRules.clean(ChordRules.load(from: edited.folder.chords) ?? []))
            check("the lyrics view shows the paragraph", rows.contains(.blank))

            model.revertLyrics(edited)
            // A whole song as a PDF: two columns take fewer pages than one, a larger size more.
            let song = FileManager.default.temporaryDirectory.appending(path: "pdf-\(UUID())")
            SeedData.writeSampleLyrics(seconds: 300, to: song.appending(path: "lyrics.json"))
            SeedData.writeSampleChords(seconds: 300, to: song.appending(path: "chords.json"))
            let lines = LyricsFile.load(from: song.appending(path: "lyrics.json"))?.lines ?? []
            let chords = ChordRules.clean(ChordRules.load(from: song.appending(path: "chords.json")) ?? [])
            try? FileManager.default.removeItem(at: song)
            func pages(_ columns: Int, _ size: Double) -> LyricsPDF.Document {
                LyricsPDF.make(title: edited.title, artist: edited.artist, lines: lines, chords: chords,
                               options: LyricsPDFOptions(columns: columns, fontSize: size, boldChords: true))
            }
            let one = pages(1, 12), two = pages(2, 12), large = pages(2, 20)
            check("the PDF has pages", one.pages > 0 && one.data.starts(with: Data("%PDF".utf8)), "\(one.pages) pages")
            check("two columns take fewer pages than one", two.pages < one.pages, "\(two.pages) vs \(one.pages)")
            check("a larger font takes more pages", large.pages > two.pages, "\(large.pages) vs \(two.pages)")
            var narrow = LyricsPDFOptions(columns: 1, fontSize: 20, boldChords: true)
            narrow.topMargin = LyricsPDFOptions.margins.lowerBound
            narrow.bottomMargin = LyricsPDFOptions.margins.lowerBound
            var wide = narrow
            wide.topMargin = LyricsPDFOptions.margins.upperBound
            wide.bottomMargin = LyricsPDFOptions.margins.upperBound
            let roomy = LyricsPDF.make(title: edited.title, artist: edited.artist, lines: lines, chords: chords, options: narrow)
            let tight = LyricsPDF.make(title: edited.title, artist: edited.artist, lines: lines, chords: chords, options: wide)
            check("larger top and bottom margins take more pages", tight.pages > roomy.pages, "\(tight.pages) vs \(roomy.pages)")
            // The title starts at the top margin.
            func titleTop(_ document: LyricsPDF.Document) -> CGFloat? {
                guard let page = PDFDocument(data: document.data)?.page(at: 0),
                      let title = page.selection(for: page.bounds(for: .mediaBox))?.selectionsByLine().first else { return nil }
                return page.bounds(for: .mediaBox).height - title.bounds(for: page).maxY
            }
            let top = titleTop(tight) ?? 0
            check("the title is under the top margin", abs(top - wide.topMargin) < 12, "\(top) pt from the top")
            let paper = PDFDocument(data: one.data)?.page(at: 0)?.bounds(for: .mediaBox).size
            check("the pages are the Mac's paper size", paper == NSPrintInfo.shared.paperSize, "\(paper.map { "\($0)" } ?? "-")")
            // The same lyrics as a Word document: a .docx (a zip), its chords over their letters with spaces.
            var wordOptions = LyricsPDFOptions(columns: 2, fontSize: 12, boldChords: true)
            wordOptions.word = true
            let docx = LyricsPDF.makeDocx(title: edited.title, artist: edited.artist, lines: lines, chords: chords, options: wordOptions)
            let xml = String(decoding: docx, as: UTF8.self)
            check("the Word export is a .docx", docx.starts(with: Data("PK".utf8)) && xml.contains("word/document.xml") && xml.contains("Courier New"),
                  "\(docx.count) bytes")
            check("the Word export has two columns and the lyrics", xml.contains("<w:cols w:num=\"2\"") && xml.contains(lines.first?.words.first?.text ?? "-"))
            let preview = LyricsPDF.make(title: edited.title, artist: edited.artist, lines: lines, chords: chords, options: wordOptions)
            check("the Word export has a preview", preview.pages > 0)
        } else {
            check("the sample lyrics have three lines", false)
        }
        model.selection = nil
        model.detailMode = .tracks
        model.delete(edited)

        let stuck = Song(title: "Interrompu")
        stuck.state = .separating
        context.insert(stuck)
        model.separation.resetInterrupted()
        check("an interrupted separation is reset on launch", stuck.state == .notSeparated)
        model.delete(stuck)

        guard let path = ProcessInfo.processInfo.environment["SEPARATRON_TEST_AUDIO"], !path.isEmpty else {
            print("SKIP real separation: set SEPARATRON_TEST_AUDIO to an audio file")
            return
        }
        guard let song = await model.importFiles([URL(fileURLWithPath: path)]).first else {
            check("the test audio file is imported", false, path)
            return
        }
        // A second song waits behind the first, then is taken out of the queue.
        let second = Song(title: "En attente")
        context.insert(second)
        model.separation.separate(song, preset: .fast)
        model.separation.separate(second, preset: .fast)
        check("the second song waits", second.state == .queued && model.separation.isBusy(with: second))
        model.separation.cancel(second)
        check("cancelling a waiting song takes it out", second.state == .notSeparated && !model.separation.isBusy(with: second))
        model.delete(second)

        let started = Date.now
        while model.separation.isBusy(with: song), Date.now.timeIntervalSince(started) < 900 {
            try? await Task.sleep(for: .seconds(1))
        }
        check("the separation finishes", song.state == .separated, "\(song.state) \(song.lastError ?? "")")
        let kinds = song.orderedStems.compactMap(\.kind)
        check("the Fast preset gives 6 tracks", kinds == SeparationPreset.fast.finalStems, kinds.map(\.rawValue).joined(separator: ", "))
        let files = kinds.filter { FileManager.default.fileExists(atPath: song.folder.stem($0).path) }
        check("every track has its file", files.count == kinds.count, "\(files.count) of \(kinds.count)")
        check("the processing time is kept", (song.processingSeconds ?? 0) > 0)
        check("the engine has its own FFmpeg", FileManager.default.isExecutableFile(atPath: EngineRuntime.root.appending(path: "venv/bin/ffmpeg").path))
        print("INFO separation took \(Int(Date.now.timeIntervalSince(started))) s")

        model.separation.separate(song, preset: .standard)
        try? await Task.sleep(for: .seconds(3))
        check("a second separation is running", song.state == .separating)
        model.separation.cancel(song)
        let cancelled = Date.now
        while model.separation.isBusy(with: song), Date.now.timeIntervalSince(cancelled) < 30 {
            try? await Task.sleep(for: .milliseconds(200))
        }
        check("cancelling stops the separation", !model.separation.isBusy(with: song))
        check("cancelling keeps the earlier tracks", song.state == .separated && song.stems.count == 6, "\(song.state) \(song.stems.count)")
        let still = kinds.filter { FileManager.default.fileExists(atPath: song.folder.stem($0).path) }
        check("the earlier track files are still there", still.count == kinds.count)

        // Chords from the tracks without vocals and drums (lv-chordia, on the CPU).
        try? FileManager.default.removeItem(at: song.folder.chords)
        let chordsStarted = Date.now
        model.separation.findChords(song)
        check("finding the chords starts", model.separation.isFindingChords(song))
        while model.separation.isFindingChords(song), Date.now.timeIntervalSince(chordsStarted) < 600 {
            try? await Task.sleep(for: .seconds(1))
        }
        let found = ChordRules.load(from: song.folder.chords) ?? []
        check("the chords are found", !found.isEmpty, model.separation.chordErrors[song.id] ?? "no file")
        check("the chords are in order", zip(found, found.dropFirst()).allSatisfy { $0.start <= $1.start && $0.end <= $1.start + 0.01 })
        check("the chords cover the song", abs((found.last?.end ?? 0) - song.duration) < 2, "\(found.last?.end ?? 0) of \(song.duration)")
        let named = ChordRules.clean(found).compactMap(\.name)
        print("INFO chords took \(Int(Date.now.timeIntervalSince(chordsStarted))) s: \(named.prefix(16).joined(separator: " "))")

        // Lyrics heard in the vocals (no LRCLIB in tests), then that text timed again on the vocals, as LRCLIB text is.
        try? FileManager.default.removeItem(at: song.folder.lyrics)
        let lyricsStarted = Date.now
        model.separation.findLyrics(song)
        check("finding the lyrics starts", model.separation.isFindingLyrics(song))
        while model.separation.isFindingLyrics(song), Date.now.timeIntervalSince(lyricsStarted) < 1_200 {
            try? await Task.sleep(for: .seconds(1))
        }
        let heard = LyricsFile.load(from: song.folder.lyrics)
        let heardWords = heard?.lines.flatMap(\.words) ?? []
        check("the lyrics are heard in the vocals", heard?.source == .transcribed && !heardWords.isEmpty,
              model.separation.lyricsErrors[song.id] ?? "no file")
        check("the words are in order", zip(heardWords, heardWords.dropFirst()).allSatisfy { $0.start <= $1.start + 0.01 })
        print("INFO lyrics took \(Int(Date.now.timeIntervalSince(lyricsStarted))) s: \(heard?.lines.prefix(3).map(\.text).joined(separator: " / ") ?? "")")
        if let heard, !heardWords.isEmpty {
            let text = heard.lines.map(\.text).joined(separator: "\n")
            let aligned = FileManager.default.temporaryDirectory.appending(path: "aligned-\(UUID()).json")
            let alignStarted = Date.now
            let job = LyricsJob(vocals: song.folder.stem(.vocals), text: text, modelDir: EngineRuntime.models, output: aligned)
            _ = try? await model.engine.runLyrics(job) { _ in }
            let timed = LyricsFile.load(from: aligned)
            check("a known text is timed on the vocals", timed?.source == .lrclib && timed?.lines.count == heard.lines.count,
                  "\(timed?.lines.count ?? -1) of \(heard.lines.count) lines")
            let timedWords = timed?.lines.flatMap(\.words) ?? []
            check("the timed words are in order", !timedWords.isEmpty && zip(timedWords, timedWords.dropFirst()).allSatisfy { $0.start <= $1.start + 0.01 })
            print("INFO alignment took \(Int(Date.now.timeIntervalSince(alignStarted))) s")
            try? FileManager.default.removeItem(at: aligned)

            model.selection = nil
        }
        model.delete(song)
    }

    /// Phase 4: the player, on a song with two FLAC tracks of 1 s and 2 s.
    private static func playerChecks(model: AppModel) async {
        let context = model.container.mainContext
        let player = model.player
        let song = Song(title: "Lecteur")
        song.sourceExtension = "wav"
        context.insert(song)
        var stems: [Stem] = []
        for (kind, seconds) in [(StemKind.bass, 1.0), (.drums, 2.0)] {
            let stem = Stem(kind: kind)
            context.insert(stem)
            stem.song = song
            stems.append(stem)
            do {
                try FileManager.default.createDirectory(at: song.folder.stems, withIntermediateDirectories: true)
                try writeTone(to: song.folder.stem(kind), seconds: seconds, flac: true)
            } catch {
                check("FLAC test tracks are written", false, "\(error)")
                return
            }
        }
        song.state = .separated
        try? context.save()

        // Selecting the song makes the detail view load it, like a click would.
        model.selection = song.id
        try? await Task.sleep(for: .seconds(0.5))
        check("selecting a song loads it in the player", player.songID == song.id)
        check("the player loads every track", player.hasTracks && player.loadError == nil, player.loadError ?? "")
        check("the length is the longest track", abs(player.duration - 2) < 0.01, "\(player.duration)")

        player.play()
        try? await Task.sleep(for: .seconds(0.6))
        check("playing moves the playhead", player.isPlaying && player.position > 0.3, "\(player.position)")
        player.pause()
        let paused = player.position
        try? await Task.sleep(for: .seconds(0.3))
        check("pause holds the playhead", !player.isPlaying && abs(player.position - paused) < 0.01)

        player.seek(to: 1.5)
        check("seeking moves the playhead", abs(player.position - 1.5) < 0.01)
        player.seek(to: 9)
        check("seeking past the end stops at the end", abs(player.position - 2) < 0.01)

        let (bass, drums) = (stems[0], stems[1])
        bass.volume = 0.5
        try? await Task.sleep(for: .milliseconds(50))
        check("volume is applied (squared)", player.gain(of: bass) == 0.25, "\(player.gain(of: bass) ?? -1)")
        drums.isMuted = true
        try? await Task.sleep(for: .milliseconds(50))
        check("a track turned off is silent", player.gain(of: drums) == 0 && player.gain(of: bass) == 0.25)
        drums.isMuted = false
        bass.pan = -1
        try? await Task.sleep(for: .milliseconds(50))
        check("turning it on brings it back", player.gain(of: drums) == 1 && player.gain(of: bass) == 0.25)

        // Track menu: choose a track, then M turns it on or off.
        let order = song.orderedStems.compactMap(\.kind)
        model.selectedStem = nil
        model.moveStemSelection(by: 1)
        check("Next Track starts at the first track", model.selectedStem == order.first)
        model.moveStemSelection(by: 1)
        model.moveStemSelection(by: 5)
        check("Next Track stops at the last track", model.selectedStem == order.last)
        model.moveStemSelection(by: -1)
        check("Previous Track goes up", model.selectedStem == order.first)
        model.selectedStemRecord?.isMuted = true
        check("M turns the chosen track off", song.stems.filter(\.isMuted).map(\.kind) == [order.first] && model.hasMutedTrack)
        model.muteAll()
        try? await Task.sleep(for: .milliseconds(50))
        check("All Off turns every track off", song.stems.allSatisfy(\.isMuted) && !model.hasUnmutedTrack)
        check("All Off silences the player", song.stems.allSatisfy { player.gain(of: $0) == 0 })
        model.unmuteAll()
        check("All On turns every track on", !model.hasMutedTrack && model.hasUnmutedTrack)

        // S: only that track on; a second S turns every track back on.
        model.solo([bass])
        try? await Task.sleep(for: .milliseconds(50))
        check("Solo turns the track on and every other one off",
              !bass.isMuted && song.stems.filter { $0 !== bass }.allSatisfy(\.isMuted) && model.isSolo([bass]))
        check("Solo silences the other tracks", player.gain(of: drums) == 0 && player.gain(of: bass) == 0.25)
        model.solo([drums])
        check("Solo on another track moves the solo", model.isSolo([drums]) && bass.isMuted)
        model.solo([drums])
        check("Solo again turns every track back on", !model.hasMutedTrack && !model.isSolo([drums]))

        // Master volume: the whole mix, squared, from 0 to 1.
        player.masterVolume = 0.5
        check("master volume is applied (squared)", player.masterGain == 0.25, "\(player.masterGain)")
        player.masterVolume = 1.5
        check("master volume above 100% amplifies (squared, in dB above 1)", player.masterGain == 2.25
              && abs(player.appliedBoost - Float(20 * log10(2.25))) < 0.001, "\(player.masterGain) \(player.appliedBoost)")
        player.masterVolume += 0.8
        check("master volume stops at 200%", player.masterVolume == MixRules.maxMasterVolume && player.masterGain == 4)
        player.masterVolume = 0.5
        check("no boost at 100% or less", player.appliedBoost == 0, "\(player.appliedBoost)")
        player.masterVolume = 1

        // The pan slider goes back to the center on a double-click.
        let panSlider = CenteringSlider(value: 0.5, minValue: -1, maxValue: 1, target: nil, action: nil)
        var centered = false
        panSlider.onDoubleClick = { centered = true }
        if let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, eventNumber: 0, clickCount: 2, pressure: 1) {
            panSlider.mouseDown(with: click)
        }
        check("double-clicking the pan slider centers it", centered && panSlider.doubleValue == 0)

        // Guitars: split, joined, and the names given to tracks.
        let band = Song(title: "Two guitars")
        context.insert(band)
        for kind in [StemKind.vocals, .guitar, .other] {
            let stem = Stem(kind: kind)
            context.insert(stem)
            stem.song = band
            if kind == .guitar { (stem.volume, stem.pan) = (0.6, -0.5) }
        }
        band.state = .separated
        // Saved like an import, so its id stays the same when the split saves.
        try? context.save()
        model.selection = band.id
        let bandKinds = { band.orderedStems.compactMap(\.kind) }
        check("a guitar track can be split, not joined", model.canSplitGuitars && !model.canJoinGuitars)
        check("without a split saved, it is explained first", !model.splitSavedGuitars(of: band))
        do {
            try FileManager.default.createDirectory(at: band.folder.stems, withIntermediateDirectories: true)
            for part in GuitarSplit.parts { try writeTone(to: band.folder.stem(part), seconds: 1, flac: true) }
            let levels = GuitarSplit(loudest: ["guitar": -20, "acousticGuitar": -24, "electricGuitar": -22, "otherGuitar": -25])
            try JSONEncoder().encode(levels).write(to: band.folder.guitarSplit)
        } catch { check("the split's files are written", false, "\(error)") }
        band.renameTrack(.guitar, to: "  David’s   guitar ")
        check("a saved split is used at once", model.splitSavedGuitars(of: band)
            && bandKinds() == [.vocals, .acousticGuitar, .electricGuitar, .otherGuitar, .other], "\(bandKinds())")
        check("the parts keep the guitar's settings", band.parts(of: .guitars).allSatisfy { $0.volume == 0.6 && $0.pan == -0.5 })
        check("the group keeps the guitar's name", TrackGroup.guitars.title(in: band) == "David’s guitar")
        model.guitarsExpanded = false
        model.selectedStem = .vocals
        model.moveStemSelection(by: 1)
        check("Next Track skips the folded guitars", model.selectedStem == .other)
        model.guitarsExpanded = true
        if let electric = band.stems.first(where: { $0.kind == .electricGuitar }) {
            model.startRenaming(electric)
            model.trackNameDraft = "Solo"
            model.finishRenamingTrack()
            check("a track shows the name given", electric.title == "Solo" && electric.mixerTitle == "Solo" && model.renamingTrack == nil)
        }
        check("exports use the names", model.dawProject(of: band, stems: band.orderedStems, labels: false).tracks.map(\.name).contains("Solo"))
        // Out of the group, and back.
        model.selectedStem = .electricGuitar
        model.toggleGrouping()
        check("a track taken out goes after its group, with its whole name", band.parts(of: .guitars).compactMap(\.kind) == [.acousticGuitar, .otherGuitar]
            && band.mixerLines.map(\.id).count == 6 && band.stems.first { $0.kind == .electricGuitar }?.group == nil)
        model.guitarsExpanded = false
        check("it stays chosen and shown when the group folds", model.selectedStem == .electricGuitar)
        model.toggleGrouping()
        check("put back in a folded group, it is hidden", model.selectedStem == nil && band.parts(of: .guitars).count == 3)
        model.guitarsExpanded = true
        model.setGrouped(GuitarSplit.parts, false, in: band)
        check("with every track out, the group has no row but the guitars can be joined", band.mixerLines.count == 5 && model.canJoinGuitars)
        model.startRenaming(.guitars, of: band)
        check("a group is renamed as its track", model.trackNameDraft == "David’s guitar" && model.renamingTrack?.isGroup == true)
        model.renamingTrack = nil
        model.splitOrJoinGuitars()
        check("joining puts the parts back in their group", GuitarSplit.parts.allSatisfy { !band.isUngrouped($0) })
        check("joining brings the guitar track back", bandKinds() == [.vocals, .guitar, .other], "\(bandKinds())")
        check("with its settings and its name", band.stems.first { $0.kind == .guitar }.map { $0.volume == 0.6 && $0.pan == -0.5 && $0.title == "David’s guitar" } ?? false)
        band.renameTrack(.guitar, to: " ")
        check("an empty name gives the track's own back", band.stems.first { $0.kind == .guitar }?.title == StemKind.guitar.displayName)
        model.selectedStem = nil
        // The parts taken out are deleted a second later.
        try? await Task.sleep(for: .seconds(1.5))
        model.selection = nil
        context.delete(band)
        try? context.save()

        // Drum group: the drum parts fold under Drums.
        check("a single drum track makes no group", model.drumParts.isEmpty)
        let kit = Song(title: "Drum kit")
        context.insert(kit)
        for kind in [StemKind.vocals, .kick, .snare, .bass] {
            let stem = Stem(kind: kind)
            context.insert(stem)
            stem.song = kit
        }
        kit.state = .separated
        model.selection = kit.id
        model.drumsExpanded = true
        check("the drum parts are grouped in order", model.drumParts.compactMap(\.kind) == [.kick, .snare])
        model.selectedStem = .vocals
        model.moveStemSelection(by: 1)
        check("Next Track goes into an open drum group", model.selectedStem == .kick)
        model.drumsExpanded = false
        check("folding the group drops a hidden chosen track", model.selectedStem == nil)
        model.selectedStem = .vocals
        model.moveStemSelection(by: 1)
        check("Next Track skips a folded drum group", model.selectedStem == .bass)
        model.setDrums(on: false)
        check("the group switch turns every drum part off", model.drumParts.allSatisfy(\.isMuted) && kit.stems.filter(\.isMuted).count == 2)
        model.setDrums(on: true)
        check("the group switch turns them back on", !kit.stems.contains(where: \.isMuted))
        model.drumsExpanded = true
        model.selectedStem = nil
        context.delete(kit)
        model.selection = song.id
        try? await Task.sleep(for: .seconds(0.5))
        try? await Task.sleep(for: .milliseconds(50))

        player.seek(to: 1.6)
        player.play()
        try? await Task.sleep(for: .seconds(0.9))
        check("playback stops at the end and returns to the start", !player.isPlaying && player.position == 0, "\(player.isPlaying) \(player.position)")

        player.isLooping = true
        player.seek(to: 1.6)
        player.play()
        try? await Task.sleep(for: .seconds(0.9))
        check("loop starts again from the top", player.isPlaying && player.position < 1, "\(player.isPlaying) \(player.position)")
        player.isLooping = false
        player.pause()

        // Loop a part: playback stays in it; from after it, it starts at its start.
        player.loopRegion = LoopRegion(from: 0.5, to: 1.0, duration: player.duration)
        player.isLooping = true
        player.seek(to: 0.6)
        player.play()
        try? await Task.sleep(for: .seconds(1.2))
        check("a loop region plays over and over", player.isPlaying && (0.5...1.0).contains(player.position), "\(player.isPlaying) \(player.position)")
        player.pause()
        player.seek(to: 1.5)
        player.play()
        try? await Task.sleep(for: .seconds(0.1))
        check("playing after the loop starts at its start", player.isPlaying && (0.5...0.8).contains(player.position), "\(player.position)")
        player.pause()
        player.seek(to: 1.2)
        model.setLoopEdge(start: true)
        check("I sets the loop start at the playhead", player.loopRegion?.start == 1.2 && player.loopRegion?.end == player.duration, "\(String(describing: player.loopRegion))")
        player.seek(to: 1.6)
        model.setLoopEdge(start: false)
        check("O sets the loop end at the playhead", player.loopRegion?.start == 1.2 && player.loopRegion?.end == 1.6)
        player.isLooping = false
        check("turning Loop off keeps the loop region visible without looping", player.loopRegion != nil && player.activeLoop == nil)
        player.loopRegion = LoopRegion(from: 0.5, to: 1.0, duration: player.duration)
        model.clearLoop()
        check("Clear Loop takes the loop region away", player.loopRegion == nil)

        // Tempo: the beats found give the tempo and the metronome's clicks; a tempo set wins.
        try? TempoRules.save(BeatsFile(beats: [0, 0.5, 1, 1.5, 2], downbeats: [0, 2]), to: song.folder.beats)
        model.refreshBeats()
        check("the tempo comes from the beats found", model.tempo(of: song) == 120 && player.metronomeBeats.count == 5)
        check("the metronome accents the first beat of each bar", player.metronomeBeats.filter(\.isDownbeat).map(\.time) == [0, 2])
        model.setTempo(60)
        check("a tempo set is kept on the song", song.bpm == 60 && model.tempo(of: song) == 60 && player.metronomeBeats.map(\.time) == [0, 1, 2])
        model.setTempo(120)
        check("setting the tempo found again follows the band", song.bpm == nil)

        // View > Chord Grid: a cell per beat of the metronome, the chords where they start, sections guessed
        // from the lyrics and changed with the Song menu.
        let gridBeats = stride(from: 0.0, to: 10, by: 0.5).map { $0 }
        try? TempoRules.save(BeatsFile(beats: gridBeats, downbeats: gridBeats.filter { $0.truncatingRemainder(dividingBy: 2) == 0 }), to: song.folder.beats)
        SeedData.writeSampleChords(seconds: 10, to: song.folder.chords)
        let chorusLine = [LyricWord(text: "la", start: 4, end: 4.5), LyricWord(text: "la", start: 4.5, end: 5),
                          LyricWord(text: "love", start: 5, end: 5.5)]
        try? LyricsFile(source: .lrclib, language: "en", lines: [
            LyricLine(start: 4, end: 5.5, words: chorusLine), LyricLine(start: 5.5, end: 5.5, words: []),
            LyricLine(start: 8, end: 9.5, words: chorusLine.map { LyricWord(text: $0.text, start: $0.start + 4, end: $0.end + 4) }),
        ]).save(to: song.folder.lyrics)
        model.refreshBeats()
        model.detailMode = .grid
        let grid = model.chordGrid(of: song)
        check("the chord grid has a bar every four beats", grid.meter == 4 && grid.bars.count == 5 && grid.bars.allSatisfy { $0.cells.count == 4 },
              "\(grid.meter) \(grid.bars.map(\.cells.count))")
        check("a chord is written where it starts", grid.bars[0].cells.map(\.label) == ["C", nil, nil, nil] && grid.bars[1].cells[0].label == "G/B")
        check("the sections are guessed from the lyrics", grid.sections.map(\.kind) == [.intro, .chorus] && !grid.sectionsSaved,
              "\(grid.sections)")
        check("the sections can change in the chord grid", model.canChangeSections(song))
        model.startSection(.verse, atBar: 1)
        let changed = model.chordGrid(of: song)
        check("a section started on a bar is saved with the song", changed.sectionsSaved && changed.titles == ["Intro", "Verse", "Chorus"]
              && SectionRules.load(from: song.folder.sections)?.count == 3, "\(changed.titles)")
        // Split, merge and move, each undone with Edit > Undo.
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
        }
        check("a bar no section starts on can split one", model.canSplitSection(atBar: 3) && !model.canSplitSection(atBar: 2))
        step { model.splitSection(atBar: 3) }
        check("Split Section Here cuts the section in two of the same kind", model.chordGrid(of: song).titles == ["Intro", "Verse", "Chorus 1", "Chorus 2"],
              "\(model.chordGrid(of: song).titles)")
        step { model.mergeSection(3, withNext: false) }
        check("Merge with Previous joins them again", model.chordGrid(of: song).titles == ["Intro", "Verse", "Chorus"])
        undo.undo()
        check("Undo brings the split back", model.chordGrid(of: song).titles == ["Intro", "Verse", "Chorus 1", "Chorus 2"])
        undo.redo()
        check("Redo merges them again", model.chordGrid(of: song).titles == ["Intro", "Verse", "Chorus"])
        step { model.moveSection(2, toBar: 3) }
        check("a section moved starts on the bar it was dragged to", model.chordGrid(of: song).sections[2].start == model.chordGrid(of: song).bars[3].start)
        step { model.mergeSection(0, withNext: true) }
        check("Merge with Next keeps the first one's kind", model.chordGrid(of: song).sections.map(\.kind) == [.intro, .chorus])
        model.undoManager = nil
        model.guessSectionsAgain()
        check("Guess Sections Again asks first", model.pendingGuessSections?.id == song.id && model.chordGrid(of: song).sectionsSaved)
        model.confirmGuessSectionsAgain()
        check("Guess Sections Again forgets the sections set", !model.chordGrid(of: song).sectionsSaved
              && !FileManager.default.fileExists(atPath: song.folder.sections.path))
        // A double click on an empty cell adds a chord there; Remove Chord takes it out again.
        check("an empty cell has no chord written", model.gridChord(atBeat: 1) == nil && model.gridChord(atBeat: 0) != nil)
        model.editGridChord(atBeat: 1)
        if let change = model.changingChord, change.adding {
            model.saveChordChange(change, chord: "F:maj", shape: nil, everywhere: false)
            let added = model.chordGrid(of: song)
            check("Add Chord writes the chord on the cell clicked, the others stay", added.bars[0].cells.map(\.label) == ["C", "F", nil, nil]
                  && added.bars[1].cells[0].label == "G/B", "\(added.bars[0].cells.map(\.label))")
            model.removeGridChord(atBeat: 1)
            check("Remove Chord takes it out, the chord before plays on", model.chordGrid(of: song).bars[0].cells.map(\.chord) == ["C", "C", "C", "C"],
                  "\(model.chordGrid(of: song).bars[0].cells.map(\.chord))")
        } else {
            check("a double click on an empty cell opens Add Chord", false)
        }
        model.changingChord = nil
        model.detailMode = .tracks
        try? FileManager.default.removeItem(at: song.folder.lyrics)
        try? FileManager.default.removeItem(at: song.folder.chords)
        try? TempoRules.save(BeatsFile(beats: [0, 0.5, 1, 1.5, 2], downbeats: [0, 2]), to: song.folder.beats)
        model.refreshBeats()
        player.metronomeOn = true
        player.seek(to: 0)
        player.play()
        try? await Task.sleep(for: .seconds(0.4))
        check("the song plays with the metronome on", player.isPlaying && player.position > 0.2, "\(player.position)")
        player.rate = 0.75
        try? await Task.sleep(for: .seconds(0.2))
        check("a speed change with the metronome on keeps playing", player.isPlaying)
        player.pause()
        player.rate = PlaybackSpeed.normal
        player.metronomeOn = false

        // The options of the count in the menu bar, as in the menu beside its checkbox.
        let options = countInOptionsMenu()
        let bars = String(localized: "2 Bars")
        check("Playback > Count-In Options has the bars and the volumes",
              options.map { menu in menu.items.map(\.title).contains(bars) && menu.items.contains { $0.title.contains("80") && $0.state == .on } } == true,
              "\(options?.items.map { "\($0.title)\($0.state == .on ? " on" : "")" } ?? [])")
        print("COUNTIN MENU \(options?.items.map { "\($0.state == .on ? "✓" : "")\($0.isSeparatorItem ? "—" : $0.title)" } ?? [])")
        if let options, let index = options.items.firstIndex(where: { $0.title == bars }) {
            options.performActionForItem(at: index)
            check("choosing 2 Bars in it counts two bars", player.countInBars == 2, "\(player.countInBars)")
            player.countInBars = 1
        }

        // The count before the song: a bar at 120 BPM (2 s), the playhead still, then the song.
        player.countInOn = true
        player.seek(to: 0)
        player.togglePlayback()
        check("Play counts before the song", player.isPlaying && player.isCounting)
        try? await Task.sleep(for: .seconds(1.15))
        check("the playhead waits during the count", player.position == 0 && player.countNumber == 3, "\(player.position) \(String(describing: player.countNumber))")
        player.togglePlayback()
        check("Space during the count calls it off", !player.isPlaying && !player.isCounting && player.countNumber == nil && player.position == 0)
        player.togglePlayback()
        try? await Task.sleep(for: .seconds(3))
        check("the song starts after the count", player.isPlaying && player.countNumber == nil && (0.2...1.2).contains(player.position), "\(player.position)")
        player.seek(to: 0.5)
        check("moving the playhead while playing doesn’t count", player.isPlaying && !player.isCounting)
        player.pause()
        player.countInOn = false

        // Playback speed: faster and slower in steps, the pitch unit follows, back to normal.
        player.rate = PlaybackSpeed.faster(than: player.rate)
        check("Faster speeds playback up a step", player.rate == 1.05 && player.appliedRate == 1.05)
        player.rate = PlaybackSpeed.slower(than: PlaybackSpeed.slower(than: player.rate))
        check("Slower slows it down a step", player.rate == 0.95 && player.appliedRate == 0.95)
        player.rate = 1.5
        player.seek(to: 0)
        player.play()
        try? await Task.sleep(for: .seconds(0.6))
        let fast = player.position
        player.pause()
        check("at 150 % the song moves faster than the clock", fast > 0.65, "\(fast)")
        player.rate = PlaybackSpeed.normal
        check("Normal Speed goes back to 100 %", player.appliedRate == 1)

        // Phase 5: waveforms and zoom.
        let drumsAudio = song.folder.stem(.drums)
        let drumsCache = song.folder.peaks(.drums)
        let peaks = await model.peaks.peaks(for: drumsAudio, cache: drumsCache)
        check("peaks are built for a track", peaks?.count == 345, "\(peaks?.count ?? -1)")
        check("the 440 Hz tone peaks near 0.2", abs((peaks?.maxs.max() ?? 0) - 0.2) < 0.01)
        check("peaks are cached on disk", FileManager.default.fileExists(atPath: drumsCache.path))
        let fromDisk = (try? Data(contentsOf: drumsCache)).flatMap(Peaks.init(encoded:))
        check("the cache reads back the same", fromDisk == peaks)

        model.timeline.showAll()
        player.seek(to: 0.5)
        model.zoom(by: 4)
        check("zooming in shows a quarter of the song", model.timeline.zoom == 4 && abs(model.timeline.length(duration: player.duration) - 0.5) < 0.01)
        check("zoom keeps the playhead in view", (0...1).contains(model.timeline.fraction(of: 0.5, duration: player.duration)))
        model.timeline.follow(1.8, duration: player.duration)
        check("the view follows the playhead", model.timeline.start > 1)
        model.timeline.showAll()
        check("Show All goes back to the whole song", model.timeline.zoom == 1 && model.timeline.start == 0)

        await exportChecks(model: model, song: song)
        await keyChecks(model: model)

        let original = Song(title: "Original")
        original.sourceExtension = "wav"
        context.insert(original)
        try? FileManager.default.createDirectory(at: original.folder.url, withIntermediateDirectories: true)
        try? writeTone(to: original.folder.original(extension: "wav"), seconds: 1)
        model.selection = original.id
        try? await Task.sleep(for: .seconds(0.5))
        check("a song with no tracks plays its original", player.hasTracks && abs(player.duration - 1) < 0.01)

        await countInTimingChecks(model: model)
        model.delete(original)
        model.selection = song.id
        model.delete(song)
        check("deleting the loaded song unloads the player", !player.hasTracks)
    }

    /// The Count-In Options menu of the menu bar, filled as when it opens.
    private static func countInOptionsMenu() -> NSMenu? {
        let title = String(localized: "Count-In Options")
        for item in NSApp.mainMenu?.items ?? [] {
            guard let menu = item.submenu else { continue }
            menu.delegate?.menuNeedsUpdate?(menu)
            guard let options = menu.items.first(where: { $0.title == title })?.submenu else { continue }
            options.delegate?.menuNeedsUpdate?(options)
            return options
        }
        return nil
    }

    /// The count before the song, as heard: the song's next beat is one beat after the last click, at any
    /// speed, from a beat or between two. Measured on drum hits, which keep their attack at any speed.
    private static func countInTimingChecks(model: AppModel) async {
        let player = model.player
        let hits = Song(title: "Hits")
        hits.sourceExtension = "wav"
        model.container.mainContext.insert(hits)
        try? FileManager.default.createDirectory(at: hits.folder.url, withIntermediateDirectories: true)
        // As many tracks as a song can have: starting them all takes a while.
        try? FileManager.default.createDirectory(at: hits.folder.stems, withIntermediateDirectories: true)
        for kind in [StemKind.leadVocals, .backingVocals, .kick, .snare, .toms, .hihat, .ride, .crash, .bass, .guitar, .piano, .other] {
            let stem = Stem(kind: kind)
            model.container.mainContext.insert(stem)
            stem.song = hits
            try? writeHits(to: hits.folder.stem(kind), seconds: 4)
        }
        hits.state = .separated
        // Saved first: its id changes when it is saved, and the song would no longer be the one chosen.
        try? model.container.mainContext.save()
        model.selection = hits.id
        try? await Task.sleep(for: .seconds(0.5))
        player.metronomeBeats = (0..<8).map { Beat(time: Double($0) * 0.5, isDownbeat: $0 % 4 == 0) }
        player.countInOn = true
        let cases = [
            (rate: 1.0, from: 0.0, bars: 1, cold: true), (1, 0, 1, false), (1, 0.25, 1, false), (1, 0, 2, false),
            (0.75, 0, 1, true), (0.75, 0, 1, false), (0.75, 0.25, 1, false), (0.5, 0, 1, true), (0.5, 0, 1, false),
            (1.5, 0, 1, true), (1.5, 0, 2, false),
        ]
        for (rate, position, bars, cold) in cases {
            player.rate = rate
            player.countInBars = bars
            let beat = 0.5 / rate
            let heard = await player.measureCountIn(from: position, seconds: Double(4 * bars + 1) * beat + 0.7, cold: cold)
            let gaps = zip(heard.clicks.dropFirst(), heard.clicks).map { $0 - $1 }
            let nextBeat = heard.song.map { $0 - (heard.clicks.last ?? 0) }
            let detail = "\(heard.clicks.count) clicks \(gaps.map(milliseconds).joined(separator: ", ")) ms apart, the first \(heard.peaks.first ?? 0) loud, the second \(heard.peaks.dropFirst().first ?? 0), the beat \(nextBeat.map(milliseconds) ?? "missing") ms after the last one, for a beat of \(milliseconds(beat)) ms, the tracks \(milliseconds(heard.spread)) ms apart"
            let name = "the count of \(bars * 4) into the song at \(Int(rate * 100)) % from \(position) s\(cold ? ", at the first Play" : "")"
            print("COUNTIN \(name): \(detail)")
            check("\(name): every click is heard, the first one as loud", heard.clicks.count == 4 * bars
                  && gaps.allSatisfy { abs($0 - beat) < 0.005 } && abs((heard.peaks.first ?? 0) - (heard.peaks.dropFirst().first ?? 1)) < 0.01, detail)
            check("\(name): the 12 tracks start together, on the beat", nextBeat.map { abs($0 - beat) < 0.02 } == true && heard.spread < 0.001, detail)
        }
        player.countInBars = 1
        player.rate = PlaybackSpeed.normal
        player.countInOn = false
        model.delete(hits)
    }

    private static func milliseconds(_ seconds: Double) -> String { "\(Int((seconds * 1000).rounded()))" }

    /// A drum hit every half second, 44.1 kHz stereo.
    private static func writeHits(to url: URL, seconds: Double, level: Double = 1.0 / 12) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let frames = AVAudioFrameCount(44_100 * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0..<2 {
            let samples = buffer.floatChannelData![channel]
            for frame in 0..<Int(frames) {
                let t = Double(frame % 22_050) / 44_100
                samples[frame] = Float(0.6 * exp(-t / 0.02) * sin(2 * .pi * 900 * t) * level)
            }
        }
        let flac: [String: Any] = [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2]
        try AVAudioFile(forWriting: url, settings: url.pathExtension == "flac" ? flac : format.settings).write(from: buffer)
    }

    /// The song in another key: its chords, the player's two pitch changes, and the exports, measured.
    private static func keyChecks(model: AppModel) async {
        let context = model.container.mainContext
        let song = Song(title: "Key")
        song.state = .separated
        context.insert(song)
        for kind in [StemKind.bass, .drums] {
            let stem = Stem(kind: kind)
            context.insert(stem)
            stem.song = song
        }
        try? FileManager.default.createDirectory(at: song.folder.stems, withIntermediateDirectories: true)
        for kind in [StemKind.bass, .drums] { try? writeHits(to: song.folder.stem(kind), seconds: 3, level: 1) }
        SeedData.writeSampleChords(seconds: 10, to: song.folder.chords)
        try? context.save()
        model.selection = song.id
        model.player.load(song)

        check("a song plays in its own key at first", song.keyShift == 0 && model.canMoveKey(by: 1) && model.canMoveKey(by: -1))
        model.setKey(2)
        check("the key is kept with the song", song.keyShift == 2)
        check("the player moves the tracks and not the drums", model.player.appliedPitch == (200, 0), "\(model.player.appliedPitch)")
        check("the chords follow the key, the file keeps them", song.shownChords()?.first?.name == "D" && song.chords()?.first?.name == "C")
        model.setCapo(2)
        check("with a capo as high, the shapes are the recorded chords", song.shownChords()?.first?.name == "C")
        check("the key and the capo are printed", song.printedDetails.contains("+2") && song.printedDetails.contains("Capo 2"), song.printedDetails)
        model.setCapo(0)
        model.setKey(40)
        check("the key stays in its range", song.keyShift == 6 && !model.canMoveKey(by: 1))
        model.player.load(nil)
        check("no song, no key change", model.player.appliedPitch.tracks == 0)
        model.player.load(song)
        check("the song comes back in its key", model.player.appliedPitch.tracks == 600)

        // The exports: as long, in step, the drums at 900 Hz and the bass moved.
        let out = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "separatron-key-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: out) }
        let recorded = measureHits(song.folder.stem(.bass))
        for key in [-6, -2, 3, 6] {
            let wanted = 900 * pow(2, Double(key) / 12)
            let folder = try? await model.exportTracks(of: song, kinds: [.bass, .drums], into: out, format: .wav, key: key) { _ in }.get()
            let bass = folder.map { measureHits($0.appending(path: "Key - Bass.wav")) }
            let drums = folder.map { measureHits($0.appending(path: "Key - Drums.wav")) }
            let detail = "bass \(String(describing: bass)), drums \(String(describing: drums)), recorded \(recorded)"
            print("KEY \(key): \(detail)")
            check("exported at \(key), the tracks are as long and in step", bass.map {
                $0.frames == recorded.frames && abs($0.time - recorded.time) < 0.005 } == true && drums?.time == recorded.time, detail)
            check("exported at \(key), the bass is moved and the drums are not", bass.map { abs(1200 * log2($0.frequency / wanted)) < 35 } == true
                  && drums.map { abs(1200 * log2($0.frequency / 900)) < 35 } == true, detail)
            for (muted, kind) in [(StemKind.drums, StemKind.bass), (.bass, .drums)] {
                for stem in song.stems { stem.isMuted = stem.kind == muted }
                let url = out.appending(path: "mix \(key) \(kind.rawValue).wav")
                _ = await model.exportMix(of: song, to: url, format: .wav, key: key) { _ in }
                let mix = measureHits(url)
                check("the mix at \(key), \(kind.rawValue) alone, is in step and in its key", mix.frames == recorded.frames
                      && abs(mix.time - recorded.time) < 0.005 && abs(1200 * log2(mix.frequency / (kind == .bass ? wanted : 900))) < 35, "\(mix)")
            }
        }
        for stem in song.stems { stem.isMuted = false }
        let project = model.dawProject(of: song, stems: song.orderedStems, labels: true, key: 2)
        check("a project's chords are in the key exported", project.chords.first?.title == "D"
              && model.dawProject(of: song, stems: song.orderedStems, labels: true).chords.first?.title == "C")
        let session = try? await model.exportProject(of: song, stems: song.orderedStems, kind: .soundCraft, version: .aup3, labels: true, to: out, key: 3) { _ in }.get()
        let moved = session.map { measureHits($0.appending(path: "Audio Files/Bass.wav")) }
        check("a session's tracks are transposed", moved.map { abs(1200 * log2($0.frequency / (900 * pow(2, 0.25)))) < 35 && $0.frames == recorded.frames } == true, "\(String(describing: moved))")
        model.selection = nil
        model.delete(song)
    }

    /// The hits of `writeHits`: the second one's middle, by its energy, its strongest frequency, and the file's length.
    private static func measureHits(_ url: URL) -> (time: Double, frequency: Double, frames: Int64) {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let samples = buffer.floatChannelData?[0] else { return (-1, 1, 0) }
        let rate = file.processingFormat.sampleRate
        let range = Int(0.8 * rate)..<min(Int(1.2 * rate), Int(buffer.frameLength))
        var sum = 0.0, weight = 0.0
        for frame in range {
            let energy = Double(samples[frame] * samples[frame])
            sum += energy * Double(frame) / rate
            weight += energy
        }
        var best = (frequency: 1.0, power: -1.0)
        for frequency in stride(from: 500.0, through: 1500, by: 5) {
            var c = 0.0, s = 0.0
            for frame in range {
                let phase = 2 * Double.pi * frequency * Double(frame) / rate
                c += Double(samples[frame]) * cos(phase)
                s += Double(samples[frame]) * sin(phase)
            }
            if c * c + s * s > best.power { best = (frequency, c * c + s * s) }
        }
        return (sum / max(weight, 1e-12), best.frequency, file.length)
    }

    /// Phase 6: export tracks and mixes. `song` has bass (1 s) and drums (2 s), 440 Hz at 0.2.
    private static func exportChecks(model: AppModel, song: Song) async {
        let out = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "separatron-export-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: out) }
        func length(_ url: URL) -> Double {
            guard let file = try? AVAudioFile(forReading: url) else { return -1 }
            return Double(file.length) / file.processingFormat.sampleRate
        }
        func peak(_ url: URL) -> Float {
            guard let peaks = try? PeakStore.build(from: url) else { return -1 }
            return max(peaks.maxs.max() ?? 0, -(peaks.mins.min() ?? 0))
        }

        check("a separated song can be exported", model.canExport(song))
        let tracks = await model.exportTracks(of: song, kinds: [.bass, .drums], into: out, format: .wav) { _ in }
        let folder = try? tracks.get()
        check("track export makes a folder named after the song", folder?.lastPathComponent == "Lecteur - tracks")
        if let folder {
            let bass = folder.appending(path: "Lecteur - Bass.wav")
            let drums = folder.appending(path: "Lecteur - Drums.wav")
            check("each track becomes a WAV file", abs(length(bass) - 1) < 0.01 && abs(length(drums) - 2) < 0.01, "\(length(bass)) \(length(drums))")
            let format = (try? AVAudioFile(forReading: bass))?.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int
            check("WAV export is 24-bit", format == 24, "\(format ?? 0)")
        }
        let again = try? await model.exportTracks(of: song, kinds: [.bass], into: out, format: .flac) { _ in }.get()
        check("a second export gets its own folder", again?.lastPathComponent == "Lecteur - tracks 2")

        let bass = song.stems.first { $0.kind == .bass }
        let drums = song.stems.first { $0.kind == .drums }
        bass?.isMuted = true
        let mixURL = out.appending(path: "mix.wav")
        let mix = await model.exportMix(of: song, to: mixURL, format: .wav) { _ in }
        check("the mix renders", (try? mix.get()) != nil, "\(mix)")
        check("the mix lasts as long as the longest track", abs(length(mixURL) - 2) < 0.02, "\(length(mixURL))")
        check("the mix keeps the level of the audible track", abs(peak(mixURL) - 0.2) < 0.02, "\(peak(mixURL))")

        let aacURL = out.appending(path: "mix.m4a")
        _ = await model.exportMix(of: song, to: aacURL, format: .aac) { _ in }
        check("an AAC mix can be read back", length(aacURL) > 1.9, "\(length(aacURL))")

        drums?.isMuted = true
        let silent = await model.exportMix(of: song, to: out.appending(path: "silent.wav"), format: .wav) { _ in }
        if case .failure(let error) = silent {
            check("a mix with nothing audible is refused", error is Exporter.Failure)
        } else {
            check("a mix with nothing audible is refused", false)
        }
        bass?.isMuted = false
        drums?.isMuted = false
        await projectExportChecks(model: model, song: song, out: out)
    }

    /// Phase 6: the tracks as an Audacity project and a SoundCraft session.
    private static func projectExportChecks(model: AppModel, song: Song, out: URL) async {
        let stems = song.orderedStems.filter { $0.kind == .bass || $0.kind == .drums }
        for version in AudacityVersion.allCases {
            let url = out.appending(path: ExportNaming.projectFile(song: song.title, extension: version.fileExtension))
            let result = await model.exportProject(of: song, stems: stems, kind: .audacity, version: version, labels: true, to: url) { _ in }
            check("an Audacity project (.\(version.fileExtension)) is written", (try? result.get()) != nil, "\(result)")
            var db: OpaquePointer?
            guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                check("the Audacity project opens as SQLite", false)
                continue
            }
            defer { sqlite3_close_v2(db) }
            func integer(_ sql: String) -> Int64 {
                var statement: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return -1 }
                defer { sqlite3_finalize(statement) }
                return sqlite3_step(statement) == SQLITE_ROW ? sqlite3_column_int64(statement, 0) : -1
            }
            check("the project is Audacity's", integer("PRAGMA application_id") == Int64(AudacityFormat.applicationID)
                    && integer("PRAGMA user_version") == Int64(version.userVersion))
            // Bass 1 s and drums 2 s, each in one block per channel, 44 100 and 88 200 samples.
            check("each track is a stereo pair of blocks", integer("SELECT count(*) FROM sampleblocks") == 4
                    && integer("SELECT sum(length(samples)) FROM sampleblocks") == Int64((44_100 + 88_200) * 2 * 4))
            check("the project has its document", integer("SELECT length(doc) FROM project WHERE id = 1") > 0)
        }

        let session = await model.exportProject(of: song, stems: stems, kind: .soundCraft, version: .aup3, labels: true, to: out) { _ in }
        let folder = try? session.get()
        check("a SoundCraft session is a new folder", folder?.lastPathComponent == "Lecteur", "\(session)")
        if let folder {
            let json = (try? Data(contentsOf: folder.appending(path: "Lecteur.scraft")))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let tracks = json?["tracks"] as? [[String: Any]]
            check("the session has a track for each", tracks?.count == 2 && json?["format_version"] as? Int == 1)
            let wav = folder.appending(path: "Audio Files/Bass.wav")
            let file = try? AVAudioFile(forReading: wav)
            check("the session's tracks are 32-bit float WAV", file?.fileFormat.commonFormat == .pcmFormatFloat32
                    && file?.length == 44_100, "\(String(describing: file?.fileFormat))")
        }
    }

    /// A 440 Hz tone, 44.1 kHz stereo.
    private static func writeTone(to url: URL, seconds: Double, flac: Bool = false) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let frames = AVAudioFrameCount(44_100 * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0..<2 {
            let samples = buffer.floatChannelData![channel]
            for frame in 0..<Int(frames) {
                samples[frame] = 0.2 * sin(2 * .pi * 440 * Float(frame) / 44_100)
            }
        }
        var settings = format.settings
        if flac {
            settings = [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2]
        }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        try file.write(from: buffer)
    }

    /// Tools > Tuner, fed as if a string was played; the microphone and the bell stay off here.
    private static func tunerChecks(model: AppModel) {
        let tuner = model.tuner
        func play(_ frequency: Double, _ readings: Int) {
            for index in 0..<readings {
                tuner.take([TunerReading(level: 0.1, frequency: frequency)], at: 100 + Double(index) * 0.085)
            }
        }
        play(108.7, 8)
        check("the tuner says a low A string is too low", tuner.engine.string?.id == "5_A2" && tuner.engine.advice == .low)
        tuner.stop()
        play(110, 16)
        check("the tuner locks a string held in tune", tuner.engine.isTuned)
        tuner.tuning = InstrumentTuning.ukulele[0]
        check("the ukulele has its own headstock", tuner.shownHeadstock == .ukulele && tuner.engine.string == nil)
        tuner.tuning = .standard
        tuner.stop()
        check("the tuner closed hears nothing", tuner.state == .stopped && !tuner.engine.isHearing)
    }

    /// File > Import from YouTube. With SEPARATRON_TEST_YOUTUBE=<song link>,
    /// also a real download (installs yt-dlp in the runtime the first time).
    private static func youTubeChecks(model: AppModel) async {
        check("the download script is in the app", Bundle.main.url(forResource: "separatron_download", withExtension: "py") != nil)
        // Everything on the clipboard, put back at the end: an image or a file as well as text.
        let pasteboard = NSPasteboard.general
        let saved = (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        pasteboard.clearContents()
        pasteboard.setString("https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVM", forType: .string)
        model.startYouTubeImport()
        check("Import from YouTube leaves the link empty, whatever is on the clipboard",
              model.youTubeImport?.link == "" && model.youTubeImport?.preset == model.defaultPreset)
        model.youTubeImport?.link = "https://music.youtube.com/playlist?list=OLAK5uy_test"
        model.downloadFromYouTube()
        let refused = if case .failed = model.youTubeImport?.phase { true } else { false }
        check("a playlist link asks for the link of one song, without downloading", refused && model.youTubeTask == nil)
        model.cancelYouTubeImport()
        check("Cancel closes the YouTube sheet", model.youTubeImport == nil)
        pasteboard.clearContents()
        if !saved.isEmpty { pasteboard.writeObjects(saved) }

        guard let link = ProcessInfo.processInfo.environment["SEPARATRON_TEST_YOUTUBE"], let url = MediaLink.youTube(link) else {
            print("SKIP real download: set SEPARATRON_TEST_YOUTUBE to a YouTube Music song link")
            return
        }
        let folder = URL(fileURLWithPath: "/tmp/Separatron-selftest-download", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        do {
            try await model.engine.ensureReady()
            try await model.engine.ensureDownloader()
            check("yt-dlp is installed in the engine", model.engine.downloaderVersion != nil, model.engine.downloaderVersion ?? "")
            var title = ""
            var path: String?
            var failure = ""
            let started = Date.now
            _ = try await model.engine.runDownload(DownloadJob(url: url, outputDir: folder, browser: .none)) { event in
                switch event {
                case .info(let name, _, _): title = name
                case .done(let file): path = file
                case .failed(let code, let message): failure = "\(code): \(message)"
                default: break
                }
            }
            check("the song is downloaded", path.map { FileManager.default.fileExists(atPath: $0) } == true,
                  "\(path ?? failure) in \(Int(Date.now.timeIntervalSince(started))) s")
            check("YouTube gives the song's title", !title.isEmpty, title)
            if let path {
                let info = try? await LibraryFiles.info(for: URL(fileURLWithPath: path))
                check("the downloaded file can be read", (info?.duration ?? 0) > 1, "\(info?.duration ?? 0) s")
            }
        } catch {
            check("the downloader runs", false, error.localizedDescription)
        }
        try? FileManager.default.removeItem(at: folder)
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
