import Foundation
import Observation

/// The cut marked on each processed clip and not yet made.
///
/// Its own object rather than a property of `FileItem`, so dragging an edge
/// redraws the marks and the cut bar, and not the waveform under them.
@Observable
@MainActor
final class CutEditor {
    struct Typed: Equatable {
        let text: String
        let reading: CutTimes.Reading
    }

    private var ranges: [UUID: CutRange] = [:]
    private var typed: [UUID: Typed] = [:]

    // See ContentViewModel: the implicit MainActor deinit aborts on macOS 15.
    nonisolated deinit {}

    func range(_ id: UUID) -> CutRange? { ranges[id] }

    /// The times the marks were set from, until an edge is moved by hand.
    func typed(_ id: UUID) -> Typed? {
        guard let entry = typed[id], entry.reading.range == ranges[id] else { return nil }
        return entry
    }

    /// Marks `range`, held inside the clip. The whole clip is no cut at all.
    func set(_ range: CutRange, for id: UUID, duration: TimeInterval) {
        let start = max(0, range.start)
        let end = min(duration, range.end)
        // A hair under the minimum still counts: an edge dragged against the
        // other is exactly that far from it, give or take the last bit.
        guard end - start >= CutRange.minimumLength - 1e-6, start > 0 || end < duration else {
            ranges[id] = nil
            return
        }
        ranges[id] = CutRange(start: start, end: end)
    }

    /// Moves the start. Set at or past the end, it takes the rest of the clip.
    func setStart(_ time: TimeInterval, for id: UUID, duration: TimeInterval) {
        let end = ranges[id]?.end ?? duration
        let keepsEnd = end - time >= CutRange.minimumLength
        set(CutRange(start: time, end: keepsEnd ? end : duration), for: id, duration: duration)
    }

    /// Moves the end. Set at or before the start, it takes the clip up to there.
    func setEnd(_ time: TimeInterval, for id: UUID, duration: TimeInterval) {
        let start = ranges[id]?.start ?? 0
        let keepsStart = time - start >= CutRange.minimumLength
        set(CutRange(start: keepsStart ? start : 0, end: time), for: id, duration: duration)
    }

    /// Drags one edge, which stops short of the other.
    func drag(start: Bool, to time: TimeInterval, for id: UUID, duration: TimeInterval) {
        var range = ranges[id] ?? CutRange(start: 0, end: duration)
        if start {
            range.start = min(time, range.end - CutRange.minimumLength)
        } else {
            range.end = max(time, range.start + CutRange.minimumLength)
        }
        set(range, for: id, duration: duration)
    }

    /// Marks the cut a host gave. Returns false when `text` is not one.
    @discardableResult
    func set(
        times text: String, for id: UUID, duration: TimeInterval, assuming: CutTimes.Direction = .down
    ) -> Bool {
        guard let reading = CutTimes.read(text, duration: duration, assuming: assuming) else { return false }
        ranges[id] = reading.range
        typed[id] = Typed(text: text.trimmingCharacters(in: .whitespacesAndNewlines), reading: reading)
        return true
    }

    func clear(_ id: UUID) {
        ranges[id] = nil
        typed[id] = nil
    }
}
