import AVFoundation
import SwiftUI

@main
struct ListeningApp: App {
    @State private var library = Library()
    @State private var settings = SettingsStore()
    @State private var player = Player()

    init() {
        // 大きな見出しは横に広い書体（メーターの文字盤）
        let nav = UINavigationBar.appearance()
        nav.largeTitleTextAttributes = [.font: UIFont.systemFont(ofSize: 34, weight: .bold, width: .expanded)]
        nav.titleTextAttributes = [.font: UIFont.systemFont(ofSize: 17, weight: .semibold, width: .expanded)]
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(settings)
                .environment(player)
                .tint(Theme.dial)
                .onAppear { player.attach(library: library, settings: settings) }
        }
    }
}
