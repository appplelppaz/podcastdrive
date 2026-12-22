import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct ListeningWidgets: WidgetBundle {
    var body: some Widget {
        NowListeningActivity()
        ContinueWidget()
        if #available(iOSApplicationExtension 18.0, *) {
            ContinueControl()
        }
    }
}

// MARK: ロック画面・Dynamic Island

/// 運転中にロック画面をちらっと見て分かるように: いまの文、その訳か説明、段階、戻る・再生・次へ
struct NowListeningActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ListeningActivity.self) { context in
            LockScreenView(title: context.attributes.title, state: context.state)
                .activityBackgroundTint(Theme.night)
                .activitySystemActionForegroundColor(Theme.lamp)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("\(s.index)/\(s.count)").font(.display(13, .semibold)).monospacedDigit()
                        .foregroundStyle(Theme.haze).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(s.stage).font(.display(12, .semibold)).foregroundStyle(Theme.dial).padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.sentence).font(.headline).foregroundStyle(Theme.lamp).lineLimit(2)
                        if !s.note.isEmpty {
                            Text(s.note).font(.subheadline).foregroundStyle(Theme.haze).lineLimit(2)
                        }
                        Controls(playing: s.playing).padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: s.playing ? "waveform" : "pause.fill").foregroundStyle(Theme.dial)
            } compactTrailing: {
                Text("\(s.index)/\(s.count)").font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.lamp)
            } minimal: {
                Image(systemName: s.playing ? "waveform" : "pause.fill").foregroundStyle(Theme.dial)
            }
            .keylineTint(Theme.dial)
        }
    }
}

struct LockScreenView: View {
    var title: String
    var state: ListeningActivity.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.haze).lineLimit(1)
                Spacer()
                Text(state.stage).font(.display(11, .semibold)).foregroundStyle(Theme.dial)
            }
            Text(state.sentence).font(.headline).foregroundStyle(Theme.lamp).lineLimit(3)
            if !state.note.isEmpty {
                Text(state.note).font(.subheadline).foregroundStyle(Theme.lamp.opacity(0.75)).lineLimit(2)
            }
            HStack(spacing: 14) {
                ProgressView(value: Double(state.index), total: Double(max(1, state.count))).tint(Theme.dial)
                Controls(playing: state.playing)
            }
            .padding(.top, 2)
        }
        .padding(16)
    }
}

/// ボタンはアプリ本体の中で実行される（AudioPlaybackIntent）
struct Controls: View {
    var playing: Bool

    var body: some View {
        HStack(spacing: 18) {
            Button(intent: PreviousStep()) { Image(systemName: "backward.fill") }
                .accessibilityLabel("Back")
            Button(intent: TogglePlayback()) {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .foregroundStyle(Theme.onDial)
                    .frame(width: 36, height: 36)
                    .background(Theme.dial, in: Circle())
            }
            .accessibilityLabel(playing ? "Pause" : "Play")
            Button(intent: NextStep()) { Image(systemName: "forward.fill") }
                .accessibilityLabel("Next")
        }
        .font(.system(size: 16, weight: .bold))
        .foregroundStyle(Theme.lamp)
        .buttonStyle(.plain)
    }
}

// MARK: ホーム画面・ロック画面のウィジェット

struct ContinueEntry: TimelineEntry {
    let date: Date
}

struct ContinueProvider: TimelineProvider {
    func placeholder(in context: Context) -> ContinueEntry { ContinueEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (ContinueEntry) -> Void) { completion(ContinueEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ContinueEntry>) -> Void) {
        completion(Timeline(entries: [ContinueEntry(date: .now)], policy: .never))
    }
}

/// 押すと、アプリを開かずに続きから流れる
struct ContinueWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Continue", provider: ContinueProvider()) { _ in
            ContinueWidgetView()
        }
        .configurationDisplayName("Continue")
        .description("Plays from where you stopped.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct ContinueWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .accessoryCircular {
                Button(intent: ContinueListening()) {
                    ZStack {
                        AccessoryWidgetBackground()
                        Image(systemName: "play.fill").font(.title2.weight(.bold))
                    }
                }
                .accessibilityLabel("Continue")
            } else {
                Button(intent: ContinueListening()) {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Theme.onDial)
                            .frame(width: 52, height: 52)
                            .background(Theme.dial, in: Circle())
                        Spacer()
                        Text("Continue").font(.display(17)).foregroundStyle(Theme.lamp)
                        Text("Listening").font(.caption).foregroundStyle(Theme.haze)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .containerBackground(for: .widget) { Theme.night }
    }
}

// MARK: コントロールセンター・ロック画面のボタン・アクションボタン（iOS 18）

@available(iOSApplicationExtension 18.0, *)
struct ContinueControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.appplelppaz.listening.continue") {
            ControlWidgetButton(action: ContinueListening()) {
                Label("Continue", systemImage: "play.fill")
            }
        }
        .displayName("Continue listening")
    }
}
