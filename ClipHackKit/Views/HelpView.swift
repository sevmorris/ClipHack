import SwiftUI

public struct HelpView: View {
    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                section("Overview") {
                    text("""
                    ClipHack prepares audio clips for use in a mix — \
                    normalizing loudness, and brick-wall limiting peaks. It's designed for \
                    broadcast clips (news, promos) that need to sit at a consistent level \
                    before dropping into a podcast or show.
                    """)
                    text("The full manual covers downloading, sessions and the notes file in more detail:")
                    Link("sevmorris.github.io/ClipHack/manual",
                         destination: URL(string: "https://sevmorris.github.io/ClipHack/manual/")!)
                }
                section("Presets") {
                    text("Presets save and recall all processing settings at once; the two built-in ones also set where processed files go:")
                    VStack(alignment: .leading, spacing: 8) {
                        definition("Clips", "Clips for the show: mono at 44.1 kHz, loudness normalized to -24 LUFS. While this preset is selected, processed files go to the episode's clips folder.")
                        definition("Voicemail", "The same settings as Clips. Drop voicemails onto the window and process them. While this preset is selected, processed files go to the episode's vm folder. Choose Clips or another preset before you process clips; quitting clears the selection.")
                    }
                    text("To save your own preset, open the preset menu and choose **Save Current Settings…**. To delete a custom preset, choose **Delete Preset** from the same menu. Built-in presets cannot be deleted.")
                }
                section("Getting Started") {
                    steps([
                        "Set the processing in the signal chain along the bottom of the window, and the sample rate and channels in the panel on the right.",
                        "Drag and drop audio or video files onto the window — or drop a folder, and ClipHack adds every audio file inside it.",
                        "Click Process.",
                        "Output files are saved in the newest episode's clips folder (see Sessions), or beside the originals when no show folder is set."
                    ])
                }
                section("Playback and Zoom") {
                    text("Select a file to play it. The time played and the time left are above the waveform, with the play button, and a line on the waveform shows the position.")
                    text("The colour of the waveform shows how loud each part is against the whole file: blue for the quietest parts, through violet and magenta, to red in light mode, or orange and yellow in dark mode, for the loudest. The legend in the corner shows the scale. Put the pointer on the waveform to see the time and the loudness there. A clip shorter than 3 seconds has no loudness colours.")
                    definition("Space", "Starts or stops playback.")
                    definition("Click the waveform", "Moves playback to that point.")
                    definition("▼", "Marks the loudest 3 seconds of the file. Click it to play from there.")
                    definition("← and →", "Moves playback back or forward 5 seconds.")
                    definition("S", "After processing, changes between the source and the output. Playback continues at the same point, and the waveform, the stats and the format line follow. You can also click SOURCE or OUTPUT.")
                    definition("Pinch, or ⌘ and scroll", "Zooms the waveform in or out at the pointer. At the closest zoom you can see each sample. A two-finger double tap zooms in, or shows the whole file again.")
                    definition("⌘=, ⌘− and ⌘0", "Zoom In, Zoom Out and Show Whole File, in the View menu. They zoom at the playhead when it is in view.")
                    definition("Swipe, or the scroll wheel", "When zoomed, moves along the file. A time ruler and a small view of the whole file show under a zoomed waveform: drag the box in the small view, or click elsewhere in it, to move.")
                    definition("⌘1 and ⌘2", "Waveform and Spectrogram, in the View menu. The spectrogram shows the frequencies in the file over time, with a lane for each channel. Low frequencies are at the bottom. Bright colours are loud and dark colours are quiet. Put the pointer on it to see the time, the frequency and the level. ClipHack keeps your choice.")
                    text("Match Loudness, on by default, plays the louder of the source and the output at the level of the quieter one, so switching lets you hear what the processing did rather than a change in level. It never makes either one louder, and its caption says which side it turned down and by how much. When the output is one channel of the source, SOURCE plays only that channel, in both speakers, and the row says which.")
                    text("Once Trash Originals has moved a source to the Trash, SOURCE plays it from there. Empty the Trash and only the output is left to play.")
                }
                section("Cutting a Clip") {
                    text("Once a clip is processed, blue edges on its waveform mark the part to keep. A cut that is already in the clip's name is marked for you.")
                    definition("Marking", "Drag the edges, or press I to set the start at the playhead and O to set the end. Times… takes the cut as the host gave it, such as 1:13 to :55.")
                    definition("Counting up or down", "With two times, the larger one first is a countdown. One time, such as :30 to end, is read as a countdown; click Counting down to read it the other way.")
                    definition("Save Cut", "Keeps only the marked part, under the same file name. The audio is not processed again, and the uncut clip stays in the orig folder.")
                    definition("Save as New Clip", "Writes the marked part to a separate file and leaves this clip alone. Use it to take two parts from one clip.")
                    definition("Undo Cut", "Puts the uncut clip back with the cut still marked, while the clip is in the list.")
                }
                section("Download from URL") {
                    text("Click the link button in the toolbar (⌘L), or drop a web link onto the window, to download a clip's audio into the file list. Video sources are saved as audio only (native codec, no re-encode) into the newest episode's clips folder (see Sessions), or ~/Music/ClipHack when no show folder is set.")
                    text("Downloads land straight in the session's folder — no folder per clip. If a clip of that name is already there, ClipHack stops and names it rather than overwriting or quietly reusing it; give this one a custom name and download it again.")
                    definition("Custom file name", "Optional. Names the download before it lands; stem only, the extension always matches the source audio. Leave blank to keep the source title.")
                    definition("The cut", "Optional. The part of the clip you want — 1:13 to :55, or :18 to end. It goes on the end of the file's name, with each colon written as a period because a file name can't hold one, and stays there when the clip is processed, so it is in front of you while you make the cut: Trump drill 1.13 to .55.m4a becomes Trump drill 1.13 to .55-44knorm-clipped-1dB.wav. The show's clip skill leaves it out of the name it files the clip under. It is also written under the clip's file name in the session's notes file, marked CUT, as you typed it.")
                    definition("Notes file", "ClipHack's own record of an episode's clips — HT_0379 2026-08-24/clips/HT_0379 2026-08-24.txt: each download's file name, cut and link, and the cut of any clip added from disk. It is how a link pasted again is recognised, and how a clip added back gets its cut. There is no need to open it. Nothing is ever appended: re-downloading a clip replaces its block. A temporary session keeps none.")
                    definition("Destination", "Where downloads land: the newest episode's clips folder, or ~/Music/ClipHack when no show folder is set. In a temporary session it is the Desktop, or the folder chosen under Output Directory. There is nothing to choose here; see Sessions.")
                    definition("Already downloaded", "ClipHack checks a link against the session's notes file. If the clip's file is still in the folder under the name it was downloaded with, it is added to the list instead of fetched a second time. If it has moved on since — processed, with its original in the Trash, or renamed and filed by the clip skill — ClipHack says so and asks; choose Download Again to fetch it anyway.")
                    text("Any row in the list — dropped or downloaded — can be renamed with right-click → Rename…, or by selecting it and pressing Return. The file is renamed on disk; the extension is kept. Once a clip is processed, its processed file is the one renamed. Delete removes the selected rows from the list (the files stay on disk), and rows can be dragged into a different order.")
                }
                section("Sessions") {
                    text("One episode is one folder, and the folder's name is the session title — HT_0380 2026-08-24. ClipHack makes none of these folders: the week's prep makes each episode and its clips folder. ClipHack always works in the newest — the episode with the highest number in your show folder — and the current one is the window title.")
                    definition("Following the newest episode", "At launch, whenever you come back to ClipHack, and before each download, it looks for the newest episode and points the download folder and the output folder at its clips folder — so an episode's source audio, its notes file and its finished WAVs stay together, and a new week's episode is used without being chosen.")
                    definition("Set Cut…", "Right-click any row and choose Set Cut… to record the part to keep: the file is renamed to end with it (colons as periods), the notes file records it, and it shows on the row. Changing the cut replaces the one in the name; leave it empty to take it out. In a temporary session the cut goes in the file name only.")
                    definition("Temporary Session", "For a file that isn't for an episode. Downloads and processed audio go to the Desktop and no notes file is written. Output Directory's Choose… sends both to another folder for this session alone, and Reset goes back to the Desktop; leaving forgets the choice. Your episode is left exactly as it was. Choose it again to leave, which goes back to the newest episode; quitting leaves it too, so ClipHack always opens on your episode. If macOS has refused ClipHack access to the Desktop, allow it in System Settings ▸ Privacy & Security ▸ Files and Folders.")
                    definition("Choose Show Folder", "The folder your episode folders live in. Taken from the episode ClipHack last used when none is set — it is simply the folder above the episode — so there is normally nothing to configure. Pick an episode folder by mistake and ClipHack uses the folder above it instead.")
                    text("A show folder usually holds more than episodes — templates, shared assets, incoming audio. Only numbered episodes are ever used.")
                }
                section("Output Naming") {
                    text("Output filenames reflect what processing was applied. The original name keeps the clip's cut, so Clip 1.13 to .55.m4a comes out as Clip 1.13 to .55-44kclipped-1dB.wav:")
                    code("{original-name}-{rate}{norm-}clipped-{limit}dB.wav")
                    VStack(alignment: .leading, spacing: 4) {
                        text("Example:")
                        code("clip-44kclipped-1dB.wav")
                    }
                    text("An output never overwrites a file already there: the new one takes a (1) name. Two files in one batch whose names differ only in capital letters count as the same name, so the second gets a short tag.")
                    text("If a source is damaged or cut short, its output has only the audio that could be read. A notice names the file when the batch is done, and its original is never moved to the Trash. Compare the two before you use the output.")
                    text("An uncut copy of each processed clip is also saved in an orig folder beside it, under the same name, so a cut can be redone from it. A copy already there is never overwritten; the new one takes a (1) name. The show's clip skill never processes a copy: when it files a clip, it renames the clip's copy to match, keeping the cut in brackets — 13 - TRUMP - know more about inflation [1.13 to .55].wav. A temporary session, and a voicemail, gets a copy only when you cut the file. Drop the orig folder itself onto the window to add a copy back; a folder dropped with an orig folder inside it adds everything but the copies.")
                }
                section("Processing Pipeline") {
                    text("ClipHack uses FFmpeg. Each stage is optional except high-pass, phase rotation, and the final limiter:")
                    numberedList([
                        "Resample to target sample rate (skipped if already matching).",
                        "Channel extraction — pan stereo to mono (left or right channel).",
                        "High-pass filter + phase rotation — removes low-frequency rumble and DC offset; allpass filter corrects phase shift. Always applied.",
                        "Leveling — Loud Spots, which turns down only the stretches well above the typical level, or Dynamic Leveling, bidirectional dynaudnorm, which lifts quiet passages and tames loud ones.",
                        "Loudness Norm — two-pass EBU R128 loudness normalization to a target LUFS.",
                        "Brick-wall limiting that holds sample peaks at your ceiling."
                    ])
                    text("Output format: 24-bit WAV")
                    text("The signal chain along the bottom of the window shows these stages in order, with each one's settings.")
                }
                section("Settings") {
                    text("These apply to every file in the queue. The processing is set in the signal chain along the bottom of the window; the sample rate, the channels, Trash Originals and the output folder are in the panel on the right. Turn a knob by dragging up or down, by scrolling over it, or by clicking it and using the arrow keys. The one exception is channel handling, which a clip can override for itself — see **Per-clip output channels** below.")
                    definition("Sample Rate", "Output sample rate — 44.1 kHz or 48 kHz.")
                    definition("Mono / Stereo", "Mono outputs one channel. Stereo outputs two, and a mono source becomes dual mono; a source with more than two channels keeps them.")
                    definition("Left / Right", "For mono output from a stereo source, the channel to keep. ClipHack takes that channel rather than mixing the two down. Off while Stereo is selected.")
                    definition("High Pass", "High-pass filter cutoff — three options. DC (20 Hz): removes DC offset only, passes all audible content including bass fundamentals. 40 Hz: removes subsonic rumble while preserving music bass. 80 Hz: standard voice HPF, removes proximity effect and handling noise.")
                    definition("Leveling", "Off, Loud Spots or Dynamic. Only one leveler runs at a time.")
                    definition("Loud Spots", "Finds the typical level of the speech in the clip, and turns each stretch that is more than Above Typical over it, such as a laugh or a shout, down to that line. The change starts about a second before the stretch and ends about a second after it. Nothing is ever turned up, and the rest of the clip is left as it was. Best for a solo voice or an interview with a few loud moments. A clip under 3 seconds passes through unchanged.")
                    definition("Above Typical", "How far above the typical level a stretch can go before Loud Spots turns it down, from +2 to +8 LU. The default is +4. A lower value changes more of the clip.")
                    definition("Dynamic Leveling", "Bidirectional dynamic normalization (dynaudnorm). Lifts quiet voices and tames loud ones. Best for panel recordings, live Q&As, or multi-guest interviews where voices are at inconsistent levels — not for a solo voice, where the room tone can rise in each pause: use Loud Spots for that. Strength, from Gentle to Aggressive, controls how quickly and strongly the leveling responds.")
                    definition("Loudness Norm", "Enables two-pass EBU R128 loudness normalization. It applies one gain to the whole clip, and the limiter turns down any peak that goes over the ceiling. A clip with many such peaks can land under the target.")
                    definition("Target", "Loudness normalization target in LUFS, from -35 to -14. -18 LUFS is a common podcast insertion target.")
                    definition("Limiter", "Brick-wall limiter ceiling, from -6 dB to -1 dB, applied to sample peaks. Always on: it sets the maximum peak level of the output.")
                    definition("Output", "The last card in the chain sums up what comes out: a 24-bit WAV at the panel's sample rate, in stereo or one named channel.")
                    definition("Trash Originals", "On by default. Moves each source file to the Trash once its processed output is written — the output is checked on disk first, and a file that fails to process, or may be damaged, is always kept. Recover anything you want back from the Trash. Reusing the link of a downloaded clip whose audio has been trashed doesn't fetch it again on its own: ClipHack asks, and Download Again fetches it.")
                    definition("Output Directory", "Where processed files go. Following the newest episode points it at that episode's clips folder; with no show folder set, output goes beside the source file. Choose… sets another folder until the next episode arrives, and Reset goes back to beside the source. With the Clips or Voicemail preset selected, the preset sets the folder and there is nothing to choose. In a temporary session they change only that session's folder; see Sessions.")
                }
                section("Per-Clip Output Channels") {
                    text("Some clips want stereo and others want one channel of a stereo source. Right-click a row and use **Output Channels** to set that clip on its own: Stereo, Mono — Left, Mono — Right, or Follow Settings to go back to the panel.")
                    text("The setting applies to every selected row at once, so several clips from the same source can be marked in one go. A clip that overrides the panel shows a small badge beside its name; rows without one follow the settings panel as they always have.")
                    text("Only channel handling can be set per clip. Sample rate, ceiling, filters and loudness stay the same for the whole batch.")
                    text("Because Process runs the whole queue rather than the selection, this is what lets a mixed batch — some stereo, some mono-left — go through in one pass instead of two.")
                    definition("Why it matters", "With mono output, ClipHack takes the channel you name rather than downmixing. A clip whose content sits on the right would come out silent under a Left setting, and which channel carries the audio is a property of that recording — so it belongs on the clip, not the batch.")
                }
                section("Updates") {
                    text("ClipHack checks for a new version at launch and from Help → Check for Updates…. Update and Relaunch downloads it, checks that it is a signed release, replaces ClipHack and reopens it. If ClipHack is processing or downloading, the update waits for the work to finish and asks before relaunching. A copy that can't replace itself, such as one still running from its disk image, offers Download instead, with the reason. A version that needs a newer macOS than this Mac has is not offered: Check for Updates… says which macOS it needs, and the check at launch says nothing.")
                }
                section("Acknowledgments") {
                    text("ClipHack bundles two open-source command-line tools:")
                    definition("yt-dlp", "Media downloader, released into the public domain (Unlicense). Bundled as the official standalone binary; the pinned version is updated with ClipHack releases.")
                    Link("github.com/yt-dlp/yt-dlp", destination: URL(string: "https://github.com/yt-dlp/yt-dlp")!)
                    definition("FFmpeg", "Audio engine for the entire processing chain.")
                    Link("ffmpeg.org", destination: URL(string: "https://ffmpeg.org")!)
                }
                Spacer()
            }
            .padding(30)
        }
        .frame(width: 580, height: 720)
    }

    // MARK: - Components

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("ClipHack Help")
                .font(.largeTitle.bold())
            Text("Clip Prep for macOS")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title2.bold())
            content()
        }
    }

    /// Parses inline markdown in help copy.
    ///
    /// `Text` only parses markdown for string *literals*; a `String` parameter picks the
    /// `StringProtocol` overload, which renders `**bold**` verbatim. Inline-only parsing
    /// keeps prose intact — full markdown swallows a leading "- " or "1. " and collapses newlines.
    private func markdown(_ string: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: string, options: options))
            ?? AttributedString(string)
    }

    private func text(_ string: String) -> some View {
        Text(markdown(string))
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Deliberately not markdown-parsed — code samples render literally.
    private func code(_ string: String) -> some View {
        Text(string)
            .font(.system(.body, design: .monospaced))
            .padding(8)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func steps(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(index + 1).")
                        .font(.body.bold())
                        .frame(width: 20, alignment: .trailing)
                    Text(markdown(item))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func numberedList(_ items: [String]) -> some View {
        steps(items)
    }

    private func definition(_ term: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(markdown(term))
                .font(.body.bold())
            Text(markdown(detail))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }
}

#Preview {
    HelpView()
}
