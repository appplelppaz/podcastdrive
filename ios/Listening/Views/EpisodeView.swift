import SwiftUI

/// エピソード: 文の一覧（時刻・原文・訳）から好きな文を選んで再生する。止めた文は琥珀色
struct EpisodeView: View {
    @Environment(Library.self) private var library
    var item: LibraryItem
    var onPlay: (LibraryItem, Int?) -> Void
    @State private var material: Material?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header
                    if let m = material {
                        let here = library.position(item.id).flatMap { $0.finished ? nil : library.resumeIndex(item, m) }
                        ForEach(Array(m.segments.enumerated()), id: \.element.id) { i, seg in
                            SentenceRow(seg: seg, here: i == here, lang: m.sourceLanguage) { onPlay(item, i) }
                                .id(i)
                            if i < m.segments.count - 1 { Rectangle().fill(Theme.rule).frame(height: 1) }
                        }
                        .onAppear { if let here { proxy.scrollTo(here, anchor: .center) } }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 48)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Theme.night)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: item.id) { material = library.material(item) }
    }

    private var header: some View {
        let resumable = (library.position(item.id).map { !$0.finished && $0.segIndex > 0 }) ?? false
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(Lang.name(item.language)).foregroundStyle(Theme.dial).fontWeight(.bold)
                if !item.channel.isEmpty { Text(item.channel).foregroundStyle(Theme.haze) }
            }
            .font(.subheadline)
            Text(item.title).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.lamp).padding(.top, 4)
            Text(library.status(item)).font(.subheadline).foregroundStyle(Theme.haze).padding(.top, 6)
            HStack(spacing: 4) {
                if resumable {
                    Button("Continue") { onPlay(item, nil) }.buttonStyle(DialButtonStyle())
                    Button("Restart") { onPlay(item, 0) }.buttonStyle(QuietButtonStyle())
                } else {
                    Button("Play") { onPlay(item, 0) }.buttonStyle(DialButtonStyle())
                }
            }
            .padding(.vertical, 18)
            ProgressRule(value: library.progress(item)).padding(.bottom, 8)
        }
    }
}

struct SentenceRow: View {
    var seg: Segment
    var here: Bool
    var lang: String?
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Self.time(seg.begin)).font(.footnote.monospacedDigit().weight(here ? .bold : .regular))
                    .foregroundStyle(here ? Theme.dial : Theme.haze).frame(width: 46, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text(seg.original).font(.body.weight(.bold)).foregroundStyle(here ? Theme.dial : Theme.lamp)
                    if let t = seg.translation, !t.isEmpty {
                        Text(t).font(.subheadline).foregroundStyle(Theme.haze).environment(\.locale, Locale(identifier: "ja"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    static func time(_ s: Double) -> String {
        let t = Int(max(0, s))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}
