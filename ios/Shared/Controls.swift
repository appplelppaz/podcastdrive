import ActivityKit
import AppIntents
import Foundation

/// アプリとウィジェット（ロック画面のライブアクティビティ・ホーム画面・コントロールセンター）で共有するもの。
///
/// 操作（Intent）は AudioPlaybackIntent なので、ウィジェットのボタンから押しても
/// iOS がアプリ本体の中で実行する（アプリを前に出さずに再生を操作できる）。
/// 実際の操作は、アプリが起動時に `ListeningCommands.handler` に入れる。

enum ListeningCommand: String, Codable, Sendable {
    case resume, pause, toggle, next, back, repeatSentence
}

@MainActor
enum ListeningCommands {
    /// アプリ本体が設定する。ウィジェットの中では nil（そこでは実行されない）
    static var handler: ((ListeningCommand) -> Bool)?

    static func run(_ c: ListeningCommand) -> Bool { handler?(c) ?? false }
}

struct ContinueListening: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Continue listening"
    static let description = IntentDescription("Plays the last episode from where you stopped.")

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = ListeningCommands.run(.resume)
        return .result()
    }
}

struct PauseListening: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Pause listening"

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = ListeningCommands.run(.pause)
        return .result()
    }
}

struct TogglePlayback: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or pause"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = ListeningCommands.run(.toggle)
        return .result()
    }
}

struct NextStep: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next step"
    static let description = IntentDescription("Moves on: translation, vocabulary, grammar, then the next sentence.")

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = ListeningCommands.run(.next)
        return .result()
    }
}

struct PreviousStep: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous step"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = ListeningCommands.run(.back)
        return .result()
    }
}

struct RepeatSentence: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Repeat sentence"

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = ListeningCommands.run(.repeatSentence)
        return .result()
    }
}

/// ロック画面・Dynamic Island に出す、いまの文
struct ListeningActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var sentence: String
        var note: String          // いまの段階の訳・説明（原文の段階では訳）
        var stage: String         // Original / Translation / Vocabulary / Grammar
        var index: Int            // 何文目（1から）
        var count: Int
        var playing: Bool
    }

    var title: String
    var language: String
}
