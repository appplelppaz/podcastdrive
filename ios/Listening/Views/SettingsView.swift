import AVFoundation
import SwiftUI

struct SettingsView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(\.dismiss) private var dismiss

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
                    NavigationLink {
                        VoicePicker()
                    } label: {
                        LabeledContent("Japanese voice", value: currentVoice)
                    }
                } footer: {
                    Text("Used for episodes added as .mp3, .json and .ttml.")
                }
                Section("Device") {
                    Toggle("Repeat episode", isOn: $store.value.repeatEpisode)
                    Toggle("Keep screen on", isOn: $store.value.keepAwake)
                    Toggle("Car “previous” restarts", isOn: $store.value.carPreviousRestarts)
                }
                Section {
                    Button("Reset", role: .destructive) { store.reset() }
                } footer: {
                    Text("Tap a word to play from it. Tap elsewhere to pause. Swipe left for next, right to go back. Hold to restart.")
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

    private var currentVoice: String {
        store.value.voice.isEmpty ? "Auto" : (Voices.voice(for: "ja", chosen: store.value.voice).map(Voices.label) ?? "Auto")
    }
}

/// 日本語の声を選ぶ画面。自然さの順に並べ、タップするとその声で試しに読む
struct VoicePicker: View {
    @Environment(SettingsStore.self) private var store
    @State private var voices = Voices.all("ja")
    @State private var tester = AVSpeechSynthesizer()
    private let sample = "では、上司のどんな振る舞いが許されないものだと言えるでしょうか。"

    var body: some View {
        List {
            if !voices.contains(where: { Voices.rank($0) >= 2 }) {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Get a natural voice").font(.headline)
                        Text("Settings › Accessibility › Spoken Content › Voices › Japanese. Download a Premium or Enhanced voice.")
                            .font(.subheadline).foregroundStyle(Theme.haze)
                    }
                    .padding(.vertical, 4)
                }
            }
            Section {
                row(title: "Auto", detail: Voices.all("ja").first.map(Voices.label), id: "")
            }
            group("Premium", voices.filter { Voices.rank($0) == 3 })
            group("Enhanced", voices.filter { Voices.rank($0) == 2 })
            group("Standard", voices.filter { Voices.rank($0) == 1 })
            group("Robotic", voices.filter { Voices.rank($0) == 0 })
        }
        .scrollContentBackground(.hidden)
        .background(Theme.night)
        .navigationTitle("Japanese voice")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            voices = Voices.all("ja")
        }
        .onDisappear { tester.stopSpeaking(at: .immediate) }
    }

    @ViewBuilder private func group(_ title: String, _ list: [AVSpeechSynthesisVoice]) -> some View {
        if !list.isEmpty {
            Section(title) {
                ForEach(list, id: \.identifier) { row(title: $0.name, detail: nil, id: $0.identifier) }
            }
        }
    }

    private func row(title: String, detail: String?, id: String) -> some View {
        Button {
            store.value.voice = id
            play(id)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.lamp)
                    if let detail { Text(detail).font(.caption).foregroundStyle(Theme.haze) }
                }
                Spacer()
                if store.value.voice == id {
                    Image(systemName: "checkmark").foregroundStyle(Theme.dial)
                } else {
                    Image(systemName: "play.circle").foregroundStyle(Theme.haze)
                }
            }
            .contentShape(Rectangle())
        }
    }

    private func play(_ id: String) {
        tester.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: sample)
        u.voice = Voices.voice(for: "ja", chosen: id)
        u.prefersAssistiveTechnologySettings = false
        tester.speak(u)
    }
}
