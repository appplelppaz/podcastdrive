import SwiftUI
import UniformTypeIdentifiers

/// iPhone: 一覧 → エピソード → 再生。iPad: 左に一覧、右にエピソード。再生はどちらも全画面
struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(\.horizontalSizeClass) private var size
    @State private var selection: LibraryItem.ID?
    @State private var path: [LibraryItem] = []
    @State private var showPlayer = false
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        Group {
            if size == .regular {
                NavigationSplitView(columnVisibility: $columns) {
                    LibraryView(selection: $selection, onPlay: play)
                        .navigationSplitViewColumnWidth(min: 340, ideal: 400, max: 460)
                } detail: {
                    if let id = selection, let item = library.items.first(where: { $0.id == id }) {
                        EpisodeView(item: item, onPlay: play)
                    } else {
                        Text("Select an episode").font(.title3.weight(.bold)).foregroundStyle(Theme.haze)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.night)
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack(path: $path) {
                    LibraryView(selection: nil, onPlay: play)
                        .navigationDestination(for: LibraryItem.self) { EpisodeView(item: $0, onPlay: play) }
                }
            }
        }
        .fullScreenCover(isPresented: $showPlayer) { PlayerView() }
        .task {
            await loadDemo()
            if selection == nil { selection = library.lastPlayedId ?? library.items.first?.id }
        }
    }

    /// 画面の確認用（CI のシミュレーター）: 環境変数のフォルダの教材を取り込み、必要なら再生画面を開く
    private func loadDemo() async {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["LISTENING_DEMO_DIR"] else { return }
        if library.items.isEmpty {
            let files = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? []
            await library.importFiles(files)
            library.importMessage = nil
        }
        if let first = library.items.first(where: { $0.title == env["LISTENING_DEMO_PLAY"] }) {
            library.lastPlayedId = first.id
            library.savePosition(first.id, Position(segIndex: 1, segId: nil, finished: false))
            selection = first.id
            if env["LISTENING_DEMO_PLAYER"] != nil { play(first, 1) }
        }
    }

    private func play(_ item: LibraryItem, _ index: Int?) {
        player.open(item, at: index)
        showPlayer = true
    }
}

/// 一覧。一番上は「続きから」（止めた文そのものを大きく）、その下にエピソード
struct LibraryView: View {
    @Environment(Library.self) private var library
    var selection: Binding<LibraryItem.ID?>?
    var onPlay: (LibraryItem, Int?) -> Void
    @State private var importing = false
    @State private var showSettings = false
    @State private var confirmDelete: LibraryItem?
    @AppStorage("langFilter") private var langFilter = ""

    private var languages: [String] {
        let present = Set(library.items.map(\.language))
        return Lang.order.filter(present.contains) + present.subtracting(Lang.order).sorted()
    }

    private var shown: [LibraryItem] {
        library.items.filter { langFilter.isEmpty || $0.language == langFilter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HeroView(onPlay: onPlay)
                HStack {
                    Text("Episodes").font(.subheadline.weight(.bold)).foregroundStyle(Theme.haze)
                    Spacer()
                    Button("Add") { importing = true }.font(.body.weight(.bold)).disabled(library.importing)
                }
                .padding(.top, 34)
                if languages.count > 1 { tabs }
                if let note = library.importMessage {
                    Text(note).font(.subheadline).foregroundStyle(Theme.haze).padding(.vertical, 6)
                }
                if library.items.isEmpty {
                    Text("No episodes yet. Add both .listening files.")
                        .font(.subheadline).foregroundStyle(Theme.haze).padding(.top, 10)
                }
                ForEach(shown) { item in
                    EpisodeRow(item: item, selected: selection?.wrappedValue == item.id,
                               onOpen: { open(item) }, onPlay: { play(item) }, onDelete: { confirmDelete = item })
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 48)
        }
        .background(Theme.night)
        .navigationTitle("Listening")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape.fill") }
                    .tint(Theme.haze).accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.types, allowsMultipleSelection: true) { result in
            if case let .success(urls) = result { Task { await library.importFiles(urls) } }
        }
        .confirmationDialog("Delete “\(confirmDelete?.title ?? "")”?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let item = confirmDelete {
                    if selection?.wrappedValue == item.id { selection?.wrappedValue = nil }
                    library.delete(item)
                }
                confirmDelete = nil
            }
        }
    }

    static let types: [UTType] = [.json, .mp3, .mpeg4Audio, .wav, .audio, .xml,
                                  UTType(filenameExtension: "ttml") ?? .xml, UTType(filenameExtension: "m4a") ?? .audio]

    private var tabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 22) {
                ForEach([""] + languages, id: \.self) { code in
                    let on = code == langFilter
                    Button(code.isEmpty ? "All" : Lang.name(code)) { langFilter = code }
                        .font(.body.weight(.bold))
                        .foregroundStyle(on ? Theme.lamp : Theme.haze)
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Rectangle().fill(on ? Theme.dial : .clear).frame(height: 2) }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func open(_ item: LibraryItem) {
        if let selection { selection.wrappedValue = item.id }
    }

    private func play(_ item: LibraryItem) {
        let pos = library.position(item.id)
        onPlay(item, (pos?.finished ?? true) ? 0 : nil)
    }
}

struct EpisodeRow: View {
    @Environment(Library.self) private var library
    var item: LibraryItem
    var selected: Bool
    var onOpen: () -> Void
    var onPlay: () -> Void
    var onDelete: () -> Void

    var body: some View {
        let resumable = (library.position(item.id).map { !$0.finished && $0.segIndex > 0 }) ?? false
        HStack(spacing: 4) {
            titleBlock
            Button(action: onDelete) { Image(systemName: "trash").font(.system(size: 18)) }
                .frame(width: 44, height: 44).foregroundStyle(Theme.haze.opacity(0.7)).accessibilityLabel("Delete")
            Button(action: onPlay) {
                Image(systemName: "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.onDial)
                    .frame(width: 46, height: 46).background(Theme.dial, in: Circle())
            }
            .accessibilityLabel(resumable ? "Continue" : "Play")
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { ProgressRule(value: library.progress(item)) }
        .contextMenu { Button("Delete", role: .destructive, action: onDelete) }
    }

    @ViewBuilder private var titleBlock: some View {
        let label = VStack(alignment: .leading, spacing: 3) {
            Text(item.title).font(.title3.weight(.bold)).foregroundStyle(selected ? Theme.dial : Theme.lamp)
                .multilineTextAlignment(.leading)
            HStack(spacing: 10) {
                if !item.channel.isEmpty { Text(item.channel) }
                Text(library.status(item))
            }
            .font(.subheadline).foregroundStyle(Theme.haze)
            if !item.hasWordTimes { Text("No word timing").font(.subheadline).foregroundStyle(Theme.alarm) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // iPhone は題名で文の一覧へ、iPad は右に出す
        if selectedBinding { Button(action: onOpen) { label }.buttonStyle(.plain) } else { NavigationLink(value: item) { label }.buttonStyle(.plain) }
    }

    @Environment(\.horizontalSizeClass) private var size
    private var selectedBinding: Bool { size == .regular }
}

/// 最後に聞いたエピソードの、止めた文そのもの（この画面でいちばん目立つところ）
struct HeroView: View {
    @Environment(Library.self) private var library
    var onPlay: (LibraryItem, Int?) -> Void

    var body: some View {
        if let id = library.lastPlayedId, let item = library.items.first(where: { $0.id == id }),
           let pos = library.position(id), !pos.finished, let m = library.material(item) {
            let i = library.resumeIndex(item, m)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Text(Lang.name(item.language)).foregroundStyle(Theme.dial).fontWeight(.bold)
                    if !item.channel.isEmpty { Text(item.channel).foregroundStyle(Theme.haze) }
                }
                .font(.subheadline)
                Text(item.title).font(.subheadline).foregroundStyle(Theme.haze).padding(.top, 2)
                Text(m.segments[i].original)
                    .font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.lamp)
                    .padding(.top, 16).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    Button("Continue") { onPlay(item, nil) }.buttonStyle(DialButtonStyle())
                    Spacer()
                    Text(library.status(item)).font(.subheadline).foregroundStyle(Theme.haze)
                }
                .padding(.vertical, 20)
                ProgressRule(value: library.progress(item))
            }
            .padding(.top, 8)
        }
    }
}
