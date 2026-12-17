import Foundation

enum RouteRate: String {
    case speed = "时速"
    case pace = "配速"

    var unit: String { self == .speed ? "km/h" : "分:秒 / km" }

    func text(_ kmh: Double) -> String {
        if self == .speed { return String(format: "%.1f", kmh) }
        guard let seconds = Int(exactly: (3600 / kmh).rounded()) else { return "—" }
        return String(format: "%ld:%02ld", seconds / 60, seconds % 60)
    }

    func parse(_ input: String) -> Double? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        switch self {
        case .speed:
            guard let kmh = Double(value.replacingOccurrences(of: ",", with: ".")),
                  (0.5...200).contains(kmh) else { return nil }
            return kmh
        case .pace:
            let parts = value.replacingOccurrences(of: "：", with: ":").split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count <= 2, let minutes = Int(parts[0]), (0...120).contains(minutes) else { return nil }
            var seconds = 0
            if parts.count == 2 {
                guard parts[1].count <= 2, let remainder = Int(parts[1]), (0...59).contains(remainder) else { return nil }
                seconds = remainder
            }
            let total = minutes * 60 + seconds
            guard (18...7200).contains(total) else { return nil }
            return 3600 / Double(total)
        }
    }

    static func adjust(_ kmh: Double, by delta: Int) -> Double? {
        let tenths = Int((kmh * 10).rounded()) + delta
        return (5...2000).contains(tenths) ? Double(tenths) / 10 : nil
    }
}
