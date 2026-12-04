import AppKit
import IOKit.pwr_mgt
import SwiftUI

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/Separatron.app/Contents/MacOS/Separatron
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=all,starred limits the pages. Add "settings" to include Settings,
/// "export" for the export sheet, "importsheet" for the import sheet, "addsongs" for a playlist's Add Songs sheet, "editsong" for the Edit Song sheet and its artist suggestions, "playlist" for the first playlist. APP_SNAPSHOT_IMPORT=<audio file> imports it and captures the list.
/// Add APP_ACCENT=<id> to see the pages in another accent.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                // The filters, then the first playlist of the seed data.
                let pages = SidebarItem.filters + model.playlists.prefix(1).map { SidebarItem.playlist($0.persistentModelID) }
                for page in pages where only?.contains(page.name) ?? true {
                    model.sidebar = page
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/\(page.name)-\(mode).png")
                }
            }
            // A song just imported, at the top of the list (APP_SNAPSHOT_IMPORT=<audio file>).
            if let file = env["APP_SNAPSHOT_IMPORT"], !file.isEmpty {
                model.sidebar = .all
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    await model.importFiles([URL(fileURLWithPath: file)])
                    try? await Task.sleep(for: .seconds(1.5))
                    capture(to: "\(dir)/import-\(mode).png")
                }
            }
            // The import sheet, with two files.
            if only?.contains("importsheet") == true {
                model.sidebar = .all
                model.importPreset = model.defaultPreset
                model.importDrafts = [
                    ImportDraft(url: URL(fileURLWithPath: "/Music/05 La Fin Du Show.flac"), title: "La Fin Du Show", artist: "Les Cowboys Fringants"),
                    ImportDraft(url: URL(fileURLWithPath: "/Music/demo_take_3.wav"), title: "demo take 3", artist: ""),
                ]
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/importsheet-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                model.cancelImport()
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The Add Songs sheet of the first playlist.
            if only?.contains("addsongs") == true, let playlist = model.playlists.first {
                model.sidebar = .playlist(playlist.persistentModelID)
                model.addingSongsTo = playlist
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/addsongs-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                model.addingSongsTo = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The Edit Song sheet on the selected song, then its artist suggestions after typing "e".
            if only?.contains("editsong") == true, let song = model.selectedSong {
                model.sidebar = .all
                model.editingSong = song
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/editsong-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                if let sheet = NSApp.windows.first(where: \.isSheet),
                   let artist = textFields(in: sheet.contentView).dropFirst().first {
                    sheet.makeFirstResponder(artist)
                    if let editor = sheet.firstResponder as? NSTextView {
                        editor.selectAll(nil)
                        editor.insertText("e", replacementRange: editor.selectedRange())
                    }
                    try? await Task.sleep(for: .seconds(1))
                    // The suggestions open in a window of their own.
                    let popup = NSApp.windows.first { $0.isVisible && $0 !== sheet && !$0.canBecomeMain && $0.frame.maxY <= sheet.frame.maxY && $0.frame.height > 20 }
                    print("SNAPSHOT suggestions window: \(popup.map { "\($0.className) \($0.frame)" } ?? "none")")
                    if let popup { capture(to: "\(dir)/editsong-suggestions.png", window: popup) }
                }
                model.editingSong = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The export sheet, on the selected song (APP_SEED_SELECT picks it).
            if only?.contains("export") == true {
                model.sidebar = .all
                model.exporting = model.selectedSong
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/export-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                model.exporting = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            if only == nil || only?.contains("settings") == true {
                let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                openSettings()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsTab.allCases {
                        model.settingsTab = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        let settings = NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet }
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: settings)
                    }
                }
            }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// Captures the real window with screencapture, so glass, sidebars, and
    /// materials look exactly as on screen. That needs Screen Recording
    /// permission for the app that started this one (your terminal, or Claude).
    /// Without it, falls back to drawing the view hierarchy, which leaves
    /// sidebars and glass blank.
    /// The text fields of a view, in order.
    private static func textFields(in view: NSView?) -> [NSTextField] {
        guard let view else { return [] }
        let own = (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []
        return own + view.subviews.flatMap { textFields(in: $0) }
    }

    private static func capture(to path: String, window: NSWindow? = nil) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        // Active, like a window someone is using: real accent colors and focus rings.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, sidebars and glass are blank)")
        }
    }
}
