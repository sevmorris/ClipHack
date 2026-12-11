import SwiftUI

/// The stats strip under the waveform, for the file the pane shows: the
/// output once processed, or the source while SOURCE is selected.
struct FileInfoStatsView: View {
    let file: FileItem

    var body: some View {
        statsRow(file.displayedStats)
            .padding(.top, 2)
    }

    /// The stats wrap onto a second row when the pane is too narrow for them,
    /// rather than scrolling sideways, which hid the last one off the edge
    /// with nothing to show it was there.
    private func statsRow(_ stats: AudioStats?) -> some View {
        StatsFlow(spacing: 8) {
            statBlock("RMS",   stats.map { String(format: "%.1f dBFS", $0.rms)   } ?? "---")
            statBlock("PEAK",  stats.map { String(format: "%.1f dBFS", $0.peak)  } ?? "---",
                      valueColor: stats.map { peakColor($0.peak) } ?? .primary,
                      help: "Orange: near-clip (≥ −3 dBFS)  •  Red: clipping (≥ 0 dBFS)")
            statBlock("CREST", stats.map { String(format: "%.1f dB",   $0.crest) } ?? "---")
            // The analyzer's −144 is a clip shorter than one 400 ms gating
            // block, which has no integrated loudness; the file list leaves
            // it out too.
            if let stats, stats.lufs <= -100 {
                statBlock("LUFS", "---", help: "Too short to measure: integrated loudness needs at least 400 ms of audio")
            } else {
                statBlock("LUFS",  stats.map { String(format: "%.1f",      $0.lufs)  } ?? "---")
            }
            if let nf = stats?.noiseFloor {
                statBlock("FLOOR", String(format: "%.1f dBFS", nf),
                          valueColor: noiseFloorColor(nf),
                          help: "Orange: high noise floor (> −50 dBFS)  •  Red: very high (> −40 dBFS)")
            }
        }
    }

    private func peakColor(_ peak: Double) -> Color {
        if peak >= 0   { return .meterCritical }
        if peak >= -3  { return .meterWarning }
        return .primary
    }

    private func noiseFloorColor(_ nf: Double) -> Color {
        if nf > -40 { return .meterCritical }
        if nf > -50 { return .meterWarning }
        return .primary
    }

    private func statBlock(_ label: String, _ value: String, valueColor: Color = .primary, help: String = "") -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(AppFont.sectionLabel)
                .foregroundStyle(.tertiary)
                .kerning(0.4)
            Text(value)
                .font(AppFont.statValue)
                .foregroundStyle(valueColor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .fixedSize()
        .help(help)
        .accessibilityElement(children: .combine)
    }
}

/// The file's format on one line above the waveform, after a tag that says
/// whether it is the source or the output.
struct FileFormatLine: View {
    let file: FileItem

    var body: some View {
        if let info = file.displayedFileInfo {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if file.outputURL != nil {
                    Text(file.isShowingOutput ? "OUTPUT" : "SOURCE")
                        .font(AppFont.sectionLabel)
                        .foregroundStyle(file.isShowingOutput ? Color.brandAccent : .secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background((file.isShowingOutput ? Color.brandAccent : Color.secondary).opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                Text(FileInfoText.parts(info).joined(separator: " · "))
                    .font(AppFont.value)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityLabel(FileInfoText.spokenParts(info).joined(separator: ", "))
            }
        }
    }
}

/// The wording of a file's facts.
enum FileInfoText {
    static func parts(_ info: FileInfo) -> [String] {
        var parts = [info.format, sampleRate(info.sampleRate), channels(info.channelCount)]
        if let bitDepth = info.bitDepth {
            parts.append("\(bitDepth)-bit")
        }
        parts.append(ClockTime.string(info.duration))
        if let bitRate = info.bitRate {
            parts.append(Self.bitRate(bitRate))
        }
        return parts
    }

    /// Commas rather than middle dots for VoiceOver, and the duration named,
    /// since "0:57" alone does not say what it is.
    static func spokenParts(_ info: FileInfo) -> [String] {
        var parts = parts(info)
        let durationIndex = info.bitDepth == nil ? 3 : 4
        if parts.indices.contains(durationIndex) {
            parts[durationIndex] = "duration " + parts[durationIndex]
        }
        return parts
    }

    static func sampleRate(_ hz: Double) -> String {
        if hz >= 1000 {
            let khz = hz / 1000
            return khz.truncatingRemainder(dividingBy: 1) == 0
                ? String(format: "%.0f kHz", khz)
                : String(format: "%.1f kHz", khz)
        }
        return String(format: "%.0f Hz", hz)
    }

    static func channels(_ count: Int) -> String {
        count == 2 ? "Stereo" : count == 1 ? "Mono" : "\(count) ch"
    }

    static func bitRate(_ bps: Double) -> String {
        bps >= 1_000_000
            ? String(format: "%.1f Mbps", bps / 1_000_000)
            : String(format: "%.0f kbps", bps / 1000)
    }
}

/// Lays its children out left to right, starting a new row when the next one
/// would not fit, so the stats strip wraps rather than scrolls.
struct StatsFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty, needed > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
