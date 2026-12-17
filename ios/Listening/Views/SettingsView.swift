import AVFoundation
import SwiftUI

struct SettingsView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var tester = AVSpeechSynthesizer()

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section("Playback") {
                    Stepper("Before notes  \(store.value.firstRepeats)×", value: $store.value.firstRepeats, in: 1...5)
                    Stepper("After notes  \(store.value.secondRepeats)×", value: $store.value.secondRepeats, in: 1...5)
                    slider("Original speed", $store.value.originalRate, 0.5...1.5, "%.2f×")
                    slider("Translation speed", $store.value.translationRate, 0.5...2.0, "%.2f×")
                    slider("Notes speed", $store.value.explanationRate, 0.5...2.0, "%.2f×")
                    slider("Gap", $store.value.gapSeconds, 0...3, "%.1f s")
                }
                Section("Read aloud") {
                    Toggle("Translation", isOn: $store.value.translation)
                    Toggle("Vocabulary", isOn: $store.value.vocab)
                    Toggle("Grammar", isOn: $store.value.grammar)
                }
                Section {
                    Picker("Japanese", selection: $store.value.voice) {
                        Text("Auto").tag("")
                        ForEach(Voices.all("ja"), id: \.identifier) { Text(Voices.label($0)).tag($0.identifier) }
                    }
                    Button("Test") { test() }
                } header: {
                    Text("Device voice")
                } footer: {
                    Text("Used for episodes added as .mp3, .json and .ttml. Add voices in Settings › Accessibility › Spoken Content.")
                }
                Section("Device") {
                    Toggle("Repeat episode", isOn: $store.value.repeatEpisode)
                    Toggle("Keep screen on", isOn: $store.value.keepAwake)
                    Toggle("Car “previous” restarts", isOn: $store.value.carPreviousRestarts)
                }
                Section {
                    Button("Reset", role: .destructive) { store.reset() }
                } footer: {
                    Text("On the sentence: tap to pause, swipe left for next, swipe right to go back, hold to restart.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.night)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ format: String) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value.wrappedValue)).font(.display(15, .semibold)).monospacedDigit().foregroundStyle(Theme.dial)
            }
            Slider(value: value, in: range, step: range.upperBound > 2 ? 0.1 : 0.05)
        }
    }

    private func test() {
        tester.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: "この声で、訳と解説を読み上げます。")
        u.voice = Voices.voice(for: "ja", chosen: store.value.voice)
        u.prefersAssistiveTechnologySettings = false
        tester.speak(u)
    }
}
