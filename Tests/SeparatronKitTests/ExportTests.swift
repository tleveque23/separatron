import Testing
@testable import SeparatronKit

@Test("Safe file names", arguments: [
    ("AC/DC: Back in Black", "AC DC Back in Black"),
    ("  Hello\n\tWorld  ", "Hello World"),
    ("...", "Sans titre"),
    ("", "Sans titre"),
])
func safeNames(_ input: String, _ expected: String) {
    #expect(ExportNaming.safe(input) == expected)
}

@Test func exportNames() {
    #expect(ExportNaming.trackFile(song: "Hotel California", track: "Basse", format: .wav) == "Hotel California - Basse.wav")
    #expect(ExportNaming.mixFile(song: "Take 5", format: .aac) == "Take 5 (mixage).m4a")
    #expect(ExportNaming.folder(song: "A/B") == "A B - pistes")
    #expect(ExportNaming.safe(String(repeating: "x", count: 300)).count == 120)
}

@Test func modelDownloads() {
    #expect(SeparationPreset.fast.modelFiles == ["htdemucs_6s.yaml"])
    #expect(SeparationPreset.maximum.modelFiles.count == 4)
    #expect(SeparationPreset.standard.downloadSize(present: []) == 695_000_000)
    #expect(SeparationPreset.standard.downloadSize(present: Set(SeparationPreset.standard.modelFiles)) == 0)
}
