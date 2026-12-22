import ActivityKit
import Foundation

/// ロック画面と Dynamic Island の「いまの文」。再生を始めたときに出し、閉じたとき・聞き終えたときに消す
@MainActor
enum LiveActivity {
    private static var current: Activity<ListeningActivity>?
    private static var last: ListeningActivity.ContentState?

    static func show(title: String, language: String, state: ListeningActivity.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if current == nil { current = Activity<ListeningActivity>.activities.first }
        if let a = current, a.attributes.title != title {
            end()
        }
        if let a = current {
            guard state != last else { return }
            last = state
            Task { await a.update(ActivityContent(state: state, staleDate: nil)) }
        } else if state.playing {
            // 新しく出せるのはアプリが前に出ているときだけ（後ろからは今あるものを更新するだけ）
            current = try? Activity.request(attributes: ListeningActivity(title: title, language: language),
                                            content: ActivityContent(state: state, staleDate: nil))
            last = state
        }
    }

    static func end() {
        for a in Activity<ListeningActivity>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        current = nil
        last = nil
    }
}
