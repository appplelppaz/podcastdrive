import Foundation
import JavaScriptCore

/// Web アプリと同じ変換コード（app/material.js・app/subtitle.js）を JavaScriptCore で動かす。
/// 取り込み時の教材の変換と、字幕の単語の照らし合わせが、Web アプリとまったく同じ結果になる。
/// 1つの JSContext は1つの所からだけ使う: shared は画面（main）、取り込みは Importer が自分のものを持つ。
final class Scripts: @unchecked Sendable {
    static let shared = Scripts()
    private let context: JSContext
    private(set) var lastError: String?

    init() {
        context = JSContext()!
        context.exceptionHandler = { [weak self] _, value in
            self?.lastError = value?.toString()
        }
        load("material", as: "Material")
        load("subtitle", as: "Subtitle")
    }

    /// ES モジュールを、export した名前を持つ1つのオブジェクトとして読み込む
    private func load(_ file: String, as name: String) {
        guard let url = Bundle.main.url(forResource: file, withExtension: "js"),
              var source = try? String(contentsOf: url, encoding: .utf8) else {
            lastError = "\(file).js is missing"
            return
        }
        let pattern = try! NSRegularExpression(pattern: #"export\s+(?:async\s+)?(?:function|const|let|class)\s+([A-Za-z_$][\w$]*)"#)
        let names = pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap {
            Range($0.range(at: 1), in: source).map { String(source[$0]) }
        }
        source = source.replacingOccurrences(of: #"(?m)^export\s+"#, with: "", options: .regularExpression)
        let wrapped = "var \(name) = (function () {\n\(source)\nreturn { \(names.joined(separator: ", ")) };\n})();"
        context.evaluateScript(wrapped)
    }

    private func call(_ script: String, _ args: [Any]) -> String? {
        lastError = nil
        guard let fn = context.evaluateScript(script), !fn.isUndefined else { return nil }
        let result = fn.call(withArguments: args)
        guard lastError == nil, let r = result, !r.isUndefined, !r.isNull else { return nil }
        return r.toString()
    }

    enum ScriptError: LocalizedError {
        case failed(String)
        var errorDescription: String? { if case let .failed(m) = self { return m }; return nil }
    }

    /// 以前の形（音声＋教材 JSON＋字幕 TTML）から、聞き流しの教材を作る
    func buildMaterial(json: String, ttml: String?, fix: String?, name: String) throws -> Material {
        let out = call("""
            (function (j, t, f, n) {
              var doc = Material.buildMaterial({ json: JSON.parse(j), ttml: t || undefined, fix: f ? JSON.parse(f) : undefined, name: n });
              return JSON.stringify(Material.tidySpeech(doc));
            })
            """, [json, ttml ?? "", fix ?? "", name])
        guard let text = out, let data = text.data(using: .utf8) else {
            throw ScriptError.failed(lastError ?? "Could not read \(name)")
        }
        return try JSONDecoder().decode(Material.self, from: data)
    }

    struct Unit: Decodable, Hashable {
        var text: String
        var b: Double?
        var e: Double?
    }

    private var aligned: [String: [Unit]] = [:]

    /// 原文を単語に分け、元の音声での時刻を付ける（合わない文は nil。強調しない）
    func align(_ seg: Segment, lang: String?) -> [Unit]? {
        let key = seg.id + "|" + seg.original
        if let hit = aligned[key] { return hit.isEmpty ? nil : hit }
        guard let timings = seg.wordTimings, !timings.isEmpty,
              let tdata = try? JSONEncoder().encode(timings), let tjson = String(data: tdata, encoding: .utf8) else {
            aligned[key] = []
            return nil
        }
        let out = call("""
            (function (o, t, l) { var r = Subtitle.alignSubtitle(o, JSON.parse(t), l); return r ? JSON.stringify(r.units) : null; })
            """, [seg.original, tjson, lang ?? ""])
        let units = out.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode([Unit].self, from: $0) } ?? []
        aligned[key] = units
        return units.isEmpty ? nil : units
    }
}
