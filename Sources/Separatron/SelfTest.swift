import AppKit
import AVFoundation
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
            check("the Separated filter shows it", SidebarItem.separated.includes(song))
            check("the Recent filter shows a new song", SidebarItem.recent.includes(song))

            model.selection = song.id
            check("the selected song is found", model.selectedSong?.uuid == song.uuid)

            model.delete(song)
            check("deleting the selected song clears the selection", model.selection == nil && model.selectedSong == nil)
            check("deleting a song removes it", songs().count == songsBefore)
            check("deleting a song removes its tracks", stems().count == stemsBefore)

            await libraryChecks(model: model)
            await separationChecks(model: model)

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

        let added = await model.importFiles([wav])
        let song = added.first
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

        guard let song else { return }
        model.rename(song, to: "   Nouveau   titre ")
        check("renaming cleans the title", song.title == "Nouveau titre", song.title)
        model.rename(song, to: "  ")
        check("an empty name becomes Sans titre", song.title == "Sans titre", song.title)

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
        for other in fromFolder { model.delete(other) }
    }

    /// Phase 3: the queue. With SEPARATRON_TEST_AUDIO=<file>, also a real
    /// separation with the Fast preset (needs the runtime; slow the first time).
    private static func separationChecks(model: AppModel) async {
        let context = model.container.mainContext
        check("the worker script is in the app", Bundle.main.url(forResource: "separatron_worker", withExtension: "py") != nil)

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
        model.delete(song)
    }

    /// A 440 Hz tone, 44.1 kHz stereo.
    private static func writeTone(to url: URL, seconds: Double) throws {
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
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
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
