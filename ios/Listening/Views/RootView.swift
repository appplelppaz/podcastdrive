import SwiftUI
import UniformTypeIdentifiers

/// iPhone: 一覧 → エピソード。iPad: 左に一覧、右にエピソード。
/// どちらも下に「いま聞いているもの」の帯があり、タップで再生画面を開く（閉じても再生は続く）
struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(\.horizontalSizeClass) private var size
    @State private var selection: LibraryItem.ID?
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
                        ContentUnavailableView("Select an episode", systemImage: "waveform")
                            .foregroundStyle(Theme.haze)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.night)
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack {
                    LibraryView(selection: nil, onPlay: play)
                        .navigationDestination(for: LibraryItem.self) { EpisodeView(item: $0, onPlay: play) }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NowPlayingBar(onOpen: { showPlayer = true }, onResume: { play($0, nil) })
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

    /// 同じエピソードを続きから: 今の位置のまま再生画面を開く。それ以外は開き直す
    private func play(_ item: LibraryItem, _ index: Int?) {
        if player.item?.id == item.id, index == nil {
            if !player.playing { player.play() }
        } else {
            player.open(item, at: index)
        }
        showPlayer = true
    }
}

/// 一覧: 言語で絞り、検索し、行の右の輪（進み具合）から再生する。左へスワイプか長押しで削除
struct LibraryView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    var selection: Binding<LibraryItem.ID?>?
    var onPlay: (LibraryItem, Int?) -> Void
    @State private var importing = false
    @State private var showSettings = false
    @State private var confirmDelete: LibraryItem?
    @State private var query = ""
    @AppStorage("langFilter") private var langFilter = ""

    private var languages: [String] {
        let present = Set(library.items.map(\.language))
        return Lang.order.filter(present.contains) + present.subtracting(Lang.order).sorted()
    }

    private var shown: [LibraryItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return library.items.filter {
            (langFilter.isEmpty || $0.language == langFilter) &&
                (q.isEmpty || $0.title.lowercased().contains(q) || $0.channel.lowercased().contains(q))
        }
    }

    var body: some View {
        List {
            if languages.count > 1 {
                Picker("Language", selection: $langFilter) {
                    Text("All").tag("")
                    ForEach(languages, id: \.self) { Text(Lang.name($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            if let progress = library.importProgress {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(progress)
                }
                .font(.subheadline).foregroundStyle(Theme.haze)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if let note = library.importMessage {
                Text(note).font(.subheadline).foregroundStyle(Theme.haze)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            ForEach(shown) { item in
                row(item)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.night)
        .navigationTitle("Listening")
        .searchable(text: $query, prompt: "Search")
        .overlay {
            if library.items.isEmpty, library.importProgress == nil {
                ContentUnavailableView {
                    Label("No episodes", systemImage: "waveform")
                } description: {
                    Text("Add both .listening files, or copy them to Listening in the Files app.")
                } actions: {
                    Button("Add") { importing = true }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { importing = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add").disabled(library.importing)
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.types, allowsMultipleSelection: true) { result in
            if case let .success(urls) = result { Task { await library.importFiles(urls) } }
        }
        .confirmationDialog("Delete “\(confirmDelete?.title ?? "")”?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let item = confirmDelete { delete(item) }
                confirmDelete = nil
            }
        }
    }

    static let types: [UTType] = [.json, .mp3, .mpeg4Audio, .wav, .audio, .xml,
                                  UTType(filenameExtension: "ttml") ?? .xml, UTType(filenameExtension: "m4a") ?? .audio]

    @ViewBuilder private func row(_ item: LibraryItem) -> some View {
        let selected = selection?.wrappedValue == item.id
        let here = player.item?.id == item.id
        let content = EpisodeRow(item: item, selected: selected, playing: here && player.playing) {
            if here, player.playing { player.pause() } else { play(item) }
        }
        Group {
            if let selection {
                Button { selection.wrappedValue = item.id } label: { content }.buttonStyle(.plain)
            } else {
                NavigationLink(value: item) { content }
            }
        }
        .listRowBackground(selected ? Theme.rule.opacity(0.7) : Theme.night)
        .listRowSeparatorTint(Theme.rule)
        .swipeActions(edge: .trailing) {
            Button { confirmDelete = item } label: { Label("Delete", systemImage: "trash") }.tint(Theme.alarm)
        }
        .contextMenu {
            Button { onPlay(item, 0) } label: { Label("Play from start", systemImage: "backward.end") }
            Button(role: .destructive) { confirmDelete = item } label: { Label("Delete", systemImage: "trash") }
        }
    }

    private func play(_ item: LibraryItem) {
        let pos = library.position(item.id)
        onPlay(item, (pos?.finished ?? true) ? 0 : nil)
    }

    private func delete(_ item: LibraryItem) {
        if player.item?.id == item.id { player.close() }
        if selection?.wrappedValue == item.id { selection?.wrappedValue = nil }
        library.delete(item)
    }
}

struct EpisodeRow: View {
    @Environment(Library.self) private var library
    var item: LibraryItem
    var selected: Bool
    var playing: Bool
    var onPlay: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.headline).foregroundStyle(selected ? Theme.dial : Theme.lamp)
                    .lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 10) {
                    if !item.channel.isEmpty { Text(item.channel).lineLimit(1) }
                    Text(library.status(item)).monospacedDigit()
                }
                .font(.subheadline).foregroundStyle(Theme.haze)
                if !item.hasWordTimes { Text("No word timing").font(.footnote).foregroundStyle(Theme.alarm) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            GaugeButton(progress: library.progress(item), playing: playing,
                        label: (library.position(item.id).map { !$0.finished && $0.segIndex > 0 } ?? false) ? "Continue" : "Play",
                        action: onPlay)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// 下の帯: いま聞いている（または止めた）文。タップで再生画面、右のボタンで再生・一時停止
struct NowPlayingBar: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    var onOpen: () -> Void
    var onResume: (LibraryItem) -> Void

    private var current: (item: LibraryItem, sentence: String, progress: Double)? {
        if let item = player.item, let m = player.material, let seg = player.segment {
            return (item, seg.original, Double(player.segIndex + 1) / Double(max(1, m.segments.count)))
        }
        guard let id = library.lastPlayedId, let item = library.items.first(where: { $0.id == id }),
              let pos = library.position(id), !pos.finished, let m = library.material(item) else { return nil }
        let i = library.resumeIndex(item, m)
        guard m.segments.indices.contains(i) else { return nil }
        return (item, m.segments[i].original, library.progress(item))
    }

    var body: some View {
        if let c = current {
            let loaded = player.item?.id == c.item.id
            HStack(spacing: 12) {
                Button { loaded ? onOpen() : onResume(c.item) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.sentence).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.lamp).lineLimit(1)
                        Text(c.item.title).font(.caption).foregroundStyle(Theme.haze).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the player")
                if loaded, player.playing {
                    Image(systemName: "waveform").font(.body).foregroundStyle(Theme.dial)
                        .symbolEffect(.variableColor.iterative, isActive: true)
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                // 帯の上でも左右のスワイプで次・前へ
                guard loaded, abs(v.translation.width) > 50, abs(v.translation.width) > abs(v.translation.height) * 1.5 else { return }
                v.translation.width < 0 ? player.forward() : player.back()
            })
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
            .frame(minHeight: 56)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .bottom) {
                ProgressRule(value: c.progress).padding(.horizontal, 16)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
            .sensoryFeedback(.impact(weight: .light), trigger: player.playing)
        }
    }
}
