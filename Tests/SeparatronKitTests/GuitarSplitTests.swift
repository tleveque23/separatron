import Foundation
import Testing
@testable import SeparatronKit

private func split(_ guitar: Double, _ acoustic: Double, _ electric: Double, _ rest: Double) -> GuitarSplit {
    GuitarSplit(loudest: ["guitar": guitar, "acousticGuitar": acoustic, "electricGuitar": electric, "otherGuitar": rest])
}

@Test func bothGuitarsMakeASplit() {
    // Levels measured on a song with both.
    #expect(split(-19.81, -23.83, -22.21, -25.30).result == .split([.acousticGuitar, .electricGuitar, .otherGuitar]))
    #expect(split(-19.81, -23.83, -22.21, -55).result == .split([.acousticGuitar, .electricGuitar]))
}

@Test func aNearlySilentGuitarIsNoSplit() {
    #expect(split(-20, -21, -66, -30).result == .single(.acousticGuitar))
    #expect(split(-20, -51, -21, -30).result == .single(.electricGuitar))
    #expect(split(-20, -80, -80, -20).result == .single(nil))
    #expect(!split(-35, -58, -36, -80).isQuiet(.acousticGuitar))
    #expect(!GuitarSplit(loudest: [:]).isQuiet(.acousticGuitar))
}

@Test func aSavedSplitNeedsItsThreeFiles() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = SongFolder(root: root, id: UUID())
    try FileManager.default.createDirectory(at: folder.stems, withIntermediateDirectories: true)
    let levels = split(-20, -21, -22, -23)
    try JSONEncoder().encode(levels).write(to: folder.guitarSplit)
    #expect(GuitarSplit.saved(in: folder) == nil)
    for part in GuitarSplit.parts { try Data().write(to: folder.stem(part)) }
    #expect(GuitarSplit.saved(in: folder) == levels)
}

@Test func theGuitarJobReadsTheGuitarTrack() throws {
    let folder = SongFolder(root: URL(filePath: "/lib"), id: UUID())
    let job = WorkerJob(splittingGuitarsIn: folder, modelDir: URL(filePath: "/models"))
    #expect(job.input == folder.stem(.guitar).path)
    #expect(job.steps.map(\.model) == [GuitarSplit.model])
    #expect(job.keep == ["acousticGuitar", "electricGuitar", "otherGuitar"])
    #expect(job.levels == folder.guitarSplit.path)
}

@Test func tracksWithTheSameNameGetDifferentFiles() {
    #expect(ExportNaming.unique(["Solo", "solo", "Solo", "Bass/Low"]) == ["Solo", "solo 2", "Solo 3", "Bass Low"])
}
