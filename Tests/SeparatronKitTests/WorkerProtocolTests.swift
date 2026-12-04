import Foundation
import Testing
@testable import SeparatronKit

@Test func parsesEvents() {
    #expect(WorkerEvent(line: #"{"event":"step","index":1,"count":4,"model":"m.ckpt"}"#) == .step(index: 1, count: 4, model: "m.ckpt"))
    #expect(WorkerEvent(line: #"{"event":"step","index":1,"count":4,"model":"m.ckpt","device":"cpu"}"#) == .step(index: 1, count: 4, model: "m.ckpt", onCPU: true))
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

@Test func failureKeepsTheCauseWithoutProgressBars() {
    let tail = """
    100%|██████████| 120/120 [05:20<00:00,  2.42s/it]
      0%|          | 0/42 [00:00<?, ?it/s]validateComputeFunctionArguments:1043: failed assertion `missing Buffer binding'
    /x/resource_tracker.py:254: UserWarning: resource_tracker: There appear to be 1 leaked semaphore objects
      warnings.warn('resource_tracker: There appear to be %d '
    """
    #expect(WorkerFailure.readable(tail) == "validateComputeFunctionArguments:1043: failed assertion `missing Buffer binding'")
    #expect(WorkerFailure.readable(" 12%|█   | 5/40 [00:01<00:07,  4.1it/s]\r") == "Le moteur de séparation s'est arrêté sans message.")
}

@Test func cpuRetrySaysWhy() {
    var progress = SeparationProgress()
    progress.apply(.step(index: 0, count: 1, model: "", onCPU: true), preset: .fast)
    #expect(progress.label == "Étape 1 sur 1 : 6 pistes, calcul sur le processeur car le GPU a échoué (plus lent)")
}
