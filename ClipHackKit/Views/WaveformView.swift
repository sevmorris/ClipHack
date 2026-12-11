import SwiftUI

struct WaveformView: View {
    let waveformData: WaveformData?
    /// The file failed analysis, so no waveform is coming: show that instead
    /// of a spinner that never stops.
    var failed: Bool = false
    /// Draws the playhead and moves it on a click. nil draws neither.
    var playback: PlaybackController? = nil
    /// The stretch shown, and what zooms it. nil shows the whole file and
    /// cannot zoom.
    var viewport: WaveformViewport? = nil
    /// The file shown, read for its samples at the closest zoom.
    var url: URL? = nil

    /// Samples read from the file for the closest zoom.
    @State private var samples: WaveformSamples?
    @State private var laneWidth: CGFloat = 0

    private let dbLevels: [Double] = [0, -1, -2, -3, -4, -5, -6, -12, -18, -24, -36, -48]
    private static let fill = Gradient(colors: [.blue, .cyan])

    var body: some View {
        Group {
            if let data = waveformData {
                let stereo = data.channelCount >= 2
                let window = timeWindow(data)
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        dbScale(sectionCount: stereo ? 2 : 1).frame(width: 32)
                        lanes(data: data, stereo: stereo, window: window)
                    }
                    if let viewport, viewport.isZoomed {
                        HStack(spacing: 4) {
                            Color.clear.frame(width: 32, height: 1)
                            VStack(spacing: 2) {
                                TimeRuler(window: window).frame(height: 14)
                                WaveformOverview(peaks: data.peaks, viewport: viewport, playback: playback)
                                    .frame(height: 18)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                        }
                        .padding(.bottom, 4)
                        .padding(.trailing, 4)
                    }
                }
                .onChange(of: data.detail?.duration, initial: true) { _, duration in
                    if let duration, duration > 0 { viewport?.duration = duration }
                }
                .onChange(of: viewport?.isZoomed) { _, zoomed in
                    if zoomed != true { samples = nil }
                }
                .onChange(of: playback?.anchor) { _, anchor in
                    // A seek while paused, such as ← and →, brings the view
                    // along; while playing, the loop below does.
                    if let anchor, playback?.isPlaying == false { viewport?.follow(anchor) }
                }
                .task(id: followKey) {
                    guard let playback, let viewport, playback.isPlaying, viewport.isZoomed else { return }
                    while !Task.isCancelled {
                        viewport.follow(playback.currentTime())
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                }
                .task(id: sampleRequest(data)) {
                    guard let request = sampleRequest(data) else { return }
                    let loaded = try? await Task.detached(priority: .userInitiated) {
                        try WaveformSamples.read(url: request.url, start: request.start, count: request.count)
                    }.value
                    guard !Task.isCancelled, let loaded else { return }
                    samples = loaded
                }
            } else if failed {
                Text("No waveform")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// The lanes with the playhead and hover over them, and the pinch and
    /// scroll that zoom them.
    private func lanes(data: WaveformData, stereo: Bool, window: TimeWindow) -> some View {
        Group {
            if stereo {
                VStack(spacing: 1) {
                    channelView(data: data, channel: 0, label: "L", window: window)
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(height: 1)
                    channelView(data: data, channel: 1, label: "R", window: window)
                }
            } else {
                ZStack {
                    dbGridLines
                    WaveformLane(data: data, channel: 0, window: window, samples: samples, fill: Self.fill)
                }
            }
        }
        .overlay {
            WaveformOverlay(playback: playback, window: window)
        }
        .background {
            if let viewport, data.detail != nil {
                WaveformScrollCatcher(
                    onZoom: { factor, fraction in
                        viewport.zoom(by: factor, around: viewport.visibleStart + fraction * viewport.visibleSpan)
                        viewport.holdFollow = playback?.isPlaying == true
                    },
                    onPan: { points in
                        guard laneWidth > 0 else { return }
                        viewport.pan(by: points / laneWidth * viewport.visibleSpan)
                        viewport.holdFollow = playback?.isPlaying == true
                    },
                    onSmartZoom: { fraction in
                        if viewport.isZoomed {
                            viewport.reset()
                        } else {
                            viewport.zoom(by: 0.125, around: fraction * viewport.duration)
                            viewport.holdFollow = playback?.isPlaying == true
                        }
                    },
                    isZoomed: { viewport.isZoomed }
                )
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { laneWidth = $0 }
    }

    /// The stretch drawn: the viewport's window once zoomed, the whole file
    /// otherwise.
    private func timeWindow(_ data: WaveformData) -> TimeWindow {
        let duration = data.detail?.duration ?? playback?.duration ?? 0
        if let viewport, viewport.isZoomed, data.detail != nil {
            return TimeWindow(start: viewport.visibleStart, span: viewport.visibleSpan)
        }
        return TimeWindow(start: 0, span: duration)
    }

    private struct FollowKey: Equatable {
        let playing: Bool
        let zoomed: Bool
    }

    private var followKey: FollowKey {
        FollowKey(playing: playback?.isPlaying == true, zoomed: viewport?.isZoomed == true)
    }

    struct SampleRequest: Equatable {
        let url: URL
        let start: Int
        let count: Int
    }

    /// The samples to read when the view is closer than one bin of the
    /// detail to a point and the window it shows is not read yet: the window
    /// and a half-window either side, on a half-window grid, so a small pan
    /// reads nothing and a long one reads once per half-window.
    private func sampleRequest(_ data: WaveformData) -> SampleRequest? {
        guard let url, let detail = data.detail, let viewport, viewport.isZoomed, laneWidth > 0 else { return nil }
        let rate = detail.sampleRate
        let first = Int((viewport.visibleStart * rate).rounded(.down))
        let last = Int((viewport.visibleEnd * rate).rounded(.up))
        let frames = max(1, last - first)
        guard Double(frames) / Double(laneWidth) < Double(detail.framesPerBin) else { return nil }
        if let samples, samples.covers(url: url, start: first, end: min(last, detail.frameCount)) { return nil }
        let grid = max(1, frames / 2)
        let start = max(0, ((first - frames / 2) / grid) * grid)
        return SampleRequest(url: url, start: start, count: 2 * frames + 2 * grid)
    }

    private func channelView(data: WaveformData, channel: Int, label: String, window: TimeWindow) -> some View {
        ZStack(alignment: .topLeading) {
            dbGridLines
            WaveformLane(data: data, channel: channel, window: window, samples: samples, fill: Self.fill)
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .padding(.top, 3)
        }
    }

    // MARK: - Scale & grid

    /// The dB labels left of the lanes. In stereo the lanes are two stacked
    /// sections, so each gets its own set, measured from its own height, and
    /// R has its 0 dBFS labelled as L does.
    private func dbScale(sectionCount: Int) -> some View {
        GeometryReader { geometry in
            let h = geometry.size.height
            ZStack {
                if sectionCount == 2 {
                    // The stereo lanes: two equal sections around a 1 pt
                    // divider with 1 pt of spacing either side.
                    let gap: CGFloat = 3
                    let sectionH = (h - gap) / 2
                    labelColumn(sectionHeight: sectionH, top: 0)
                    labelColumn(sectionHeight: sectionH, top: sectionH + gap)
                } else {
                    labelColumn(sectionHeight: h, top: 0)
                }
            }
        }
    }

    private func labelColumn(sectionHeight: CGFloat, top: CGFloat) -> some View {
        ForEach(visibleLabels(midY: sectionHeight / 2), id: \.db) { item in
            Text(formatDb(item.db))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.secondary)
                .position(x: 16, y: top + item.y)

            if item.db == 0 {
                Text(formatDb(item.db))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .position(x: 16, y: top + (sectionHeight - item.y))
            }
        }
    }

    private func visibleLabels(midY: CGFloat) -> [(db: Double, y: CGFloat)] {
        let edge: CGFloat = 6
        let minGap: CGFloat = 12
        var result: [(db: Double, y: CGFloat)] = []
        for db in dbLevels {
            let amplitude = pow(10.0, db / 20.0)
            let y = max(edge, min((1 - amplitude) * midY, midY - edge))
            if let prev = result.last, y - prev.y < minGap { continue }
            result.append((db, y))
        }
        return result
    }

    private var dbGridLines: some View {
        GeometryReader { geometry in
            let midY = geometry.size.height / 2

            Path { path in
                path.move(to: CGPoint(x: 0, y: midY))
                path.addLine(to: CGPoint(x: geometry.size.width, y: midY))

                for db in dbLevels {
                    let amplitude = pow(10, db / 20)
                    let yOffset = (1 - amplitude) * midY

                    path.move(to: CGPoint(x: 0, y: yOffset))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: yOffset))

                    path.move(to: CGPoint(x: 0, y: geometry.size.height - yOffset))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height - yOffset))
                }
            }
            .stroke(Color.primary.opacity(0.15), lineWidth: 0.5)
        }
    }

    private func formatDb(_ db: Double) -> String {
        db == 0 ? "0" : String(format: "%.0f", db)
    }
}

/// One channel's waveform over a stretch of time. From the detail: each
/// pixel column's lowest and highest sample, signed, so clipping shows on the
/// rail it hit. Closer than one bin of the detail to a point, from samples
/// read from the file, and closer than two samples to a column, a line
/// through the samples themselves. Without detail (previews), the overview's
/// peaks across the whole width.
private struct WaveformLane: View {
    let data: WaveformData
    let channel: Int
    let window: TimeWindow
    let samples: WaveformSamples?
    let fill: Gradient

    var body: some View {
        if let detail = data.detail {
            Canvas { context, size in
                draw(detail: detail, in: &context, size: size)
            }
            .accessibilityHidden(true)
        } else {
            WaveformShape(peaks: channel < data.channelPeaks.count && data.channelCount >= 2 ? data.channelPeaks[channel] : data.peaks)
                .fill(LinearGradient(gradient: fill, startPoint: .leading, endPoint: .trailing))
        }
    }

    private func draw(detail: WaveformDetail, in context: inout GraphicsContext, size: CGSize) {
        let w = Double(size.width)
        let h = Double(size.height)
        guard w > 0, h > 0, window.span > 0, detail.sampleRate > 0 else { return }
        let scale = Double(context.environment.displayScale)
        let columns = max(1, Int((w * scale).rounded()))
        let f0 = window.start * detail.sampleRate
        let f1 = window.end * detail.sampleRate
        let framesPerPoint = (f1 - f0) / w
        let mid = h / 2
        let shading = GraphicsContext.Shading.linearGradient(fill, startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
        func y(_ v: Float) -> Double { mid - Double(min(max(v, -1), 1)) * mid }

        let fromSamples: WaveformSamples? = {
            guard framesPerPoint < Double(detail.framesPerBin), let samples,
                  samples.covers(url: samples.url, start: Int(f0.rounded(.down)), end: min(Int(f1.rounded(.up)), detail.frameCount)),
                  samples.channels.indices.contains(channel) else { return nil }
            return samples
        }()

        if let s = fromSamples, (f1 - f0) / Double(columns) < 2 {
            // Fewer than two samples a column: a line through the samples.
            let values = s.channels[channel]
            let i0 = max(s.startFrame, Int(f0.rounded(.down)))
            let i1 = min(s.endFrame - 1, Int(f1.rounded(.up)))
            guard i0 <= i1 else { return }
            var line = Path()
            for i in i0...i1 {
                let point = CGPoint(x: (Double(i) - f0) / (f1 - f0) * w, y: y(values[i - s.startFrame]))
                i == i0 ? line.move(to: point) : line.addLine(to: point)
            }
            context.stroke(line, with: shading, lineWidth: 1.25)
            if w / (f1 - f0) >= 6 {
                var dots = Path()
                for i in i0...i1 {
                    let x = (Double(i) - f0) / (f1 - f0) * w
                    dots.addEllipse(in: CGRect(x: x - 1.5, y: y(values[i - s.startFrame]) - 1.5, width: 3, height: 3))
                }
                context.fill(dots, with: shading)
            }
            return
        }

        let (low, high) = fromSamples?.columns(channel: channel, start: f0, end: f1, count: columns)
            ?? detail.columns(channel: channel, start: f0, end: f1, count: columns)
        // At least a hairline in each column, so silence still reads as a line.
        let minimum = 1 / scale
        var tops = [Double](repeating: 0, count: columns)
        var bottoms = [Double](repeating: 0, count: columns)
        for c in 0..<columns {
            var top = y(high[c])
            var bottom = y(low[c])
            if bottom - top < minimum {
                let centre = (top + bottom) / 2
                top = centre - minimum / 2
                bottom = centre + minimum / 2
            }
            tops[c] = top
            bottoms[c] = bottom
        }
        func x(_ c: Int) -> Double { (Double(c) + 0.5) / Double(columns) * w }
        var path = Path()
        path.move(to: CGPoint(x: 0, y: tops[0]))
        for c in 0..<columns { path.addLine(to: CGPoint(x: x(c), y: tops[c])) }
        path.addLine(to: CGPoint(x: w, y: tops[columns - 1]))
        path.addLine(to: CGPoint(x: w, y: bottoms[columns - 1]))
        for c in stride(from: columns - 1, through: 0, by: -1) { path.addLine(to: CGPoint(x: x(c), y: bottoms[c])) }
        path.addLine(to: CGPoint(x: 0, y: bottoms[0]))
        path.closeSubpath()
        context.fill(path, with: shading)
    }
}

struct WaveformShape: Shape {
    let peaks: [Float]

    func path(in rect: CGRect) -> Path {
        var path = Path()

        guard !peaks.isEmpty else { return path }

        let sampleWidth = rect.width / CGFloat(peaks.count)
        let midY = rect.midY
        path.move(to: CGPoint(x: 0, y: midY))

        for (index, peak) in peaks.enumerated() {
            let x = CGFloat(index) * sampleWidth + sampleWidth / 2
            let height = CGFloat(peak) * rect.height / 2
            path.addLine(to: CGPoint(x: x, y: midY - height))
        }

        for (index, peak) in peaks.enumerated().reversed() {
            let x = CGFloat(index) * sampleWidth + sampleWidth / 2
            let height = CGFloat(peak) * rect.height / 2
            path.addLine(to: CGPoint(x: x, y: midY + height))
        }

        path.closeSubpath()
        return path
    }
}

/// Over the waveform: while the pointer hovers, a cursor line and the time
/// under it; the playhead; and a click to move it. Its own view, so hover and
/// playhead updates don't redraw the waveform.
private struct WaveformOverlay: View {
    let playback: PlaybackController?
    let window: TimeWindow
    @State private var hoverX: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point): hoverX = point.x
                        case .ended: hoverX = nil
                        }
                    }
                    .onTapGesture(coordinateSpace: .local) { point in
                        guard let playback, w > 0 else { return }
                        playback.seek(to: window.time(atX: Double(point.x), width: Double(w)))
                    }
                    .accessibilityHidden(true)
                if let playback {
                    Playhead(playback: playback, window: window, width: w, height: h)
                }
                if let x = hoverX, w > 0, window.span > 0 {
                    let time = window.time(atX: Double(x), width: Double(w))
                    let flip = x > w / 2
                    Rectangle()
                        .fill(Color.primary.opacity(0.45))
                        .frame(width: 1, height: h)
                        .position(x: x, y: h / 2)
                        .allowsHitTesting(false)
                    Text(TimeRulerScale.label(time, secondsPerPoint: window.span / Double(w)))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.primary)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                        .frame(width: w, height: h, alignment: flip ? .topTrailing : .topLeading)
                        .offset(x: flip ? -(w - x) - 6 : x + 6, y: 14)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: w, height: h)
        }
    }
}

/// The line where playback stands, drawn while it plays or once it has moved
/// from the start. It reads the live position every frame while playing, and
/// draws nothing while the playhead is outside a zoomed window.
private struct Playhead: View {
    let playback: PlaybackController
    let window: TimeWindow
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        if playback.isPlaying || playback.anchor > 0 {
            TimelineView(.animation(paused: !playback.isPlaying)) { _ in
                let x = CGFloat(window.x(at: playback.currentTime(), width: Double(width)))
                // Out of the window when zoomed: drawn nowhere, rather than
                // pinned to an edge where it would mark the wrong time.
                Rectangle()
                    .fill(Color.primary.opacity(0.9))
                    .frame(width: 1.5, height: height)
                    .position(x: min(max(0.75, x), width - 0.75), y: height / 2)
                    .opacity(x >= -1 && x <= width + 1 ? 1 : 0)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

#Preview {
    let peaks: [Float] = [0.8, 0.5, 0.9, 0.3, 0.7, 0.6, 0.4]
    WaveformView(waveformData: WaveformData(peaks: peaks, channelPeaks: [peaks, peaks], channelCount: 2))
        .frame(height: 100)
        .padding()
}
