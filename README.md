# ClipHack
### Audio Clip Preparation Tool for macOS

<p align="center">
  <strong>Broadcast and Clip Normalization Tool</strong>
  <br />
  <strong>Version:</strong> 1.41.0
  <br />
  <a href="https://github.com/sevmorris/ClipHack-releases/releases/latest/download/ClipHack-v1.41.0.dmg"><strong>Download</strong></a>
  &nbsp;&middot;&nbsp;
  <a href="https://sevmorris.github.io/ClipHack/manual/"><strong>Manual</strong></a>
</p>

ClipHack is an internal tool. It prepares third-party audio clips (for example: news, promos, and broadcast assets) to mix with other audio. It normalizes loudness and enforces peak ceilings. This makes sure that different audio sources have the same audio level in a podcast or a show.

---

## Primary Features

* **High pass filter:** The filter has three fixed cutoffs: 20 Hz (DC block), 40 Hz, or 80 Hz. The filter operates with all-pass phase rotation. This is always active.
* **Loud Spots:** The tool finds the typical speech level of a clip. It decreases the level of each stretch that is much louder, for example a laugh or a shout. It never increases the level. You can use Loud Spots or dynamic leveling, but not the two together.
* **Dynamic leveling:** The tool uses `dynaudnorm` for bidirectional leveling. This makes the audio level of different speakers consistent. It uses mirror padding to stop boundary artifacts.
* **Loudness normalization:** The tool does a two-pass EBU R128 normalization. You set the target level (for example, -18 LUFS). The tool applies one gain to the whole clip. If the gain pushes a peak over the ceiling, the limiter decreases only that peak. A clip with many such peaks can be quieter than the target.
* **Peak control:** The tool applies a brick-wall limiter at the native sample rate, holding sample peaks at the ceiling you set (from -6 dB to -1 dB).
* **Signal chain:** The processing settings are in a row of cards along the bottom of the window, in the order that the tool applies them.
* **Playback and comparison:** You can play a file from its waveform. After processing, you can switch between the source and the output at the same moment, at the same loudness.
* **Loudness colours:** The colour of the waveform shows how loud each part of a file is. A ▼ marks the loudest 3 seconds.
* **Zoom:** You can zoom the waveform in until you see each sample.
* **Spectrogram:** You can show the frequencies in a file over time in place of the waveform. It zooms, plays and switches between the source and the output as the waveform does.
* **Download from URL:** You can paste or drop a web link into the application. The tool downloads the audio into the file list. It uses the included yt-dlp software.
* **Sessions:** The tool always works in the newest episode folder of your show. Downloads and processed audio go to that episode's `clips` folder. A temporary session sends them to the Desktop, or to a folder you choose for that session.
* **The cut in the file name:** You can record the part of a clip that you want, for example `1:13 to :55`. The tool puts it in the file name and in the episode's notes file.
* **Two clocks:** The tool shows the time played and the time left, because a host can give a cut in either one.
* **Cutting:** You can cut a processed clip in the tool and save it. You do not need a second audio editor.
* **Uncut copies:** The tool saves an uncut copy of each processed clip in an `orig` folder, so you can make a cut again.
* **Per-clip output channels:** One clip can be stereo, or take its left or right channel, while the rest of the batch follows the settings.
* **Presets:** Two built-in presets, and presets that you save yourself.
* **Trash Originals:** After a file is processed, the tool moves the source file to the Trash. This is on by default.
* **Updates:** The tool checks for new versions, and installs them itself.

---

## Download from URL

To download audio from a web link directly into the file list, do one of these steps:
* Click the link button in the toolbar (Command + L).
* Drop a web link onto the window.

The tool saves video sources as audio only. It uses the native codec without re-encoding. The tool saves downloads in the `clips` folder of the newest episode (see [Sessions](#sessions)). If no show folder is set, the tool saves downloads in the `~/Music/ClipHack` directory.

Downloads go straight into the session's folder. The tool does not make a folder for each clip:

```
HT_0379 2026-08-24/clips/
├── Some Title 1.13 to .55.m4a          ← the download, with its cut
├── Some Title 1.13 to .55-44knorm-clipped-1dB.wav  ← the processed clip, with its cut
└── docs/
    └── HT_0379 2026-08-24.txt          ← the session's notes file
```

If a clip with the same name is already there, the tool stops and tells you. Type a custom name and download the clip again. The tool never writes over a clip you already have.

* **Custom name (optional):** Type a name for the download. The tool changes the file name before it saves the file. You can only change the name stem. The tool keeps the original file extension. If you do not type a name, the tool uses the source title.
* **The cut (optional):** Type the part of the clip you want, for example `1:13 to :55` or `:18 to end`. The tool adds the cut to the end of the downloaded file's name. A file name cannot contain a colon, thus the tool writes each colon as a period: `Some Title 1.13 to .55.m4a`. When you process the clip, the processed file keeps the cut in its name: `Some Title 1.13 to .55-44knorm-clipped-1dB.wav`. Thus you can read the cut from the name when you make it. The show's clip skill does not put the cut in the name that it files the clip under. The tool also writes the cut, with its colons, in the session's [notes file](#the-notes-file).

When you open the download form, the tool copies a web link from the clipboard into it. It reads the clipboard only when macOS says it holds a link, so if macOS asks whether ClipHack may paste, that's why; ⌘V works whatever you answer. A link to a video in a playlist downloads that one video, not the playlist.

### The notes file

The tool keeps its own record of the episode's clips in one text file:

```
HT_0379 2026-08-24/clips/docs/HT_0379 2026-08-24.txt
```

The file goes in the `docs` folder, not loose in `clips`, where the show's clip skill takes each file as incoming audio. If the `docs` folder is not there, the tool makes it. A notes file that an earlier version left in `clips` moves to `docs` the next time the tool reads it.

For each download, the tool writes the file name, the cut if you typed one, and the source link. For a file that you add from your disk, the tool writes the file name and the cut only when you set a cut. You do not need to open this file. The tool uses it for two things:

* To recognise a link that you use a second time (see below).
* To give a clip its cut when you add it to the list again.

The tool does not append to this file. The tool writes the file again from what it holds. Thus a second download of the same link replaces that clip's block. In a temporary session, the tool does not write a notes file.

If you use a link a second time, the tool reads the session's notes file. If the clip's file is still in the folder with the name that it had when you downloaded it, the tool adds that file to the list and tells you. It does not download the clip again. If the file is not there now, the tool tells you and asks. For example, you processed the clip and the original went to the Trash, or the clip skill renamed the clip and moved it. To download the clip again, select **Download Again**.

The yt-dlp software is included with each release. You do not need Homebrew or other external software.

## Per-Clip Output Channels

The settings panel applies to every file in the queue. Channel handling is the exception: one clip can override it.

Right-click a row and open **Output Channels**:

* **Follow Settings** — use the settings panel. This is the default.
* **Stereo** — this clip only.
* **Mono — Left** / **Mono — Right** — this clip only.

The choice applies to every selected row, so you can mark several clips at once. A clip that overrides the panel shows a badge beside its name.

This matters because mono output takes the channel you name; it does not downmix. If a clip's audio sits on the right, a Left setting gives you silence. Which channel carries the audio is a fact about that recording, so it belongs on the clip.

Only channel handling works this way. Sample rate, ceiling, filters, and loudness are the same for the whole batch. Process runs the whole queue, not your selection, so this is what lets a mixed batch go through in one pass.

The override lives in the file list for the current session. It is not written to the notes file, so it does not survive quitting the application.

## The File List

You can drop a folder onto the window. The tool finds all the audio files in the folder and in the directories below it, but not in an `orig` folder (see below). Thus, you can drop one clip folder, or all the clip folders for a show. If you drop the same file two times, the tool does not add it two times.

When the tool processes a clip, it also saves an uncut copy of the processed file in an `orig` folder next to it. The copy has the same name. Thus, if you must do a cut again, you can start from the copy. To add a copy to the list, drop the `orig` folder onto the window. The tool does not write over a copy that is already there. It gives the new copy a ` (1)` name. The show's clip skill does not process the copies. When it files a clip, it gives the clip's copy the same new name, and keeps the cut in brackets: `13 - TRUMP - know more about inflation [1.13 to .55].wav`. In a temporary session, and for voicemails, the tool saves a copy only when you cut the file.

To rename a file in the list, do one of these steps:
* Right-click the row and select **Rename…**.
* Select the row and push **Return**.

The tool renames the file on your disk. You can only change the name stem. The file extension does not change. After a file is processed, the tool renames the processed file, not the original. A clip keeps the processing details at the end of its name, and its uncut copy gets the same name. A voicemail gets exactly the name that you type.

To remove the selected rows from the list, push **Delete**. To remove all the rows, click **Clear** (Option + Command + Delete). The files stay on your disk. You can drag the rows into a different order.

To record the cut of a clip, right-click the row and select **Set Cut…**. Type the part of the clip that you want, for example `1:13 to :55` or `:18 to end`. The tool renames the file on your disk: the cut goes on the end of the file name, with a period for each colon. The tool also writes the cut in the notes file. The row shows the cut below the file name. When you process the clip, the processed file keeps the cut in its name. To change the cut, select **Change Cut…**. The new cut replaces the old cut in the file name. To remove the cut, select **Change Cut…** and delete the text. You can use **Set Cut…** for a downloaded clip too. You cannot set a cut while the tool analyzes or processes the clip. In a temporary session, the tool puts the cut in the file name only.

## Playback and Zoom

Select a file to play it. A line on the waveform shows the position.

The colour of the waveform shows the loudness of each part, compared with the loudness of the full file. Quiet parts are blue. Then the colour changes through violet and magenta. The loudest parts are red in light mode, or orange and yellow in dark mode. Put the pointer on the waveform to see the time and the loudness.

* **Space:** Start or stop playback.
* **Click the waveform:** Move playback to that point.
* **Click the ▼:** Play from the loudest 3 seconds of the file.
* **Left Arrow and Right Arrow:** Move playback 5 seconds back or forward.
* **S:** After processing, switch between the source and the output. Playback continues at the same point. You can also click **SOURCE** or **OUTPUT**.
* **Pinch, or Command and scroll:** Zoom the waveform in or out at the pointer. A two-finger double tap zooms in, or shows all of the file again.
* **Command + =, Command + − and Command + 0:** **Zoom In**, **Zoom Out** and **Show Whole File**, in the **View** menu.
* **Swipe, or the scroll wheel:** When the waveform is zoomed, move along the file. You can also drag the box in the small view of the file below the waveform.
* **Command + 1 and Command + 2:** **Waveform** and **Spectrogram**, in the **View** menu. The spectrogram shows the frequencies in the file over time, one lane for each channel. Low frequencies are at the bottom, and bright colours are loud. Put the pointer on it to see the frequency and the level.

**Match Loudness** is on by default. It plays the louder file at the level of the quieter file, so you hear what the processing did, not a change in level. It never makes a file louder. If the output is one channel of the source, **SOURCE** plays only that channel.

## Cut a Clip

After you process a clip, two blue edges show on its waveform. The part between them is the part to keep. The tool dims the other parts. If the clip's name has a cut that the tool can read, the tool marks it for you.

To mark the cut, do one of these steps:
* Drag the edges.
* Move the playhead, then push **I** for the start or **O** for the end. You can also click **Set Start** or **Set End**.
* Click **Times…** and type the times that the host gave, for example `1:13 to :55`.

Some hosts read the time left, and some read the time played. If you type two times, the tool can tell: when the first time is larger, it is a countdown. If you type one time, for example `:30 to end`, the tool reads it as a countdown. Click **Counting down** to read it the other way.

To hear only the part to keep, click the play button below the waveform. Then save the cut:
* **Save Cut:** The processed file keeps its name and holds only the marked part. The tool does not process the audio again. The uncut file stays in the `orig` folder.
* **Save as New Clip:** The marked part becomes a separate file, with the cut in its name. The first file does not change. Use this when you want two parts of one clip.
* **Undo Cut:** The uncut file comes back, and the cut stays marked so that you can adjust it. This is available while the clip is in the list.

If you change the processed file in another application, the tool does not cut it.

## Sessions

One episode is one folder. The folder's name is the session title:

```
~/Desktop/Hacks on Tap/          ← the show folder
├── HT_0378 2026-08-18/
├── HT_0379 2026-08-24/
│   └── clips/                   ← downloads and processed audio; the notes file in docs/
└── HT_0380 2026-08-31/
```

The tool does not make these folders. The weekly prep makes each episode folder and its `clips` folder.

The tool always uses the newest episode: the episode with the highest number in the show folder. The tool points the download folder and the output folder at that episode's `clips` folder. The tool looks for the newest episode when it starts, each time that you go back to it, and before each download. Thus, when the prep makes the next episode, the tool uses it. You do not select it. The current session is the window title.

The session menu shows the current episode. It also has these items:

* **Temporary Session:** For a file that is not for an episode. Downloads and processed audio go to the Desktop. To use another folder for that session only, click **Choose…** under Output Directory. **Reset** goes back to the Desktop. The tool does not write a notes file.
* **Choose Show Folder:** Sets the folder that holds your episode folders. If no show folder is set, the tool uses the folder above the episode that it used last. If you pick an episode folder by mistake, the tool uses the folder above it.

The show folder usually holds other folders too, for example templates and shared audio. The tool uses only the numbered episodes.

## Presets

The preset menu is next to the session menu. A preset sets all the processing settings at one time. The built-in presets also set where processed files go. Your own presets do not. These are the built-in presets:

* **Clips:** 44.1 kHz mono, an 80 Hz high pass, loudness normalization to -24 LUFS, and a -1 dB ceiling. While this preset is selected, processed files go to the `clips` folder of the newest episode, and you cannot choose a different output folder.
* **Voicemail:** The same settings as **Clips**. Drop the voicemails onto the window. While this preset is selected, processed files go to the `vm` folder of the newest episode. The tool does not make the `clips` or `vm` folder: if the folder is not there, the tool tells you and does not process the files. Select **Clips** or another preset before you process clips. The tool does not keep the selection when you quit.

To save your own preset, select **Save Current Settings…**. To delete one of your presets, select **Delete Preset**. You cannot delete the built-in presets.

## Trash Originals

This setting is on by default. After the tool writes a processed file, it moves the source file to the Trash. Before it does this, it makes sure that the processed file is on the disk. If a file is not processed, the tool keeps the source file. If a source file can be damaged or cut short, the tool also keeps it, and a notice tells you which file it is. If a disk has no Trash, for example a network disk, the tool keeps the source files and tells you. To get a file back, look in the Trash. **SOURCE** plays a source file from the Trash until you empty the Trash.

## Output Folder

The tool saves processed files in the `clips` folder of the newest episode. If no show folder is set, it saves each processed file next to its source file. To use a different folder, click **Choose…** below **OUTPUT DIR** in the settings panel. When the next episode arrives, the tool uses that episode's `clips` folder again. The tool does not write over a file: a new file with the same name gets a ` (1)` name.

## Updates

The tool checks for a new version when it starts. To check yourself, select **Help ▸ Check for Updates…**. **Update and Relaunch** downloads the new version, makes sure that it is a signed release, replaces the tool, and opens it again. If the tool is busy processing or downloading, the update waits until the work is done. Then it asks before it opens the tool again. If the tool cannot replace itself, for example when it operates from the disk image, it shows **Download** and tells you why. If a new version needs a newer macOS than your Mac has, the tool does not offer it.

---

## Technical Specifications

* **Loudness measurement:** The tool monitors loudness for each file with the ITU-R BS.1770 standard.
* **Signal monitoring:** The tool shows separate Left and Right waveforms for stereo files. It gives warnings for noise floor detection.
* **Boundary integrity:** The tool uses custom mirror-padding logic for dynamic leveling. This stops gain changes at the start and the end of the file.
* **Batch processing:** The tool processes multiple files at the same time. It tracks the progress for each file independently.
* **Environment:** You must use macOS 15.0 (Sequoia) or newer on an Apple Silicon (arm64) processor.
* **Dependencies:** The tool includes FFmpeg 9.0.3 (arm64) and yt-dlp (universal2). You do not need to install external software.

> **Security warning:** The App Sandbox is disabled. This lets ClipHack operate the included `ffmpeg`, `ffprobe`, and `yt-dlp` files. Only download the software from the [official releases](https://github.com/sevmorris/ClipHack-releases/releases) page.

## Build from Source

To build the software from source code, run these commands in your terminal:

```bash
git clone https://github.com/sevmorris/ClipHack.git
cd ClipHack
./scripts/fetch-ffmpeg.sh   # This downloads the correct ffmpeg and ffprobe files (approximately 42 MB).
./scripts/fetch-ytdlp.sh    # This downloads the correct yt-dlp file (approximately 35 MB).
open ClipHack.xcodeproj
```

The scripts download the FFmpeg files (arm64 only) from the [ClipHack dependencies release](https://github.com/sevmorris/ClipHack-releases/releases/tag/ffmpeg-deps-9.0.3-audio-arm64-r6). They download the yt-dlp file from the [official yt-dlp releases](https://github.com/yt-dlp/yt-dlp/releases). The tool records the correct versions and checksums in the `Vendor/ffmpeg-manifest.env` and `Vendor/ytdlp-manifest.env` files. Xcode operates both fetch scripts before it builds the software.

To run the tests, fetch the binaries first, then use this command:

```bash
xcodebuild test -project ClipHack.xcodeproj -scheme ClipHack -destination 'platform=macOS,arch=arm64'
```

CI runs the same tests on macOS 15 and macOS 26 with Xcode 26.3, and on macOS 27 with Xcode 27. It runs only when you start it, with `gh workflow run ci.yml`.

To read the release history, look at the [CHANGELOG.md](CHANGELOG.md) file.

### Build the FFmpeg Binaries

The release binaries are pre-built. To build them again from source, use this command:

```bash
./scripts/build-ffmpeg.sh
```

The script downloads FFmpeg 9.0.3 and LAME 4.1. It verifies the SHA-256 checksum of each file. Then it builds the audio-only binaries. The script stops with an error if the result uses a GPL option, links a library that is not part of the system, or does not agree with the deployment target. This script is the Corresponding Source recipe for the included binaries.

### Check DSP Parity

Before you change the FFmpeg binaries, make sure the audio output does not change:

```bash
export CLIPHACK_PARITY_CORPUS=/path/outside/the/repo
export CLIPHACK_OLD_FFMPEG=./ClipHackKit/ffmpeg
./scripts/parity-corpus-gen.sh              # Makes the test files one time.
export CLIPHACK_NEW_FFMPEG=./build/ffmpeg-audio/ffmpeg
./scripts/parity-check.sh
```

The check operates the full processing sequence of the application through both binaries. It compares the null residual, the loudness, the true peak, the format, and the number of samples. A result is PASS, FAIL, or INCOMPLETE. An INCOMPLETE result is never a PASS. The check operates on all the test files and stops with an error if there is one FAIL or one INCOMPLETE.

### Release a Version

Releases are made from `main` with `./release.sh <version>`. The script publishes the DMG to the [ClipHack-releases](https://github.com/sevmorris/ClipHack-releases) repository. In this order, it:

1. Checks the tools, that `python3` can start a subprocess (dmgbuild needs this), and the `notarytool` keychain profile (set `NOTARY_PROFILE` to use a different profile).
2. Stops if the working tree is not clean, if the branch is not `main`, or if `origin/main` has commits that are not in the branch. It fetches the remote's tags, and stops if the version is already tagged or released, or is lower than the highest tag.
3. Runs `scripts/check-shared.sh`. This compares the files marked "Shared verbatim across the sibling app repos" (`tools/dmg/`, `FFmpegProcess.swift`, `SelfUpdater.swift`, and the script itself) with the sibling repositories.
4. Stops if there is no `release-notes/v<version>.md`. Use `--generated-notes` to use commit subjects instead. Write the CHANGELOG entry first, and put the same text in the notes file.
5. Stops if the CI run (`.github/workflows/ci.yml`) for the commit being released has failed, or if one of its jobs has. It does not wait for a run that is not finished: it gives a warning and continues. It does the same if GitHub had no computer available for a job. `--allow-red-ci` releases after a failure too, with a warning.
6. Fetches FFmpeg and yt-dlp, then runs the tests. `--skip-tests` skips them, for an emergency release only.
7. Changes the version and build number, builds, and signs yt-dlp, FFmpeg, the framework, and the app.
8. Reads the minimum macOS from the built app, notarizes and staples the app, builds the DMG with its installer window, signs, notarizes and staples the DMG, and checks the mounted DMG.
9. Commits the version change, changes the download links in this README and in the manual, and pushes the branch and the tag in one atomic push.
10. Publishes the release. The notes end with a "Requires macOS" line and a `<!-- minimum-macos: … -->` marker, which the update check reads.
11. Deletes all but the five newest release pages. It keeps the newest release for each older minimum macOS, and it never deletes tags.

If the script stops before step 9, it removes the version change.

## Processing Pipeline

ClipHack operates this sequence in floating point, thus a peak above full scale does not clip between the steps. The output is a 24-bit WAV file:
1. **Resampling:** It changes the sample rate to 44.1 kHz or 48 kHz.
2. **Channel management:** It extracts a mono signal or forces a stereo signal.
3. **High-pass filter and phase rotation:** It always applies these functions.
4. **Leveling:** It can apply Loud Spots or bidirectional dynamic leveling (this is optional).
5. **Loudness normalization:** It can apply one gain to the whole clip (this is optional).
6. **Peak limiting:** It always applies this function.

---

## Technical Origin

ClipHack is a signal chain that uses FFmpeg. I designed the digital signal processing (DSP) logic and parameters for professional podcasting standards. I used AI assistance to write the Swift user interface and the process orchestration.

This software is a personal tool. It is supplied "as-is". It is not a commercial product.

---

### Included Software

ClipHack includes these programs. It does not change them.

* **FFmpeg 9.0.3 (arm64):** ClipHack uses FFmpeg for all audio processing. This is an audio-only build. It does not use the `--enable-gpl`, `--enable-nonfree`, or `--enable-version3` options, and it includes no video or image libraries. The only external library is libmp3lame (LAME 4.1). The FFmpeg core is supplied under the GNU Lesser General Public License v2.1 or later. LAME is supplied under the LGPL v2.0 or later. The `arnndn` filter is supplied under the BSD 2-Clause License. No GPL components are included.
  * FFmpeg source code: [ffmpeg-9.0.3.tar.xz](https://ffmpeg.org/releases/ffmpeg-9.0.3.tar.xz) ([signature](https://ffmpeg.org/releases/ffmpeg-9.0.3.tar.xz.asc))
  * LAME source code: [lame-4.1.tar.gz](https://downloads.sourceforge.net/project/lame/lame/4.1/lame-4.1.tar.gz)
  * Build recipe: `scripts/build-ffmpeg.sh` in this repository. It rebuilds the shipped binaries byte for byte, so the checksums in `Vendor/ffmpeg-manifest.env` are independently verifiable. To see the build configuration of the included binary, run `ffmpeg -version`.
* **yt-dlp 2026.12.12 (universal2):** ClipHack uses yt-dlp to download audio from web links. It is public domain software (the Unlicense). Get the yt-dlp source code from [yt-dlp/yt-dlp](https://github.com/yt-dlp/yt-dlp).

---

### License

Copyright © 2026 Seven Morris.
This software is distributed under the [GNU General Public License v3.0](LICENSE).
