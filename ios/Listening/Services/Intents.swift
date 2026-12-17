import AppIntents

/// Siri・ショートカット・アクションボタンから操作する（運転中に画面を見ずに）。
/// AudioPlaybackIntent なので、アプリを前に出さずに再生を始められる。

struct ContinueListening: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Continue listening"
    static let description = IntentDescription("Plays the last episode from where you stopped.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppModel.player.resumeLast() ? .result(dialog: "Playing.") : .result(dialog: "Add an episode first.")
    }
}

struct PauseListening: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Pause listening"

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.player.pause()
        return .result()
    }
}

struct NextStep: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next step"
    static let description = IntentDescription("Moves on: translation, vocabulary, grammar, then the next sentence.")

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.player.forward()
        return .result()
    }
}

struct RepeatSentence: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Repeat sentence"

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.player.restart()
        if !AppModel.player.playing { AppModel.player.play() }
        return .result()
    }
}

struct ListeningShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ContinueListening(), phrases: [
            "Continue \(.applicationName)", "Resume \(.applicationName)", "Play \(.applicationName)",
        ], shortTitle: "Continue", systemImageName: "play.fill")
        AppShortcut(intent: PauseListening(), phrases: ["Pause \(.applicationName)"],
                    shortTitle: "Pause", systemImageName: "pause.fill")
        AppShortcut(intent: NextStep(), phrases: ["Next in \(.applicationName)"],
                    shortTitle: "Next step", systemImageName: "forward.fill")
        AppShortcut(intent: RepeatSentence(), phrases: ["Repeat in \(.applicationName)"],
                    shortTitle: "Repeat sentence", systemImageName: "arrow.counterclockwise")
    }

    static let shortcutTileColor: ShortcutTileColor = .orange
}
