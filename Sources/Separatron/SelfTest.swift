import AppKit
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

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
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
