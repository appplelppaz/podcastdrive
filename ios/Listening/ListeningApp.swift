import AVFoundation
import SwiftUI

@main
struct ListeningApp: App {
    @State private var library = Library()
    @State private var settings = SettingsStore()
    @State private var player = Player()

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
