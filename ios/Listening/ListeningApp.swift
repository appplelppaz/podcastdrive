import AVFoundation
import SwiftUI

/// アプリ全体で1つ（画面・Siri・ショートカットから同じ再生を操作する）
@MainActor
enum AppModel {
    static let library = Library()
    static let settings = SettingsStore()
    static let player: Player = {
        let p = Player()
        p.attach(library: library, settings: settings)
        return p
    }()
}

@main
struct ListeningApp: App {
    @Environment(\.scenePhase) private var phase

    init() {
        // 大きな見出しは横に広い書体（メーターの文字盤）
        ListeningShortcuts.updateAppShortcutParameters()
        // Siri・ショートカット・ウィジェットのボタンからの操作
        ListeningCommands.handler = { command in
            let p = AppModel.player
            switch command {
            case .resume: return p.resumeLast()
            case .pause: p.pause()
            case .toggle: if p.playing { p.pause() } else { return p.resumeLast() }
            case .next: p.forward()
            case .back: p.back()
            case .repeatSentence:
                p.restart()
                if !p.playing { p.play() }
            }
            return true
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(AppModel.library)
                .environment(AppModel.settings)
                .environment(AppModel.player)
                .tint(Theme.dial)
                // 「ファイル」アプリや共有から開いた教材
                .onOpenURL { url in
                    if url.scheme == "listening-run" { playForRun() } else { Task { await AppModel.library.receive(url) } }
                }
                // 受け取りのフォルダ: 前に出ている間、数秒ごとに見る（Mac の Finder からのコピーが終わったら取り込む）
                .task(id: phase) {
                    guard phase == .active else { return }
                    while !Task.isCancelled {
                        await AppModel.library.importInbox()
                        try? await Task.sleep(for: .seconds(4))
                    }
                }
        }
    }

    /// Ghost Run から開かれたとき: 続きを流し始めたら、ランの画面に戻る。
    /// 流せる教材がないときは、選べるようにこのまま残る
    private func playForRun() {
        guard AppModel.player.resumeLast() else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if AppModel.player.playing, let back = URL(string: "ghostrun://") { await UIApplication.shared.open(back) }
        }
    }
}
