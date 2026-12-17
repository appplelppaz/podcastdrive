import SwiftUI

/// エピソード: 文の一覧（時刻・原文・訳）。好きな文をタップするとそこから再生する。止めた文には琥珀色の印
struct EpisodeView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    var item: LibraryItem
    var onPlay: (LibraryItem, Int?) -> Void
    @State private var material: Material?

    private var here: Int? {
        if player.item?.id == item.id { return player.segIndex }
        guard let m = material, let p = library.position(item.id), !p.finished else { return nil }
        return library.resumeIndex(item, m)
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                header
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                if let m = material {
                    ForEach(Array(m.segments.enumerated()), id: \.element.id) { i, seg in
                        SentenceRow(seg: seg, here: i == here) { onPlay(item, i) }
                            .id(i)
                            .listRowBackground(Theme.night)
                            .listRowSeparatorTint(Theme.rule)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.night)
            .onChange(of: material == nil) { if let here { proxy.scrollTo(here, anchor: .center) } }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: item.id) { material = library.material(item) }
    }

    private var header: some View {
        let resumable = here.map { $0 > 0 } ?? false
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(Lang.name(item.language)).foregroundStyle(Theme.dial).fontWeight(.semibold)
                if !item.channel.isEmpty { Text(item.channel).foregroundStyle(Theme.haze) }
            }
            .font(.subheadline)
            Text(item.title).font(.display(28)).foregroundStyle(Theme.lamp).padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button { onPlay(item, resumable ? nil : 0) } label: {
                    Label(resumable ? "Continue" : "Play", systemImage: "play.fill").fontWeight(.bold)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .foregroundStyle(Theme.onDial)
                if resumable {
                    Button("Restart") { onPlay(item, 0) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).tint(Theme.haze)
                }
                Spacer()
                Text(library.status(item)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.haze)
            }
            .padding(.top, 18)
        }
        .padding(.vertical, 8)
    }
}

struct SentenceRow: View {
    var seg: Segment
    var here: Bool
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Self.time(seg.begin)).font(.footnote.monospacedDigit().weight(here ? .bold : .regular))
                    .foregroundStyle(here ? Theme.dial : Theme.haze).frame(width: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text(seg.original).font(.body.weight(.semibold)).foregroundStyle(Theme.lamp)
                    if let t = seg.translation, !t.isEmpty {
                        Text(t).font(.subheadline).foregroundStyle(Theme.haze).environment(\.locale, Locale(identifier: "ja"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 6)
            .padding(.leading, 10)
            .overlay(alignment: .leading) {
                Capsule().fill(here ? Theme.dial : .clear).frame(width: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(here ? .isSelected : [])
    }

    static func time(_ s: Double) -> String {
        let t = Int(max(0, s))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}
