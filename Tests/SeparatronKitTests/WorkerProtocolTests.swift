import Foundation
import Testing
@testable import SeparatronKit

@Test func parsesEvents() {
    #expect(WorkerEvent(line: #"{"event":"step","index":1,"count":4,"model":"m.ckpt"}"#) == .step(index: 1, count: 4, model: "m.ckpt"))
    #expect(WorkerEvent(line: #"{"event":"progress","fraction":1.7}"#) == .progress(1))
    #expect(WorkerEvent(line: #"{"event":"stem","kind":"kick","path":"/s/kick.flac"}"#) == .stem(kind: .kick, path: "/s/kick.flac"))
    #expect(WorkerEvent(line: #"{"event":"done","seconds":12.5}"#) == .done(seconds: 12.5))
    #expect(WorkerEvent(line: #"{"event":"error","message":"boom"}"#) == .failed(message: "boom"))
}

@Test func ignoresNoise() {
    #expect(WorkerEvent(line: "INFO loading model") == nil)
    #expect(WorkerEvent(line: #"{"event":"stem","kind":"banjo","path":"/x"}"#) == nil)
    #expect(WorkerEvent(line: "{not json") == nil)
}

@Test func jobListsEveryStepAndKeepsFinalStems() throws {
    let folder = SongFolder(root: URL(fileURLWithPath: "/lib"), id: UUID())
    let job = WorkerJob(input: URL(fileURLWithPath: "/lib/a.mp3"), folder: folder, modelDir: URL(fileURLWithPath: "/models"), preset: .maximum)
    #expect(job.steps.count == 4)
    #expect(job.steps[0].input == nil)
    #expect(job.steps[3].input == "drums")
    #expect(job.steps[3].stems["hh"] == "hihat")
    #expect(job.keep.count == 12)
    #expect(job.stemsDir == folder.stems.path)
    let data = try JSONEncoder().encode(job)
    #expect(try JSONDecoder().decode(WorkerJob.self, from: data) == job)
}

@Test func progressCoversAllSteps() {
    var progress = SeparationProgress()
    progress.apply(.step(index: 2, count: 4, model: ""), preset: .maximum)
    progress.apply(.progress(0.5), preset: .maximum)
    #expect(progress.fraction == 0.625)
    #expect(progress.label == "Étape 3 sur 4 : instruments")
    progress.apply(.done(seconds: 1), preset: .maximum)
    #expect(progress.fraction == 1)
}
