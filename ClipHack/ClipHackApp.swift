import ClipHackKit
import SwiftUI

@main
struct ClipHackApp: App {
    @Environment(\.openWindow) private var openWindow
    /// Published by the window on screen while it shows a clip.
    @FocusedValue(\.waveformZoom) private var waveformZoom

    /// True when the process is hosting an XCTest run. The unit tests use this
    /// app as their XCTest host; firing the launch-time network update check in
    /// that process makes `xcodebuild test` hang launching the host before any
    /// test runs (observed on CI and locally).
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    init() {
        if !Self.isRunningTests {
            Task { await checkForUpdates(silent: true) }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands {
            // The waveform panel's display and zoom, at the top of the View
            // menu. Waveform and Spectrogram take ⌘1 and ⌘2, as Finder's
            // View menu numbers its ways of showing a folder.
            CommandGroup(before: .toolbar) {
                WaveformDisplayMenu()
                Divider()
                Button("Zoom In") { waveformZoom?.zoomIn() }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(waveformZoom?.canZoomIn != true)
                Button("Zoom Out") { waveformZoom?.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(waveformZoom?.canZoomOut != true)
                Button("Show Whole File") { waveformZoom?.fit() }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(waveformZoom?.canZoomOut != true)
                Divider()
            }

            CommandGroup(replacing: .help) {
                Button("ClipHack Help") {
                    openWindow(id: "help")
                }
                .keyboardShortcut("?", modifiers: .command)

                Divider()

                Button("Check for Updates…") {
                    Task { await checkForUpdates(silent: false) }
                }
            }
        }

        Window("ClipHack Help", id: "help") {
            HelpView()
        }
        .windowResizability(.contentSize)
    }
}
