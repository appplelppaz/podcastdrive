import Foundation
import Observation

/// 再生の設定（端末に保存）。範囲は Web アプリと同じ
struct PlaybackSettings: Codable, Equatable {
    var firstRepeats = 1          // 説明の前に流す元の音声の回数
    var secondRepeats = 1         // 説明の後に流す元の音声の回数
    var originalRate = 0.9
    var translationRate = 1.0
    var explanationRate = 1.0
    var gapSeconds = 0.7
    var translation = true
    var vocab = true
    var grammar = true
    var repeatEpisode = false
    var keepAwake = true
    var carPreviousRestarts = false   // 車・イヤホンの「前へ」で今の文を最初から
    var voice = ""                    // 端末の声で読むときの日本語の声（identifier）。空なら最も品質の高い声

    static let limits: [WritableKeyPath<PlaybackSettings, Double>: ClosedRange<Double>] = [
        \.originalRate: 0.5...1.5, \.translationRate: 0.5...2.0, \.explanationRate: 0.5...2.0, \.gapSeconds: 0...3,
    ]
}

@MainActor
@Observable
final class SettingsStore {
    var value: PlaybackSettings {
        didSet {
            if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: "settings") }
        }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: "settings"),
           let saved = try? JSONDecoder().decode(PlaybackSettings.self, from: data) {
            value = saved
        } else {
            value = PlaybackSettings()
        }
    }

    func reset() { value = PlaybackSettings() }
}

/// 1文ぶんの再生手順。順序と間合いは Web アプリ（engine.js の buildSteps）と同じ
struct Step: Hashable {
    enum Kind { case original, speech, pause }
    var kind: Kind
    var label = ""
    var group: String?      // translation / vocab / grammar
    var clip: String?       // 音声の中の区間（Studio の音声）
    var lang: String?
    var text: String?
    var rate = 1.0
    var seconds = 0.0

    static func build(_ seg: Segment, _ s: PlaybackSettings) -> [Step] {
        var steps: [Step] = []
        func original(_ n: Int, _ total: Int, again: Bool) -> Step {
            Step(kind: .original, label: total > 1 ? "Original \(n)/\(total)" : again ? "Original (again)" : "Original",
                 clip: "orig:" + seg.id, rate: s.originalRate)
        }
        for r in 0..<s.firstRepeats {
            if r > 0 { steps.append(Step(kind: .pause, seconds: 0.5)) }
            steps.append(original(r + 1, s.firstRepeats, again: false))
        }
        var spoke = false
        for (group, on, rate, label) in [("translation", s.translation, s.translationRate, "Translation"),
                                         ("vocab", s.vocab, s.explanationRate, "Vocabulary"),
                                         ("grammar", s.grammar, s.explanationRate, "Notes")] {
            let parts = seg.parts(in: group)
            guard on, !parts.isEmpty else { continue }
            steps.append(Step(kind: .pause, seconds: 0.4))
            for (i, p) in parts.enumerated() {
                if i > 0 { steps.append(Step(kind: .pause, seconds: 0.15)) }
                steps.append(Step(kind: .speech, label: label, group: group, clip: p.clip, lang: p.lang, text: p.text, rate: rate))
            }
            spoke = true
        }
        steps.append(Step(kind: .pause, seconds: spoke ? 0.4 : 0.5))
        for r in 0..<s.secondRepeats {
            if r > 0 { steps.append(Step(kind: .pause, seconds: 0.5)) }
            steps.append(original(r + 1, s.secondRepeats, again: true))
        }
        if s.gapSeconds > 0 { steps.append(Step(kind: .pause, label: "Next sentence", seconds: s.gapSeconds)) }
        return steps
    }

    /// 文の中の段階（原文 → 訳 → 語彙 → 解説）の最初の手順の位置。スワイプで1段ずつ進む・戻るのに使う
    static func stages(_ steps: [Step]) -> [Int] {
        var out = [0]
        var last: String?
        for (i, st) in steps.enumerated() where st.group != nil && st.group != last {
            out.append(i)
            last = st.group
        }
        return out
    }
}
