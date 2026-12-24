import SwiftUI

/// The processing controls along the bottom of the window, drawn as the signal
/// flows: one card per stage, in the order the chain runs them, and an arrow
/// from each stage to the next. After WaxOn/WaxOff's bar, smaller, since
/// ClipHack's window is.
///
/// The order is a claim about the audio, so it has to match `AudioProcessor`:
/// high-pass with its phase rotation, leveling, loudness
/// normalization, the limiter, then the file it writes.
enum SignalChain {
    /// Every cell shares one grid, so the labels, the controls and the
    /// captions each sit on one line across the bar, whatever a cell holds.
    static let cellWidth: CGFloat = 116
    /// Two lines of `AppFont.sectionLabel`. A one-line label sits on the
    /// bottom line, so every label shares a baseline.
    static let labelHeight: CGFloat = 28
    /// The knob's size. A switch is centred in the same height, so switches,
    /// knob centres and arrows all meet on one line.
    static let controlHeight: CGFloat = 56
    /// Two lines of caption.
    static let footerHeight: CGFloat = 30
    static let rowGap: CGFloat = 6
    static let cardPadding: CGFloat = 8
    static let cardCornerRadius: CGFloat = 10
    static let arrowWidth: CGFloat = 24
    /// Wider than a control cell: "24-bit · 44.1 kHz" beside its name does not
    /// fit in 116.
    static let summaryCellWidth: CGFloat = 150

    static var cellHeight: CGFloat {
        labelHeight + rowGap + controlHeight + rowGap + footerHeight
    }

    static var cardHeight: CGFloat { cellHeight + 2 * cardPadding }

    /// Where the control row's centre line falls inside a card, measured from
    /// the card's top. The arrows run along it.
    static var flowLineY: CGFloat {
        cardPadding + labelHeight + rowGap + controlHeight / 2
    }

    /// A cell's ALL-CAPS label as VoiceOver should say it: "HIGH\nPASS" is
    /// "High Pass".
    static func spokenLabel(_ label: String) -> String {
        label.replacingOccurrences(of: "\n", with: " ").capitalized
    }
}

/// The bar itself: the stages and arrows, centred, on the window's material.
struct SignalChainBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Spacer(minLength: 0)
            content
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background(.regularMaterial)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.brandAccent.opacity(0.35))
                .frame(height: 1)
        }
    }
}

/// One processing stage: a card around its cells. The border takes the accent
/// colour while the stage is on and turns neutral when it is bypassed, so the
/// bar shows at a glance which stages the signal goes through.
struct SignalChainStage<Content: View>: View {
    var isActive: Bool = true
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SignalChain.cardCornerRadius)
        HStack(alignment: .top, spacing: 0) {
            content
        }
        .padding(.vertical, SignalChain.cardPadding)
        .frame(height: SignalChain.cardHeight)
        .background(shape.fill(Color.primary.opacity(0.04)))
        .overlay(
            shape.strokeBorder(
                isActive ? Color.brandAccent.opacity(0.5) : Color.primary.opacity(0.1),
                lineWidth: 1
            )
        )
        .animation(.easeInOut(duration: 0.2), value: isActive)
    }
}

/// The arrow from one stage to the next, on the line through the controls.
/// It is decoration: VoiceOver reads the stages in order without it.
struct SignalFlowArrow: View {
    var body: some View {
        // Read outside the renderer, which runs as a function value: the
        // project's default actor isolation is MainActor.
        let y = SignalChain.flowLineY
        let color = Color.brandAccent.opacity(0.7)
        Canvas { context, size in
            let inset: CGFloat = 4
            let headLength: CGFloat = 7
            let headHalfHeight: CGFloat = 4.5
            let tipX = size.width - inset

            var shaft = Path()
            shaft.move(to: CGPoint(x: inset, y: y))
            shaft.addLine(to: CGPoint(x: tipX - headLength + 1, y: y))
            context.stroke(shaft, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

            var head = Path()
            head.move(to: CGPoint(x: tipX, y: y))
            head.addLine(to: CGPoint(x: tipX - headLength, y: y - headHalfHeight))
            head.addLine(to: CGPoint(x: tipX - headLength, y: y + headHalfHeight))
            head.closeSubpath()
            context.fill(head, with: .color(color))
        }
        .frame(width: SignalChain.arrowWidth, height: SignalChain.cardHeight)
        .accessibilityHidden(true)
    }
}

/// A stage that is either on or bypassed: its label, its switch and a short
/// caption.
struct SignalChainSwitchCell: View {
    /// May hold a line break, for a two-line label.
    let label: String
    let caption: String
    let help: String
    @Binding var isOn: Bool

    var body: some View {
        VStack(spacing: SignalChain.rowGap) {
            SignalChainLabel(text: label)

            ToggleSwitch(isOn: $isOn, size: 18)
                .frame(height: SignalChain.controlHeight)
                .accessibilityRepresentation {
                    Toggle(SignalChain.spokenLabel(label), isOn: $isOn)
                }

            SignalChainCaption(text: caption)
        }
        .padding(.horizontal, 8)
        .frame(width: SignalChain.cellWidth, height: SignalChain.cellHeight)
        .help(help)
    }
}

/// A stage with a few choices: its label, a segmented control where a switch
/// would be, and a caption for the choice made.
struct SignalChainPickerCell<Value: Hashable>: View {
    let label: String
    let options: [(title: String, value: Value)]
    @Binding var selection: Value
    let caption: String
    let help: String
    var width: CGFloat = SignalChain.cellWidth

    var body: some View {
        VStack(spacing: SignalChain.rowGap) {
            SignalChainLabel(text: label)

            Picker(SignalChain.spokenLabel(label), selection: $selection) {
                ForEach(options, id: \.value) { option in
                    Text(option.title).tag(option.value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            .frame(height: SignalChain.controlHeight)

            SignalChainCaption(text: caption)
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: SignalChain.cellHeight)
        .help(help)
    }
}

/// A stage that is bypassed or runs one of a few ways: its label, one button
/// per choice stacked where a switch would be, and the chosen one's caption.
/// The leveling stage is one: off, Loud Spots or Dynamic Leveling. A card for
/// each would not fit the bar at the window's narrowest.
struct SignalChainChoiceCell<Choice: Hashable>: View {
    struct Option {
        let choice: Choice
        let title: String
        let caption: String
        let help: String
    }

    /// May hold a line break, for a two-line label.
    let label: String
    let options: [Option]
    @Binding var selection: Choice

    private var selected: Option? { options.first { $0.choice == selection } }

    var body: some View {
        VStack(spacing: SignalChain.rowGap) {
            SignalChainLabel(text: label)

            // Three of these and their gaps fill `controlHeight`.
            VStack(spacing: 2.5) {
                ForEach(options, id: \.choice) { option in
                    let isOn = option.choice == selection
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { selection = option.choice }
                    } label: {
                        Text(option.title)
                            .font(AppFont.sectionLabel)
                            .kerning(0.4)
                            .foregroundStyle(isOn ? Color.white : Color.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 17)
                            .background(
                                Capsule().fill(isOn ? AnyShapeStyle(Color.brandAccent) : AnyShapeStyle(Color.primary.opacity(0.08)))
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(option.help)
                    .accessibilityLabel(option.title.capitalized)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .frame(height: SignalChain.controlHeight)

            SignalChainCaption(text: selected?.caption ?? "")
        }
        .padding(.horizontal, 8)
        .frame(width: SignalChain.cellWidth, height: SignalChain.cellHeight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SignalChain.spokenLabel(label))
    }
}

/// A stage that reports settings kept elsewhere: one line for each item, a
/// name and its detail, and a caption that says where to change them. The
/// Output card is one: the chain ends by writing the file, and the card shows
/// how, while its controls stay in the settings panel.
struct SignalChainSummaryCell: View {
    struct Row: Equatable {
        let name: String
        let detail: String
    }

    let label: String
    let rows: [Row]
    let caption: String
    let help: String

    var body: some View {
        VStack(spacing: SignalChain.rowGap) {
            SignalChainLabel(text: label)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows, id: \.name) { row in
                    HStack(spacing: 6) {
                        Text(row.name)
                            .font(AppFont.sectionLabel)
                            .kerning(0.4)
                            .foregroundStyle(Color.brandAccent)
                            .frame(width: 30, alignment: .leading)
                        Text(row.detail)
                            .font(AppFont.help)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(height: SignalChain.controlHeight)

            SignalChainCaption(text: caption)
        }
        .padding(.horizontal, 8)
        .frame(width: SignalChain.summaryCellWidth, height: SignalChain.cellHeight)
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SignalChain.spokenLabel(label))
        .accessibilityValue(
            rows.map { "\($0.name), \($0.detail.replacingOccurrences(of: " · ", with: ", "))" }
                .joined(separator: "; ")
        )
        .accessibilityHint(caption)
    }
}

/// A stage's knob: its label, the knob, the value it is set to and an
/// optional caption.
struct SignalChainKnobCell: View {
    let label: String
    let valueLabel: String
    var caption: String = ""
    @Binding var value: Double
    let step: Double
    var enabled: Bool = true
    let help: String

    var body: some View {
        VStack(spacing: SignalChain.rowGap) {
            SignalChainLabel(text: label)

            RotaryKnobView(
                value: $value,
                size: SignalChain.controlHeight,
                step: step,
                accessibilityLabel: SignalChain.spokenLabel(label),
                accessibilityValueText: valueLabel
            )
            .disabled(!enabled)
            // Grey as well as faint, so a knob whose stage is off does not
            // read as a live control.
            .saturation(enabled ? 1 : 0)
            .opacity(enabled ? 1 : 0.35)

            VStack(spacing: 2) {
                Text(valueLabel)
                    .font(AppFont.valueMono)
                    .foregroundStyle(.secondary)
                if !caption.isEmpty {
                    Text(caption)
                        .font(AppFont.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                }
            }
            .opacity(enabled ? 1 : 0.35)
            .frame(maxWidth: .infinity)
            .frame(height: SignalChain.footerHeight, alignment: .top)
        }
        .padding(.horizontal, 8)
        .frame(width: SignalChain.cellWidth, height: SignalChain.cellHeight)
        .help(help)
    }
}

/// The caption under a switch, a picker or a summary, up to two lines.
private struct SignalChainCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(AppFont.caption)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: .infinity)
            .frame(height: SignalChain.footerHeight, alignment: .top)
    }
}

/// The ALL-CAPS label over a cell, on the bottom of its two-line slot.
private struct SignalChainLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(AppFont.sectionLabel)
            .foregroundStyle(.secondary)
            .kerning(0.4)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: .infinity)
            .frame(height: SignalChain.labelHeight, alignment: .bottom)
    }
}

/// Pill-style switch, after WaxOn/WaxOff's. The track glows in the accent
/// colour when on.
struct ToggleSwitch: View {
    @Binding var isOn: Bool
    var size: CGFloat = 22

    private var trackWidth: CGFloat { size * 1.85 }
    private var thumbSize: CGFloat { size - 4 }
    private var thumbOffset: CGFloat { (trackWidth - thumbSize) / 2 - 2 }

    var body: some View {
        ZStack {
            Capsule()
                .fill(isOn ? AnyShapeStyle(Color.brandAccent) : AnyShapeStyle(Color.primary.opacity(0.18)))
                .overlay(Capsule().stroke(Color.primary.opacity(0.18), lineWidth: 0.5))
                .shadow(color: isOn ? Color.brandAccent.opacity(0.6) : .clear, radius: isOn ? 4 : 0)

            Circle()
                .fill(Color.white)
                .frame(width: thumbSize, height: thumbSize)
                .shadow(color: .black.opacity(0.35), radius: 1, x: 0, y: 0.5)
                .offset(x: isOn ? thumbOffset : -thumbOffset)
        }
        .frame(width: trackWidth, height: size)
        .contentShape(Capsule())
        .onTapGesture {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                isOn.toggle()
            }
        }
    }
}

#Preview {
    @Previewable @State var on = true
    @Previewable @State var off = false
    @Previewable @State var amount = 0.5

    SignalChainBar {
        SignalChainStage(isActive: on) {
            SignalChainSwitchCell(label: "LOUDNESS\nNORM", caption: "Two-pass EBU R128", help: "", isOn: $on)
        }
        SignalFlowArrow()
        SignalChainStage(isActive: off) {
            SignalChainSwitchCell(label: "DYNAMIC\nLEVELING", caption: "Lifts quiet voices, tames loud ones", help: "", isOn: $off)
            SignalChainKnobCell(label: "STRENGTH", valueLabel: "Medium", value: $amount, step: 0.125, enabled: off, help: "")
        }
    }
    .frame(width: 700)
}
