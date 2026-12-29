import Foundation

/// Pure Muse gadget command decoding and coordinate mapping.
/// Muse logical points use a top-left origin. Skydive input uses fractions in [0, 1).
public enum MuseCommand {
    public static let supported: Set<String> = [
        "phone.screen", "phone.tap", "phone.type", "phone.key", "phone.swipe",
        "phone.open", "phone.home", "phone.back", "device.health", "device.guide",
        "camera.capture"
    ]

    public static func number(_ value: Any?) -> Double? {
        if let n = value as? Double { return n.isFinite ? n : nil }
        if let n = value as? Int { return Double(n) }
        if let n = value as? NSNumber { return n.doubleValue.isFinite ? n.doubleValue : nil }
        if let s = value as? String, let n = Double(s), n.isFinite { return n }
        return nil
    }

    public static func int(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let n = number(value) { return Int(n) }
        return nil
    }

    public static func bool(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        if let s = value as? String {
            switch s.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        }
        return nil
    }

    public static func string(_ value: Any?) -> String? {
        guard let s = value as? String else { return nil }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public enum MuseCoordinates {
    /// Convert a Muse point into a Skydive fraction.
    /// Values in 0...1 are treated as already-normalized fractions.
    /// Larger values are treated as logical points in `width` x `height`.
    public static func fraction(x: Double, y: Double, width: Double, height: Double) -> (x: Double, y: Double)? {
        guard x.isFinite, y.isFinite, width > 0, height > 0 else { return nil }
        let fx: Double
        let fy: Double
        if (0...1).contains(x) && (0...1).contains(y) && (x > 1 || y > 1) == false && max(x, y) <= 1 {
            // A tap at exactly 1.0 is outside Skydive's [0, 1) range; clamp later.
            fx = x
            fy = y
        } else {
            fx = x / width
            fy = y / height
        }
        let cx = min(0.999, max(0, fx))
        let cy = min(0.999, max(0, fy))
        guard (0..<1).contains(cx), (0..<1).contains(cy) else { return nil }
        return (cx, cy)
    }

    public static func point(params: [String: Any], width: Double, height: Double) -> (x: Double, y: Double)? {
        guard let x = MuseCommand.number(params["x"]), let y = MuseCommand.number(params["y"]) else { return nil }
        return fraction(x: x, y: y, width: width, height: height)
    }
}

public struct MuseOCRHit: Equatable, Sendable {
    public var text: String
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double
    public init(text: String, x: Double, y: Double, w: Double, h: Double) {
        self.text = text; self.x = x; self.y = y; self.w = w; self.h = h
    }
}

public enum MuseLabelMatch {
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Exact matches win; otherwise substring matches. `index` is 0-based.
    public static func find(_ label: String, in hits: [MuseOCRHit], index: Int = 0) -> MuseOCRHit? {
        let wanted = fold(label)
        guard !wanted.isEmpty, index >= 0 else { return nil }
        let exact = hits.filter { fold($0.text) == wanted }
        let matches = exact.isEmpty ? hits.filter { fold($0.text).contains(wanted) } : exact
        guard index < matches.count else { return nil }
        return matches[index]
    }
}

public enum MuseTextRoute: Equatable, Sendable {
    case ascii
    case paste
}

public enum MuseTyping {
    /// SkyDive HID typing accepts printable US-ASCII only. Anything else uses paste.
    public static func route(for text: String) -> MuseTextRoute {
        let scalars = Array(text.utf8)
        guard !scalars.isEmpty else { return .ascii }
        return scalars.allSatisfy { (32...126).contains($0) } ? .ascii : .paste
    }

    public static func asciiChunks(_ text: String, limit: Int = 32) -> [String] {
        guard limit > 0 else { return [] }
        var chunks: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if current.utf8.count >= limit {
                chunks.append(current)
                current = ""
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}

public enum MuseSwipe {
    public static func endpoints(params: [String: Any], width: Double, height: Double) -> (fromX: Double, fromY: Double, toX: Double, toY: Double)? {
        if let direction = MuseCommand.string(params["direction"])?.lowercased() {
            switch direction {
            case "up": return (0.50, 0.72, 0.50, 0.28)
            case "down": return (0.50, 0.28, 0.50, 0.72)
            case "left": return (0.78, 0.50, 0.22, 0.50)
            case "right": return (0.22, 0.50, 0.78, 0.50)
            default: return nil
            }
        }
        guard let fromX = MuseCommand.number(params["from_x"]),
              let fromY = MuseCommand.number(params["from_y"]),
              let toX = MuseCommand.number(params["to_x"]),
              let toY = MuseCommand.number(params["to_y"]),
              let start = MuseCoordinates.fraction(x: fromX, y: fromY, width: width, height: height),
              let end = MuseCoordinates.fraction(x: toX, y: toY, width: width, height: height),
              start.x != end.x || start.y != end.y else { return nil }
        return (start.x, start.y, end.x, end.y)
    }
}
