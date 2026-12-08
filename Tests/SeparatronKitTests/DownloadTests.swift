import Foundation
import Testing
@testable import SeparatronKit

@Test func readsYouTubeSongLinks() {
    let music = "https://music.youtube.com/watch?v=dQw4w9WgXcQ"
    #expect(MediaLink.youTube("https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVMdQw4w9WgXcQ")?.absoluteString == music)
    #expect(MediaLink.youTube("  music.youtube.com/watch?v=dQw4w9WgXcQ \n")?.absoluteString == music)
    let video = "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    #expect(MediaLink.youTube("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s")?.absoluteString == video)
    #expect(MediaLink.youTube("https://youtu.be/dQw4w9WgXcQ?si=abc")?.absoluteString == video)
    #expect(MediaLink.youTube("https://m.youtube.com/watch?v=dQw4w9WgXcQ")?.absoluteString == video)
    #expect(MediaLink.youTube("https://www.youtube.com/shorts/dQw4w9WgXcQ")?.absoluteString == video)
    #expect(MediaLink.youTube("HTTPS://YOUTUBE.COM/watch?v=dQw4w9WgXcQ")?.absoluteString == video)
}

@Test func refusesOtherLinks() {
    #expect(MediaLink.youTube("") == nil)
    #expect(MediaLink.youTube("hello world") == nil)
    #expect(MediaLink.youTube("https://vimeo.com/123") == nil)
    #expect(MediaLink.youTube("https://www.youtube.com/watch?v=short") == nil)
    #expect(MediaLink.youTube("https://evil.com/?u=youtube.com/watch?v=dQw4w9WgXcQ") == nil)
    #expect(MediaLink.youTube("https://music.youtube.com/playlist?list=OLAK5uy_abc") == nil)
    #expect(MediaLink.isPlaylistOnly("https://music.youtube.com/playlist?list=OLAK5uy_abc"))
    #expect(MediaLink.isPlaylistOnly("music.youtube.com/browse/MPREb_abc"))
    #expect(!MediaLink.isPlaylistOnly("https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RD"))
    #expect(!MediaLink.isPlaylistOnly("https://vimeo.com/123?list=1"))
}

@Test func parsesDownloadEvents() {
    #expect(DownloadEvent(line: #"{"event":"info","title":"Take Five","artist":"Dave Brubeck","duration":324.5}"#)
        == .info(title: "Take Five", artist: "Dave Brubeck", duration: 324.5))
    #expect(DownloadEvent(line: #"{"event":"progress","fraction":1.4}"#) == .progress(1))
    #expect(DownloadEvent(line: #"{"event":"converting"}"#) == .converting)
    #expect(DownloadEvent(line: #"{"event":"done","path":"/tmp/x.m4a"}"#) == .done(path: "/tmp/x.m4a"))
    #expect(DownloadEvent(line: #"{"event":"error","code":"login","message":"Sign in"}"#) == .failed(.login, message: "Sign in"))
    #expect(DownloadEvent(line: #"{"event":"error","code":"new","message":"?"}"#) == .failed(.other, message: "?"))
    #expect(DownloadEvent(line: #"{"event":"notice","code":"cookies","message":"Operation not permitted"}"#)
        == .notice(.cookies, message: "Operation not permitted"))
    #expect(DownloadEvent(line: "WARNING: something") == nil)
}

@Test func downloadJobUsesTheWorkerKeys() throws {
    let job = DownloadJob(url: URL(string: "https://music.youtube.com/watch?v=dQw4w9WgXcQ")!,
                          outputDir: URL(fileURLWithPath: "/tmp/dl"), browser: .safari)
    let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as? [String: Any]
    #expect(object?["outputDir"] as? String == "/tmp/dl")
    #expect(object?["cookiesFromBrowser"] as? String == "safari")
    #expect(DownloadJob(url: URL(string: "https://a.b")!, outputDir: URL(fileURLWithPath: "/t"), browser: .none).cookiesFromBrowser == nil)
}

@Test func updatesTheDownloaderOnceADay() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(DownloaderUpdates.isDue(lastUpdate: nil, now: now))
    #expect(!DownloaderUpdates.isDue(lastUpdate: now.addingTimeInterval(-3600), now: now))
    #expect(DownloaderUpdates.isDue(lastUpdate: now.addingTimeInterval(-25 * 3600), now: now))
    #expect(DownloaderUpdates.isDue(lastUpdate: now.addingTimeInterval(3600), now: now))
}
