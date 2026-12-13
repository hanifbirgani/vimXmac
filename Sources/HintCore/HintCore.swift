import CoreGraphics
import Foundation

public enum HintCode {
    // Fixed-width, deterministic, prefix-free labels; no ambiguous early selection.
    public static func make(count: Int, alphabet: String) -> [String] {
        let keys = Array(alphabet)
        guard count > 0, keys.count >= 2, Set(keys).count == keys.count else { return [] }
        var width = 1
        var capacity = keys.count
        while capacity < count {
            let (next, overflow) = capacity.multipliedReportingOverflow(by: keys.count)
            if overflow { return [] }
            capacity = next
            width += 1
        }
        return (0..<count).map { number in
            var n = number
            var code = Array(repeating: keys[0], count: width)
            for i in (0..<width).reversed() {
                code[i] = keys[n % keys.count]
                n /= keys.count
            }
            return String(code)
        }
    }
}

public enum HintMatch: Equatable {
    case pending, selected(Int), invalid
}

public struct HintInput {
    public let codes: [String]
    public private(set) var prefix = ""
    private let exact: [String: Int]
    private let prefixes: Set<String>
    public init(codes: [String]) {
        self.codes = codes
        var exact: [String: Int] = [:]
        var prefixes = Set<String>()
        for (index, code) in codes.enumerated() {
            if exact[code] == nil { exact[code] = index }
            var partial = ""
            for char in code {
                partial.append(char)
                prefixes.insert(partial)
            }
        }
        self.exact = exact
        self.prefixes = prefixes
    }
    public mutating func append(_ key: Character) -> HintMatch {
        let next = prefix + String(key)
        guard prefixes.contains(next) else { return .invalid }
        prefix = next
        if let index = exact[next] { return .selected(index) }
        return .pending
    }
    public mutating func backspace() { if !prefix.isEmpty { prefix.removeLast() } }
}

/// Tracks only intercepted physical key codes until key-up, never typed text.
public struct KeyGate {
    public enum Decision {
        case pass
        case consume
        case repeatable
    }
    private var held: [Int64: Decision] = [:]
    public init() {}
    public mutating func down(_ code: Int64, repeating: Bool, decide: () -> Decision, onRepeat: () -> Void)
        -> Bool
    {
        if repeating {
            guard let decision = held[code] else { return false }
            if decision == .repeatable { onRepeat() }
            return decision != .pass
        }
        let decision = decide()
        if decision == .pass { held.removeValue(forKey: code) } else { held[code] = decision }
        return decision != .pass
    }
    public mutating func up(_ code: Int64) -> Bool { held.removeValue(forKey: code) != nil }
    public mutating func reset() { held.removeAll() }
    public mutating func stopRepeats() {
        for key in Array(held.keys) where held[key] == .repeatable { held[key] = .consume }
    }
}

public enum Grid {
    public static func canRefine(_ rect: CGRect) -> Bool {
        rect.width >= 3 && rect.height >= 3
    }

    public static func split(_ rect: CGRect) -> [CGRect] {
        let w = rect.size.width / 3
        let h = rect.size.height / 3
        return (0..<9).map { index in
            return CGRect(
                x: rect.minX + CGFloat(index % 3) * w,
                y: rect.minY + CGFloat(index / 3) * h,
                width: w,
                height: h
            )
        }
    }
}

public enum WindowVisibility {
    public static func uncovered(_ regions: [CGRect], by window: CGRect) -> [CGRect] {
        regions.flatMap { region -> [CGRect] in
            let overlap = region.intersection(window)
            guard !overlap.isEmpty else { return [region] }
            let (left, rest) = region.divided(atDistance: overlap.minX - region.minX, from: .minXEdge)
            let (right, middle) = rest.divided(atDistance: region.maxX - overlap.maxX, from: .maxXEdge)
            let (top, below) = middle.divided(atDistance: overlap.minY - region.minY, from: .minYEdge)
            let (bottom, _) = below.divided(atDistance: region.maxY - overlap.maxY, from: .maxYEdge)
            return [left, right, top, bottom].filter { !$0.isEmpty }
        }
    }
}

public struct Config: Equatable {
    public enum WindowScope: String {
        case focused
        case systemwide
    }

    public var alphabet = "asdfghjklqwertyuiopzxcvbnm"
    public var hintShortcut = "ctrl+space"
    public var commandShortcut = "ctrl+shift+space"
    public var fontSize = 14.0
    public var background = "#FFD54A"
    public var foreground = "#161616"
    public var scrollPixels = 85
    public var maxHints = 350
    public var scanSeconds = 1.2
    public var windowScope: WindowScope = .focused
    public var includeSystem = true
    public var preferAXPress = true
    public var excludedApps: [String] = []
    public init() {}
    public enum ParseError: Error, LocalizedError {
        case badLine(Int, String)
        public var errorDescription: String? {
            switch self {
            case let .badLine(n, reason): return "Configuration line \(n): \(reason)"
            }
        }
    }
    // Deliberately small flat TOML subset: strings, booleans, numbers, arrays of strings.
    public static func parse(_ text: String) throws -> Config {
        var c = Config()
        var seen = Set<String>()
        for (i, raw) in text.components(separatedBy: .newlines).enumerated() {
            var quoted = false
            var clean = ""
            for ch in raw {
                if ch == "#" && !quoted { break }
                if ch == "\"" { quoted.toggle() }
                clean.append(ch)
            }
            let line = clean.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            func bad(_ reason: String) -> ParseError { .badLine(i + 1, reason) }
            guard !quoted, let equal = line.firstIndex(of: "=") else { throw bad("Expected key = value") }
            let k = line[..<equal].trimmingCharacters(in: .whitespaces)
            let v = line[line.index(after: equal)...].trimmingCharacters(in: .whitespaces)
            guard seen.insert(k).inserted else { throw bad("Duplicate key \(k)") }
            func string(_ s: String) throws -> String {
                guard s.count >= 2, s.first == "\"", s.last == "\"" else {
                    throw bad("Expected a quoted string")
                }
                let content = String(s.dropFirst().dropLast())
                guard !content.contains("\""), !content.contains("\\") else {
                    throw bad("Escapes are not supported")
                }
                return content
            }
            func boolean() throws -> Bool {
                guard let b = Bool(v) else { throw bad("Expected true or false") }
                return b
            }
            func integer(_ range: ClosedRange<Int>) throws -> Int {
                guard let n = Int(v), range.contains(n) else { throw bad("Expected integer in \(range)") }
                return n
            }
            func decimal(_ range: ClosedRange<Double>) throws -> Double {
                guard let n = Double(v), range.contains(n) else { throw bad("Expected number in \(range)") }
                return n
            }
            func color() throws -> String {
                let s = try string(v)
                guard s.utf8.count == 7, s.first == "#",
                    s.dropFirst().allSatisfy({ $0.isASCII && $0.isHexDigit })
                else {
                    throw bad("Expected #RRGGBB")
                }
                return s
            }
            switch k {
            case "alphabet":
                let s = try string(v)
                guard s.count >= 9, Set(s).count == s.count,
                    s.allSatisfy({ "abcdefghijklmnopqrstuvwxyz0123456789".contains($0) })
                else { throw bad("Use at least nine unique lowercase ASCII letters or digits") }
                c.alphabet = s
            case "hint_shortcut": c.hintShortcut = try string(v)
            case "command_shortcut": c.commandShortcut = try string(v)
            case "font_size": c.fontSize = try decimal(10...30)
            case "background": c.background = try color()
            case "foreground": c.foreground = try color()
            case "scroll_pixels": c.scrollPixels = try integer(10...1000)
            case "max_hints": c.maxHints = try integer(10...1000)
            case "scan_seconds": c.scanSeconds = try decimal(0.2...5)
            case "window_scope":
                guard let scope = WindowScope(rawValue: try string(v)) else {
                    throw bad("Expected \"focused\" or \"systemwide\"")
                }
                c.windowScope = scope
            case "include_system": c.includeSystem = try boolean()
            case "prefer_ax_press": c.preferAXPress = try boolean()
            case "excluded_apps":
                guard v.first == "[", v.last == "]" else { throw bad("Expected an array of quoted strings") }
                let inner = v.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                c.excludedApps =
                    inner.isEmpty
                    ? []
                    : try inner.split(separator: ",", omittingEmptySubsequences: false).map {
                        try string($0.trimmingCharacters(in: .whitespaces))
                    }
            default: throw bad("Unknown key \(k)")
            }
        }
        return c
    }
}
