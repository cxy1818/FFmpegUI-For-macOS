import Foundation

public enum Timecode {
    /// Parses `ss`, `mm:ss` or `hh:mm:ss`, with an optional fractional part.
    public static func parse(_ raw: String) -> Double? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let pieces = value.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (1...3).contains(pieces.count) else { return nil }

        var seconds = 0.0
        for (index, piece) in pieces.enumerated() {
            let isLast = index == pieces.count - 1
            let number: Double?
            if isLast {
                number = Double(piece)
            } else {
                guard let integer = Int(piece) else { return nil }
                number = Double(integer)
            }
            guard let number, number.isFinite, number >= 0 else { return nil }
            if !isLast, !piece.allSatisfy(\.isNumber) { return nil }
            seconds = seconds * 60 + number
        }
        return seconds
    }

    public static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00:00.000" }
        let totalMilliseconds = Int((seconds * 1000).rounded())
        let milliseconds = totalMilliseconds % 1000
        let totalSeconds = totalMilliseconds / 1000
        let secondsPart = totalSeconds % 60
        let minutes = (totalSeconds / 60) % 60
        let hours = totalSeconds / 3600
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, secondsPart, milliseconds)
    }

    public static func compact(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds.rounded())
        let s = total % 60
        let m = (total / 60) % 60
        let h = total / 3600
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
