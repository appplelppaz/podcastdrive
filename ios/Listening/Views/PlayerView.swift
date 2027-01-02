import SwiftUI

/// 再生画面: ボタンを置かず、文の上の指の動きだけで操る。
/// タップ 一時停止・再開 / 左スワイプ 次の段階 / 右スワイプ 1つ戻る / 長押し 今の文を最初から / 下スワイプ 閉じる。
/// 閉じても再生は続く（一覧の下の帯から戻れる）
struct PlayerView: View {
    @Environment(Player.self) private var player
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.verticalSizeClass) private var vsize
    @State private var scrub = 0.0
    @State private var scrubbing = false
    @State private var flash: String?
    @State private var flashID = 0
    /// 原文の単語の場所（タップした所がどの単語か調べる）
    @State private var words = WordHits()

    private var big: Bool { size == .regular }
    /// iPhone を横にしたとき（車のホルダーなど）
    private var wide: Bool { vsize == .compact }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if !player.stageNames.isEmpty {
                StageTrack(names: player.stageNames, current: player.stage, big: big) { k in player.go(player.segIndex, stage: k) }
            }
            if let seg = player.segment { text(seg) } else { Spacer() }
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.night.ignoresSafeArea())
        .overlay { flashView }
        .sensoryFeedback(.selection, trigger: player.segIndex)
        .sensoryFeedback(.selection, trigger: player.stage)
        .sensoryFeedback(.impact(weight: .light), trigger: player.playing)
        .onChange(of: settings.value) { player.settingsChanged() }
        .onChange(of: player.segIndex, initial: true) { if !scrubbing { scrub = Double(player.segIndex) } }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: big ? 22 : 18, weight: .semibold))
                    .frame(width: 44, height: 44)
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
                Image(systemName: "ellipsis.circle").font(.system(size: big ? 22 : 19)).frame(width: 44, height: 44)
            }
            .foregroundStyle(Theme.haze)
            .accessibilityLabel("More")
        }
        .padding(.horizontal, big ? 20 : 8)
    }

    /// 読む幅: iPad では1行がおよそ40字に収まる幅にして、画面の中央に置く
    private var column: CGFloat { big ? 760 : .infinity }

    /// 原文を置く高さ。下に訳と説明が入る場所を残しつつ、上の余白を広げすぎない
    private func topInset(_ height: CGFloat) -> CGFloat {
        big ? min(max(height * 0.10, 40), 140) : wide ? 12 : min(max(height * 0.06, 16), 56)
    }

    private func text(_ seg: Segment) -> some View {
        GeometryReader { g in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: big ? 28 : 18) {
                        SubtitleView(seg: seg, lang: player.material?.sourceLanguage, size: big ? 40 : wide ? 24 : 28, hits: words)
                            .id("top")
                        spoken(seg)
                    }
                    .padding(.horizontal, big ? 40 : 22)
                    // 原文の位置は固定: 画面の上から一定の高さ（iPad は約1割、iPhone は約6%）。
                    // 訳・語彙・解説は原文の下に足されるだけで、原文は動かない
                    .padding(.top, topInset(g.size.height))
                    .padding(.bottom, big ? 32 : 20)
                    .frame(maxWidth: column, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .opacity(player.playing ? 1 : 0.55)
                    .animation(.easeOut(duration: 0.2), value: player.playing)
                }
                .scrollIndicators(.hidden)
                .onChange(of: seg.id) { proxy.scrollTo("top", anchor: .top) }
            }
        }
        .contentShape(Rectangle())
        .coordinateSpace(.named(WordHits.space))
        // 単語の上をタップ: その単語から流す。それ以外の所: 一時停止・再開
        .onTapGesture(coordinateSpace: .named(WordHits.space)) { p in
            if let t = words.start(at: p, seg: seg.id) {
                player.playFrom(word: t)
                show("play.fill")
            } else {
                player.toggle()
                show(player.playing ? "play.fill" : "pause.fill")
            }
        }
        .onLongPressGesture(minimumDuration: 0.6) { player.restart(); show("arrow.counterclockwise") }
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
            let dx = v.translation.width, dy = v.translation.height
            if abs(dx) > 50, abs(dx) > abs(dy) * 1.5 {
                if dx < 0 { player.forward(); show("chevron.right") } else { player.back(); show("chevron.left") }
            } else if dy > 140, dy > abs(dx) * 2 {
                dismiss()
            }
        })
        .accessibilityAction(named: "Play or pause") { player.toggle() }
        .accessibilityAction(named: "Next") { player.forward() }
        .accessibilityAction(named: "Back") { player.back() }
        .accessibilityAction(named: "Restart sentence") { player.restart() }
    }

    /// 下: 細い線で文の位置（ドラッグで好きな文へ）。止めているときだけ操作の案内を1行出す
    private var footer: some View {
        let count = player.material?.segments.count ?? 1
        return VStack(spacing: 8) {
            if count > 1 {
                Slider(value: $scrub, in: 0...Double(count - 1), step: 1, onEditingChanged: { editing in
                    scrubbing = editing
                    if !editing, Int(scrub) != player.segIndex { player.go(Int(scrub)) }
                })
                .tint(Theme.lamp)
                .controlSize(.mini)
                .accessibilityLabel("Sentence")
                .accessibilityValue("\(Int(scrub) + 1) of \(count)")
                HStack {
                    Text("\(Int(scrub) + 1)")
                    Spacer()
                    Text("\(count)")
                }
                .font(.caption2).monospacedDigit().foregroundStyle(Theme.haze)
            }
            Group {
                if let msg = player.message ?? (player.finished ? "Finished" : nil) {
                    Text(msg)
                } else if !player.playing {
                    Text("Tap to play. Swipe to move. Hold to repeat.")
                } else {
                    Text(" ")
                }
            }
            .font(.footnote).foregroundStyle(Theme.haze)
            .animation(.easeOut(duration: 0.2), value: player.playing)
        }
        .padding(.horizontal, big ? 40 : 22)
        .padding(.top, 8)
        .padding(.bottom, big ? 24 : 8)
        .frame(maxWidth: big ? 760 : .infinity)
    }

    /// 指の動きに答える小さな印（中央に一瞬だけ出て消える）
    @ViewBuilder private var flashView: some View {
        if let flash {
            Image(systemName: flash)
                .font(.system(size: big ? 40 : 30, weight: .semibold))
                .foregroundStyle(Theme.lamp)
                .frame(width: big ? 96 : 76, height: big ? 96 : 76)
                .background(.ultraThinMaterial, in: Circle())
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func show(_ symbol: String) {
        flashID += 1
        let id = flashID
        withAnimation(.easeOut(duration: 0.12)) { flash = symbol }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(550))
            if id == flashID { withAnimation(.easeIn(duration: 0.25)) { flash = nil } }
        }
    }

    /// 訳・語彙・解説の読み上げ中（その前の間も）は、その項目の全文を原文の下に出す
    @ViewBuilder private func spoken(_ seg: Segment) -> some View {
        if let group = player.step?.group ?? lastGroup, !seg.parts(in: group).isEmpty {
            Text(Self.join(seg.parts(in: group)))
                .font(.system(size: big ? 28 : 20, weight: .regular))
                .lineSpacing(big ? 6 : 4)
                .foregroundStyle(Theme.lamp)
                .padding(.leading, big ? 18 : 12)
                .overlay(alignment: .leading) { Capsule().fill(Theme.dial).frame(width: 3) }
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
                        Capsule().fill(k == current ? Theme.dial : k < current ? Theme.haze.opacity(0.6) : Theme.rule)
                            .frame(height: 3)
                        Text(name).font(big ? .footnote.weight(.medium) : .caption.weight(.medium))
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
        .padding(.horizontal, big ? 40 : 22)
        .padding(.top, 4)
        .frame(maxWidth: big ? 760 : .infinity)
        .animation(.easeOut(duration: 0.2), value: current)
    }
}

/// 原文の単語の場所と、元の音声での始まりの時刻。描き直しのたびに画面を作り直さないよう、観察しない入れ物にする
final class WordHits {
    static let space = "reading"
    var seg = ""
    var frames: [Int: CGRect] = [:]
    var starts: [Int: Double] = [:]

    func reset(_ id: String) {
        guard seg != id else { return }
        seg = id
        frames = [:]
        starts = [:]
    }

    /// タップした所にある単語の始まりの時刻（単語の上でなければ nil）
    func start(at p: CGPoint, seg id: String) -> Double? {
        guard seg == id else { return nil }
        let hit = frames.first { $0.value.insetBy(dx: -3, dy: -4).contains(p) }?.key
        guard let i = hit else { return nil }
        // 時刻のない語（記号など）は、その後の最初の時刻のある語から
        return starts.keys.sorted().first { $0 >= i }.flatMap { starts[$0] }
    }
}

/// 字幕: 原文を単語ごとに分け、元の音声で読まれている単語を藍色、読み終えた語を白、まだの語を霞んだ色にする。
/// 単語の時刻があるときは、単語ごとに並べてタップで選べるようにする
struct SubtitleView: View {
    @Environment(Player.self) private var player
    var seg: Segment
    var lang: String?
    var size: CGFloat
    var hits: WordHits

    var body: some View {
        let units = Scripts.shared.align(seg, lang: lang)
        // 単語の強調は、元の音声を流している間だけ 1秒に30回描き直す（訳の読み上げ中や止めているときは描き直さない。
        // 120Hz の画面でも電池を使いすぎないように）
        let live = units != nil && player.playing && player.step?.kind == .original
        let _ = hits.reset(seg.id)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !live)) { _ in
            if let units {
                let tokens = Self.tokens(units)
                let colors = Self.colors(tokens, player.originalTime())
                WordFlow(lineSpacing: size * 0.15) {
                    ForEach(tokens.indices, id: \.self) { i in
                        Text(tokens[i].text)
                            .font(.system(size: size, weight: .semibold))
                            .foregroundStyle(colors[i])
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WordHits.space)) } action: { r in
                                hits.frames[i] = r
                                if let b = tokens[i].b { hits.starts[i] = b }
                            }
                    }
                }
                .id(seg.id)   // 文が変わったら並べ直し、単語の場所を測り直す
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(seg.original)
            } else {
                Text(seg.original)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(Theme.lamp)
                    .lineSpacing(size * 0.15)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 並べる単位: 単語と、その後ろの空白（空白だけの単位は前の語に付ける。行の頭に空白が来ないように）
    static func tokens(_ units: [Scripts.Unit]) -> [Scripts.Unit] {
        var out: [Scripts.Unit] = []
        for u in units {
            if u.text.allSatisfy(\.isWhitespace), !out.isEmpty {
                out[out.count - 1].text += u.text
            } else {
                out.append(u)
            }
        }
        return out
    }

    static func colors(_ tokens: [Scripts.Unit], _ t: Double?) -> [Color] {
        guard let t else { return tokens.map { _ in Theme.lamp } }
        var prevDone = false
        return tokens.map { u in
            if let b = u.b, let e = u.e {
                prevDone = t >= e
                return t >= b && t < e ? Theme.dial : t >= e ? Theme.lamp : Theme.haze
            }
            return prevDone ? Theme.lamp : Theme.haze
        }
    }
}

/// 単語を左から並べ、入らなければ次の行へ送る
struct WordFlow: Layout {
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.flatMap(\.items).map { $0.x + $0.size.width }.max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(bounds.width, subviews) {
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + row.y + row.height - item.size.height),
                                           proposal: ProposedViewSize(item.size))
            }
        }
    }

    private struct Row { var y: CGFloat; var height: CGFloat = 0; var items: [(index: Int, x: CGFloat, size: CGSize)] = [] }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row(y: 0)], x: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            var s = v.sizeThatFits(.unspecified)
            if s.width > width { s = v.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + s.width > width + 0.5 {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + lineSpacing))
                x = 0
            }
            rows[rows.count - 1].items.append((i, x, s))
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, s.height)
            x += s.width
        }
        return rows
    }
}
