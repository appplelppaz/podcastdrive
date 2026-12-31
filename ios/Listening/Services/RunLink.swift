import Foundation
import notify
import Security

// Ghost Run と、音を鳴らすアプリ（Listening・Musicsense）をつなぐ。
// 同じファイルを3つのアプリに置いている。変えるときは3つとも同じにする（元は ghost-run/Link/RunLink.swift）。
//
// - 鳴らすアプリは、いまの字幕や楽譜を共有のキーチェーンに置き、変わったことを知らせる
//   （App Group は App ID ごとに Apple の画面での割り当てが要り、キーチェーンの共有は同じチームなら要らない）
// - 楽譜の中の位置はよく変わるので、キーチェーンに書かず、通知に付く64ビットの値で渡す
// - Ghost Run は、再生・一時停止などの合図を送る
// - 止まっているアプリは iOS に眠らされて合図が届かないので、そのときは URL で開いて起こす

@MainActor
enum RunLink {
    private static let group = "88PR8N558R.jp.localstudy.runlink"

    enum Source: String, CaseIterable, Codable {
        case listening, musicsense
        var playURL: URL { URL(string: "\(rawValue)-run://play")! }
    }

    enum Command: String, CaseIterable {
        case play, pause, next, back, again
        /// 生きていれば、いまの状態を書き直して答える
        case ping
    }

    struct State: Codable, Equatable {
        var title = ""
        var detail = ""
        var playing = false
        // 字幕
        var sentence: String?
        var translation: String?
        var stage: String?
        var note: String?
        var index: Int?
        var count: Int?
        // 楽譜
        var score: Score?
        var updated = Date()
    }

    struct Score: Codable, Equatable {
        /// 段ごとの画像の置き場所。曲や調が変わると新しくなる
        var folder: String
        var systems: Int
        var current: Int
        /// 段の中の再生位置（0〜1）
        var cursor: Double
    }

    // MARK: 置き場所

    private static func item(_ name: String) -> [CFString: Any] {
        let kind = name.contains(".image.") ? ".images" : ""
        return [kSecClass: kSecClassGenericPassword, kSecAttrAccessGroup: group, kSecAttrService: "jp.localstudy.runlink" + kind, kSecAttrAccount: name]
    }

    @discardableResult
    private static func write(_ data: Data, _ name: String) -> Bool {
        // 画面をロックして走っている間も読み書きできるように
        let new: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(item(name) as CFDictionary, new as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(item(name).merging(new) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    private static func read(_ name: String) -> Data? {
        var out: CFTypeRef?
        let query = item(name).merging([kSecReturnData: true]) { $1 }
        return SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    // MARK: 楽譜の画像

    /// 前の楽譜の画像を消して、新しい楽譜を始める
    static func clearImages(_ source: Source) {
        var all = item("\(source.rawValue).image.")
        all[kSecAttrAccount] = nil               // 楽譜を出すのは1つのアプリだけなので、まとめて消す
        SecItemDelete(all as CFDictionary)
    }

    static func setImage(_ png: Data, _ source: Source, _ folder: String, _ index: Int) {
        write(Data(folder.utf8) + [0] + png, "\(source.rawValue).image.\(index)")
    }

    /// まだ描けていないか、前の楽譜の画像なら nil
    static func image(_ source: Source, _ folder: String, _ index: Int) -> Data? {
        let head = Data(folder.utf8) + [0]
        guard let d = read("\(source.rawValue).image.\(index)"), d.starts(with: head) else { return nil }
        return Data(d.dropFirst(head.count))
    }

    // MARK: 状態

    private static var last: State?

    static func publish(_ state: State, from source: Source) {
        // 変わったのが楽譜の中の位置だけか、何も変わっていないとき（生きているかの問い合わせへの答えも兼ねる）
        if let score = state.score, var before = last, before.score != nil {
            before.score?.cursor = score.cursor
            before.updated = state.updated
            if before == state {
                last = state
                setPosition(score, source)
                return
            }
        }
        guard let data = try? JSONEncoder().encode(state), write(data, source.rawValue) else { return }
        last = state
        post("\(source.rawValue).changed")
    }

    static func state(of source: Source) -> State? {
        read(source.rawValue).flatMap { try? JSONDecoder().decode(State.self, from: $0) }
    }

    // MARK: 楽譜の中の位置

    private static var tokens: [Source: Int32] = [:]
    private static func token(_ s: Source) -> Int32? {
        if let t = tokens[s] { return t }
        var t: Int32 = 0
        guard notify_register_check(prefix + "\(s.rawValue).position", &t) == NOTIFY_STATUS_OK else { return nil }
        tokens[s] = t
        return t
    }

    private static func setPosition(_ score: Score, _ s: Source) {
        guard let t = token(s) else { return }
        let x = UInt64(min(1, max(0, score.cursor)) * 1_000_000)
        notify_set_state(t, UInt64(score.current) << 32 | x)
        post("\(s.rawValue).position")
    }

    /// 段の番号と、段の中の位置（0〜1）
    static func onPosition(of source: Source, _ act: @escaping @MainActor (Int, Double) -> Void) {
        observe("\(source.rawValue).position") {
            var v: UInt64 = 0
            guard let t = token(source), notify_get_state(t, &v) == NOTIFY_STATUS_OK else { return }
            act(Int(v >> 32), Double(v & 0xFFFF_FFFF) / 1_000_000)
        }
    }

    // MARK: 合図

    static func send(_ command: Command, to source: Source) { post("\(source.rawValue).\(command.rawValue)") }

    static func onCommand(to source: Source, _ act: @escaping @MainActor (Command) -> Void) {
        for c in Command.allCases { observe("\(source.rawValue).\(c.rawValue)") { act(c) } }
    }

    static func onChange(of source: Source, _ act: @escaping @MainActor () -> Void) {
        observe("\(source.rawValue).changed", act)
    }

    private static var handlers: [String: @MainActor () -> Void] = [:]
    private static let prefix = "jp.localstudy.runlink."

    private static func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName((prefix + name) as CFString), nil, nil, true)
    }

    private static func observe(_ name: String, _ act: @escaping @MainActor () -> Void) {
        let full = prefix + name
        let known = handlers[full] != nil
        handlers[full] = act
        guard !known else { return }
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, runLinkReceived,
                                        full as CFString, nil, .deliverImmediately)
    }

    fileprivate static func fire(_ name: String) { handlers[name]?() }
}

nonisolated private func runLinkReceived(_ center: CFNotificationCenter?, _ observer: UnsafeMutableRawPointer?,
                                         _ name: CFNotificationName?, _ object: UnsafeRawPointer?, _ info: CFDictionary?) {
    guard let name = name?.rawValue as String? else { return }
    Task { @MainActor in RunLink.fire(name) }
}
