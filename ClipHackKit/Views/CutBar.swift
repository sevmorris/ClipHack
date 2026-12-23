import SwiftUI

/// The position as both times a player can show, side by side: the time played
/// and the time left. Hosts give cuts in either.
struct TwoWayClock: View {
    let playback: PlaybackController

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: !playback.isPlaying)) { _ in
            let times = TwoWayTime.strings(at: playback.currentTime(), duration: playback.duration)
            HStack(spacing: 20) {
                readout("PLAYED", times.up)
                readout("LEFT", times.down)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(times.up) played, \(times.down.dropFirst()) left")
        }
        .help("The time played, and the time left. A host may give a cut in either.")
    }

    private func readout(_ label: String, _ time: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(time)
                .font(.system(size: 26, weight: .medium).monospacedDigit())
            Text(label)
                .font(AppFont.sectionLabel)
                .foregroundStyle(.secondary)
        }
        .fixedSize()
    }
}

/// Under the waveform of a processed clip: the cut marked on it, and what to
/// do with it.
struct CutBar: View {
    let file: FileItem
    let viewModel: ContentViewModel
    let playback: PlaybackController
    @State private var isEnteringTimes = false

    private var cuts: CutEditor { viewModel.cuts }
    private var duration: TimeInterval { file.outputFileInfo?.duration ?? 0 }
    private var isSaving: Bool { viewModel.savingCuts.contains(file.id) }

    var body: some View {
        let range = cuts.range(file.id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                edge("Start", key: "I", time: range?.start ?? 0) {
                    cuts.setStart(playback.currentTime(), for: file.id, duration: duration)
                }
                edge("End", key: "O", time: range?.end ?? duration) {
                    cuts.setEnd(playback.currentTime(), for: file.id, duration: duration)
                }
                Spacer(minLength: 0)
                // One time alone could be read off either clock, so the
                // reading that was assumed is shown, and one click swaps it.
                // Undo Cut needs the room on a cut clip; Times… has the choice.
                if file.outputCut == nil, let typed = cuts.typed(file.id), typed.reading.isAssumed {
                    let direction = typed.reading.direction
                    Button(direction == .down ? "Counting down" : "Counting up") {
                        cuts.set(times: typed.text, for: file.id, duration: duration, assuming: direction.opposite)
                    }
                    .buttonStyle(.link)
                    .help("\u{201C}\(typed.text)\u{201D} gives one time, which could be the time played or the time left. Click to read it the other way.")
                }
                if file.outputCut != nil {
                    Button("Undo Cut") { viewModel.startUndoingCut(file.id) }
                        .help("Put the uncut clip back, with this cut marked on it")
                }
                Button("Times…") { isEnteringTimes = true }
                    .help("Mark the cut from the times the host gave, such as 1:13 to :55")
                    .popover(isPresented: $isEnteringTimes, arrowEdge: .bottom) {
                        CutTimesForm(
                            initialText: cuts.typed(file.id)?.text ?? file.cut ?? "",
                            duration: duration
                        ) { text, direction in
                            cuts.set(times: text, for: file.id, duration: duration, assuming: direction)
                            isEnteringTimes = false
                        }
                    }
            }
            HStack(spacing: 8) {
                summary(range)
                Spacer(minLength: 0)
                if isSaving {
                    ProgressView().controlSize(.small)
                }
                Button {
                    if let range { playback.play(range) }
                } label: {
                    Label("Play Cut", systemImage: "play.fill").labelStyle(.iconOnly)
                }
                .disabled(range == nil)
                .help("Play only the part to keep")
                Button("Save as New Clip") { viewModel.startSavingNewClip(file.id) }
                    .disabled(range == nil)
                    .help("Save the marked part as a separate clip, and leave this one as it is")
                Button("Save Cut") { viewModel.startSavingCut(file.id) }
                    .buttonStyle(.borderedProminent)
                    .disabled(range == nil)
                    .help("Keep only the marked part, under the same file name. The uncut clip stays in the orig folder.")
            }
        }
        .controlSize(.regular)
        .lineLimit(1)
        .disabled(isSaving || !viewModel.canMarkCut(file))
    }

    /// Sets one edge at the playhead, and shows where it is in both times.
    private func edge(_ title: String, key: String, time: TimeInterval, set: @escaping () -> Void) -> some View {
        let times = TwoWayTime.strings(at: time, duration: duration)
        return HStack(spacing: 6) {
            Button("Set \(title)", action: set)
                .fixedSize()
                .help("Set the \(title.lowercased()) of the cut at the playhead (\(key))")
            VStack(alignment: .leading, spacing: 0) {
                Text(times.up)
                Text(times.down).foregroundStyle(.secondary)
            }
            .font(.system(size: 11).monospacedDigit())
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Cut \(title.lowercased())")
            .accessibilityValue("\(times.up) from the start, \(times.down.dropFirst()) from the end")
        }
    }

    @ViewBuilder
    private func summary(_ range: CutRange?) -> some View {
        if !viewModel.canMarkCut(file), file.outputCut != nil {
            Text("Switch to OUTPUT to cut").font(AppFont.help).foregroundStyle(.secondary)
        } else if let range {
            HStack(spacing: 8) {
                Text("Keeps \(TwoWayTime.strings(at: range.length, duration: range.length).up)")
                    .font(AppFont.help.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Button("Clear") { cuts.clear(file.id) }
                    .buttonStyle(.link)
            }
        } else {
            Text("Drag the edges, or press I and O")
                .font(AppFont.help)
                .foregroundStyle(.secondary)
                .truncationMode(.tail)
        }
    }
}

/// The host's times, typed in. In a popover, so the window's own keys (Space,
/// I, O, Delete) are not taken while typing.
struct CutTimesForm: View {
    let duration: TimeInterval
    let onSet: (String, CutTimes.Direction) -> Void
    @State private var text: String
    @State private var direction: CutTimes.Direction = .down

    init(initialText: String, duration: TimeInterval, onSet: @escaping (String, CutTimes.Direction) -> Void) {
        self.duration = duration
        self.onSet = onSet
        _text = State(initialValue: initialText)
    }

    private var reading: CutTimes.Reading? {
        CutTimes.read(text, duration: duration, assuming: direction)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("1:13 to :55", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            Picker("One time counts", selection: $direction) {
                Text("Down").tag(CutTimes.Direction.down)
                Text("Up").tag(CutTimes.Direction.up)
            }
            .pickerStyle(.segmented)
            .disabled(reading?.isAssumed != true)
            .help("With two times ClipHack can tell: the larger one first is a countdown.")
            Text(explanation)
                .font(AppFont.help.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Mark Cut", action: submit)
                    .buttonStyle(.borderedProminent)
                    .disabled(reading == nil)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private var explanation: String {
        guard let reading else {
            return text.trimmingCharacters(in: .whitespaces).isEmpty
                ? "Type the times as the host gave them: 1:13 to :55, or :30 to end."
                : "That isn't a cut of this clip, which is \(ClockTime.string(duration.rounded())) long."
        }
        let start = TwoWayTime.strings(at: reading.range.start, duration: duration).up
        let end = TwoWayTime.strings(at: reading.range.end, duration: duration).up
        return "\(reading.direction == .down ? "Counting down" : "Counting up"): keeps \(start) to \(end) from the start."
    }

    private func submit() {
        if reading != nil { onSet(text, direction) }
    }
}

/// Over the waveform: what the cut leaves out, dimmed, and an edge to drag at
/// each end of what it keeps. With no cut marked the edges wait at the ends of
/// the clip.
struct CutMarks: View {
    let cuts: CutEditor
    let id: UUID
    let duration: TimeInterval
    let window: TimeWindow
    let width: CGFloat
    let height: CGFloat

    private static let grip: CGFloat = 14
    private static let space = "cut marks"

    var body: some View {
        let range = cuts.range(id) ?? CutRange(start: 0, end: duration)
        let x0 = x(range.start)
        let x1 = x(range.end)
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            shade(from: 0, to: x0)
            shade(from: x1, to: width)
            edge(start: true, at: x0, time: range.start)
            edge(start: false, at: x1, time: range.end)
        }
        .frame(width: width, height: height)
        .coordinateSpace(.named(Self.space))
    }

    private func x(_ time: TimeInterval) -> CGFloat {
        CGFloat(window.x(at: time, width: Double(width)))
    }

    @ViewBuilder
    private func shade(from: CGFloat, to: CGFloat) -> some View {
        let left = min(max(0, from), width)
        let right = min(max(0, to), width)
        if right - left > 0.5 {
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.75))
                .frame(width: right - left, height: height)
                .offset(x: left)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func edge(start: Bool, at x: CGFloat, time: TimeInterval) -> some View {
        // Half a point of slack, since the end of the clip lands on the width
        // only as nearly as arithmetic allows.
        if x >= -0.5, x <= width + 0.5 {
            // The line is on the cut; the grip is on the side that is kept, so
            // it is whole at the ends of the clip.
            ZStack(alignment: start ? .leading : .trailing) {
                Color.clear
                Rectangle().fill(Color.brandAccent).frame(width: 2)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.brandAccent)
                    .frame(width: 8, height: 34)
            }
            .frame(width: Self.grip, height: height)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        let time = window.time(atX: Double(value.location.x), width: Double(width))
                        cuts.drag(start: start, to: time, for: id, duration: duration)
                    }
            )
            .offset(x: start ? x : x - Self.grip)
            .help(start ? "Drag to set where the clip starts" : "Drag to set where the clip ends")
            .accessibilityElement()
            .accessibilityLabel(start ? "Cut start" : "Cut end")
            .accessibilityValue(ClockTime.string(time))
            .accessibilityAdjustableAction { change in
                let step = change == .increment ? 0.1 : -0.1
                cuts.drag(start: start, to: time + step, for: id, duration: duration)
            }
        }
    }
}
