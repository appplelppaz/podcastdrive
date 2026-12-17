import SwiftUI

/// 再生画面: 上に段階（原文 → 訳 → 語彙 → 解説）、中央にいまの文と説明、下に文の位置と操作。
/// 文の上で: タップ 一時停止・再開 / 左スワイプ 次の段階 / 右スワイプ 1つ戻る / 長押し 今の文を最初から。
/// 閉じても再生は続く（一覧の下の帯から戻れる）
struct PlayerView: View {
    @Environment(Player.self) private var player
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.verticalSizeClass) private var vsize
    @State private var scrub = 0.0
    @State private var scrubbing = false

    private var big: Bool { size == .regular }
    /// iPhone を横にしたとき（車のホルダーなど）: 文は左、操作は右
    private var wide: Bool { vsize == .compact }

    var body: some View {
        Group {
            if wide {
                HStack(spacing: 0) {
                    VStack(spacing: 0) { topBar; reading }
                    transport.frame(width: 300).frame(maxHeight: .infinity, alignment: .bottom)
                }
            } else {
                VStack(spacing: 0) { topBar; reading; transport }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.night.ignoresSafeArea())
        .sensoryFeedback(.selection, trigger: player.segIndex)
        .sensoryFeedback(.selection, trigger: player.stage)
        .sensoryFeedback(.impact(weight: .light), trigger: player.playing)
        .onChange(of: settings.value) { player.settingsChanged() }
        .onChange(of: player.segIndex, initial: true) { if !scrubbing { scrub = Double(player.segIndex) } }
    }

    @ViewBuilder private var reading: some View {
        if !player.stageNames.isEmpty {
            StageTrack(names: player.stageNames, current: player.stage, big: big) { k in player.go(player.segIndex, stage: k) }
        }
        if let seg = player.segment { text(seg) } else { Spacer() }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: big ? 24 : 19, weight: .semibold))
                    .frame(width: 48, height: 48)
            }
            .foregroundStyle(Theme.haze)
            .accessibilityLabel("Close")
            VStack(spacing: 1) {
                Text(player.item?.title ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.lamp)
                if let c = player.item?.channel, !c.isEmpty { Text(c).font(.caption).foregroundStyle(Theme.haze) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            Menu {
                Button { player.restart() } label: { Label("Restart sentence", systemImage: "arrow.counterclockwise") }
                Button { player.go(0) } label: { Label("Restart episode", systemImage: "backward.end") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: big ? 22 : 18, weight: .semibold)).frame(width: 48, height: 48)
            }
            .foregroundStyle(Theme.haze)
            .accessibilityLabel("More")
        }
        .padding(.horizontal, big ? 24 : 8)
    }

    private func text(_ seg: Segment) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: big ? 30 : 20) {
                    SubtitleView(seg: seg, lang: player.material?.sourceLanguage, size: big ? 56 : wide ? 28 : 32)
                        .id("top")
                    spoken(seg)
                }
                .padding(.horizontal, big ? 56 : 22)
                .padding(.vertical, big ? 40 : 24)
                .frame(maxWidth: big ? 980 : .infinity, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: big ? .center : .leading)
                .opacity(player.playing ? 1 : 0.6)
                .animation(.easeOut(duration: 0.2), value: player.playing)
            }
            .scrollIndicators(.hidden)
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
        .accessibilityAction(named: "Next") { player.forward() }
        .accessibilityAction(named: "Back") { player.back() }
    }

    /// 下: 文の位置（ドラッグで好きな文へ）と、戻る・再生・次へ
    private var transport: some View {
        let count = player.material?.segments.count ?? 1
        return VStack(spacing: big ? 18 : 10) {
            if let msg = player.message ?? (player.finished ? "Finished" : nil) {
                Text(msg).font(.subheadline).foregroundStyle(Theme.haze)
            }
            if count > 1 {
                VStack(spacing: 2) {
                    Slider(value: $scrub, in: 0...Double(count - 1), step: 1, onEditingChanged: { editing in
                        scrubbing = editing
                        if !editing, Int(scrub) != player.segIndex { player.go(Int(scrub)) }
                    })
                    .tint(Theme.dial)
                    .accessibilityLabel("Sentence")
                    .accessibilityValue("\(Int(scrub) + 1) of \(count)")
                    HStack {
                        Text("\(Int(scrub) + 1)")
                        Spacer()
                        Text("\(count)")
                    }
                    .font(.display(12, .semibold)).monospacedDigit().foregroundStyle(Theme.haze)
                }
            }
            HStack(spacing: big ? 64 : wide ? 16 : 44) {
                Button { player.back() } label: {
                    Image(systemName: "backward.fill").font(.system(size: big ? 30 : 24)).frame(width: 60, height: 60)
                }
                .accessibilityLabel("Back")
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: big ? 34 : 28, weight: .bold))
                        .foregroundStyle(Theme.onDial)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: big ? 92 : 76, height: big ? 92 : 76)
                        .background(Theme.dial, in: Circle())
                }
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                Button { player.forward() } label: {
                    Image(systemName: "forward.fill").font(.system(size: big ? 30 : 24)).frame(width: 60, height: 60)
                }
                .accessibilityLabel("Next")
            }
            .foregroundStyle(Theme.lamp)
        }
        .padding(.horizontal, big ? 48 : wide ? 12 : 24)
        .padding(.top, 12)
        .padding(.bottom, big ? 28 : 8)
        .frame(maxWidth: big ? 720 : .infinity)
    }

    /// 訳・語彙・解説の読み上げ中（その前の間も）は、その項目の全文を原文の下に出す
    @ViewBuilder private func spoken(_ seg: Segment) -> some View {
        if let group = player.step?.group ?? lastGroup, !seg.parts(in: group).isEmpty {
            Text(Self.join(seg.parts(in: group)))
                .font(.system(size: big ? 38 : 22, weight: .semibold))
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


/// 段階の目盛り: いまの文で流れる段階だけを並べ、いまの段階を琥珀色にする。タップでその段階へ
struct StageTrack: View {
    var names: [String]
    var current: Int
    var big: Bool
    var onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: big ? 10 : 6) {
            ForEach(Array(names.enumerated()), id: \.offset) { k, name in
                Button { onSelect(k) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(k == current ? Theme.dial : k < current ? Theme.lamp.opacity(0.45) : Theme.rule)
                            .frame(height: 4)
                        Text(name).font(.display(big ? 13 : 11, .semibold))
                            .foregroundStyle(k == current ? Theme.dial : Theme.haze)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(k == current ? .isSelected : [])
            }
        }
        .padding(.horizontal, big ? 56 : 22)
        .padding(.top, 4)
        .frame(maxWidth: big ? 980 : .infinity)
        .animation(.easeOut(duration: 0.2), value: current)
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
