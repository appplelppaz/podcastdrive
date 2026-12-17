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
    @ObservationIgnored private var failed: Set<String> = []
    var importing = false

    private let root: URL

    init() {
        root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Library", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        lastPlayedId = UserDefaults.standard.string(forKey: "lastPlayed")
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
        guard let data = try? Data(contentsOf: folder(item.id).appendingPathComponent("material.json")) else { return nil }
        return try? JSONDecoder().decode(Material.self, from: data)
    }

    func delete(_ item: LibraryItem) {
        try? FileManager.default.removeItem(at: folder(item.id))
        UserDefaults.standard.removeObject(forKey: "pos." + item.id)
        if lastPlayedId == item.id { lastPlayedId = nil }
        reload()
    }

    // MARK: 再生位置

    func position(_ id: String) -> Position? {
        guard let data = UserDefaults.standard.data(forKey: "pos." + id) else { return nil }
        return try? JSONDecoder().decode(Position.self, from: data)
    }

    func savePosition(_ id: String, _ pos: Position) {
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
        return min(p.segIndex, material.segments.count - 1)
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
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let dest = inbox.appendingPathComponent(url.lastPathComponent)
        if url.standardizedFileURL.path != dest.standardizedFileURL.path {
            try? FileManager.default.removeItem(at: dest)
            do { try FileManager.default.copyItem(at: url, to: dest) } catch {
                importMessage = "\(url.lastPathComponent): could not be read"
                return
            }
            try? FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: dest.path)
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
        defer { importing = false }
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
        for (stem, g) in groups.sorted(by: { $0.key < $1.key }) {
            if waitForPairs, (g["json"] ?? g["listening"]) == nil || g["audio"] == nil || failed.contains(stem) { continue }
            do {
                let item = try add(stem: stem, files: g)
                used += g.values
                notes.append("Added “\(item.title)”")
            } catch {
                notes.append("\(stem): \(error.localizedDescription)")
                if waitForPairs { failed.insert(stem) }   // 受け取りのフォルダの失敗は、くり返し試さない
            }
        }
        reload()
        if !(waitForPairs && notes.isEmpty) { importMessage = notes.joined(separator: "\n") }
        return used
    }

    static func kind(of name: String) -> String? {
        let n = name.lowercased()
        if n.hasSuffix(".listening.json") { return "listening" }
        if n.hasSuffix(".fix.json") { return "fix" }
        if n.hasSuffix(".json") { return "json" }
        if n.hasSuffix(".ttml") || n.hasSuffix(".xml") { return "ttml" }
        if [".mp3", ".m4a", ".aac", ".wav"].contains(where: { n.hasSuffix($0) }) { return "audio" }
        return nil
    }

    static func stem(of name: String) -> String {
        name.replacingOccurrences(of: #"(\.listening|\.fix)?\.(json|ttml|xml|mp3|m4a|aac|wav)$"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
            .precomposedStringWithCanonicalMapping
    }

    enum ImportError: LocalizedError {
        case needAudio, needJson
        var errorDescription: String? {
            switch self {
            case .needAudio: "add its audio too"
            case .needJson: "add its .json too"
            }
        }
    }

    private func read(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }

    private func add(stem: String, files: [String: URL]) throws -> LibraryItem {
        guard let audio = files["audio"] else { throw ImportError.needAudio }
        var material: Material
        if let listening = files["listening"] {
            material = try JSONDecoder().decode(Material.self, from: try read(listening))
        } else if let json = files["json"] {
            let text = String(decoding: try read(json), as: UTF8.self)
            let ttml = try files["ttml"].map { String(decoding: try read($0), as: UTF8.self) }
            let fix = try files["fix"].map { String(decoding: try read($0), as: UTF8.self) }
            material = try Scripts.shared.buildMaterial(json: text, ttml: ttml, fix: fix, name: json.lastPathComponent)
        } else {
            throw ImportError.needJson
        }
        // Studio の音声（訳・解説入り）でない音声と組にしたときは、元の音声＋端末の声で読む
        let isSpriteAudio = audio.lastPathComponent.lowercased().contains(".listening.")
        if material.isSprite && !isSpriteAudio { material.audio = nil }

        let id = material.materialId ?? UUID().uuidString
        let dir = folder(id)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let audioName = "audio." + audio.pathExtension.lowercased()
        try read(audio).write(to: dir.appendingPathComponent(audioName))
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
