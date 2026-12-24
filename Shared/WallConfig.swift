import Foundation

enum WallStyle: String, Codable, CaseIterable, Identifiable {
    case month, year, today
    case week, progress, free, bigDate
    var id: String { rawValue }
    var isPro: Bool { self != .month }
}

enum WallFont: String, Codable, CaseIterable, Identifiable {
    case standard, rounded, serif, mono, hand
    var id: String { rawValue }
}

enum WallRange: String, Codable, CaseIterable, Identifiable {
    case month, twoWeeks
    var id: String { rawValue }
}

enum WallPosition: String, Codable, CaseIterable, Identifiable {
    case upper, lower
    var id: String { rawValue }
}

enum WallTint: String, Codable, CaseIterable, Identifiable {
    case ink, forest, sand, slate
    case navy, wine, olive, terracotta, sage, blush, lavender, mist, cream, mocha, charcoal
    var id: String { rawValue }

    var hex: String? {
        switch self {
        case .ink, .forest, .sand, .slate: return nil
        case .navy: return "#1D3557"
        case .wine: return "#6D2E46"
        case .olive: return "#5B6236"
        case .terracotta: return "#C8664A"
        case .sage: return "#B7C4A8"
        case .blush: return "#F2D4CC"
        case .lavender: return "#D9D2E9"
        case .mist: return "#DCE6EC"
        case .cream: return "#F6EFDF"
        case .mocha: return "#6F4E37"
        case .charcoal: return "#2B2D31"
        }
    }
}

struct WallConfig: Codable, Equatable {
    var style: WallStyle = .month
    var range: WallRange = .month
    var grayPast = true
    var position: WallPosition = .upper
    var tint: WallTint = .ink
    var showEvents = false
    var usePhoto = false
    var textScale: Double = 1.0
    var font: WallFont?
    var customHex: String?
    var avoidSubject: Bool?
    var memo: String?

    func limitedToFree() -> WallConfig {
        var config = WallConfig()
        config.showEvents = showEvents
        config.memo = memo
        return config
    }

    var needsPro: Bool { self != limitedToFree() }

    static let memoMaxLines = 4
    static let memoMaxLength = 120
    static func cleanMemo(_ raw: String) -> String? {
        let lines = raw.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .prefix(memoMaxLines)
        let text = String(lines.joined(separator: "\n").prefix(memoMaxLength))
        return text.isEmpty ? nil : text
    }
}

enum HexColor {
    static func valid(_ text: String) -> Bool {
        text.count == 7 && text.hasPrefix("#") && text.dropFirst().allSatisfy(\.isHexDigit)
    }
    static func rgb(_ text: String) -> (Double, Double, Double)? {
        guard valid(text), let v = Int(text.dropFirst(), radix: 16) else { return nil }
        return (Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255)
    }
    static func hex(r: Double, g: Double, b: Double) -> String {
        func c(_ x: Double) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }
}

enum StyleCode {
    static let prefix = "CW1:"
    static let maxLength = 400

    private struct Payload: Codable {
        var s: String; var r: String; var g: Bool; var p: String; var t: String; var x: Double
        var f: String?; var c: String?
    }

    enum Failure: Error, Equatable { case empty, prefix, tooLong, corrupt }

    static func encode(_ c: WallConfig) -> String {
        let payload = Payload(s: c.style.rawValue, r: c.range.rawValue, g: c.grayPast,
                              p: c.position.rawValue, t: c.tint.rawValue, x: c.textScale,
                              f: c.font?.rawValue, c: c.customHex)
        let data = (try? JSONEncoder().encode(payload)) ?? Data()
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return prefix + b64
    }

    static func decode(_ raw: String, into base: WallConfig) throws -> WallConfig {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.empty }
        guard text.count <= maxLength else { throw Failure.tooLong }
        guard let start = text.range(of: prefix) else { throw Failure.prefix }
        var body = String(text[start.upperBound...]).split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        body = body.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while body.count % 4 != 0 { body += "=" }
        guard let data = Data(base64Encoded: body),
              let p = try? JSONDecoder().decode(Payload.self, from: data),
              let style = WallStyle(rawValue: p.s), let range = WallRange(rawValue: p.r),
              let position = WallPosition(rawValue: p.p), let tint = WallTint(rawValue: p.t),
              (0.8...1.4).contains(p.x) else { throw Failure.corrupt }
        var c = base
        c.style = style; c.range = range; c.grayPast = p.g; c.position = position; c.tint = tint; c.textScale = p.x
        c.font = p.f.flatMap(WallFont.init(rawValue:))
        c.customHex = p.c.flatMap { HexColor.valid($0) ? $0 : nil }
        return c
    }
}
