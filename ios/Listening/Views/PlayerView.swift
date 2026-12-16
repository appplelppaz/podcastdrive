import SwiftUI

/// 再生画面: いま流れている文と、その訳・説明だけを大きく出す（運転中・ランニング中に一目で読めるように）。
/// タップ: 一時停止・再開 / 左スワイプ: 次へ（原文 → 訳 → 語彙 → 解説 → 次の文）/ 右スワイプ: 1つ戻る / 長押し: 今の文を最初から
struct PlayerView: View {
    @Environment(Player.self) private var player
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size

    private var big: Bool { size == .regular }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.night.ignoresSafeArea()
            if let seg = player.segment {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: big ? 28 : 18) {
                            SubtitleView(seg: seg, lang: player.material?.sourceLanguage, size: big ? 64 : 34)
                                .id("top")
                            spoken(seg)
                        }
                        .padding(.horizontal, big ? 48 : 20)
                        .padding(.top, big ? 110 : 70)
                        .padding(.bottom, 40)
                        .frame(maxWidth: .infinity, minHeight: 0, alignment: .leading)
                        .opacity(player.playing ? 1 : 0.55)
                    }
                    .onChange(of: seg.id) { proxy.scrollTo("top", anchor: .top) }
                }
                .contentShape(Rectangle())
                .onTapGesture { player.toggle() }
                .onLongPressGesture(minimumDuration: 0.6) { player.restart() }
                .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in
                    let dx = v.translation.width, dy = v.translation.height
                    guard abs(dx) > 50, abs(dx) > abs(dy) * 1.5 else { return }
                    dx < 0 ? player.forward() : player.back()
                })
            }
            topBar
            if let msg = player.message ?? (player.finished ? "Finished" : nil) {
                VStack { Spacer(); Text(msg).font(.subheadline).foregroundStyle(Theme.haze).padding(.bottom, 24) }
            }
        }
        .sensoryFeedback(.selection, trigger: player.segIndex)
        .sensoryFeedback(.impact(weight: .light), trigger: player.playing)
        .onChange(of: settings.value) { player.settingsChanged() }
        .statusBarHidden(big)
    }

    private var topBar: some View {
        ZStack {
            HStack {
                Button { player.close(); dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: big ? 34 : 24, weight: .semibold))
                        .frame(width: big ? 72 : 48, height: big ? 72 : 48)
                }
                .foregroundStyle(Theme.haze.opacity(0.7))
                .accessibilityLabel("Back")
                Spacer()
            }
            Text("Ⅱ").font(.system(size: big ? 44 : 26, weight: .bold)).foregroundStyle(Theme.dial)
                .opacity(player.playing ? 0 : 1).accessibilityHidden(true)
        }
        .padding(.horizontal, big ? 24 : 8)
    }

    /// 訳・語彙・解説の読み上げ中（その前の間も）は、その項目の全文を原文の下に出す
    @ViewBuilder private func spoken(_ seg: Segment) -> some View {
        if let group = player.step?.group ?? lastGroup, !seg.parts(in: group).isEmpty {
            Text(Self.join(seg.parts(in: group)))
                .font(.system(size: big ? 44 : 24, weight: .bold))
                .foregroundStyle(Theme.lamp)
                .padding(.leading, big ? 22 : 14)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.dial).frame(width: big ? 6 : 4) }
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 間（pause）の間は直前の説明を出したままにする。元の音声に戻ったら消す
    private var lastGroup: String? {
        guard let step = player.step, step.kind == .pause else { return nil }
        return player.steps[..<player.stepIndex].last(where: { $0.kind != .pause })?.group
    }

    /// 読み上げの区切りをつなぐ。言語が変わるところには空白を入れ、日本語どうし・句読点の前は詰める
    static func join(_ parts: [Part]) -> String {
        var out = "", lastLang: String?
        for p in parts {
            let t = p.text ?? ""
            guard let first = t.first else { continue }
            if let prev = out.last {
                let tight = "「『（".contains(prev) || "、。，」』）".contains(first) ||
                    (p.lang == lastLang && (!prev.isASCII || !first.isASCII))
                if !tight { out += " " }
            }
            out += t
            lastLang = p.lang
        }
        return out
    }
}

/// 字幕: 原文を単語ごとに分け、元の音声で読まれている単語を琥珀色、読み終えた語を白、まだの語を霞んだ色にする
struct SubtitleView: View {
    @Environment(Player.self) private var player
    var seg: Segment
    var lang: String?
    var size: CGFloat

    var body: some View {
        let units = Scripts.shared.align(seg, lang: lang)
        TimelineView(.animation(paused: !player.playing)) { _ in
            Text(attributed(units, player.originalTime()))
                .font(.system(size: size, weight: .bold))
                .lineSpacing(size * 0.12)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func attributed(_ units: [Scripts.Unit]?, _ t: Double?) -> AttributedString {
        guard let units, let t else {
            var a = AttributedString(seg.original)
            a.foregroundColor = Theme.lamp
            return a
        }
        var out = AttributedString()
        var prevDone = false
        for u in units {
            var piece = AttributedString(u.text)
            if let b = u.b, let e = u.e {
                piece.foregroundColor = t >= b && t < e ? Theme.dial : t >= e ? Theme.lamp : Theme.haze
                prevDone = t >= e
            } else {
                piece.foregroundColor = prevDone ? Theme.lamp : Theme.haze
            }
            out += piece
        }
        return out
    }
}
