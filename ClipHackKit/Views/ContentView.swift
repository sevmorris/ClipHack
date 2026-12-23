import AppKit
import SwiftUI

public struct ContentView: View {
    @State private var viewModel = ContentViewModel()
    @State private var fileListWidth: CGFloat = 250
    @State private var showSettings: Bool = true
    /// Plays the clip the waveform shows, and switches between its source and
    /// its output.
    @State private var playback = PlaybackController()
    /// The stretch of the selected clip the waveform shows.
    @State private var viewport = WaveformViewport()

    public init() {}

    private var selectedFile: FileItem? {
        guard viewModel.selectedFileIDs.count == 1,
              let id = viewModel.selectedFileIDs.first,
              let file = viewModel.files.first(where: { $0.id == id })
        else { return nil }
        return file
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerView
            HStack(spacing: 0) {
                fileListSection
                    .frame(width: fileListWidth)

                PaneResizeHandle(width: $fileListWidth, range: 150...500)

                waveformSection
                    .frame(minWidth: 300)

                if showSettings {
                    staticDivider
                    SettingsView(viewModel: viewModel)
                        .frame(width: 260)
                }
            }
            // The processing stages, drawn as the signal flows through them.
            ClipHackControlBar(viewModel: viewModel)
        }
        // As wide as the signal chain, so no stage is ever cut off.
        .frame(minWidth: 1000, minHeight: 640)
        // Playback follows the detail pane: the clip shown, and its source or
        // output.
        .onChange(of: selectedFile.map(PlaybackPair.make), initial: true) { _, pair in
            playback.load(pair)
        }
        // Another clip shows whole. A clip and its output share a timeline,
        // so switching between them keeps the zoom.
        .onChange(of: selectedFile?.id) { _, _ in
            viewport.reset()
        }
        // Nor does a cut clip share its source's.
        .onChange(of: selectedFile?.outputRevision) { _, _ in viewport.reset() }
        .onChange(of: selectedFile?.showingSource) { _, _ in
            if selectedFile?.outputCut != nil { viewport.reset() }
        }
        .playbackKeys(
            playback,
            toggleSource: selectedFile.flatMap { file in
                file.outputURL == nil ? nil : { viewModel.toggleSource(id: file.id) }
            },
            markCut: selectedFile.flatMap { file in
                guard viewModel.canMarkCut(file), !viewModel.savingCuts.contains(file.id),
                      let duration = file.outputFileInfo?.duration else { return nil }
                return { isStart in
                    let time = playback.currentTime()
                    if isStart {
                        viewModel.cuts.setStart(time, for: file.id, duration: duration)
                    } else {
                        viewModel.cuts.setEnd(time, for: file.id, duration: duration)
                    }
                }
            }
        )
        .focusedSceneValue(\.waveformZoom, selectedFile == nil ? nil : viewport.menuAction(playback: playback))
        .dropDestination(for: URL.self) { urls, _ in
            var handled = false
            let localURLs = urls.filter { $0.isFileURL }
            if !localURLs.isEmpty {
                viewModel.addFiles(localURLs)
                handled = true
            }
            // A web URL dragged from a browser prefills the download popover;
            // the download itself only starts from its Download button.
            if let webURL = urls.first(where: { !$0.isFileURL }) {
                handled = viewModel.acceptDroppedURL(webURL.absoluteString) || handled
            }
            return handled
        }
        .alert(viewModel.alertTitle, isPresented: alertBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage ?? "")
        }
        .navigationTitle(viewModel.sessionTitle)
        .navigationSubtitle(viewModel.sessionSubtitle)
        .onAppear { viewModel.followNewestEpisode() }
        .alert("Already Processed?", isPresented: $viewModel.showReprocessWarning) {
            Button("Add Anyway") { viewModel.confirmReprocessWarning() }
            Button("Cancel", role: .cancel) { viewModel.dismissReprocessWarning() }
        } message: {
            Text("One or more files look like ClipHack outputs (*clipped*.wav). Re-processing will create another generation.")
        }
        .alert("Rename File", isPresented: renameBinding) {
            TextField("Name", text: $viewModel.renameField)
            Button("Cancel", role: .cancel) { viewModel.cancelRename() }
            Button("Rename") { viewModel.confirmRename() }
        } message: {
            Text(viewModel.renameExplanation)
        }
        .alert("Set Cut", isPresented: cutBinding) {
            TextField("1:13 to :55", text: $viewModel.cutField)
            Button("Cancel", role: .cancel) { viewModel.cancelCut() }
            Button("Set") { viewModel.confirmCut() }
        } message: {
            Text("The part of the clip to keep, such as 1:13 to :55 or :18 to end. The file is renamed to end with it, colons written as periods (1.13 to .55), and it's written under the clip's name in the session's notes file. Leave it empty to remove the cut.")
        }
        // Episode folders are made outside ClipHack, by the week's prep, so the
        // newest is looked for again whenever ClipHack comes forward — one made
        // while it was in the background is used without a relaunch.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.followNewestEpisode()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            viewModel.cancelProcessing()
            // Terminates the yt-dlp child (cancellation handlers run
            // synchronously) so quitting mid-download leaves no orphan.
            viewModel.cancelDownload()
        }
    }

    private var headerView: some View {
        HStack {
            sessionMenu

            Divider().frame(height: 20)

            PresetPicker(viewModel: viewModel)

            Spacer()

            Button {
                viewModel.isDownloadPopoverPresented.toggle()
            } label: {
                Label("Add from URL", systemImage: "link")
            }
            .help("Download audio from a web URL")
            .keyboardShortcut("l", modifiers: .command)
            .popover(isPresented: $viewModel.isDownloadPopoverPresented, arrowEdge: .bottom) {
                DownloadPopover(viewModel: viewModel)
                    // A click outside must not discard typed input or hide a
                    // download error. The popover closes only on a successful
                    // download (finishDownload) or via its explicit Close button.
                    .interactiveDismissDisabled()
            }

            Divider().frame(height: 20)

            if viewModel.isProcessing {
                Button {
                    viewModel.cancelProcessing()
                } label: {
                    Label("Cancel", systemImage: "stop.fill")
                }
                .tint(.red)
                .keyboardShortcut(".", modifiers: .command)
            } else {
                Button {
                    viewModel.process()
                } label: {
                    Label("Process", systemImage: "play.fill")
                }
                .disabled(!viewModel.hasProcessableFiles || viewModel.isAnyFileAnalyzing)
                .help(viewModel.isAnyFileAnalyzing ? "Waiting for analysis to complete…" : "")
                .keyboardShortcut(.return, modifiers: .command)
            }

            Menu {
                Button {
                    viewModel.removeSelected()
                } label: {
                    Label("Remove Selected", systemImage: "minus.circle")
                }
                .disabled(viewModel.selectedFileIDs.isEmpty)

                Button {
                    viewModel.removeProcessed()
                } label: {
                    Label("Remove Processed", systemImage: "checkmark.circle")
                }
                .disabled(!viewModel.files.contains { $0.isProcessed })
            } label: {
                Label("Remove", systemImage: "minus.circle")
            }
            .fixedSize()
            .disabled(viewModel.selectedFileIDs.isEmpty && !viewModel.files.contains { $0.isProcessed })

            Button {
                viewModel.clearAll()
            } label: {
                Label("Clear", systemImage: "trash")
            }
            .keyboardShortcut(.delete, modifiers: [.command, .option])

            Divider().frame(height: 20)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showSettings.toggle() }
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .help(showSettings ? "Hide Settings" : "Show Settings")
        }
        .padding()
        .background(.regularMaterial)
    }

    /// Which episode the app is pointed at. There is nothing to pick: it is
    /// always the newest episode in the show folder, so the menu only names
    /// it, and offers the temporary session and the show folder.
    private var sessionMenu: some View {
        Menu {
            if let session = viewModel.currentSession {
                Label(session.title, systemImage: "checkmark")
            } else {
                Text(viewModel.sessionRoot == nil
                     ? "No show folder chosen yet"
                     : "No episodes in \(viewModel.sessionRootDisplayName)")
            }

            Divider()

            // Checked like an episode while it is open, and choosing it again
            // goes back to the episode that was open before.
            Button {
                if viewModel.isTemporarySession {
                    viewModel.closeTemporarySession()
                } else {
                    viewModel.openTemporarySession()
                }
            } label: {
                if viewModel.isTemporarySession {
                    Label(ContentViewModel.temporarySessionTitle, systemImage: "checkmark")
                } else {
                    Text(ContentViewModel.temporarySessionTitle)
                }
            }

            Button("Choose Show Folder…") { viewModel.chooseSessionRoot() }
        } label: {
            Label(viewModel.sessionTitle,
                  systemImage: viewModel.isTemporarySession ? "desktopcomputer" : "calendar")
        }
        .fixedSize()
        .help(sessionMenuHelp)
    }

    private var sessionMenuHelp: String {
        if viewModel.isTemporarySession {
            return "Temporary session — downloads and processed audio go to \(viewModel.temporarySessionFolder.path). Your episode is left as it was."
        }
        return viewModel.currentSession.map { "The newest episode in the show folder: \($0.folder.path)" }
            ?? "No session — downloads go to the default folder"
    }

    private var staticDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.15))
            .frame(width: 1)
    }

    @ViewBuilder
    private var fileListSection: some View {
        if viewModel.files.isEmpty {
            EmptyStateView()
        } else {
            FileListView(viewModel: viewModel)
        }
    }

    @ViewBuilder
    private var waveformSection: some View {
        if let file = selectedFile {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(file.displayName)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help((file.isNamedByOutput ? file.outputURL ?? file.url : file.url).path)
                    FileFormatLine(file: file)
                }

                TwoWayClock(playback: playback)

                PlaybackBar(
                    file: file,
                    playback: playback,
                    showSource: { viewModel.showSource(id: file.id) },
                    showOutput: { viewModel.showOutput(id: file.id) }
                )

                WaveformView(
                    waveformData: file.displayedWaveform,
                    failed: file.hasFailed,
                    playback: playback,
                    viewport: viewport,
                    url: file.displayedAudioURL,
                    loudness: file.displayedLoudness,
                    cuts: viewModel.canMarkCut(file) ? viewModel.cuts : nil,
                    fileID: file.id
                )
                    // The samples it read belong to the audio that was there.
                    .id(file.outputRevision)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                if file.outputURL != nil {
                    CutBar(file: file, viewModel: viewModel, playback: playback)
                }

                FileInfoStatsView(file: file)
            }
            .padding()
        } else {
            VStack {
                Image(systemName: "waveform")
                    .font(.system(size: 40))
                    .foregroundStyle(.tertiary)
                Text("Select a file to view waveform")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { viewModel.alertMessage != nil },
            set: { if !$0 { viewModel.alertMessage = nil } }
        )
    }

    private var renameBinding: Binding<Bool> {
        Binding(
            get: { viewModel.renameTargetID != nil },
            set: { if !$0 { viewModel.cancelRename() } }
        )
    }

    private var cutBinding: Binding<Bool> {
        Binding(
            get: { viewModel.cutTargetID != nil },
            set: { if !$0 { viewModel.cancelCut() } }
        )
    }
}

#Preview {
    ContentView()
}
