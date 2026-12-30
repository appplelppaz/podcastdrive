import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// 聞き流しの再生エンジン。1文ずつ「元の音声 → 訳 → 語彙 → 解説 → 元の音声」の順に流す。
///
/// - Studio で作った教材: 1つの音声（元の音声と訳・解説の声が入っている）の中の区間を順に流す。
///   声は音声に入っているので、途中で変わることはない。
/// - 以前の形の教材: 元の音声の区間と、端末の声（AVSpeechSynthesizer）での読み上げを交互に流す。
/// - 一時停止したときは、その手順の中の位置（音声の秒・読み上げの文字の位置）を覚えて、続きから流す。
/// - 画面をロックしても流れ続けるよう、再生中は無音を小さく流し続ける（手順の間の無音でアプリが止まらないように）。
@MainActor
@Observable
final class Player {
    private(set) var item: LibraryItem?
    private(set) var material: Material?
    private(set) var segIndex = 0
    private(set) var stepIndex = 0
    private(set) var steps: [Step] = []
    private(set) var playing = false
    private(set) var finished = false
    var message: String?

    var segment: Segment? { material.flatMap { segIndex < $0.segments.count ? $0.segments[segIndex] : nil } }
    var step: Step? { stepIndex < steps.count ? steps[stepIndex] : nil }

    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var keepAlive: AVAudioPlayer?
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private let speech = SpeechEvents()
    @ObservationIgnored private var token = 0
    @ObservationIgnored private var resumeAt: (seg: Int, step: Int, at: Double)?
    @ObservationIgnored private var speechFrom = 0
    @ObservationIgnored private var speechAt = 0
    @ObservationIgnored private var library: Library?
    @ObservationIgnored private var settings: SettingsStore?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pausedByInterruption = false
    @ObservationIgnored private lazy var artwork: MPMediaItemArtwork? = UIImage(named: "Artwork").map { img in
        MPMediaItemArtwork(boundsSize: img.size) { _ in img }
    }

    init() {
        synth.delegate = speech
        speech.onWord = { [weak self] loc in
            guard let self else { return }
            self.speechAt = self.speechFrom + loc
        }
    }

    func attach(library: Library, settings: SettingsStore) {
        guard self.library == nil else { return }
        self.library = library
        self.settings = settings
        setupRemoteCommands()
        setupRunLink()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            // 電話・ナビの案内・Siri などで止められたら、その位置で止める。
            // 終わったときに iOS が「再開してよい」と言えば（ナビの案内の後など）、続きから再開する
            let info = note.userInfo
            let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let resume = ((info?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init)?
                .contains(.shouldResume)) ?? false
            Task { @MainActor in
                guard let self else { return }
                if type == .began {
                    let was = self.playing
                    self.pause()
                    self.pausedByInterruption = was
                } else if type == .ended {
                    if resume, self.pausedByInterruption { self.play() }
                    self.pausedByInterruption = false
                }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            // イヤホンが外れたら止める
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            if reason == .oldDeviceUnavailable { Task { @MainActor in self?.pause() } }
        })
    }

    private var s: PlaybackSettings { settings?.value ?? PlaybackSettings() }

    // MARK: 開く・操作

    func open(_ item: LibraryItem, at index: Int? = nil) {
        stop()
        guard let library, let material = library.material(item), !material.segments.isEmpty else {
            message = "Could not open this episode"
            return
        }
        do {
            let player = try AVAudioPlayer(contentsOf: library.audioURL(item))
            player.enableRate = true
            player.prepareToPlay()
            audio = player
        } catch {
            message = "Could not open the audio"
            return
        }
        self.item = item
        self.material = material
        message = nil
        finished = false
        library.lastPlayedId = item.id
        segIndex = min(max(0, index ?? library.resumeIndex(item, material)), material.segments.count - 1)
        rebuild(stage: 0)
        savePosition()
        play()
    }

    func close() {
        LiveActivity.end()
        stop()
        savePosition()
        item = nil
        material = nil
        audio = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        RunLink.publish(.init(), from: .listening)
    }

    func play() {
        guard !playing, material != nil else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            message = "Audio is not available"
        }
        startKeepAlive()
        playing = true
        finished = false
        message = nil
        token += 1
        let t = token
        updateIdle()
        updateNowPlaying()
        Task { await run(t) }
    }

    /// 続きから: 開いているエピソードがあれば再生、なければ最後に聞いたものを止めた文から（Siri・ショートカット用）
    @discardableResult
    func resumeLast() -> Bool {
        if material != nil { play(); return true }
        guard let library, let id = library.lastPlayedId, let item = library.items.first(where: { $0.id == id }) else { return false }
        let done = library.position(id)?.finished ?? false
        open(item, at: done ? 0 : nil)
        return true
    }

    func pause() {
        pausedByInterruption = false
        guard playing else { return }
        halt()
        savePosition()
    }

    func toggle() { playing ? pause() : play() }

    /// 段階を1つ進める（原文 → 訳 → 語彙 → 解説 → 次の文）
    func forward() {
        let starts = Step.stages(steps), k = stage
        if k + 1 < starts.count { go(segIndex, stage: k + 1) } else { next() }
    }

    /// 段階を1つ戻す。原文の段階からは前の文の最後の段階へ
    func back() {
        let k = stage
        if k > 0 { go(segIndex, stage: k - 1) } else if segIndex > 0 { go(segIndex - 1, stage: -1) } else { go(0) }
    }

    /// 段階の名前（Original / Translation / Vocabulary / Grammar）
    var stageNames: [String] {
        Step.stages(steps).map { i in
            switch steps[i].group {
            case "translation": "Translation"
            case "vocab": "Vocabulary"
            case "grammar": "Grammar"
            default: "Original"
            }
        }
    }

    func next() { if let m = material, segIndex + 1 < m.segments.count { go(segIndex + 1) } }
    func previous() { go(max(0, segIndex - 1)) }
    func restart() { go(segIndex) }

    func go(_ index: Int, stage: Int = 0) {
        guard let m = material else { return }
        let wasPlaying = playing
        if playing { halt() }
        segIndex = min(max(0, index), m.segments.count - 1)
        rebuild(stage: stage)
        savePosition()
        updateNowPlaying()
        if wasPlaying { play() }
    }

    /// 設定を変えたら、次の文から反映する（止めているときはすぐ）
    func settingsChanged() {
        if !playing, material != nil { rebuild(stage: 0) }
    }

    /// いまの段階（0: 原文、続いて訳・語彙・解説の順。設定で切った項目や説明のない項目は含まない）
    var stage: Int {
        let starts = Step.stages(steps)
        return starts.lastIndex(where: { $0 <= stepIndex }) ?? 0
    }

    private func rebuild(stage: Int) {
        guard let seg = segment else { return }
        steps = Step.build(seg, s)
        let starts = Step.stages(steps)
        stepIndex = starts[stage < 0 ? starts.count - 1 : min(stage, starts.count - 1)]
        resumeAt = nil
    }

    // MARK: 流す

    private func run(_ t: Int) async {
        while t == token {
            guard let step else {
                if !advance() { return }
                continue
            }
            var from: Double?
            if let r = resumeAt, r.seg == segIndex, r.step == stepIndex { from = r.at }
            resumeAt = nil
            updateNowPlaying()
            let ok = await exec(step, from: from, token: t)
            guard t == token else { return }
            if !ok {
                halt()
                message = "Playback stopped. Tap to try again."
                return
            }
            stepIndex += 1
        }
    }

    /// 次の文へ。最後の文の後は、くり返すか、聞き終えたとして止める
    private func advance() -> Bool {
        guard let m = material else { return false }
        if segIndex + 1 >= m.segments.count {
            if s.repeatEpisode {
                segIndex = 0
            } else {
                halt()
                segIndex = 0
                rebuild(stage: 0)
                finished = true
                LiveActivity.end()
                if let item { library?.savePosition(item.id, Position(segIndex: 0, segId: m.segments.first?.id, finished: true)) }
                return false
            }
        } else {
            segIndex += 1
        }
        rebuild(stage: 0)
        savePosition()
        return true
    }

    private func exec(_ step: Step, from: Double?, token t: Int) async -> Bool {
        guard let m = material, let seg = segment else { return false }
        switch step.kind {
        case .pause:
            return await wait(step.seconds, token: t)
        case .original:
            if m.isSprite, let c = m.audio?.clips?[step.clip ?? ""] {
                return await playRange(from ?? c.start, c.end, rate: step.rate, token: t)
            }
            return await playRange(from ?? seg.clip.begin, seg.clip.end, rate: step.rate, token: t)
        case .speech:
            if m.isSprite {
                guard let c = m.audio?.clips?[step.clip ?? ""] else { return false }
                return await playRange(from ?? c.start, c.end, rate: step.rate, token: t)
            }
            return await say(step.text ?? "", lang: step.lang, rate: step.rate, from: Int(from ?? 0), token: t)
        }
    }

    /// 間をあける。止めたら（token が変わったら）すぐ抜ける
    private func wait(_ seconds: Double, token t: Int) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while t == token {
            let left = end.timeIntervalSinceNow
            if left <= 0 { break }
            try? await Task.sleep(nanoseconds: UInt64(min(left, 0.05) * 1_000_000_000))
        }
        return true
    }

    /// 音声の start〜end を流す。終わりに着いたら止める
    private func playRange(_ start: Double, _ end: Double, rate: Double, token t: Int) async -> Bool {
        guard let audio else { return false }
        audio.currentTime = start
        audio.rate = Float(rate)
        guard audio.play() else { return false }
        while t == token {
            let now = audio.currentTime
            if now >= end - 0.012 || !audio.isPlaying { break }
            let remain = (end - now) / rate
            try? await Task.sleep(nanoseconds: UInt64(max(0.004, min(0.04, remain - 0.004)) * 1_000_000_000))
        }
        if t == token { audio.pause() }
        return true
    }

    /// 端末の声で読む。止めたときは読んでいた単語の位置を覚える（続きから読み直す）
    private func say(_ text: String, lang: String?, rate: Double, from: Int, token t: Int) async -> Bool {
        let ns = text as NSString
        let start = min(max(0, from), ns.length)
        let rest = ns.substring(from: start)
        guard !rest.trimmingCharacters(in: .whitespaces).isEmpty else { return true }
        let u = AVSpeechUtterance(string: Lang.base(lang) == "ja" ? Voices.speakable(rest) : rest)
        u.voice = Voices.voice(for: lang, chosen: s.voice)
        let base = AVSpeechUtteranceDefaultSpeechRate
        u.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, base * Float(pow(rate, 0.8))))
        u.prefersAssistiveTechnologySettings = false
        speechFrom = start
        speechAt = start
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            // この読み上げの知らせだけを受け取る（止めた前の読み上げの「終わった」が後から届いても、次の読み上げを飛ばさない）
            speech.begin(u) { c.resume(returning: true) }
            synth.speak(u)
        }
    }

    // MARK: 止める

    private func stop() {
        if playing { halt() }
        playing = false
    }

    private func halt() {
        if playing { resumeAt = position() }
        playing = false
        token += 1
        audio?.pause()
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        speech.finishNow()
        keepAlive?.stop()
        updateIdle()
        updateNowPlaying()
    }

    /// 今の手順の中の位置。無音や分からないときは nil（その手順の最初から）
    private func position() -> (seg: Int, step: Int, at: Double)? {
        guard let step, step.kind != .pause, let m = material, let seg = segment, let audio else { return nil }
        let t = audio.currentTime
        if step.kind == .speech && !m.isSprite {
            return speechAt > 0 && speechAt < ((step.text ?? "") as NSString).length ? (segIndex, stepIndex, Double(speechAt)) : nil
        }
        let range: (Double, Double)
        if m.isSprite, let c = m.audio?.clips?[step.clip ?? ""] { range = (c.start, c.end) } else { range = (seg.clip.begin, seg.clip.end) }
        return t > range.0 && t < range.1 - 0.05 ? (segIndex, stepIndex, t) : nil
    }

    /// 元の音声を流しているときの、元のファイルでの時刻（字幕の単語の強調に使う）
    func originalTime() -> Double? {
        guard playing, let step, step.kind == .original, let audio, let m = material, let seg = segment else { return nil }
        if m.isSprite, let c = m.audio?.clips?[step.clip ?? ""] { return seg.clip.begin + (audio.currentTime - c.start) }
        return audio.currentTime
    }

    private func savePosition() {
        guard let item, let seg = segment, !finished else { return }
        library?.savePosition(item.id, Position(segIndex: segIndex, segId: seg.id, finished: false))
    }

    // MARK: 画面ロック中も流し続ける・ロック画面と車の操作

    private func startKeepAlive() {
        if keepAlive == nil {
            keepAlive = try? AVAudioPlayer(data: Self.silence)
            keepAlive?.numberOfLoops = -1
            keepAlive?.volume = 0
        }
        keepAlive?.play()
    }

    private static let silence: Data = {
        let n = 8000, header = 44
        var d = Data(count: header + n * 2)
        func put(_ o: Int, _ s: String) { d.replaceSubrange(o..<o + 4, with: Array(s.utf8)) }
        func u32(_ o: Int, _ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.replaceSubrange(o..<o + 4, with: $0) } }
        func u16(_ o: Int, _ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.replaceSubrange(o..<o + 2, with: $0) } }
        put(0, "RIFF"); u32(4, UInt32(36 + n * 2)); put(8, "WAVE"); put(12, "fmt ")
        u32(16, 16); u16(20, 1); u16(22, 1); u32(24, 8000); u32(28, 16000); u16(32, 2); u16(34, 16)
        put(36, "data"); u32(40, UInt32(n * 2))
        return d
    }()

    private func updateIdle() {
        UIApplication.shared.isIdleTimerDisabled = playing && s.keepAwake
    }

    /// ロック画面・車の画面: 題名にいまの文、その下に訳（運転中にちらっと見て分かるように）
    private func updateNowPlaying() {
        guard let item, let m = material, let seg = segment else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: seg.original,
            MPMediaItemPropertyArtist: (seg.translation?.isEmpty == false ? seg.translation : nil) ?? item.title,
            MPMediaItemPropertyAlbumTitle: "\(item.title)  \(segIndex + 1)/\(m.segments.count)",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        let names = stageNames, k = stage
        let group = step?.group ?? steps[..<min(stepIndex, steps.count)].last(where: { $0.kind != .pause })?.group
        let note = group.map { PlayerView.join(seg.parts(in: $0)) } ?? (seg.translation ?? "")
        LiveActivity.show(title: item.title, language: item.language, state: .init(
            sentence: seg.original, note: note, stage: k < names.count ? names[k] : "Original",
            index: segIndex + 1, count: m.segments.count, playing: playing))
        RunLink.publish(.init(
            title: item.title, detail: item.channel, playing: playing, sentence: seg.original, translation: seg.translation,
            stage: k < names.count ? names[k] : "Original", note: note, index: segIndex + 1, count: m.segments.count), from: .listening)
    }

    /// Ghost Run（ランニングのアプリ）からの操作
    private func setupRunLink() {
        RunLink.onCommand(to: .listening) { [weak self] c in
            guard let self else { return }
            switch c {
            case .play: self.resumeLast()
            case .pause: self.pause()
            case .next: self.next()
            case .back: self.previous()
            case .again: self.restart()
            case .ping: self.updateNowPlaying()
            }
        }
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        // 操作は main スレッドに届く
        func on(_ command: MPRemoteCommand, _ act: @escaping @MainActor (Player) -> Void) {
            command.addTarget { [weak self] _ in
                MainActor.assumeIsolated { if let self { act(self) } }
                return .success
            }
        }
        on(c.playCommand) { $0.play() }
        on(c.pauseCommand) { $0.pause() }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        on(c.nextTrackCommand) { $0.next() }
        on(c.previousTrackCommand) { $0.s.carPreviousRestarts ? $0.restart() : $0.previous() }
        // 秒送りのボタンは出さない（車やロック画面で「前へ・次へ」を出すため）
        c.skipForwardCommand.isEnabled = false
        c.skipBackwardCommand.isEnabled = false
        c.changePlaybackPositionCommand.isEnabled = false
    }
}

/// 端末の声の読み上げの知らせ（終わり・止めた・いま読んでいる語の位置）。
/// 知らせは少し遅れて届くので、いま読んでいる1つ（current）の知らせだけを使う
final class SpeechEvents: NSObject, AVSpeechSynthesizerDelegate {
    private var current: ObjectIdentifier?
    private var finish: (() -> Void)?
    var onWord: ((Int) -> Void)?

    @MainActor func begin(_ u: AVSpeechUtterance, finish: @escaping () -> Void) {
        finishNow()
        current = ObjectIdentifier(u)
        self.finish = finish
    }

    @MainActor func finishNow() {
        current = nil
        let f = finish
        finish = nil
        f?()
    }

    @MainActor func ended(_ id: ObjectIdentifier) {
        if id == current { finishNow() }
    }

    @MainActor func word(_ id: ObjectIdentifier, _ location: Int) {
        if id == current { onWord?(location) }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in self.ended(id) }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in self.ended(id) }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u), loc = r.location
        Task { @MainActor in self.word(id, loc) }
    }
}

/// 端末の声の選び方: 設定で選んだ声。なければその言語でいちばん自然な声
/// （プレミアム → 拡張 → 標準。機械的な Eloquence の声やおもしろ声は後ろに回す）
enum Voices {
    static func all(_ lang: String) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { Lang.base($0.language) == lang }
            .sorted { (rank($0), $1.name) > (rank($1), $0.name) }
    }

    /// 自然さの順位（大きいほど自然）
    static func rank(_ v: AVSpeechSynthesisVoice) -> Int {
        if isRobotic(v) { return 0 }
        switch v.quality {
        case .premium: return 3
        case .enhanced: return 2
        default: return 1
        }
    }

    static func isRobotic(_ v: AVSpeechSynthesisVoice) -> Bool {
        v.voiceTraits.contains(.isNoveltyVoice) || v.identifier.contains("eloquence")
    }

    static func voice(for lang: String?, chosen: String) -> AVSpeechSynthesisVoice? {
        let base = Lang.base(lang)
        if base == "ja", !chosen.isEmpty, let v = AVSpeechSynthesisVoice(identifier: chosen) { return v }
        return all(base).first ?? AVSpeechSynthesisVoice(language: Lang.locales[base] ?? lang)
    }

    /// 読み上げで引っかかる記号を、間（読点）に置き換える。文字の数は変えない（単語の強調の位置がずれないように）
    static func speakable(_ text: String) -> String {
        let pause: Set<Character> = ["/", "／", "→", "⇒", "｜", "|", "＝", "=", "※", "＊", "*", "#", "＃", "~", "＞", ">", "＜", "<"]
        return String(text.map { pause.contains($0) ? "、" : $0 })
    }

    static func label(_ v: AVSpeechSynthesisVoice) -> String {
        switch v.quality {
        case .premium: "\(v.name) (Premium)"
        case .enhanced: "\(v.name) (Enhanced)"
        default: v.name
        }
    }
}
