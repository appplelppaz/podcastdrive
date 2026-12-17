import AppIntents

/// Siri・ショートカット・アクションボタン。英語と日本語の言い回し（日本語は ja.lproj/AppShortcuts.strings）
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
