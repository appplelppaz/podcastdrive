import Foundation

// Ghost Run と、音を鳴らすアプリ（Listening・Musicsense）をつなぐ。
// 同じファイルを3つのアプリに置いている。変えるときは3つとも同じにする（元は ghost-run/Link/RunLink.swift）。
//
// - 鳴らすアプリは、いまの字幕や楽譜を App Group に書き、変わったことを知らせる
// - Ghost Run は、再生・一時停止などの合図を送る
// - 止まっているアプリは iOS に眠らされて合図が届かないので、そのときは URL で開いて起こす

@MainActor
enum RunLink {
    static let group = "group.jp.localstudy.runlink"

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

    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    static func imageURL(_ source: Source, _ folder: String, _ index: Int) -> URL? {
        container?.appendingPathComponent("\(source.rawValue)-scores/\(folder)/\(index).png")
    }

    // MARK: 状態

    private static func stateURL(_ s: Source) -> URL? { container?.appendingPathComponent("\(s.rawValue).json") }

    static func publish(_ state: State, from source: Source) {
        guard let url = stateURL(source), let data = try? JSONEncoder().encode(state) else { return }
        // 画面をロックして走っている間も読み書きできるように
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        post("\(source.rawValue).changed")
    }

    static func state(of source: Source) -> State? {
        stateURL(source).flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(State.self, from: $0) }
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
