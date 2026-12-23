import Foundation

/// The part of a clip to keep, in seconds from its start.
nonisolated struct CutRange: Equatable, Sendable {
    var start: TimeInterval
    var end: TimeInterval

    var length: TimeInterval { end - start }

    /// The shortest cut that can be made. It also keeps the two edges from
    /// crossing while one is dragged.
    static let minimumLength: TimeInterval = 0.05
}

/// Reading a cut as a host gives it, and writing one the same way.
///
/// Hosts read their times off a player, and players show either the time played
/// or the time left, so the same words can mean two places. With two times the
/// order settles it: `1:13 to :55` counts down and `:55 to 1:13` counts up.
/// With one, such as `:30 to end`, nothing does, and the caller says which.
nonisolated enum CutTimes {
    enum Direction: Sendable {
        case down
        case up

        var opposite: Direction { self == .down ? .up : .down }
    }

    struct Reading: Equatable, Sendable {
        let range: CutRange
        let direction: Direction
        /// Only one time was given, so `direction` is an assumption.
        let isAssumed: Bool
    }

    /// How far past the clip a time may be and still mean its edge. Players
    /// round the length they show, so a clip of 95.6 s can read 1:36.
    private static let slack: TimeInterval = 1

    /// Reads `text` against a clip `duration` seconds long, or returns nil when
    /// it is not a cut of that clip. Anything up to a comma is a note, as in
    /// `part 1, 2:37 to 2:06`. Colons may be written as periods, as they are in
    /// a file name.
    static func read(_ text: String, duration: TimeInterval, assuming: Direction = .down) -> Reading? {
        guard duration > 0 else { return nil }
        var cut = text.lowercased()
        if let comma = cut.lastIndex(of: ",") { cut = String(cut[cut.index(after: comma)...]) }
        cut = " " + cut.replacingOccurrences(of: #"[–—-]"#, with: " to ", options: .regularExpression) + " "
        let sides = cut.components(separatedBy: " to ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard sides.count == 2 else { return nil }

        let fromStart = ["", "open", "start", "beginning", "top"].contains(sides[0])
        let toEnd = ["", "end", "close"].contains(sides[1])
        let first = seconds(sides[0])
        let second = seconds(sides[1])
        guard fromStart || first != nil, toEnd || second != nil, !(fromStart && toEnd) else { return nil }

        let direction: Direction
        if let first, let second {
            guard first != second else { return nil }
            direction = first > second ? .down : .up
        } else {
            direction = assuming
        }
        func position(_ time: TimeInterval) -> TimeInterval? {
            guard time <= duration + slack else { return nil }
            let clamped = min(time, duration)
            return direction == .down ? duration - clamped : clamped
        }
        guard let start = first.map(position) ?? 0, let end = second.map(position) ?? duration,
              end - start >= CutRange.minimumLength else { return nil }
        return Reading(
            range: CutRange(start: start, end: end),
            direction: direction,
            isAssumed: first == nil || second == nil
        )
    }

    /// `1:13`, `:55`, `1:02:03`, `:55.5`, a bare `55`, or the file name's
    /// `1.13` and `.55`.
    static func seconds(_ text: String) -> TimeInterval? {
        func groups(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: "^" + pattern + "$"),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
            else { return nil }
            return (1..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
        }
        guard let parts = groups(#"(?:(\d+):)?(\d*):(\d{1,2}(?:\.\d+)?)"#)
                ?? groups(#"(?:(\d+)\.)?(\d*)\.(\d{2})"#)
                ?? groups(#"()()(\d{1,4})"#),
              let secs = Double(parts[2]) else { return nil }
        return (Double(parts[0]) ?? 0) * 3600 + (Double(parts[1]) ?? 0) * 60 + secs
    }

    /// `range` as a host would give it, counting down: `1:13 to :55`, or
    /// `open to :32` and `:40 to end` at the clip's own edges.
    static func label(_ range: CutRange, duration: TimeInterval) -> String {
        func time(_ position: TimeInterval) -> String {
            let left = (duration - position).rounded()
            let clock = ClockTime.string(left)
            return left < 60 ? String(clock.dropFirst()) : clock
        }
        let start = range.start < 0.05 ? "open" : time(range.start)
        let end = range.end > duration - 0.05 ? "end" : time(range.end)
        return "\(start) to \(end)"
    }
}

/// The two times a player can show for one position. Tenths of a second, and
/// taken from one count, so the two always add up to the length.
nonisolated enum TwoWayTime {
    static func strings(at time: TimeInterval, duration: TimeInterval) -> (up: String, down: String) {
        let total = Int((max(0, duration) * 10).rounded())
        let played = min(total, max(0, Int((time * 10 + 0.0001).rounded(.down))))
        return (string(played), "−" + string(total - played))
    }

    private static func string(_ tenths: Int) -> String {
        ClockTime.string(Double(tenths / 10)) + ".\(tenths % 10)"
    }
}
