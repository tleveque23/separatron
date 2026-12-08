import AppKit
import SeparatronKit

/// APP_SNAPSHOT_PAGES=lyricsclicks: drives the lyrics editor with real mouse
/// and key events, through the event queue like a person's, and prints a
/// CHECK line for each result: one caret at a time, Return cuts a line and
/// Delete joins it back, a click elsewhere ends the typing, Esc puts the words
/// back, chords dragged to another word or after a line, Move Right in the
/// popover, then Save. Writes lyricsclicks-*.png.
@MainActor
enum EditorProbe {
    private static var failures = 0

    static func run(model: AppModel, dir: String) async {
        model.sidebar = .all
        model.detailMode = .lyrics
        try? await Task.sleep(for: .seconds(1))
        model.startEditingLyrics()
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else { return print("CHECK FAIL no window") }
        // Clicks in a window in the back only bring it forward: wait to be in front.
        for _ in 1...20 where !window.isKeyWindow {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(0.5))
        }
        guard window.isKeyWindow else { return print("CHECK FAIL the app could not come to the front (another app is in use): run it again") }
        for _ in 1...20 where textViews(in: window).isEmpty { try? await Task.sleep(for: .seconds(0.25)) }
        try? await Task.sleep(for: .seconds(0.5))
        guard model.lyricsDraft != nil else { return print("CHECK FAIL no draft") }

        // A chord dragged over a letter inside a word stays there once saved:
        // the Am of the third line over the "b" of "harbor" (letter 3), in the first.
        if let am = model.lyricsDraft?.lines[2].chords.first {
            print("CHECK INFO before the letter drag: key \(window.isKeyWindow), active \(NSApp.isActive), \(textViews(in: window).count) lines, start \(point(line: 2, .word(am.word), chordBand: true, in: window).map { "\($0)" } ?? "-"), end \(point(line: 0, .letter(5, 3), chordBand: true, in: window).map { "\($0)" } ?? "-")")
            await drag(from: (2, .letter(am.word, am.letter)), to: (0, .letter(5, 3)), in: window, captureTo: "\(dir)/lyricsclicks-letter.png")
            check("a chord dropped over a letter goes there", model.lyricsDraft?.place(of: am.id) == .word(line: 0, word: 5, letter: 3))
            model.saveLyricsEdit()
            try? await Task.sleep(for: .seconds(1.5))
            check("chords alone are saved at once", !model.isEditingLyrics)
            capture(window, to: "\(dir)/lyricsclicks-playback.png")
            model.startEditingLyrics()
            try? await Task.sleep(for: .seconds(1))
            print("CHECK INFO reopened: editing \(model.isEditingLyrics), key \(window.isKeyWindow), \(textViews(in: window).count) lines, first \(textViews(in: window).first?.string ?? "-")")
            check("opened again, it is over the same letter",
                  model.lyricsDraft?.lines[0].chords.contains { $0.name == am.name && $0.word == 5 && $0.letter == 3 } == true)
        }

        // One click on a word: the caret there, nothing selected.
        await click(word: 2, ofLine: 0, in: window)
        var lines = textViews(in: window)
        check("a click gives the line the keyboard", window.firstResponder === lines[safe: 0])
        check("nothing is selected", lines[safe: 0]?.selectedRange().length == 0)
        check("the caret is in the clicked word", (lines[safe: 0]?.selectedRange().location ?? 0) > 0)
        check("the line is being typed", model.lyricsTyping == model.lyricsDraft?.lines[0].id)
        lines[safe: 0]?.insertText("X", replacementRange: lines[0].selectedRange())
        try? await Task.sleep(for: .seconds(0.3))
        check("typing reaches the model", model.lyricsTyped.contains("X"))

        // Another line: the first one lets go of the keyboard and keeps its words.
        // Typed with keys, with a double space the draft tidies away.
        await click(word: 1, ofLine: 1, in: window)
        for character in ["Z", " ", " "] { await key(character == " " ? 49 : 6, character, in: window) }
        check("keys typed reach the line", model.lyricsTyped.contains("Z"))
        await click(word: 3, ofLine: 2, in: window)
        try? await Task.sleep(for: .seconds(0.6))
        lines = textViews(in: window)
        check("the last line clicked has the keyboard", window.firstResponder === lines[safe: 2])
        check("the first line's words were kept", model.lyricsDraft?.lines[0].text.contains("X") == true)
        for (index, line) in lines.prefix(4).enumerated() {
            let found = indicators(in: line)
            print("CHECK INFO line \(index): \(found.count) caret views: " + found.map { "mode \($0.displayMode.rawValue) hidden \($0.isHidden) alpha \($0.alphaValue) frame \($0.frame) super \(type(of: $0.superview!))" }.joined(separator: "; "))
        }
        let carets = lines.map(caretShows)
        print("CHECK INFO carets showing per line: \(carets.prefix(4))")
        check("only one line shows a caret", carets.filter { $0 }.count <= 1 && carets[safe: 0] == false && carets[safe: 1] == false)
        check("no other line keeps a selection", lines.enumerated().allSatisfy { $0.offset == 2 || $0.element.selectedRange().length == 0 })
        capture(window, to: "\(dir)/lyricsclicks-lines.png")
        // Real screen frames, a blink apart: does an old line still show a caret?
        for (index, line) in lines.prefix(3).enumerated() {
            let rect = line.convert(line.bounds, to: nil)
            print("CHECK INFO line \(index) rect top-left \(Int(rect.minX)),\(Int(window.frame.height - rect.maxY)) size \(Int(rect.width))x\(Int(rect.height)) window \(Int(window.frame.width))")
        }
        for frame in 0..<8 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), "\(dir)/lyricsclicks-frame\(frame).png"]
            try? shot.run()
            shot.waitUntilExit()
            try? await Task.sleep(for: .seconds(0.15))
        }

        // Return cuts a line at the caret, Delete at its start joins it back,
        // Forward Delete at its end joins the next line: the chords go with their words.
        await click(word: 1, ofLine: 3, in: window)
        if let third = model.lyricsDraft?.lines[3], let fourth = model.lyricsDraft?.lines[4], third.words.count > 2 {
            // Every chord's name, in the order they are shown.
            let order = { (model.lyricsDraft?.lines.flatMap { $0.chords.map(\.name) + $0.trailing.map(\.name) }) ?? [] }
            let chords = order()
            let head = third.words.prefix(2).joined(separator: " ")
            let cut = (head as NSString).length + 1
            textViews(in: window)[safe: 3]?.setSelectedRange(NSRange(location: cut, length: 0))
            await key(36, "\r", in: window)
            try? await Task.sleep(for: .seconds(0.4))
            check("Return cuts the line at the caret", model.lyricsDraft?.lines[3].text == head
                  && model.lyricsDraft?.lines[4].text == third.words.dropFirst(2).joined(separator: " "))
            check("the chords go with their words", order() == chords)
            await caret("at the start of the new line", line: 4, at: 0, in: window)
            capture(window, to: "\(dir)/lyricsclicks-split.png")
            await key(51, "\u{7f}", in: window)
            try? await Task.sleep(for: .seconds(0.4))
            check("Delete at its start joins it back", model.lyricsDraft?.lines[3].text == third.text && model.lyricsDraft?.lines[4].text == fourth.text)
            check("the chords are back over their words", model.lyricsDraft?.lines[3].chords.map(\.name) == third.chords.map(\.name)
                  && model.lyricsDraft?.lines[3].chords.map(\.word) == third.chords.map(\.word))
            await caret("where the two lines met", line: 3, at: cut, in: window)
            let end = (third.text as NSString).length
            textViews(in: window)[safe: 3]?.setSelectedRange(NSRange(location: end, length: 0))
            await key(117, String(UnicodeScalar(NSDeleteFunctionKey)!), in: window)
            try? await Task.sleep(for: .seconds(0.4))
            check("Forward Delete at its end joins the next line", model.lyricsDraft?.lines[3].text == third.text + " " + fourth.text)
            await caret("where the joined line starts", line: 3, at: end + 1, in: window)
            await key(36, "\r", in: window)
            try? await Task.sleep(for: .seconds(0.4))
            check("Return there cuts it as it was", model.lyricsDraft?.lines[3].text == third.text && model.lyricsDraft?.lines[4].text == fourth.text
                  && model.lyricsDraft?.lines[4].chords.map(\.name) == fourth.chords.map(\.name))
        } else {
            check("the fourth line has three words", false)
        }

        // More ways from line to line: Return then a click, a chord's popover
        // then a click, a new line, then a click on another line.
        await click(word: 2, ofLine: 4, in: window)
        await oneCaret("after Return and a click on another line", focused: 4, in: window)
        if let chord = model.lyricsDraft?.lines[5].chords.first {
            await click(word: 0, ofLine: 5, in: window)
            await clickChord(line: 5, word: chord.word, letter: chord.letter, in: window)
            await key(53, "\u{1b}", in: window)
            await click(word: 1, ofLine: 6, in: window)
            await oneCaret("after a chord's popover and a click on another line", focused: 6, in: window)
        }
        model.lyricsFocusRequest = nil
        await click(word: 0, ofLine: 2, in: window)
        model.lyricsDraft?.insertLine(after: 2)
        model.lyricsFocusRequest = model.lyricsDraft?.lines[3].id
        try? await Task.sleep(for: .seconds(0.6))
        await oneCaret("in a line just inserted", focused: 3, in: window)
        for character in ["n", "e", "w"] { await key(character == "n" ? 45 : character == "e" ? 14 : 13, character, in: window) }
        await click(word: 0, ofLine: 7, in: window)
        await oneCaret("after typing in a new line and a click on another", focused: 7, in: window)
        check("the new line kept its words", model.lyricsDraft?.lines[3].text == "new")
        // Back and forth quickly between two lines.
        for _ in 1...3 {
            await click(word: 0, ofLine: 0, in: window)
            await click(word: 0, ofLine: 1, in: window)
        }
        await oneCaret("after going back and forth", focused: 1, in: window)
        lines = textViews(in: window)

        // A click beside the words ends the typing.
        if let line = lines[safe: 2] {
            let rect = line.convert(line.bounds, to: nil)
            await clickAt(NSPoint(x: rect.minX - Space.lg, y: rect.midY), in: window)
        }
        check("a click elsewhere ends the typing", !(window.firstResponder is LyricLineTextView) && model.lyricsTyping == nil)

        // Esc puts the words back.
        let before = model.lyricsDraft?.lines[1].text
        await click(word: 0, ofLine: 1, in: window)
        lines = textViews(in: window)
        lines[safe: 1]?.insertText("Y", replacementRange: lines[1].selectedRange())
        await key(53, "\u{1b}", in: window)
        check("Esc puts the words back", model.lyricsDraft?.lines[1].text == before && lines[safe: 1]?.string == before)
        check("Esc ends the typing", !(window.firstResponder is LyricLineTextView))

        // Drag the first chord of the first line onto the third word of the second.
        guard let chord = model.lyricsDraft?.lines[0].chords.first else { return print("CHECK FAIL no chord on the first line") }
        await drag(from: (0, .letter(chord.word, chord.letter)), to: (1, .word(2)), in: window, captureTo: "\(dir)/lyricsclicks-drag.png")
        check("a chord dragged onto a word goes there", model.lyricsDraft?.place(of: chord.id) == .word(line: 1, word: 2))
        check("a moved chord starts on its new word", model.lyricsDraft?.chord(chord.id)?.isMoved == true)
        // Then past the end of the second line.
        await drag(from: (1, .word(2)), to: (1, .end), in: window, captureTo: nil)
        check("a chord dragged past the words goes after the line", model.lyricsDraft?.place(of: chord.id) == .after(line: 1))

        // A click on a chord opens its popover; Move Right moves it and the popover stays.
        if let other = model.lyricsDraft?.lines[2].chords.first {
            await clickChord(line: 2, word: other.word, letter: other.letter, in: window)
            check("a click on a chord opens its popover", model.openDraftChord == other.id && popoverShows())
            model.moveOpenChord(by: 1)
            try? await Task.sleep(for: .seconds(0.8))
            // From inside a word, Move Right goes to the next word's start.
            check("Move Right puts it on the next word", model.lyricsDraft?.place(of: other.id) == .word(line: 2, word: other.word + 1))
            check("its popover stays open", model.openDraftChord == other.id && popoverShows())
            capture(window, to: "\(dir)/lyricsclicks-popover.png")
            model.openDraftChord = nil
            try? await Task.sleep(for: .seconds(0.5))
        }

        model.saveLyricsEdit()
        try? await Task.sleep(for: .seconds(1))
        check("Save leaves the editor", !model.isEditingLyrics)
        print("CHECK \(failures == 0 ? "ALL PASS" : "\(failures) FAILED")")
    }

    // MARK: Checks

    private static func check(_ name: String, _ ok: Bool) {
        if !ok { failures += 1 }
        print("CHECK \(ok ? "PASS" : "FAIL") \(name)")
    }

    /// Only this line has the keyboard and a caret.
    private static func oneCaret(_ name: String, focused index: Int, in window: NSWindow) async {
        try? await Task.sleep(for: .seconds(0.4))
        let lines = textViews(in: window)
        let showing = lines.indices.filter { caretShows(lines[$0]) }
        let selections = lines.indices.filter { $0 != index && lines[$0].selectedRange().length > 0 }
        check("one caret \(name)", window.firstResponder === lines[safe: index] && showing == [index] && selections.isEmpty)
        if showing != [index] { print("CHECK INFO carets on lines \(showing), keyboard on line \(lines.firstIndex { $0 === window.firstResponder } ?? -1)") }
    }

    /// This line has the keyboard, with the caret at this place (UTF-16).
    private static func caret(_ name: String, line index: Int, at location: Int, in window: NSWindow) async {
        try? await Task.sleep(for: .seconds(0.4))
        let lines = textViews(in: window)
        let range = lines[safe: index]?.selectedRange()
        check("the caret is \(name)", window.firstResponder === lines[safe: index] && range == NSRange(location: location, length: 0))
        if range != NSRange(location: location, length: 0) { print("CHECK INFO caret at \(range.map { "\($0)" } ?? "-"), keyboard on line \(lines.firstIndex { $0 === window.firstResponder } ?? -1)") }
    }

    /// A text view's caret is on screen.
    private static func caretShows(_ view: NSTextView) -> Bool {
        indicators(in: view).contains { !$0.isHidden && $0.displayMode != .hidden && $0.alphaValue > 0 }
    }

    private static func indicators(in view: NSView) -> [NSTextInsertionIndicator] {
        view.subviews.flatMap { ($0 as? NSTextInsertionIndicator).map { [$0] } ?? indicators(in: $0) }
    }

    private static func popoverShows() -> Bool {
        NSApp.windows.contains { $0.isVisible && $0.className.contains("Popover") }
    }

    /// The editor's lines, top first.
    private static func textViews(in window: NSWindow) -> [LyricLineTextView] {
        func all(_ view: NSView) -> [LyricLineTextView] {
            view.subviews.flatMap { ($0 as? LyricLineTextView).map { [$0] } ?? all($0) }
        }
        return all(window.contentView!).sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
    }

    // MARK: Events

    private enum Spot { case word(Int), letter(Int, Int), end }

    /// A point in the window: in a line's words, or in the chord band above them.
    private static func point(line index: Int, _ spot: Spot, chordBand: Bool, in window: NSWindow) -> NSPoint? {
        guard let view = textViews(in: window)[safe: index] else { return nil }
        let measure = LyricLineText.measure(view.string, width: view.bounds.width)
        let x: CGFloat
        switch spot {
        case .word(let word): x = (measure.words[safe: word]?.x ?? 0) + Space.sm
        case .letter(let word, let letter): x = (measure.letters[safe: word]?[safe: letter] ?? 0) + Space.sm
        case .end: x = measure.end.x + Space.section * 2
        }
        let y = chordBand ? -LyricLineText.chordBand / 2 : LyricLineText.lineHeight / 2
        return view.convert(NSPoint(x: x, y: y), to: nil)
    }

    private static func click(word: Int, ofLine line: Int, in window: NSWindow) async {
        guard let point = point(line: line, .word(word), chordBand: false, in: window) else { return check("line \(line) is there", false) }
        await clickAt(point, in: window)
    }

    private static func clickChord(line: Int, word: Int, letter: Int, in window: NSWindow) async {
        guard let point = point(line: line, .letter(word, letter), chordBand: true, in: window) else { return check("line \(line) is there", false) }
        await clickAt(point, in: window)
    }

    private static func clickAt(_ point: NSPoint, in window: NSWindow) async {
        post(.leftMouseDown, at: point, in: window)
        post(.leftMouseUp, at: point, in: window)
        try? await Task.sleep(for: .seconds(0.5))
    }

    private static func drag(from: (Int, Spot), to: (Int, Spot), in window: NSWindow, captureTo path: String?) async {
        guard let start = point(line: from.0, from.1, chordBand: true, in: window),
              let end = point(line: to.0, to.1, chordBand: true, in: window) else { return check("the drag's lines are there", false) }
        post(.leftMouseDown, at: start, in: window)
        try? await Task.sleep(for: .seconds(0.1))
        for step in 1...12 {
            let t = CGFloat(step) / 12
            post(.leftMouseDragged, at: NSPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t), in: window)
            try? await Task.sleep(for: .seconds(0.05))
        }
        try? await Task.sleep(for: .seconds(0.3))
        if let path { capture(window, to: path) }
        post(.leftMouseUp, at: end, in: window)
        try? await Task.sleep(for: .seconds(0.6))
    }

    private static func post(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) {
        guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                             pressure: type == .leftMouseUp ? 0 : 1) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    private static func key(_ code: UInt16, _ characters: String, in window: NSWindow) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: characters,
                                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) {
                NSApp.postEvent(event, atStart: false)
            }
        }
        try? await Task.sleep(for: .seconds(0.5))
    }

    private static func capture(_ window: NSWindow, to path: String) {
        guard let view = window.contentView?.superview,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

/// APP_SNAPSHOT_PAGES=muteprobe: plays the selected song on the Tracks page, clicks a track's
/// switch with real mouse events six times, and prints for each click how long the switch and
/// the model took to change, the longest the main thread was busy, and the frames drawn
/// (CHECK INFO lines). Run it under Instruments to see where the time goes.
@MainActor
enum MuteProbe {
    private final class FrameCounter: NSObject {
        var count = 0
        @objc func tick(_ link: CADisplayLink) { count += 1 }
    }

    static func run(model: AppModel) async {
        model.sidebar = .all
        model.detailMode = .tracks
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }), let content = window.contentView else {
            return print("CHECK FAIL no window")
        }
        for _ in 1...20 where !window.isKeyWindow {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(0.5))
        }
        try? await Task.sleep(for: .seconds(1.5))
        guard let song = model.selectedSong, song.state == .separated else { return print("CHECK FAIL no separated song selected") }
        let counter = FrameCounter()
        let link = content.displayLink(target: counter, selector: #selector(FrameCounter.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        // Silent: the test store keeps this volume to itself.
        model.player.masterVolume = 0
        model.player.play()
        try? await Task.sleep(for: .seconds(2))
        counter.count = 0
        try? await Task.sleep(for: .seconds(1))
        print("CHECK INFO playing, no click: \(counter.count) frames in 1 s")
        let switches = allSwitches(in: content)
        print("CHECK INFO \(switches.count) switches found, playing \(model.player.isPlaying)")
        guard let target = switches.first(where: { !$0.isHidden && $0.window != nil }) else { return print("CHECK FAIL no track switch") }
        for round in 1...6 {
            let point = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: nil)
            let stems = song.stems.map(\.isMuted)
            let state = target.state
            let start = ProcessInfo.processInfo.systemUptime
            counter.count = 0
            post(.leftMouseDown, at: point, in: window)
            post(.leftMouseUp, at: point, in: window)
            var switchMs: Double?, modelMs: Double?, longest = 0.0
            var last = start
            while ProcessInfo.processInfo.systemUptime - start < 1 {
                try? await Task.sleep(for: .milliseconds(2))
                let now = ProcessInfo.processInfo.systemUptime
                longest = max(longest, now - last)
                last = now
                if switchMs == nil, target.state != state { switchMs = (now - start) * 1000 }
                if modelMs == nil, song.stems.map(\.isMuted) != stems { modelMs = (now - start) * 1000 }
            }
            let ms = { (value: Double?) in value.map { String(format: "%.0f ms", $0) } ?? "never" }
            print("CHECK INFO click \(round): switch drawn changed after \(ms(switchMs)), model after \(ms(modelMs)), "
                  + "main thread busy at most \(String(format: "%.0f", longest * 1000)) ms, \(counter.count) frames in 1 s, playing \(model.player.isPlaying)")
            try? await Task.sleep(for: .seconds(0.5))
        }
        model.player.pause()
    }

    private static func allSwitches(in view: NSView) -> [NSSwitch] {
        ((view as? NSSwitch).map { [$0] } ?? []) + view.subviews.flatMap(allSwitches)
    }

    private static func post(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) {
        guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                             pressure: type == .leftMouseUp ? 0 : 1) else { return }
        NSApp.postEvent(event, atStart: false)
    }
}
