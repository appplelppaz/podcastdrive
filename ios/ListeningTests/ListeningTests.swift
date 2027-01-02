import AVFoundation
import XCTest
@testable import Listening

/// シミュレーターで動かすテスト。本物の番組の音声は入れられないので、無音の音声と小さな教材を作って確かめる
@MainActor
final class ListeningTests: XCTestCase {
    // 以前の形の教材（教材 JSON と、単語ごとの時刻がある字幕）
    static let json = """
    {"metadata": {"title": "Demo - Morning", "channel": "Demo Radio", "episode": "Morning", "publishDate": "2026-01-01",
      "sourceLanguage": "en", "targetLanguage": "ja"},
     "segments": [
      {"id": 1, "begin": "00:00:00.500", "end": "00:00:02.000", "original": "Prices went up.", "translation": "物価が上がった。",
       "words": [{"word": "went up", "meaning": "上がった", "pos": "句動詞"}], "grammar": "",
       "speak": {"vocab": [["went up", "上がった"]], "grammar": []}},
      {"id": 2, "begin": "00:00:02.500", "end": "00:00:04.000", "original": "People are worried.", "translation": "人々は心配している。",
       "words": [], "grammar": ""}]}
    """
    static let ttml = """
    <tt xmlns="http://www.w3.org/ns/ttml" xmlns:podcasts="http://podcasts.apple.com/transcript-ttml-internal" xml:lang="en">
    <body dur="5.0"><div>
    <p begin="0.500" end="2.000"><span begin="0.500" end="2.000" podcasts:unit="sentence"><span begin="0.500" end="1.000" podcasts:unit="word">Prices</span> <span begin="1.000" end="1.500" podcasts:unit="word">went</span> <span begin="1.500" end="2.000" podcasts:unit="word">up.</span></span></p>
    <p begin="2.500" end="4.000"><span begin="2.500" end="4.000" podcasts:unit="sentence"><span begin="2.500" end="3.000" podcasts:unit="word">People</span> <span begin="3.000" end="3.500" podcasts:unit="word">are</span> <span begin="3.500" end="4.000" podcasts:unit="word">worried.</span></span></p>
    </div></body></tt>
    """

    /// seconds 秒の無音の WAV
    static func silence(_ seconds: Double) -> Data {
        let rate = 8000, n = Int(Double(rate) * seconds)
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + n * 2)); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(n * 2)); d.append(Data(count: n * 2))
        return d
    }

    func write(_ name: String, _ data: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fixtures-\(name.hashValue)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testBuildMaterialFromLegacyFiles() throws {
        let m = try Scripts.shared.buildMaterial(json: Self.json, ttml: Self.ttml, fix: nil, name: "[Demo Radio] Morning (20260101).json")
        XCTAssertEqual(m.segments.count, 2)
        XCTAssertEqual(Lang.base(m.sourceLanguage), "en")
        XCTAssertFalse(m.isSprite)
        let seg = m.segments[0]
        XCTAssertEqual(seg.parts(in: "translation").first?.text, "物価が上がった。")
        XCTAssertEqual(seg.parts(in: "vocab").map(\.lang), ["en", "ja"])
        XCTAssertEqual(seg.wordTimings?.count, 3)
    }

    func testAlignHighlightsWords() throws {
        let m = try Scripts.shared.buildMaterial(json: Self.json, ttml: Self.ttml, fix: nil, name: "a.json")
        let units = try XCTUnwrap(Scripts.shared.align(m.segments[0], lang: "en"))
        let went = try XCTUnwrap(units.first { $0.text == "went" })
        XCTAssertEqual(went.b ?? -1, 1.0, accuracy: 0.01)
        XCTAssertEqual(units.map(\.text).joined(), "Prices went up.")
    }

    func testStepsOrderAndStages() throws {
        let m = try Scripts.shared.buildMaterial(json: Self.json, ttml: Self.ttml, fix: nil, name: "a.json")
        var s = PlaybackSettings()
        s.firstRepeats = 2
        let steps = Step.build(m.segments[0], s)
        let kinds = steps.filter { $0.kind != .pause }.map { $0.group ?? "original" }
        XCTAssertEqual(kinds, ["original", "original", "translation", "vocab", "vocab", "original"])
        XCTAssertEqual(Step.stages(steps).map { steps[$0].group ?? "original" }, ["original", "translation", "vocab"])
        s.vocab = false
        XCTAssertFalse(Step.build(m.segments[0], s).contains { $0.group == "vocab" })
    }

    func testImportGroupsFilesByName() async throws {
        let library = Library()
        let before = library.items.count
        let urls = [try write("[Demo Radio] Morning (20260101).json", Data(Self.json.utf8)),
                    try write("[Demo Radio] Morning (20260101).ttml", Data(Self.ttml.utf8)),
                    try write("[Demo Radio] Morning (20260101).wav", Self.silence(5)),
                    try write("notes.txt", Data("x".utf8))]
        await library.importFiles(urls)
        let item = try XCTUnwrap(library.items.first { $0.title == "Morning" })
        XCTAssertEqual(item.mode, "direct")
        XCTAssertEqual(item.segmentCount, 2)
        XCTAssertTrue(item.hasWordTimes)
        XCTAssertTrue(library.importMessage?.contains("notes.txt: skipped") ?? false)
        XCTAssertEqual(library.items.count, before + 1)
        library.delete(item)
        XCTAssertNil(library.items.first { $0.id == item.id })
    }

    /// 受け取りのフォルダ: 組がそろうまで待ち、そろったら取り込んでフォルダから消す
    func testInboxWaitsForPairThenImports() async throws {
        let library = Library(), fm = FileManager.default
        let stem = "[Demo Radio] Inbox (20260102)"
        func put(_ name: String, _ data: Data) throws -> URL {
            let u = library.inbox.appendingPathComponent(name)
            try data.write(to: u)
            try fm.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: u.path)
            return u
        }
        let json = try put(stem + ".json", Data(Self.json.replacingOccurrences(of: "Morning", with: "Inbox").utf8))
        await library.importInbox()
        XCTAssertTrue(fm.fileExists(atPath: json.path), "a JSON alone waits for its audio")
        let wav = try put(stem + ".wav", Self.silence(5))
        await library.importInbox()
        library.reload()
        XCTAssertFalse(fm.fileExists(atPath: json.path))
        XCTAssertFalse(fm.fileExists(atPath: wav.path))
        let items = library.items.filter { $0.title == "Inbox" }
        XCTAssertFalse(items.isEmpty)
        items.forEach(library.delete)
    }

    /// Studio で作った教材（訳・解説の声が入った1つの音声）を流し、止めて、続きから流す
    func testPlaySpriteEpisode() async throws {
        let sprite = """
        {"materialId": "test-sprite", "title": "Sprite", "channel": "Demo", "episode": "Sprite", "sourceLanguage": "en", "targetLanguage": "ja",
         "segments": [
          {"id": "s001", "begin": 0.5, "end": 1.0, "clip": {"begin": 0.5, "end": 1.0}, "original": "One.", "translation": "一。",
           "parts": [{"type": "original", "role": "first"}, {"type": "speech", "group": "translation", "lang": "ja", "text": "一。", "clip": "t1"},
                     {"type": "original", "role": "second"}]},
          {"id": "s002", "begin": 1.5, "end": 2.0, "clip": {"begin": 1.5, "end": 2.0}, "original": "Two.", "translation": "二。",
           "parts": [{"type": "original", "role": "first"}, {"type": "speech", "group": "translation", "lang": "ja", "text": "二。", "clip": "t2"},
                     {"type": "original", "role": "second"}]}],
         "audio": {"mode": "sprite", "clips": {"silence": {"start": 0, "end": 1}, "orig:s001": {"start": 1.0, "end": 1.4},
           "t1": {"start": 1.6, "end": 1.9}, "orig:s002": {"start": 2.0, "end": 2.4}, "t2": {"start": 2.6, "end": 2.9}}}}
        """
        let library = Library(), settings = SettingsStore(), player = Player()
        settings.value = PlaybackSettings()
        settings.value.gapSeconds = 0
        player.attach(library: library, settings: settings)
        await library.importFiles([try write("Sprite.listening.json", Data(sprite.utf8)), try write("Sprite.listening.wav", Self.silence(3.5))])
        let item = try XCTUnwrap(library.items.first { $0.id == "test-sprite" })
        XCTAssertEqual(item.mode, "sprite")

        player.open(item, at: 0)
        XCTAssertTrue(player.playing, player.message ?? "")
        // 1文目の手順を順に流して2文目へ進む
        try await waitUntil(5) { player.segIndex == 1 }
        XCTAssertEqual(library.position(item.id)?.segIndex, 1)

        // 止めると位置を覚え、再開すると続きから
        player.pause()
        XCTAssertFalse(player.playing)
        player.play()
        XCTAssertTrue(player.playing)
        try await waitUntil(5) { !player.playing }
        XCTAssertTrue(player.finished)
        XCTAssertEqual(library.position(item.id)?.finished, true)

        // 単語のタップ: 1文目の元の音声を、その単語の時刻から流す（Studio の音声の中の位置に直す）
        player.go(0)
        player.forward()
        player.playFrom(word: 0.7)
        XCTAssertTrue(player.playing)
        XCTAssertEqual(player.step?.kind, .original)
        XCTAssertEqual(player.segIndex, 0)
        // 流し始めるのは次の一瞬（Task）なので、少し待って位置を見る
        try await waitUntil(2) { abs((player.originalTime() ?? 0) - 0.7) < 0.15 }
        player.pause()

        // 段階のスワイプ: 訳 → 次の文
        player.go(0)
        player.forward()
        XCTAssertEqual(player.step?.group, "translation")
        player.forward()
        XCTAssertEqual(player.segIndex, 1)
        player.close()
        library.delete(item)
    }

    func waitUntil(_ seconds: Double, _ cond: @escaping () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !cond() {
            if Date() > end { XCTFail("timed out"); return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// 教材のファイルに書かれた ID に「../」があっても、ライブラリの外にフォルダを作らない・消さない
    func testUnsafeMaterialIdStaysInsideLibrary() async throws {
        XCTAssertEqual(Library.safeID("abc-123_X"), "abc-123_X")
        for bad in ["..", "../../Documents", "/etc", "", nil] {
            let id = Library.safeID(bad)
            XCTAssertFalse(id.contains("/") || id.contains("."), id)
            XCTAssertFalse(id.isEmpty)
        }
        let library = Library()
        let json = """
        {"materialId": "../../escape", "title": "Escape", "sourceLanguage": "en",
         "segments": [{"id": "s001", "begin": 0.5, "end": 1.0, "clip": {"begin": 0.5, "end": 1.0}, "original": "One.",
           "parts": [{"type": "original", "role": "first"}]}],
         "audio": {"mode": "sprite", "clips": {"orig:s001": {"start": 0.5, "end": 1.0}}}}
        """
        await library.importFiles([try write("Escape.listening.json", Data(json.utf8)), try write("Escape.listening.wav", Self.silence(2))])
        let item = try XCTUnwrap(library.items.first { $0.id.contains("escape") })
        XCTAssertEqual(library.folder(item.id).deletingLastPathComponent().standardizedFileURL,
                       library.folder("x").deletingLastPathComponent().standardizedFileURL)
        library.delete(item)
    }

    /// 文が1つもない教材は取り込まない（開くと落ちないように）
    func testEmptyMaterialIsRejected() async throws {
        let library = Library(), before = library.items.count
        let empty = #"{"materialId": "empty-1", "segments": [], "audio": {"mode": "sprite", "clips": {}}}"#
        await library.importFiles([try write("Empty.listening.json", Data(empty.utf8)), try write("Empty.listening.wav", Self.silence(1))])
        XCTAssertEqual(library.items.count, before)
        XCTAssertTrue(library.importMessage?.contains("no sentences") ?? false, library.importMessage ?? "")
    }

    /// 再生位置は保存され、次に起動したときも読める
    func testPositionsPersist() {
        let library = Library(), id = "pos-test"
        library.savePosition(id, Position(segIndex: 3, segId: "s004", finished: false))
        XCTAssertEqual(library.position(id)?.segIndex, 3)
        XCTAssertEqual(Library().position(id)?.segId, "s004")
        UserDefaults.standard.removeObject(forKey: "pos." + id)
    }

    /// 止めた前の読み上げの「終わった」が後から届いても、いまの読み上げを終わらせない
    func testStaleSpeechEventIsIgnored() async throws {
        let events = SpeechEvents(), synth = AVSpeechSynthesizer()
        let old = AVSpeechUtterance(string: "古い"), now = AVSpeechUtterance(string: "いま")
        var done = 0, words: [Int] = []
        events.onWord = { words.append($0) }
        events.begin(now) { done += 1 }
        events.speechSynthesizer(synth, didCancel: old)
        events.speechSynthesizer(synth, willSpeakRangeOfSpeechString: NSRange(location: 5, length: 1), utterance: old)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(done, 0)
        XCTAssertEqual(words, [])
        events.speechSynthesizer(synth, willSpeakRangeOfSpeechString: NSRange(location: 1, length: 1), utterance: now)
        events.speechSynthesizer(synth, didFinish: now)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(done, 1)
        XCTAssertEqual(words, [1])
    }

    /// 取り込みは裏で進む: 取り込みの間も main（画面）は止まらず、進み具合が出る
    func testImportRunsOffTheMainThread() async throws {
        let library = Library()
        let urls = [try write("[Demo Radio] Background (20260103).json", Data(Self.json.replacingOccurrences(of: "Morning", with: "Background").utf8)),
                    try write("[Demo Radio] Background (20260103).ttml", Data(Self.ttml.utf8)),
                    try write("[Demo Radio] Background (20260103).wav", Self.silence(60))]
        let job = Task { await library.importFiles(urls) }
        var ticks = 0, sawProgress = false
        while library.importing || ticks == 0 {
            ticks += 1
            if library.importProgress != nil { sawProgress = true }
            // main が空いていれば、取り込みの途中でもここが動く
            if ticks < 50 { await Task.yield() } else { try await Task.sleep(nanoseconds: 1_000_000) }
            if ticks > 20_000 { break }
        }
        _ = await job.value
        XCTAssertTrue(sawProgress)
        XCTAssertNil(library.importProgress)
        let item = try XCTUnwrap(library.items.first { $0.title == "Background" })
        library.delete(item)
    }

    /// 単語のタップ: 空白は前の語に付け、タップした所の単語の時刻を返す（時刻のない語は次の語の時刻）
    func testWordTokensAndHits() throws {
        let m = try Scripts.shared.buildMaterial(json: Self.json, ttml: Self.ttml, fix: nil, name: "a.json")
        let tokens = SubtitleView.tokens(try XCTUnwrap(Scripts.shared.align(m.segments[0], lang: "en")))
        XCTAssertEqual(tokens.map(\.text).joined(), "Prices went up.")
        XCTAssertFalse(tokens.contains { $0.text.allSatisfy(\.isWhitespace) })
        let hits = WordHits()
        hits.reset("s1")
        hits.frames = [0: CGRect(x: 0, y: 0, width: 50, height: 30), 1: CGRect(x: 50, y: 0, width: 40, height: 30)]
        hits.starts = [1: 1.0]
        XCTAssertEqual(hits.start(at: CGPoint(x: 60, y: 10), seg: "s1"), 1.0)
        XCTAssertEqual(hits.start(at: CGPoint(x: 10, y: 10), seg: "s1"), 1.0)
        XCTAssertNil(hits.start(at: CGPoint(x: 300, y: 10), seg: "s1"))
        XCTAssertNil(hits.start(at: CGPoint(x: 60, y: 10), seg: "other"))
    }

    func testSpeakableKeepsLengthAndSoftensSymbols() {
        let t = "counts as / conduct → 振る舞い"
        let out = Voices.speakable(t)
        XCTAssertEqual((out as NSString).length, (t as NSString).length)
        XCTAssertFalse(out.contains("/"))
        XCTAssertFalse(out.contains("→"))
        XCTAssertTrue(out.hasSuffix("振る舞い"))
    }
}
