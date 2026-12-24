import SwiftUI
import AppKit

struct SettingsView: View {
    @Bindable var viewModel: ContentViewModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text("OUTPUT")
                    .font(AppFont.sectionLabel)
                    .foregroundStyle(Color.brandAccent.opacity(0.8))
                    .kerning(0.4)
                    .padding(.top, 6)
                    .padding(.horizontal, 2)

                // The processing stages are in the signal chain along the
                // bottom of the window; what is left here is where the audio
                // ends up: its format, its channels and its folder. Each picker
                // sits on the panel's leading edge, with the headings: a
                // segmented control keeps its own width on macOS, and a wider
                // frame only centres it.
                row("Sample Rate") {
                    Picker("Sample Rate", selection: $viewModel.settings.sampleRate) {
                        Text("44.1 kHz").tag(ClipHackSettings.SampleRate.s44100)
                        Text("48 kHz").tag(ClipHackSettings.SampleRate.s48000)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                row("Channels", caption: "A clip's own Output Channels, from the file list's context menu, wins over this one.") {
                    Picker("Channels", selection: $viewModel.settings.stereoOutput) {
                        Text("Mono").tag(false)
                        Text("Stereo").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                row("Mono Channel") {
                    Picker("Mono Channel", selection: $viewModel.settings.channel) {
                        Text("Left").tag(ClipHackSettings.MonoChannel.left)
                        Text("Right").tag(ClipHackSettings.MonoChannel.right)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Only the control dims: the heading stays readable.
                .disabled(viewModel.settings.stereoOutput)
                .opacity(viewModel.settings.stereoOutput ? 0.4 : 1)
                .help(viewModel.settings.stereoOutput ? "Only applies in Mono output mode" : "")

                Divider().padding(.vertical, 6)

                row("Trash Originals", caption: "Move each source file to the Trash once its output is written. SOURCE still plays it from there.") {
                    Toggle("", isOn: $viewModel.trashOriginalsEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }

                Divider().padding(.vertical, 6)

                VStack(alignment: .leading, spacing: 5) {
                    Text("OUTPUT DIR")
                        .font(AppFont.sectionLabel)
                        .foregroundStyle(.tertiary)
                        .kerning(0.4)
                    // Where output goes, which in a temporary session is its
                    // own folder, and with the Clips or Voicemail preset the
                    // episode's, not the saved one.
                    let folderPreset = viewModel.folderPreset
                    if folderPreset == nil || viewModel.presetFolder != nil,
                       let path = viewModel.processingSettings.outputDirectoryPath {
                        Text(ContentViewModel.folderDisplayName(path))
                            .font(AppFont.help)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                            .help(path)
                    } else if let folderPreset {
                        Text(viewModel.currentSession == nil
                             ? "No episode is open"
                             : "No \(folderPreset.subfolder) folder in this episode")
                            .font(AppFont.help)
                            .foregroundStyle(Color.meterWarning)
                    } else {
                        Text("Same as source")
                            .font(AppFont.help)
                            .foregroundStyle(.secondary)
                    }
                    if let folderPreset {
                        Text("Set by the \(folderPreset.name) preset.")
                            .font(AppFont.help)
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 6) {
                            Button("Choose…") {
                                let panel = NSOpenPanel()
                                panel.canChooseDirectories = true
                                panel.canChooseFiles = false
                                panel.allowsMultipleSelection = false
                                // A temporary session's choice is held for it alone,
                                // never written over the episode's saved folder.
                                if viewModel.isTemporarySession {
                                    panel.directoryURL = viewModel.temporarySessionFolder
                                }
                                if panel.runModal() == .OK, let url = panel.url {
                                    if viewModel.isTemporarySession {
                                        viewModel.chooseTemporarySessionFolder(url)
                                    } else {
                                        viewModel.settings.outputDirectoryPath = url.path
                                    }
                                }
                            }
                            .controlSize(.small)
                            .help(viewModel.isTemporarySession
                                  ? "Choose where this temporary session's downloads and processed audio go. Your episode is left as it was."
                                  : "Choose where processed audio goes.")
                            if viewModel.isTemporarySession {
                                if viewModel.temporarySessionChosenFolder != nil {
                                    Button("Reset") {
                                        viewModel.resetTemporarySessionFolder()
                                    }
                                    .controlSize(.small)
                                    .help("Send this temporary session back to the Desktop.")
                                }
                            } else if viewModel.settings.outputDirectoryPath != nil {
                                Button("Reset") {
                                    viewModel.settings.outputDirectoryPath = nil
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
            .padding(12)
        }
        .background(.thinMaterial)
    }

    @ViewBuilder
    private func row<Content: View>(
        _ label: String?,
        caption: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let label {
                Text(label.uppercased())
                    .font(AppFont.sectionLabel)
                    .foregroundStyle(.tertiary)
                    .kerning(0.4)
            }
            content()
            if let caption {
                Text(caption)
                    .font(AppFont.help)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
    }

}
