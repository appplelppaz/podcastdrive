import Foundation

/// 聞き流しの教材（Studio の .listening.json と同じ形。以前の mp3・json・ttml は取り込むときにこの形に変換する）
struct Material: Codable {
    var materialId: String?
    var title: String?
    var channel: String?
    var episode: String?
    var sourceLanguage: String?
    var targetLanguage: String?
    var segments: [Segment]
    var audio: AudioInfo?

    var isSprite: Bool { audio?.mode == "sprite" && audio?.clips != nil }
}

struct AudioInfo: Codable {
    var mode: String?
    var clips: [String: ClipRange]?
    var sprite: SpriteFile?
}

struct SpriteFile: Codable {
    var file: String?
}

struct ClipRange: Codable, Hashable {
    var start: Double
    var end: Double
}

struct Clip: Codable, Hashable {
    var begin: Double
    var end: Double
}

struct Segment: Codable, Identifiable, Hashable {
    var id: String
    var begin: Double
    var end: Double
    var clip: Clip
    var original: String
    var translation: String?
    var wordTimings: [WordTiming]?
    var parts: [Part]

    var speechParts: [Part] { parts.filter { $0.type == "speech" } }
    func parts(in group: String) -> [Part] { speechParts.filter { $0.group == group } }
}

struct Part: Codable, Hashable {
    var type: String
    var group: String?
    var lang: String?
    var text: String?
    var clip: String?
    var role: String?
}

/// [開始秒, 終了秒, "語"]
struct WordTiming: Codable, Hashable {
    var begin: Double
    var end: Double
    var text: String

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        begin = try c.decode(Double.self)
        end = try c.decode(Double.self)
        text = (try? c.decode(String.self)) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(begin)
        try c.encode(end)
        try c.encode(text)
    }
}

/// ライブラリの1件（教材のフォルダの item.json）
struct LibraryItem: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var channel: String
    var language: String
    var mode: String          // "sprite": 訳・解説の音声入り（Studio）/ "direct": 元の音声＋端末の声
    var audioFile: String
    var segmentCount: Int
    var addedAt: Date
    var hasWordTimes: Bool
}

/// 教材ごとの再生位置
struct Position: Codable, Hashable {
    var segIndex: Int
    var segId: String?
    var finished: Bool
}

enum Lang {
    static func base(_ lang: String?) -> String {
        String((lang ?? "").lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "")
    }

    static let names = ["zh": "Chinese", "en": "English", "es": "Spanish", "fr": "French"]
    static let order = ["zh", "en", "es", "fr"]

    static func name(_ code: String) -> String { names[code] ?? (code.isEmpty ? "Other" : code.uppercased()) }

    static let locales = ["ja": "ja-JP", "en": "en-US", "es": "es-ES", "fr": "fr-FR", "zh": "zh-CN", "de": "de-DE",
                          "it": "it-IT", "ko": "ko-KR", "pt": "pt-BR"]
}
