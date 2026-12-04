import Foundation
import Testing
@testable import SeparatronKit

@Test("Each preset gives the expected tracks", arguments: [
    (SeparationPreset.fast, 6),
    (.standard, 6),
    (.maximum, 12),
])
func finalStemCount(_ preset: SeparationPreset, expected: Int) {
    #expect(preset.finalStems.count == expected)
}

@Test func maximumSplitsVocalsAndDrums() {
    let stems = SeparationPreset.maximum.finalStems
    #expect(stems.contains(.leadVocals))
    #expect(stems.contains(.kick))
    #expect(!stems.contains(.vocals))
    #expect(!stems.contains(.drums))
    #expect(!stems.contains(.instrumental))
}

@Test func everyStepReadsTheMixOrAnEarlierOutput() {
    for preset in SeparationPreset.allCases {
        var made: Set<StemKind> = []
        for step in preset.steps {
            if let input = step.input { #expect(made.contains(input), "\(preset) reads \(input) before it exists") }
            made.formUnion(step.outputs)
        }
    }
}

@Test func finalStemsFollowMixerOrder() {
    let stems = SeparationPreset.maximum.finalStems
    #expect(stems == stems.sorted { $0.sortIndex < $1.sortIndex })
}
