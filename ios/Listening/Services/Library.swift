import Foundation
import Observation

/// 取り込んだ教材（端末の中に保存。通信なしで聞ける）と、教材ごとの再生位置
@MainActor
@Observable
final class Library {
    private(set) var items: [LibraryItem] = []
    var lastPlayedId: String? {
        didSet { UserDefaults.standard.set(lastPlayedId, forKey: "lastPlayed") }
    }
    var importMessage: String?
    /// 教材ごとの再生位置（端末に保存。変わると一覧の進み具合もすぐ変わる）
    private(set) var positions: [String: Position] = [:]
    @ObservationIgnored private var failed: Set<String> = []
    /// 開いた教材（material.json）の読み込み結果。帯や一覧が描き直すたびにファイルを読み直さないように
    @ObservationIgnored private var cache: [String: Material] = [:]
    var importing = false
    /// 取り込みの進み具合（一覧の上に出す）。取り込みは裏で進むので、その間もアプリは使える
    var importProgress: String?

    private let root: URL

    init() {
        root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Library", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        lastPlayedId = UserDefaults.standard.string(forKey: "lastPlayed")
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() where key.hasPrefix("pos.") {
            if let data = value as? Data, let p = try? JSONDecoder().decode(Position.self, from: data) {
                positions[String(key.dropFirst(4))] = p
            }
        }
        reload()
    }

    func reload() {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        items = dirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("item.json")) else { return nil }
            return try? JSONDecoder().decode(LibraryItem.self, from: data)
        }.sorted { $0.addedAt > $1.addedAt }
    }

    func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }
    func audioURL(_ item: LibraryItem) -> URL { folder(item.id).appendingPathComponent(item.audioFile) }

    func material(_ item: LibraryItem) -> Material? {
        if let hit = cache[item.id] { return hit }
        guard let data = try? Data(contentsOf: folder(item.id).appendingPathComponent("material.json")),
              let m = try? JSONDecoder().decode(Material.self, from: data) else { return nil }
        if cache.count >= 4 { cache.removeAll() }
        cache[item.id] = m
        return m
    }

    func delete(_ item: LibraryItem) {
        try? FileManager.default.removeItem(at: folder(item.id))
        cache[item.id] = nil
        positions[item.id] = nil
        UserDefaults.standard.removeObject(forKey: "pos." + item.id)
        if lastPlayedId == item.id { lastPlayedId = nil }
        reload()
    }

    // MARK: 再生位置

    func position(_ id: String) -> Position? { positions[id] }

    func savePosition(_ id: String, _ pos: Position) {
        guard positions[id] != pos else { return }
        positions[id] = pos
        if let data = try? JSONEncoder().encode(pos) { UserDefaults.standard.set(data, forKey: "pos." + id) }
    }

    func progress(_ item: LibraryItem) -> Double {
        guard let p = position(item.id) else { return 0 }
        return p.finished ? 1 : Double(p.segIndex) / Double(max(1, item.segmentCount))
    }

    func status(_ item: LibraryItem) -> String {
        guard let p = position(item.id) else { return "\(item.segmentCount) sentences" }
        return p.finished ? "Finished" : "Sentence \(p.segIndex + 1) of \(item.segmentCount)"
    }

    func resumeIndex(_ item: LibraryItem, _ material: Material) -> Int {
        guard let p = position(item.id), !p.finished else { return 0 }
        if let id = p.segId, let i = material.segments.firstIndex(where: { $0.id == id }) { return i }
        return max(0, min(p.segIndex, material.segments.count - 1))
    }

    // MARK: 取り込み

    /// 選んだファイルから教材を作る。同じ名前のファイルを1つの教材として組にする:
    ///   Studio で作ったもの  名前.listening.json ＋ 名前.listening.m4a（訳・解説の音声入り）
    ///   以前の形            名前.mp3 ＋ 名前.json（＋ 名前.ttml ＋ 名前.fix.json）
    /// 受け取りのフォルダ（Mac の Finder の「ファイル」や、iPhone の「ファイル」アプリの「この iPhone 内 › Listening」）。
    /// ここに置いた教材は自動で取り込み、取り込んだファイルはフォルダから消す（中身はライブラリに入っている）。
    /// JSON と音声がそろっていない組は、残りが届くまで待つ。
    var inbox: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    func importInbox() async {
        guard !importing else { return }
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        let files = (try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        // コピーの途中のファイルは取り込まない（3秒以上変わっていないものだけ）
        let ready = files.filter { u in
            guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, Self.kind(of: u.lastPathComponent) != nil else { return false }
            return Date().timeIntervalSince(v.contentModificationDate ?? .distantPast) > 3
        }
        guard !ready.isEmpty else { return }
        let used = await importFiles(ready, waitForPairs: true)
        for u in used { try? fm.removeItem(at: u) }
    }

    /// 1つだけ開いたファイル（「ファイル」アプリや共有から）は受け取りのフォルダに置き、組がそろったら取り込む
    func receive(_ url: URL) async {
        // 教材のファイル（拡張子で見分ける）だけを受け取る。「..」のような名前で受け取りのフォルダの外を消さないように
        guard Self.kind(of: url.lastPathComponent) != nil else {
            importMessage = "\(url.lastPathComponent): skipped"
            return
        }
        let dest = inbox.appendingPathComponent(url.lastPathComponent)
        if url.standardizedFileURL.path != dest.standardizedFileURL.path {
            // 大きな音声のコピーは裏で（画面を止めない）
            importProgress = "Copying…"
            let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
                let fm = FileManager.default
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try? fm.removeItem(at: dest)
                do { try fm.copyItem(at: url, to: dest) } catch { return false }
                try? fm.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: dest.path)
                return true
            }.value
            importProgress = nil
            guard ok else {
                importMessage = "\(url.lastPathComponent): could not be read"
                return
            }
        }
        await importInbox()
        if FileManager.default.fileExists(atPath: dest.path) {
            importMessage = "Waiting for the other file of “\(Self.stem(of: url.lastPathComponent))”"
        }
    }

    /// 取り込んだ教材のもとになったファイルを返す
    @discardableResult
    func importFiles(_ urls: [URL], waitForPairs: Bool = false) async -> [URL] {
        importing = true
        defer {
            importing = false
            importProgress = nil
        }
        var groups: [String: [String: URL]] = [:]
        var notes: [String] = []
        for url in urls {
            let name = url.lastPathComponent
            guard let kind = Self.kind(of: name) else {
                notes.append("\(name): skipped")
                continue
            }
            groups[Self.stem(of: name), default: [:]][kind] = url
        }
        // 名前が違っていても、JSON と音声が1つずつだけなら組にする
        let jsons = groups.filter { $0.value["json"] != nil }, audios = groups.filter { $0.value["audio"] != nil }
        // 受け取りのフォルダでは名前が同じものだけ組にする（コピーの途中の別の回と組にしないように）
        if !waitForPairs, jsons.count == 1, audios.count == 1, let j = jsons.first, j.value["audio"] == nil, let a = audios.first {
            groups[j.key]?["audio"] = a.value["audio"]
            if groups[j.key]?["ttml"] == nil { groups[j.key]?["ttml"] = a.value["ttml"] }
            groups[a.key] = nil
        }
        var used: [URL] = []
        var added = false
        let todo = groups.sorted(by: { $0.key < $1.key }).filter { stem, g in
            !(waitForPairs && ((g["json"] ?? g["listening"]) == nil || g["audio"] == nil || failed.contains(stem)))
        }
        for (n, (stem, g)) in todo.enumerated() {
            importProgress = todo.count > 1 ? "Adding \(n + 1) of \(todo.count)…" : "Adding…"
            do {
                // 変換（JavaScriptCore）とファイルの書き出しは裏の Importer で行う。その間も画面はそのまま動く
                let item = try await Importer.shared.add(stem: stem, files: g, root: root)
                cache[item.id] = nil
                used += g.values
                added = true
                reload()
                notes.append("Added “\(item.title)”")
            } catch {
                notes.append("\(stem): \(error.localizedDescription)")
                if waitForPairs { failed.insert(stem) }   // 受け取りのフォルダの失敗は、くり返し試さない
            }
        }
        // 受け取りのフォルダは数秒ごとに見るので、何も取り込まなかったときは一覧を読み直さない
        if added || !waitForPairs { reload() }
        if !(waitForPairs && notes.isEmpty) { importMessage = notes.joined(separator: "\n") }
        return used
    }

    nonisolated static func kind(of name: String) -> String? {
        let n = name.lowercased()
        if n.hasSuffix(".listening.json") { return "listening" }
        if n.hasSuffix(".fix.json") { return "fix" }
        if n.hasSuffix(".json") { return "json" }
        if n.hasSuffix(".ttml") || n.hasSuffix(".xml") { return "ttml" }
        if [".mp3", ".m4a", ".aac", ".wav"].contains(where: { n.hasSuffix($0) }) { return "audio" }
        return nil
    }

    nonisolated static func stem(of name: String) -> String {
        name.replacingOccurrences(of: #"(\.listening|\.fix)?\.(json|ttml|xml|mp3|m4a|aac|wav)$"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
            .precomposedStringWithCanonicalMapping
    }

    enum ImportError: LocalizedError {
        case needAudio, needJson, empty
        var errorDescription: String? {
            switch self {
            case .needAudio: "add its audio too"
            case .needJson: "add its .json too"
            case .empty: "no sentences"
            }
        }
    }

    /// 教材のフォルダ名。教材のファイルに書かれた ID は信用せず、英数字と - _ だけにする（「../」でライブラリの外を消さないように）
    nonisolated static func safeID(_ raw: String?) -> String {
        let ok = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let cleaned = String((raw ?? "").map { ok.contains($0) ? $0 : "-" }.prefix(100))
        return cleaned.contains(where: { $0 != "-" }) ? cleaned : UUID().uuidString
    }

    nonisolated static func copy(_ url: URL, to dest: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try FileManager.default.copyItem(at: url, to: dest)
    }

    nonisolated static func read(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }
}

/// 取り込みの重い仕事（ファイルの読み込み・教材の変換・音声のコピー・書き出し）を、画面とは別の所で1件ずつ行う
actor Importer {
    static let shared = Importer()
    /// 画面の字幕に使うものとは別の JavaScriptCore（同じものを2つの所から同時に使わないように）
    private let scripts = Scripts()

    func add(stem: String, files: [String: URL], root: URL) throws -> LibraryItem {
        guard let audio = files["audio"] else { throw Library.ImportError.needAudio }
        var material: Material
        if let listening = files["listening"] {
            material = try JSONDecoder().decode(Material.self, from: try Library.read(listening))
        } else if let json = files["json"] {
            let text = String(decoding: try Library.read(json), as: UTF8.self)
            let ttml = try files["ttml"].map { String(decoding: try Library.read($0), as: UTF8.self) }
            let fix = try files["fix"].map { String(decoding: try Library.read($0), as: UTF8.self) }
            material = try scripts.buildMaterial(json: text, ttml: ttml, fix: fix, name: json.lastPathComponent)
        } else {
            throw Library.ImportError.needJson
        }
        guard !material.segments.isEmpty else { throw Library.ImportError.empty }
        // Studio の音声（訳・解説入り）でない音声と組にしたときは、元の音声＋端末の声で読む
        let isSpriteAudio = audio.lastPathComponent.lowercased().contains(".listening.")
        if material.isSprite && !isSpriteAudio { material.audio = nil }

        let id = Library.safeID(material.materialId)
        let dir = root.appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let audioName = "audio." + audio.pathExtension.lowercased()
        // 音声は大きい（数十〜数百 MB）ので、メモリに読み込まずにそのままコピーする
        try Library.copy(audio, to: dir.appendingPathComponent(audioName))
        try JSONEncoder().encode(material).write(to: dir.appendingPathComponent("material.json"))
        let item = LibraryItem(
            id: id, title: material.episode ?? material.title ?? stem, channel: material.channel ?? "",
            language: Lang.base(material.sourceLanguage), mode: material.isSprite ? "sprite" : "direct",
            audioFile: audioName, segmentCount: material.segments.count, addedAt: Date(),
            hasWordTimes: material.segments.contains { !($0.wordTimings ?? []).isEmpty })
        try JSONEncoder().encode(item).write(to: dir.appendingPathComponent("item.json"))
        return item
    }
}
