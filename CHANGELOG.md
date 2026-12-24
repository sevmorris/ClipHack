# Changelog

All notable changes to ClipHack are documented here. Version numbers match GitHub releases (`v*` tags).

## [Unreleased]

**Developer**
- `release.sh` no longer waits for CI. It stops only when the commit's CI run has failed, or a job in an unfinished run has, and warns when CI has no result yet, or when GitHub had no runner for a job and marked the run as failed for it. It still runs the test suite itself before it builds.
- CI's Mac tests run only when they are started by hand, with `gh workflow run ci.yml`. `release.sh` still runs the full suite before it builds.
- The shell scripts are checked on every push and pull request.
- The shared-files check compares against Downlord too, the tenth app that carries them.

## [1.41.0] — 2026-12-24

ClipHack can now turn down only the loud spots of a clip: a laugh, a shout, a guest who leaned in. Nothing is turned up, so the pauses of a solo voice do not pump the way they can under Dynamic Leveling.

**Added**
- **Loud Spots**, the leveler WaxOn has. ClipHack finds the typical speech level of the clip and turns each stretch more than **Above Typical** over it (+2 to +8 LU, default +4) down to that line. The cut starts about a second before the stretch and ends about a second after it. The rest of the clip leaves the stage sample for sample as it came in. A clip under 3 seconds passes through unchanged.

**Changed**
- **The leveling card has three choices: Off, Loud Spots and Dynamic**, in place of the Dynamic Leveling switch. Only one leveler runs. Settings and presets saved with Dynamic Leveling on keep it.

**Documentation**
- The manual, the theory page and the app's help describe Loud Spots, and point a solo voice to it rather than to Dynamic Leveling.

**Developer**
- `LoudSpotLeveler` is the same file as WaxOnWaxOff's. `AudioProcessor.levelLoudSpots` differs in giving the one gain to any number of channels, since ClipHack's stereo output keeps a source's extra ones. `ClipHackSettings` gains `loudSpotsEnabled`, `loudSpotsThreshold` and `leveling`, which the control bar sets and the processor follows. `SignalChainChoiceCell` is the bar's three-way cell.

## [1.40.1] — 2026-12-24

**Fixed**
- **Saving to another drive is no longer refused with "0 MB free".** The figure macOS gives for free space can be 0 on a volume other than the startup disk, however much is free, and ClipHack then refused the batch. When it is 0, ClipHack goes by the plain free-space figure.
- **Loudness normalization works on a clip whose tags are not UTF-8**, such as an accented title written in Latin-1 by older software. The clip failed with "Could not parse loudnorm analysis output", because one such byte in FFmpeg's log discarded the whole log, and the loudness reading with it.
- **An app kept on another drive can update itself.** The updater read its free space as 0 there and said there wasn't enough disk space to install the new version. It goes by the plain free-space figure when macOS gives 0 for the other one.

**Developer**
- CI tests with Xcode 27.3, the version releases are built with, in place of 27.0.

## [1.40.0] — 2026-12-23

**Removed**
- **The Zoom 48 kHz, Broadcast Conform and Clean & Limit presets.** Clips and Voicemail are the built-in presets now. Presets you saved yourself are unaffected, and every setting the three used is still there to set by hand and save. All three were mono with a -1 dB ceiling. Zoom 48 kHz: 48 kHz, an 80 Hz high pass, -18 LUFS. Broadcast Conform: the same at 44.1 kHz. Clean & Limit: 44.1 kHz, the DC block high pass, no loudness normalization.

## [1.39.1] — 2026-12-23

**Changed**
- **The Clips preset sets the output folder**, as Voicemail does. While it is selected, processed files go to the episode's `clips` folder, whatever was chosen under **Output Dir**, and the choice comes back with another preset. If no episode is open, or the episode has no `clips` folder, ClipHack says so and processes nothing. A temporary session still uses its own folder.

## [1.39.0] — 2026-12-23

**Added**
- **A Clips preset**: 44.1 kHz mono, an 80 Hz high pass, loudness normalization to -24 LUFS and a -1 dB ceiling. It processes as Voicemail does, but leaves the output folder alone. Presets you saved yourself are unaffected.

## [1.38.1] — 2026-12-23

**Fixed**
- With the Voicemail preset selected, **Output Dir** names the episode as well as the folder, as in `HT_0398 2027-01-12/vm`. It showed only `vm`.

## [1.38.0] — 2026-12-23

Clips can be cut in ClipHack, so a processed clip no longer has to go through another editor.

**Added**
- **Two clocks above the waveform**: the time played and the time left, side by side, since a host may give a cut in either. The readout at the pointer shows both too.
- **Cutting a processed clip.** Drag the blue edges on the waveform, press I and O at the playhead, or click **Times…** and type what the host gave. With two times, the larger one first is a countdown. One time, as in `:30 to end`, is read as a countdown, and one click reads it the other way. A cut already in the clip's name is marked as soon as the clip is processed. **Play Cut** plays only the part to keep.
- **Save Cut** replaces the processed file under the same name. The samples it keeps are copied as they are. **Undo Cut** puts the uncut clip back with the cut still marked, so it can be adjusted.
- **Save as New Clip** writes the marked part to a file of its own, named with its cut, and leaves the first clip alone.
- **A Voicemail preset**, with loudness normalization to -24 LUFS. While it is selected, processed files go to the episode's `vm` folder instead of `clips`, with no copies in an `orig` folder. A relaunch clears the selection.

**Changed**
- **Rename… renames the processed file once a clip is processed**, including when its original is in the Trash, which used to rule a rename out. Until now it renamed the original. A clip keeps the processing details at the end of its name and its uncut copy is renamed with it; a voicemail takes exactly the name typed. **Set Cut…** works on a processed clip in the same way.
- A cut in a temporary session, or of a voicemail, makes an uncut copy in an `orig` folder first. Neither gets one otherwise.

**Developer**
- `CutTimes` reads and writes cuts, `CutEditor` holds the marks, `ClipTrimmer` cuts with `atrim` in 24-bit PCM, and `ContentViewModel+Cutting` puts the new file in place after it has been written and measured. A file that changed outside ClipHack is refused. `FileItem.outputRevision` tells playback and the waveform that a file's audio was replaced under the same name. After a cut the source and the output no longer share a timeline, so playback opens only the side heard and converts the position on a switch.

## [1.37.1] — 2026-12-16

Downloads use the newest yt-dlp.

**Changed**
- **yt-dlp 2026.12.12.** The bundled downloader moves up from 2026.12.06. Its changes include several YouTube extraction fixes, clearer warnings for gated YouTube videos, a fix to format filtering on numeric values, and fragment downloads that now honor the downloader's options. A test download through ClipHack's own settings came out the same as before.

## [1.37.0] — 2026-12-12

Loudness Norm now applies one gain to the whole clip, every time. Before, it could change the level from moment to moment in a clip with sharp peaks or a very wide loudness range. Such a clip can sound different from the one 1.36.2 made.

**Changed**
- **Loudness Norm no longer rides the level.** It asked FFmpeg's `loudnorm` filter for one constant gain, but the filter refused when the gain would have put even one peak over the ceiling, or when the loudness range was over 20 LU, and then raised the quiet parts and lowered the loud ones. ClipHack now applies the gain itself. The limiter turns down the peaks, and the rest of the clip is left alone. An uneven clip therefore stays uneven, unless Dynamic Leveling is on. A clip that already got one gain comes out the same as before.
- **A clip that needs a lot of limiting can land under the target**: 0.3 LU for speech with peaks 3 dB over the ceiling, and about 2 LU for a quiet voice with loud claps.
- **Sharp peaks stay closer to the ceiling.** When Loudness Norm's gain would push a peak past it, a limiter at 4× oversampling runs before the last one. No sample passes the ceiling now. Where the filter had ridden the level, some were up to 0.5 dB over.

**Documentation**
- The manual, the theory page, the README and the app's help describe the one gain, and no longer the case where it did not apply. The theory page says when the limiter is oversampled.

**Developer**
- `LoudnessMeasurement` reads the loudness and true peak from a `loudnorm=print_format=json` run, and `FFmpegFilters.gain`, `limiter` and `oversampledLimiter` build the last pass. `ConstantGainTests` runs the cases through the real processor.

## [1.36.2] — 2026-12-12

Loud clips are no longer clipped on the way through.

**Fixed**
- **The filters clipped loud, limited clips**, such as promos and finished mixes. The high-pass filter and phase rotation can lift their peaks past full scale, and in a 16-bit or 24-bit file those peaks were cut flat. So were a float or MP3 clip's, in the files between the stages. The whole chain now runs in floating point, where the peaks survive until Loudness Norm or the limiter brings them down. An ordinary voice recording comes out the same as before.

**Changed**
- **A loud clip can come out quieter with Loudness Norm off**, because its full peaks now have to fit under the ceiling: by up to 0.5 LU in the mixes tried, and by 2 to 3.5 LU with Dynamic Leveling on, which sets its gain by the peaks. With Norm on, a clip still reaches the target. One already within a few LU of it may now be normalized dynamically, because its true peaks would pass the ceiling.

**Documentation**
- The theory page said the stages ran in 24-bit. It now explains why they run in floating point.

**Developer**
- `FFmpegFilters.floatInput` goes before the high pass, and the intermediates are `pcm_f32le`, which `DiskSpaceChecker` allows for. FFmpeg scales a channel remix for integer output only, and `-ac` remixes a 3.0, quad, 6.0 or 6.1(back) clip to the usual layout for its channel count. Float alone would have made those 3 to 8 dB louder, so `FFmpegFilters.scaledRemix` (`-rematrix_maxval 1.0`) goes on every step. Resampling already ran in 32-bit float. `FloatChainTests` runs each part through the real processor.

## [1.36.1] — 2026-12-11

Five ways a batch could lose audio, or process the wrong audio, and still report success are fixed. WaxOn/WaxOff had the first four too.

**Fixed**
- **Two files whose names differ only in capital letters could be mixed into one output.** With one output folder, `Interview.wav` and `interview.wav` were given one name, and macOS treats the two as one file. When both were being written at once, one clip reported success with the other's audio mixed into it, and with Trash Originals on its original went to the Trash. The other failed with "Processing produced no output". The second now gets a tag in its name, as two identical names already did.
- **A damaged or cut-short clip was processed short with no warning**, and its original went to the Trash. A notice now names each such file, says how much audio is missing when that can be measured, and its original stays where it is. It checks every format ClipHack accepts, and finds a download that lost a piece in the middle too. Some damage still can't be found, such as a cut in a raw `.aac` file, which doesn't say how long it should be. An MP3 with stray data in it may be named when its output is fine.
- **A file that no audio could be read from came out as an empty WAV and counted as a success**, and with Trash Originals on nothing kept its original. An RF64 recording that was never closed is one, and so is one that FFmpeg wrote to a pipe: the size in its header is 0, so FFmpeg reads nothing. Such a file now fails with a message, nothing is written, and its original stays where it is.
- **A WAV over 4 GB had a broken header**, so Apple's audio tools read only the first part of it: 4 h 8 min of a 4 h 20 min clip. That is stereo at 48 kHz; more channels reach it sooner. Such a file is now written as RF64, the version of WAV for large files. Smaller files stay plain WAVs.
- **A video with two audio tracks could be processed from the wrong one.** The first track is now always used, the one ClipHack reads the sample rate and channels from. FFmpeg could pick another that was marked as the default.

**Documentation**
- The manual has a Damaged files section, and says which names count as the same and when a file is RF64. The theory page explains how a damaged source is found, where Dynamic Leveling's trim length comes from, and RF64. The in-app Help and the README say that a damaged original is kept.

**Developer**
- `SourceIssue` decides whether a source lost audio, with WaxOn/WaxOff's rules: the length its stream claims, the measured length of the WAV made from it, and the log of the run that read it, from `FFmpegRunner.captureLog`. `SourceEnd` finds a WAV, RF64, RIFX, Wave64, CAF, Ogg, Opus, WMA or fragmented MP4 file that stops inside something its container says is longer, where FFmpeg says little or nothing. It passes over the placeholder sizes that SoX, `arecord` and FFmpeg leave when they write to a pipe, and leaves an ordinary MP4 to its length, since a cut video may have lost only picture. Its WAV, Wave64 and MP4 rules are WaxOn/WaxOff's, with RF64 and RIFX added. `AudioProcessor.runStep` runs every stage but the last, and checks the one that reads the source. It throws `noAudioRead` when the WAV made from the source is under a millisecond long. FFmpeg's `-ignore_length` can read an unclosed RF64, but it takes any chunk after the audio for sound, so ClipHack doesn't use it. `ClipHackFilename.fileKey` is the case-insensitive key that the output names and `OriginalFileTrash` compare, and `FFmpegFilters.wavMuxerOptions` (`-rf64 auto`) goes on every WAV.
- Another WaxOn/WaxOff fault, Dynamic Leveling trimming a raw AAC or an MP3 with no Xing header to a guessed length, was never in ClipHack: its leveler measures the stage before it. A test now holds it to that.
- `AudioLossTests` runs each case through the real processor: cut files of every format, damaged middles, files with no readable audio, and healthy files of every format that must raise nothing. `SourceIssueTests` covers the rules with logs taken from FFmpeg, and `SourceEndTests` the containers.

## [1.36.0] — 2026-12-11

The waveform now shows where a clip is loudest.

**Added**
- **The waveform is coloured by loudness**, as WaxOn/WaxOff's is. Its colour follows short-term loudness, measured over 3-second windows, against the file's own integrated loudness: blue for the quietest parts, through violet and magenta, to red in light mode or orange and yellow in dark mode for the loudest. The scale runs from 12 LU below the file's level to 6 LU above it, and a legend in the corner of the waveform shows it. Lightness changes with loudness as well as colour, so the order reads with colour-blind vision too. A clip shorter than 3 seconds keeps the plain blue waveform.
- **A ▼ marks the loudest 3 seconds.** Click it to play them. It shows over the spectrogram too.
- **The hover readout gives the loudness** at the pointer as well as the time: the short-term loudness in LUFS, and how far that is above or below the file's level.

**Documentation**
- The manual has a Loudness colours section under Playback and Zoom. The theory page explains how short-term loudness is measured and laid over the waveform, and which processing changes the colours. The in-app Help and the README describe the colours and the ▼.

**Developer**
- `LoudnessMap.swift` (`LoudnessMap` and `ShortTermLoudness`) and `LoudnessColorScale.swift` are ported from WaxOn/WaxOff. `AudioAnalyzer.analyze` builds the map from the K-weighted energy of the 100 ms steps it already makes `GatingBlocks` from, and `AudioStats.loudness` carries it, since ClipHack measures its stats and its waveform in separate passes. The series divides each window by its own frame count, because ClipHack's steps vary by a frame at rates such as 11025 Hz. `FileItem.displayedLoudness` gives the map of the file whose waveform is drawn, so the output's waveform never shows with the source's colours while its own stats are still being measured.
- `LoudnessMapTests` cover the series, the map, the colour scale and the analyzer, and check every window of a stereo file against the short-term loudness FFmpeg's `ebur128` prints.

## [1.35.0] — 2026-12-11

The waveform plays, and after processing it switches between the source and the output at the same moment, at matched loudness. It zooms down to single samples and can show a spectrogram, and the processing settings move into a signal chain along the bottom of the window. Loudness figures now agree with FFmpeg's `ebur128` and other BS.1770 meters, so stereo files read about 3 dB higher than before, and processed clips no longer start 5 ms late.

**Added**
- **Play a clip from the waveform.** A row above the waveform holds a play button and the time. **Space** plays and pauses, a click on the waveform moves the playhead there, and **←** and **→** move five seconds back or forward. A line on the waveform shows the position.
- **Compare the source and the output at the same moment.** After processing, the row shows **SOURCE** and **OUTPUT** tags. Click one, or press **S**, to switch: playback carries on from the same position, and the waveform, the stats and the format line follow. ClipHack never trims, so the two share a timeline. When the output is one channel of a stereo source, SOURCE plays that channel alone, in both speakers, and the row says which.
- **MP3 and MP2 sources line up with their outputs to the sample.** macOS and FFmpeg disagree about where some MPEG audio starts. A mono MP3, or one at 24 kHz and below, played 12–13 ms behind its output in macOS's reading. An MP3 with no LAME tag played 11 ms ahead, and an MP2 5 ms ahead. The waveform, playback, the length on the format line and the stats now read every file as FFmpeg does, so a switch lands on the same sample, the two waveforms line up at the closest zoom, and an MP3's LUFS agrees with FFmpeg's `ebur128`, where it could read a tenth of a LU apart. A tagged MP3's length is now the one its tag gives, without the encoder's padding.
- **SOURCE plays a trashed original.** With Trash Originals on, the source of a processed clip is played from the Trash, where it went, until the Trash is emptied.
- **Match Loudness**, on by default, turns the louder of the two down to the quieter one's integrated loudness, so switching compares the processing rather than the level. It never turns anything up. Its caption says which side it turned down and by how much, such as `source −6.2 dB`. For an output made from one channel, the source is matched by that channel's own loudness. The setting is kept between launches.
- **Zoom the waveform.** Pinch on the trackpad, or hold ⌘ and scroll, to zoom in or out at the pointer; a two-finger double tap zooms in, or shows the whole file again. The View menu has **Zoom In** (⌘=), **Zoom Out** (⌘−) and **Show Whole File** (⌘0), which zoom at the playhead when it is in view. At the closest zoom 10 ms fills the waveform and each sample shows. A two-finger swipe or a mouse's scroll wheel moves along the file, and the view follows playback a page at a time.
- **A time ruler and a small view of the whole file** show under a zoomed waveform. A box in the small view marks what the waveform shows: drag it, or click elsewhere in the small view, to move. The hover readout gives the time under the pointer to the precision of the zoom.
- **A spectrogram of the selected clip.** Choose **Spectrogram** (⌘2) in the View menu, or **Waveform** (⌘1) to go back; the choice is kept between launches. Each channel has a lane, L above R. Frequency runs up the side on a log scale from 20 Hz to the file's Nyquist frequency, labelled in Hz and kHz, and level is colour, from black at −120 dBFS through purple, red and orange to pale yellow at 0 dBFS, with a legend in the corner. It shows what a waveform cannot: mains hum and its harmonics, a whine, hiss, and the frequency where a clip's bandwidth stops, such as a phone call's or a low-bit-rate stream's.
- **The spectrogram works as the waveform does.** Zoom, the time ruler and the small view of the file, the playhead, a click to seek, and **S** to switch between the source and the output all work on it, so you can see what the high pass took out. The hover readout gives the frequency and level under the pointer, such as `1.25 kHz  −48.0 dBFS`. Zoomed in, ClipHack reads the stretch in view from the file for finer detail, which fills in a moment after the zoom.
- **A signal chain along the bottom of the window.** The processing settings are a row of cards in the order they run, joined by arrows: HIGH PASS, DYNAMIC LEVELING with a STRENGTH knob, LOUDNESS NORM with a TARGET knob, LIMITER, and an OUTPUT card that sums up the format. A stage that is off is greyed. Knobs turn by dragging, scrolling or the arrow keys.

**Changed**
- **The settings panel holds the output format and the folders.** Sample rate, channels, the mono channel, Trash Originals and the output folder stay in the panel on the right; the ceiling, the high pass, Dynamic Leveling and Loudness Norm move into the signal chain. Aggressiveness is now **Strength**, labelled Gentle to Aggressive, and Ceiling is **Limiter**.
- **A format line under the clip's name** gives the side on show — format, sample rate, channels, bit depth, length and bit rate — with a SOURCE or OUTPUT tag once the clip is processed.
- **The waveform keeps the sign of the audio.** It draws each moment's lowest and highest sample, where it used to draw the peak mirrored about the centre line, so a clipped stretch shows on the rail it hit.
- **The stats wrap onto a second row** when the waveform pane is too narrow for them, rather than scroll sideways.
- **The window is at least 1000 × 640 points**, up from 780 × 500, to fit the signal chain.

**Fixed**
- **Stereo loudness reads right.** The LUFS figure for a stereo file now follows ITU-R BS.1770, which sums the channels' energy where ClipHack averaged it, so stereo files read about 3 dB higher than before and agree with FFmpeg's `ebur128` filter and other BS.1770 meters. A stereo speech clip that read −17.8 LUFS now reads −14.8, as `ebur128` has it. Mono files read as before. Processing is unchanged: loudness normalization takes FFmpeg's own measurement, not this figure.
- **Processed clips no longer start 5 ms late.** The limiter looks 5 ms ahead and did not compensate for it, so every output came out 5 ms behind its source, with the last 5 ms of the source missing. Now it does. Apart from that shift the output is unchanged, sample for sample, and it now ends with the source.
- **Loudness reads as a BS.1770 meter does on speech too.** ClipHack measured integrated loudness in 400 ms blocks that did not overlap, and counted a clip's last, shorter block as a whole one. BS.1770 starts a 400 ms block every 100 ms and counts only whole ones, and ClipHack now does the same. Speech and other material with pauses, where it could read a tenth or two of a LU off FFmpeg's `ebur128` and more on a short clip, now reads within about a hundredth of it, and so does the figure for each channel that Match Loudness uses. A clip shorter than 400 ms holds no whole block, so it now shows no LUFS, as `ebur128` and `loudnorm` give it none; Loudness Norm already left such a clip's level alone. Processing is unchanged.
- **Loudness no longer reads 0.04 LU low.** The second stage of BS.1770's K-weighting is a high-pass filter whose coefficients leave it about 0.04 dB above unity gain, and the loudness formula is calibrated with that gain in, as FFmpeg's `ebur128` is. ClipHack scaled the filter to exactly unity, so every file read about 0.04 LU low. A full-scale 1 kHz sine, which BS.1770 puts at −3.01, now reads −3.00, where it read −3.05.

**Documentation**
- The manual has a Playback and Zoom section, describes the signal chain and the panel in the Interface section, and renames Aggressiveness and Ceiling in the Settings Reference. The theory page explains playback, how the two sides are matched and kept on one timeline, the detail the waveform draws, and the spectrogram: its 2048-frame Hann-windowed segments, the columns a long clip's segments are averaged into, the 256 log-spaced bands, the levels from −120 to 0 dBFS, the colour map, and reading the file at close zoom. The manual has a Spectrogram section under Playback and Zoom. The in-app Help and the README list the keys and gestures.

**Developer**
- Playback and zoom are ported from WaxOn/WaxOff 2.20 and 2.21. `PlaybackController` plays the selected clip through one `AVAudioEngine` with two player nodes, the source and the output, started at the same host time; switching sides ramps their volumes. `PlaybackStream` reads a file in half-second chunks. `PlaybackPair` says what each side plays and how loud it is heard, and `LoudnessMatch` turns that into gains. `WaveformDetail` is a min/max pyramid built in the waveform pass; `WaveformViewport` holds the visible window in seconds; `WaveformZoom.swift` holds the ruler, the overview, the scroll and magnify monitor and the View menu's `FocusedValue`.
- `AudioStats.channelLUFS` carries each channel's integrated loudness for a stereo file. `JobResult.sourceChannel` and `FileItem.outputSourceChannel` record the channel a mono output was made from, and `FileItem.trashedURL` where Trash Originals put the source. `OriginalFileTrash.trash` now returns that location.
- `PlaybackTests` and `WaveformZoomTests` cover the matching, the pairs, the controller, the stream, the pyramid, the viewport and the ruler.
- `AlignedAudioFile` reads a file on FFmpeg's timeline. It wraps `AVAudioFile`, and `MPEGAudioTimeline` works out the offset from the first frame's Xing/Info and LAME tag, read where FFmpeg reads it, and from the priming Core Audio reports. `PlaybackStream`, `WaveformGenerator`, `WaveformSamples` and `AudioAnalyzer`, both `info` and `analyze`, read through it. The limiter runs with `latency=1`. `AlignedAudioFileTests` check nine formats against FFmpeg's own decode, and a click's timing through the processing chain, the player and the waveform.
- `GatingBlocks` makes BS.1770's gating blocks, 400 ms long and one every 100 ms, from 100 ms steps of each channel's K-weighted energy, for the file and for each channel. The noise floor keeps its own 400 ms blocks of the mono mix, which do not overlap, since its −50 and −40 dBFS thresholds were set on them. `AudioAnalyzerLoudnessTests` check the blocks and the steps; a speech-like signal, each of its channels, a speech-like MP3 and clips of 0.35 and 0.4 s against `ebur128`; and a full-scale 1 kHz sine against BS.1770's −3.01.
- The spectrogram is ported from WaxOn/WaxOff (sevmorris/WaxOnWaxOff#118). `Spectrogram.swift` (`Spectrogram`, `SpectrogramBands`, `SpectrogramAnalyzer`, `SpectrogramColumnSum`, `SpectrogramBuilder`, `SpectrogramStretch`) and `SpectrogramView.swift` (the lanes, the image cache, the inferno-in-OKLab colour table, the frequency scale, the legend, the readout, the stretch request rules and `WaveformDisplay`) are WaxOn's, except that `SpectrogramStretch.compute` reads through `AlignedAudioFile`. `WaveformGenerator` builds the spectrogram in the waveform pass, from the same chunks as the peaks and the detail, and `WaveformData.spectrogram` carries it: at most 4,096 columns of 256 one-byte levels a channel, 1 MB a channel whatever the length. The View menu's items are `WaveformDisplayMenu`, public in ClipHackKit because the choice is kept as `waveformDisplay` in `UserDefaults.app`. Over the spectrogram the playhead is white with a dark edge, where light mode's primary colour would vanish on its black. `SpectrogramTests` are WaxOn's 23, with the waveform pass in place of WaxOn's analysis pass, and one more: a mono MP3's stretch reads the same as its stored columns, which it misses by 3.5 dB read through plain `AVAudioFile`.
- `release.sh` checks, before the version bump, each commit and the push, that HEAD is still on main where the release started, and names the files of each commit it makes, so another session switching branches or staging a change in the clone during a release can no longer send its work to main. The build scripts pass shellcheck 0.12: no `grep -q` ends a pipe, where under `pipefail` it could fail a pipeline that had matched.

## [1.34.6] — 2026-12-10

The bundled FFmpeg is rebuilt with LAME 4.1. Clips come out the same.

**Changed**
- **LAME 4.1.** The bundled FFmpeg is rebuilt with LAME 4.1, up from 4.0. ClipHack reads MP3 but never writes it, so processed clips are unchanged: in a comparison of the two builds over 17 test files, every stage came out bit-identical. The build is otherwise the same FFmpeg 9.0.3, now recipe revision r6 (`ffmpeg-deps-9.0.3-audio-arm64-r6`).

**Developer**
- `check-shared.sh`, shared verbatim with the sibling apps, no longer compares Barkeep, which Dipstick 0.17 took in as its Homebrew window.

## [1.34.5] — 2026-12-06

Downloads use the newest yt-dlp.

**Changed**
- **yt-dlp 2026.12.06.** The bundled downloader moves up from 2026.11.23. Among its changes, YouTube's player handling is reworked and its default clients adjusted, Facebook downloads can impersonate a browser, and login and proxy credentials are no longer passed along when a download follows a redirect. A test download through ClipHack's own settings came out the same as before.

**Developer**
- `release.sh` refuses to release a commit unless GitHub's CI run for it finished green; `--allow-red-ci` overrides it.

## [1.34.4] — 2026-11-30

ClipHack now bundles FFmpeg 9.0.3. Processed clips are unchanged.

**Changed**
- **FFmpeg 9.0.3.** The bundled FFmpeg moves up from 9.0.2 to the newest bug-fix release on its branch. Processed clips are unchanged: in a comparison of the two builds over 17 test files, every stage came out bit-identical.

## [1.34.3] — 2026-11-23

Downloads use the newest yt-dlp, and updating works while a sheet is open.

**Changed**
- **yt-dlp 2026.11.23.** The bundled downloader moves up from 2026.10.26. Among its changes, YouTube downloads no longer try the `web` client by default, and age-restricted videos are detected. A test download through ClipHack's own settings came out the same as before.

**Fixed**
- **An update finishes even with a sheet open.** If a sheet, alert or save panel was open when an update was ready to restart ClipHack, macOS refused to quit the old copy: the new version was already in place, but the old one kept running and never restarted. The update now quits and restarts ClipHack whatever is open. This takes effect from the update after this one, since the version you have now installs this one.

**Developer**
- `SelfUpdater.swift`, shared verbatim with the sibling apps, asks AppKit to quit for the relaunch and, when an open sheet is what refused, finishes the quit itself. A refusal from the app's own delegate still stands. All ten copies changed together.

## [1.34.2] — 2026-11-20

A temporary session can file somewhere other than the Desktop.

**Changed**
- **A temporary session's folder can be chosen.** Output Directory's **Choose…** was off in a temporary session, so everything went to the Desktop. It now sends that session's downloads and processed audio to the folder you pick, and **Reset** goes back to the Desktop. The choice is held for that session alone and never saved: your episode's folders are untouched, and the next temporary session starts on the Desktop again. ClipHack writes a test file to the folder as you choose it, so a folder it can't write to is refused then, with an alert, rather than partway through a job.

## [1.34.1] — 2026-11-20

Opening the download form no longer prompts about the clipboard for nothing.

**Changed**
- **Opening the download form reads the clipboard only when it holds a link.** ClipHack fills an empty URL field from the clipboard. It used to read the clipboard every time the form opened, which macOS's paste privacy rules can answer with an "Allow Paste?" alert. Now it first asks macOS, without reading, whether the clipboard holds a web link, and reads it only then, at most once for each thing you copy. If macOS does ask, ⌘V into the field works whatever you answer, and when Privacy & Security is set to deny ClipHack the clipboard, it doesn't try at all.

## [1.34.0] — 2026-11-18

The session's notes file moves out of the clips folder.

**Changed**
- **The session's notes file goes in `clips/docs`.** It was written loose in the episode's `clips` folder, among the audio. ClipHack makes `docs` if the week's prep hasn't, and moves a notes file an earlier version left in `clips` into `docs` the next time it reads it.

**Developer**
- `release.sh` sets `POSIX_TRAPS` before its cleanup trap, so a step that fails inside a function still puts the version bump back.

## [1.33.2] — 2026-11-13

Updating is sturdier. Most of this takes effect from the update after this one, because the version you have now installs this one.

**Changed**
- **Cancel stops an update at once.** While ClipHack was checking a download, Cancel waited for the check to finish.
- **A download that stalls is given up.** An update stops waiting when the download makes no progress for 30 seconds, or runs past 15 minutes, and offers the download instead. A slow connection could leave it waiting indefinitely.
- **An update stops early when the disk can't hold it.** It checks the free space as the download starts and again before the new version is unpacked, rather than failing partway.
- **A copy that can't update itself where it is says so up front.** On a drive that can't swap an app in one step, such as an exFAT or network drive, the prompt explains and offers **Download**. It used to download everything first and then fail.
- **The update prompt at launch no longer lands on work you've just started.** If you start processing or a download while the check at launch is still getting ready, it says nothing, and the next launch offers the update again.

**Developer**
- `SelfUpdater.swift`, shared verbatim with the sibling apps, runs hdiutil and ditto with a deadline and real cancellation, and limits downloads by stall time, size and free space. All ten copies changed together.
- `release.sh` prunes no release pages unless the list of releases it must keep proves itself, and the shared-files check compares against Transcoder, the newest sibling app.

## [1.33.1] — 2026-11-10

**Removed**
- **The Normalize & Limit preset.** Once noise reduction, the de-esser and leveling left the presets, it held exactly the settings of Broadcast Conform, which stays. Three built-in presets remain: Zoom 48 kHz, Broadcast Conform and Clean & Limit. Presets you saved yourself are unaffected.

**Documentation**
- **Help, README and manual say what loudness normalization really does.** They said it was always one fixed gain. FFmpeg applies one fixed gain only when it keeps true peaks under the ceiling; when it would push them over, typically on a quiet clip with sharp peaks, it normalizes dynamically instead.
- **Help corrections.** Its preset list left out Zoom 48 kHz, and it left Dynamic Leveling out of the pipeline. It said a reused link whose clip went to the Trash downloads again, where since 1.30.0 ClipHack asks first. It said output goes beside the source by default, where it goes to the newest episode's clips folder. It now also covers the Mono/Stereo and Left/Right controls and updates.
- **Manual corrections.** The session menu no longer lists episodes to switch between, as the manual still said. High-pass always runs, not only the limiter. Output goes to the episode's clips folder, and Choose… lasts until the next episode. The manual now covers Trash Originals, renaming, the file list's keys and the built-in presets.
- **README.** Its feature list covers sessions, cuts, uncut copies, per-clip channels, presets, Trash Originals and updates. It describes how to run the tests and what `release.sh` does.
- The unreferenced screenshot of a long-gone version is removed.

## [1.33.0] — 2026-11-01

**Added**
- **ClipHack updates itself.** The update prompt now offers **Update and Relaunch**. ClipHack downloads the new version, checks that it's a signed release, replaces itself and reopens, with no disk image to open or app to drag. This starts with the update after this one: to get this version, download it as usual.
- **An update never interrupts processing or a download.** If you start an update while ClipHack is working, it waits for the work to finish, then asks before relaunching, since a relaunch clears the results on screen.

**Changed**
- **If ClipHack can't update itself, it says why.** A copy running from the disk image, or one you don't have permission to change, still offers **Download**, with the reason. So does any update that fails, and the installed app is left as it was.

**Developer**
- `SelfUpdater.swift` is shared verbatim with the sibling apps and needs no update feed or new key: it relies on the Developer ID signature that release DMGs and apps already carry.

## [1.32.2] — 2026-10-29

**Changed**
- **The bundled yt-dlp is updated from 2026.10.21 to 2026.10.26.** The new release fixes two critical flaws in the libraries packed inside the yt-dlp executable. The old copy carries brotli 1.2.0, whose decoder for compressed web responses has an out-of-bounds write (advisory GHSA-9v8h-qqgm-4m35); the new one carries brotli 1.2.1. The new one also carries curl_cffi 0.17.0, which completes the fix for the compromised certificate authorities that 2026.10.21 began (advisory GHSA-6q48-6c7w-9gw2). Neither flaw depends on an option, so the copy in 1.32.1 is affected. Run as ClipHack runs it, with its arguments, its bundled FFmpeg and no JavaScript runtime, the new release produces the same file, name and audio as the old one, with or without a custom name.

## [1.32.1] — 2026-10-22

**Changed**
- **The bundled yt-dlp is updated from 2026.08.19 to 2026.10.21.** The new release replaces the certificate authorities its downloads trust: yt-dlp warns that older executables are open to man-in-the-middle attacks through their bundled `certifi` (advisory GHSA-6q48-6c7w-9gw2). ClipHack never uses yt-dlp's self-updater, but every download it makes goes over HTTPS, so the old copy is affected. Run as ClipHack runs it, with its arguments, its bundled FFmpeg and no JavaScript runtime, the new release produces the same file, name and audio as the old one, with or without a custom name.

**Documentation**
- Help, README and manual say what the show's clip skill now does with the uncut copies: when it files a clip, it renames the clip's copy in `orig` to match, keeping the cut in brackets. They said it left the copies alone.

## [1.32.0] — 2026-10-17

**Added**
- **An uncut copy of every processed clip.** Processing now also saves the WAV it writes into an `orig` folder beside it, under the same name, so a cut made by hand can be redone from the copy. A copy already there is never overwritten; the new one takes a ` (1)` name. The show's clip skill takes only the files lying directly in `clips/`, so it leaves the copies alone, and the week's prep clears them out with the episode. A temporary session keeps no copies.

**Changed**
- **A dropped folder passes over its `orig` copies.** Dropping an episode's clips folder adds its clips but not their uncut copies; drop the `orig` folder itself to add one back.

## [1.31.1] — 2026-10-17

**Fixed**
- **The processed clip keeps its cut in its name again.** 1.30.0 named the processed WAV without the cut, on the reading that the cut was made before processing. It is made after: you process the download, then cut the WAV, reading the cut from its name. So `Some Title 1.13 to .55.m4a` now comes out as `Some Title 1.13 to .55-44knorm-clipped-1dB.wav`. The show's clip skill still leaves the cut out of the name it files the clip under, and out of the clip list.

## [1.31.0] — 2026-10-16

**Changed**
- **The notes file holds only what ClipHack itself uses.** Nobody reads it by hand, and the clip skill no longer reads it at all, so it now records each download's file name, cut and link, and the cut of a clip added from disk. A link pasted again is matched against it, and a clip added back gets its cut from it, which is what its processed copy is named without. It is read only as ClipHack writes it: a line typed into it by hand is ignored, and a cut has to carry its `CUT` label.
- **Every episode keeps its notes file.** The download popover's **Save clip notes** checkbox is gone: with it off, a link pasted again was downloaded again, and a clip added back lost its cut and kept it in its processed name. A temporary session still keeps none.

**Removed**
- **Listing clips added from disk.** A file you drag in or open is no longer written into the notes file by name. One gets a block when you give it a cut, and loses it when the cut is taken out.

## [1.30.0] — 2026-10-16

**Changed**
- **A clip's cut is in the downloaded file's name, and only there.** Type `1:13 to :55` as the cut when you download, and the clip arrives as `Some Title 1.13 to .55.m4a`, so the cut is in front of you while you make it. A file name can't hold a colon, so each one is written as a period. The cut follows the custom name when you typed one, and the source title when you didn't. The cut is made before the clip is processed, so the processed clip is named without it: `Some Title-44knorm-clipped-1dB.wav`. **Set Cut…** renames the file the same way, and **Change Cut…** replaces the cut in the name rather than adding a second one; the clip's block in the notes file follows it to the new name. The notes file and the row keep the cut with its colons. Because the name carries the cut, **Set Cut…** works in a temporary session and with Save clip notes off too, where it renames the file only. It can't be used while a clip is being analyzed or processed, as **Rename…** can't.
- **ClipHack always works in the newest episode.** The week's prep makes each episode folder, and ClipHack now points itself at the highest-numbered one: at launch, whenever you come back to it, and before each download. When prep makes next week's episode and clears this one out, ClipHack moves on its own instead of asking for a folder at the next download. Leaving a temporary session goes to the newest episode too.
- **A link whose clip has moved on is asked about before it is downloaded again.** ClipHack used to recognise a link only while the downloaded file sat in the folder under its download name. Processing trashes that file, and the clip skill renames and moves the processed one, so the same link pasted later was quietly downloaded again. Now the notes file decides: a file still in place is added to the list as before, and otherwise the popover says the link was already downloaded, and as what, and offers **Download Again**.

**Removed**
- **Person in clip.** The download popover no longer asks who is speaking.
- **Notes, and the X/Twitter post text.** The popover's Notes box, the post text fetched into it, and the notes shown under a row are gone. They were never saved, and the clip skill writes each clip's description from its transcript.
- **New Session, and choosing an episode or a download folder.** ClipHack makes no folders, and the session menu no longer lists episodes to switch between; the Destination row's **Change…** and **Reset** are gone with them. The menu names the current episode and keeps **Temporary Session** and **Choose Show Folder…**.
- **Reading notes files from before 1.29.** Per-clip notes files, session files with `---` between clips, 1.29.0's count line, and clips filed in a folder of their own are no longer read. Prep clears each episode's clips weekly, so none of those files is left.

## [1.29.2] — 2026-10-13

**Developer**
- Builds with Xcode 27 without warnings again. The notes-file code 1.29.0 introduced passes three of its own helpers to `contains`, `lastIndex` and `map` as function values, and under main-actor default isolation Swift 6.4 warned on each; Swift 6 mode makes them errors. That code is pure text and file handling, so it is `nonisolated` now, as `ClipNotesFile` already was. ClipHack behaves exactly as in 1.29.1.

## [1.29.1] — 2026-10-13

**Changed**
- **The notes file no longer opens with a count of its clips and cuts.** 1.29.0 started the file with a line like `HT_0385 2026-10-13 · 20 clips · 2 cuts`. Nothing used the counts, and the file is already named after the session, so it now starts with the first clip. A file 1.29.0 wrote loses that line the next time ClipHack saves it; until then it is skipped, never read as a clip.

**Documentation**
- The manual's Clip Notes section shows the layout the notes file actually has, and covers clips added from disk and **Set Cut…**. It still described the layout from before 1.29.0.

## [1.29.0] — 2026-10-12

**Added**
- **Clips you add from disk are listed in the notes file, and any clip can have a cut.** A file you drag in or open while an episode is open goes in the session's notes file by its name, so the notes list every clip of the episode, not only the downloads. Right-click a row and choose **Set Cut…** to record the part to keep, such as `1:13 to :55` or `:18 to end`: it goes under the clip's name, marked `CUT`, and shows on the row. It works for downloaded clips too, so a cut can be changed after the download. A ClipHack output added to be processed again is not listed, and nothing is written in a temporary session or with Save clip notes off.

**Changed**
- **The notes file is laid out to work from while you edit the clips.** It opens with a summary line: the session, how many clips, how many have a cut. Then each clip gets a short block: the file name at the left edge, the cut right under it marked `CUT`, and the source link indented below. A week's clips take about a third of the lines they did, and a clip's cut is easy to find. X links are written without their tracking query (`?s=43`). A cut ending in "end" (`:18 to end`) now counts as a cut, and so does one you type into the file yourself, with or without the label. Files in the earlier layout still read, and switch to this one the next time ClipHack saves them.

**Fixed**
- **Other text files in the clips folder no longer end up in the notes file.** ClipHack folds older per-clip notes files into the session's notes file, and it took any multi-line `.txt` in the clips folder, or in a folder inside it, for one. So a running order or a page of transcripts kept there (`clips/docs/Clip_List.txt`) was pasted into the notes as a "clip", and pasted again each time its last line changed. A file is now taken in only when it ends with its source link, or sits in its clip's own folder or beside its audio. Older notes files that lost their link still come in.

## [1.28.0] — 2026-10-04

**Changed**
- **ClipHack now requires macOS 15 (Sequoia) or later.** It ran on macOS 14 until now. GitHub no longer offers macOS 14 to test on, so nothing could check ClipHack there any more. On an older Mac, keep 1.27.1: from that version on, the update check sees that this release needs macOS 15 and doesn't offer it.

**Developer**
- The deployment target is 15.0 in every configuration, and the README says macOS 15 (Sequoia) or later. The bundled FFmpeg is still built for 14 and later; its next rebuild targets 15.

## [1.27.1] — 2026-10-04

**Changed**
- **Check for Updates won't offer a version this Mac can't run.** From this release on, every ClipHack release says which macOS it needs, and the update check reads it. When a newer version needs a newer macOS than this Mac has, Check for Updates… says which macOS that is instead of offering the download, and the check at launch says nothing. This is in place before any release needs macOS 15: without it, an older Mac would be offered that release, and dragging the app into Applications would replace the working copy with one that does not open.

**Developer**
- `release.sh` runs the test suite before the version bump, with the Xcode that builds the release. CI tests with Xcode 26.3, and its Xcode 27 leg is a preview. `--skip-tests` skips it for an emergency release. FFmpeg and yt-dlp are now fetched before the tests, since the integration tests run both.
- `release.sh` reads the minimum macOS from the built app's `LSMinimumSystemVersion` and ends every release's notes with it: a "Requires macOS" line, and a `<!-- minimum-macos: … -->` marker that the update check reads and GitHub does not show.
- `release.sh` releases only from `main`, and its header lists every tool its preflight checks.
- CI tests on `macos-26` as well as `macos-15`. CI also builds and tests on GitHub's `xcode-27` runner, macOS 27 with Xcode 27.0, which is the toolchain releases are built with.
- A fresh clone's first build bundles FFmpeg and yt-dlp. Before, the build planned its files before the fetch script had run, so the first build left them out.
- The tests never touch your own ClipHack settings: each test's settings go to a scratch store in a temporary folder.
- `scripts/check-shared.sh` looks for the sibling repos beside the main checkout, so a release from a worktree compares the shared files, and Barkeep is now one of the siblings.

## [1.27.0] — 2026-09-24

**Added**
- **Temporary Session, for a file that isn't for an episode.** Choose it from the session menu and downloads and processed audio go to the Desktop, with no notes file written. The window reads *Temporary Session* over *Desktop*. Your episode is left exactly as it was: the mode is held in memory, never in the saved folders, so the show folder, the episode's folders and its notes file are untouched, and ClipHack opens on the episode again after a relaunch. Choose Temporary Session again, or pick any episode, to leave. While it is on, the Destination and Output Directory controls are off, since both would change the episode's folders. ClipHack writes a test file to the Desktop as the session starts, so on a Mac where it has not yet been allowed into the Desktop, macOS asks then, naming ClipHack, instead of refusing ffmpeg or yt-dlp partway through a job.

**Fixed**
- **A download finished after switching session records its notes where its audio went.** The notes file was chosen when the download finished, so switching episode partway through filed the clip's block in the new episode's notes while its audio sat in the old one's folder. The notes file is now chosen when the download starts.

## [1.26.0] — 2026-09-24

**Changed**
- **The bundled FFmpeg is 9.0.2**, the newest line, up from 8.0.3. FFmpeg's 8.0 line has had no release since June, while 8.1 and 9.0 have had theirs in September, so the pin moves to the maintained newest line. ClipHack runs every downloaded and third-party clip through FFmpeg's file readers, so staying on a maintained line matters most here. Processing is unchanged for the clips ClipHack usually sees: a clip downloaded from Twitter came out bit-identical. The exception is AAC in MP4, MOV or M4A that FFmpeg itself wrote: 9.0 now reads the encoder delay such files record, so they decode 59 samples (1.3 ms) shorter, and the level-ridden result moves by about −70 dBFS, with loudness and true peak unchanged. Every other file processes bit-identically to 1.25.9 (322 of 340 parity checks pass; the rest are those timing differences). The source verified against FFmpeg's release signing key, the licence files are unchanged, and the build is still this project's own reproducible, LGPL, audio-only recipe, now revision r5 (`ffmpeg-deps-9.0.2-audio-arm64-r5`).

**Developer**
- `release.sh` now says when a locked screen, not a missing profile, stops notarization: the notary credentials sit in a keychain that locks with the screen.

## [1.25.9] — 2026-09-23

**Changed**
- **The bundled FFmpeg is 8.0.3**, the third point release on the 8.0 branch, up from 8.0. It carries about 500 fixes, many of them hardening the file readers a downloaded or third-party clip goes through — MOV/MP4, Matroska, WAV and AAC — against overflows, out-of-bounds reads and use-after-frees on malformed files. Processing is unchanged: run through ClipHack's real multi-pass pipeline, the new build's output is bit-identical to the old one's (340 parity gates pass, every null residual at −inf). The source verified against FFmpeg's release signing key, the licence files are unchanged, and the build is still ClipHack's own reproducible, LGPL, audio-only recipe (`ffmpeg-deps-8.0.3-audio-arm64-r4`).

## [1.25.8] — 2026-09-23

**Changed**
- **The bundled yt-dlp is updated from 2026.06.09 to 2026.08.19.** Both releases in between carry YouTube fixes, and yt-dlp only reaches ClipHack with a ClipHack release — 2026.06.09 had begun printing its own warning that it was more than 90 days old. 2026.07.04 also fixed CVE-2026-55404, a command injection through `--write-link` output; ClipHack never passes that option, so it was not exposed. The new binary's checksum file carries a good signature from yt-dlp's signing key, the same key as before, and ClipHack's own download arguments produce the same file with it as with the old one.

## [1.25.7] — 2026-09-23

**Fixed**
- **The app keeps its notarization once it is out of the disk image.** Only the DMG was stapled, so the copy dragged into Applications — the only one anyone runs — carried no ticket of its own, and Gatekeeper had to ask Apple about it on first launch, which needs a working network. The app is now notarized and stapled by itself before the image is built around it, and the release checks the ticket on the copy that ships.
- **The disk image is signed.** Only the app inside it was, so `spctl` reported the download itself as having "no usable signature" even with a valid ticket stapled to it.

**Changed**
- **The waveform scan uses Accelerate.** Each bucket's peak is found with `vDSP_maxmgv`, a vectorized maximum over a run of samples, instead of a per-sample loop over every channel. A maximum is exact, so the waveform is the same as before; the scan does less work to reach it.
- **A leaner Release build.** ClipHackKit no longer builds its Release configuration for testability — the tests run in Debug — so the shipped framework stops exporting internals only the tests needed, and the project now strips dead code.

## [1.25.6] — 2026-09-17

**Fixed**
- **Picking a session files into its clips folder, even one that arrived after the menu was built.** The session menu recorded each episode's clips folder when it built its list — at launch, or after the last switch. An episode folder made in the Finder usually gets its `clips` folder a moment later, and a session listed in between opened into the episode folder itself, so downloads and processed audio landed beside `clips` rather than in it. The folder is now looked up when you pick the session.
- **An episode folder made while ClipHack is open appears in the session menu.** It used to wait for a relaunch or a session switch. The menu is now read again whenever ClipHack comes to the front.

**Changed**
- **OUTPUT DIR and the download Destination name the session's clips folder the same way: `HT_0382 2026-09-22/clips`.** OUTPUT DIR showed just "clips", the same for every session, so switching sessions looked like it changed nothing. Destination showed only the episode, which reads as the episode folder rather than its clips folder.

## [1.25.5] — 2026-09-17

**Fixed**
- **A broken FFmpeg no longer passes itself off as a file with no audio.** Whenever the bundled ffprobe could not run — missing, unlaunchable, crashed or timed out — the file was reported as "No audio stream found — file may be misnamed or unsupported." That is how 1.17.1 through 1.25.2 described every file on macOS 26.7, where the fault was ffprobe being refused at launch, and it sent the first diagnosis after the files. Those cases now say the bundled ffprobe failed to run, give the reason, and say the file was not checked. A file ffprobe reads and finds no audio in is reported as before, without the "FFmpeg failed (-1):" prefix a failed job used to add. Cancelling a batch while a file is being probed now cancels it, instead of recording that file as having no audio.

## [1.25.4] — 2026-09-17

**Fixed**
- **The installer window is back.** The 1.25.2 and 1.25.3 disk images open as a plain folder holding only the app — no background, no layout, and no Applications shortcut to drag it onto. On the Mac they were built on, the Python that runs dmgbuild crashed on its first subprocess (it had been compiled against Xcode 27's macOS 27 SDK, on macOS 26.7), and a fallback added that day built a bare image instead while still reporting a styled one. The fallback is gone. `release.sh` now tests the interpreter before building anything, fails rather than ships an image without its layout, and checks the mounted image for it.

**Developer**
- **The bundled FFmpeg is repinned to r4: the same machine code as 1.25.3's r3, now rebuildable byte for byte.** r3 restored the `LC_UUID` load command, but its recipe could not reproduce it — the linker folds object-file timestamps into the UUID, so every rebuild differed in 48 bytes. `scripts/build-ffmpeg.sh` now sets `ZERO_AR_DATE=1`, keeping `LC_UUID` and reproducibility both, and refuses a binary without the load command. Parity against r3: 340 gates pass, every null residual at −inf.
- **`release.sh` can no longer publish half a release.** It checked only this clone's tags, so a version already tagged on GitHub passed, was built, notarized and pushed to `main`, and only then had its tag refused — which is how a second commit for 1.25.2 reached `main` with nothing tagging it. It now fetches the remote's tags first, stops when a local tag disagrees with one or the releases repo already has the version, and pushes the branch and the tag in one atomic push. The version and build-number bump is committed only after notarization and reverted on any earlier failure, where the build number used to be left in the working tree for the next run to trip over. It also checks the notarytool profile up front (`notarytool`, or `NOTARY_PROFILE`), and builds for `generic/platform=macOS`.
- Builds with Xcode 27 without warnings. Swift 6.4 flags main-actor code reached from `AudioProcessor` and from function values, and the pure helpers involved are now `nonisolated`.

## [1.25.3] — 2026-09-16

**Fixed**
- **FFmpeg runs on macOS 26.7 again.** From 1.17.1 the bundled `ffmpeg` and `ffprobe` were built without an `LC_UUID` load command — that is what made them reproducible — and dyld on macOS 26.7 refuses to load an executable without one, so processing failed there in every version from 1.17.1 through 1.25.2. The binaries are rebuilt with it (`ffmpeg-deps-8.0-audio-arm64-r3`).

## [1.25.2] — 2026-09-16

**Changed**
- **A bundled tool that is not executable is no longer run in place.** ClipHack checked only that `ffmpeg`, `ffprobe` and `yt-dlp` existed inside the app. It now requires them to be executable too, and otherwise runs a copy from its temporary folder with the permission set.

## [1.25.1] — 2026-09-13

**Changed**
- **The session's notes file records the file name, the cut and the source URL — nothing else.** The person and the notes are no longer written to it. They still go on the clip's row in the file list, and last as long as the row does.
  The file name is now written every time, including a name you typed yourself. It used to be left out as a repeat of the name just typed, but with the notes gone it is the only line saying which clip a cut belongs to. A side effect: the already-downloaded check now recognises a clip named by hand, which it could not before.
  The source URL stays because the file is matched on it — re-downloading a link replaces its block rather than adding a second, and a link whose clip is still on disk adds that clip instead of fetching it again.
  Nothing already in a file is taken out. Blocks an earlier version wrote keep their notes, including when the file is rewritten around a new download: the parser cannot always tell a free-form cut from notes, so stripping notes on the way out would take cuts with them.

## [1.25.0] — 2026-09-06

**Added**
- **Output channels can be set per clip.** Right-click a row and use *Output Channels* to put that clip on Stereo, Mono — Left or Mono — Right, or back on *Follow Settings*. It applies to the whole selection at once, and a clip that overrides the panel carries a badge beside its name.
  Channel handling was the one batch-wide setting that is really a property of the recording rather than of the run: mono output pans to the channel you name rather than downmixing, so a clip whose audio sits on the right came out silent in a batch set to Left. Getting a mixed set through meant two passes, because Process runs the whole queue rather than the selection — it is now one.
  Deliberately narrow: only channel handling can be overridden. Sample rate, ceiling, filters and loudness stay batch-wide, and a queue with no overrides behaves exactly as before. The override lives in the file list and is not written to the notes file, so it does not survive quitting.

## [1.24.1] — 2026-09-05

**Documentation**
- **The manual covers downloading, sessions and clip notes.** It had only ever documented the processing side, so the two controls furthest left in the window — the session menu and Add from URL — were the two it did not mention. Three new sections now cover the download form field by field, what switching session moves and why, and the shape of the session's notes file. The Interface section gains the two missing toolbar entries.
- **The manual is published.** GitHub Pages is enabled for the repo, serving `docs/` at [sevmorris.github.io/ClipHack/manual](https://sevmorris.github.io/ClipHack/manual/). It had been written and version-stamped by every release for months without being reachable anywhere.
- **Links to it from the README and the Help window.** Neither pointed at the manual, so finding it meant already knowing the URL.

## [1.24.0] — 2026-09-05

**Removed**
- **The clip list.** ClipHack no longer assembles a numbered list of a session's clips: the panel (⇧⌘L), the Copy List button (⇧⌘C) and the numbered export are gone. Nothing else about how a clip is recorded changes — the person, the notes, the cut and the source URL are still written to the session's notes file exactly as before, and that file is still folded together from any per-clip files an older version left behind. What is gone is only the reading side: the notes are now read in a text editor rather than in a panel.

**Fixed**
- **The app no longer claims each download gets its own folder.** That stopped being true in 1.23.1, but the download popover and the Help window still said it, and Help still described naming a download as naming "its folder". Downloads land flat in the session's folder, and the text now says so.

## [1.23.1] — 2026-08-24

**Changed**
- **Downloads land straight in the session's folder.** Each one used to be filed into a folder of its own, so that a clip's audio, its notes and whatever was rendered from it stayed together. None of that is true any more — notes moved to the session's own file, processed output goes flat beside it, and the source is trashed once processed — so the folder was left behind empty. It is no longer created.

**Fixed**
- **A clip can no longer be given another clip's audio.** yt-dlp skips rather than overwrites, so with flat filenames a download whose title matched one already in the session would silently resolve to that existing file. ClipHack checks a link against the session before downloading, so a skip at that point means a genuinely different clip sharing a title: it now stops with a message naming the file and asking for a custom name. Not reachable before, because filing each download into its own folder always left the flat name free.
- **The test suite no longer trips over itself.** Its scratch preferences suite had one fixed name while xcodebuild runs test classes in parallel processes, so one class's teardown could wipe another's settings mid-test. Keyed on the process now.

## [1.23.0] — 2026-08-24

**Changed**
- **One notes file per session, instead of one per clip.** A session keeps `HT_0379 2026-08-24/clips/HT_0379 2026-08-24.txt`, holding every clip in it, blocks separated by a `---` rule. Each block is the same shape as before — filename, entry, cut, source URL, a blank line between each — so nothing about how a clip reads has changed, only how many files it takes.
  Maintained rather than appended. ClipHack rewrites the file from what it holds, so a re-download or an edit replaces a clip's block instead of stacking a second one after it. That is why the per-clip files existed: the daily appending log this returns to grew a history that had to be pruned by hand. The name is recorded only when ClipHack chose it, exactly as before, but it now carries weight — in a shared file it is what ties a block back to a clip on disk, so the already-downloaded check works for auto-named clips and not for ones named by hand.
- **Existing per-clip files are folded in automatically** the first time a session is opened or a link is checked, in the order they were written and without duplicating a clip already recorded. The originals are left exactly where they are: they are your files, and a migration that deletes them has no undo. They are simply no longer read.

**Fixed**
- **An edit in the clip list could be written into the wrong clip.** The panel's fields were bound to a row's position, and reloading re-sorts the rows — Refresh, ⇧⌘C and switching session all reload. Typing after a reload therefore wrote into whichever clip had taken that slot, destroying what was there. Fields now follow the row itself.
- A clip dropped in from outside the session keeps its notes: the per-clip file beside it is still read when the session file has nothing for it.
- The 1.22.0 entry below was dated 2026-08-22; its tag is 2026-08-24.

## [1.22.0] — 2026-08-24

**Added**
- **A box for the cut.** The download popover takes a timestamp — `1:13 to :55` — beside the person, and writes it on its own line in the clip's notes file. It is deliberately kept out of the copied clip list, which stays one line per clip. The clip list panel shows it per row so it can be corrected later.

**Changed**
- **The notes file separates every element with a blank line**, so the source URL, the cut and the clip's entry each stand apart instead of running together.
- **A clip you name yourself no longer records its filename.** The line only repeated the name just typed. Nothing needs it to find the audio — the notes file already shares the clip's stem, which is what lookup falls back to.
- Sidecars written before this change still read correctly, and a cut sitting at the end of their notes is lifted into its own field. Files are migrated as they are edited rather than rewritten in bulk.

**Fixed**
- A clip with no recorded filename could resolve to its own folder rather than its audio, because appending an empty name lands back on the directory and that exists. Only reachable via the new hand-named form, and caught before it shipped.

## [1.21.1] — 2026-08-22

**Added**
- **The window title carries the session**, with the show folder as its subtitle — so which episode you are in is readable without opening a menu.
- **An existing setup is picked up on launch.** Before sessions, only the *output* folder pointed at an episode while downloads went to the shared default. That shape is now recognised and adopted, so upgrading lands you in the right session instead of showing a bare title bar and an empty clip list until one is chosen by hand. Deliberately narrow: only a folder actually named `clips` counts, so an unrelated output folder is never adopted.

**Fixed**
- **Choosing the episode as the show folder now resolves upward.** "Choose Show Folder…" took whatever was picked, so selecting `HT_0379 2026-08-24` rather than the show above it made the session menu list `ads`, `clips` and `recordings` as if each were an episode. A folder named like an episode, or holding a `clips` folder, is now understood as one and its parent becomes the show; a root already stored wrong is repaired on launch.
- **Episodes sort above everything else in the session menu.** A show folder also holds templates, shared assets and incoming audio, and sorting purely by name buried the episodes beneath them — `TEMPLATES` sat above `HT_0379`. Numbered episodes now come first, highest number first, with the rest following in reading order.

## [1.21.0] — 2026-08-22

**Added**
- **Saved sessions.** One episode is one folder, and the folder's name is the session title — `HT_0380 2026-08-24`. The toolbar menu lists every episode under the show folder, newest first, and switching to one points downloads, processed output, and the clip list at that episode's `clips` folder in a single move. New Session suggests the next episode number by reading the highest one already on disk and stamps today's date, then creates `<episode>/clips` and switches to it. The session name is also the window title.
  Nothing about a session is stored: it is read back from the folder path, so renaming or moving a folder in Finder cannot leave a stale record behind, and an episode folder made by hand shows up on its own. The show folder is adopted automatically the first time a session folder is chosen — it is simply the episode's parent — so there is no separate setup step.
  Pointing both the download and output folders at the episode is what makes the clip list genuinely per-episode rather than reading a scratch folder shared by every show, and it leaves an old episode still browsable months later.

**Fixed**
- **Applying a preset no longer moves the folders you chose.** `applyPreset` replaced the whole settings struct and restored only the output folder, so picking any preset silently reset the download folder back to `~/Music/ClipHack`. A preset says how audio is processed, not where files live; the download folder, the output folder and the show folder are all preserved now. Without this, switching preset would also have dropped you out of the current session.

**Developer**
- Preferences now persist through one overridable store, and the tests point it at a scratch suite. The test target builds real view models and assigns settings, which save on every change — so running the suite rewrote the real user's download and output folders. It no longer touches them.

## [1.20.0] — 2026-08-22

**Added**
- **A clip list.** Every clip in the download folder as one numbered list, ready to paste — `⇧⌘L` to edit it, `⇧⌘C` to copy it without opening anything. Lines come out as `1) TRUMP traveled to South Dakota…`: the name is capitalized on the way out, which separates it from the description without needing a dash. The notes file stores the name as typed, so a row edited later shows what you wrote rather than a shout. Rows are the clips' own notes files edited in place, not a document of their own: change a person or a description and it is written straight back to that clip's `.txt`. That keeps one source of truth, and it means the list survives everything the audio does not — a week of prep, quitting, processing, and originals being trashed — because the sidecars already outlive the files they describe. A clip whose audio is gone keeps its line, marked "audio removed". Scope comes from the download folder, so pointing ClipHack at an episode's folder makes the list that episode; there is no separate notion of a show to keep in sync.
- **A Person field in the download popover**, and a name read out of an X post's own text to fill it. Both shapes clips arrive in put the speaker first — `Trump: we're going to…` and `Trump traveled all the way to…` — so one rule covers both: the opening run of capitalized words, stopping at a colon or at the first word that isn't one, after any `BREAKING:` style marker is dropped. It abstains rather than guesses, leaving the field blank when no name reads confidently, because a wrong name looks correct and an empty field does not. The account that posted a clip is deliberately never used: aggregator accounts post most clips and are almost never the person in them.

**Changed**
- **The first line of a clip's notes is now its list entry** — `Person — what they said` — with every line below it left free for timings and scratch, exactly as before. The notes sidecar's format is unchanged and stays byte-compatible, since its body was always free text; nothing already reading those files has to change.
- The Notes box placeholder now says what its first line is for.

## [1.19.3] — 2026-08-20

**Interface**
- **A styled installer window.** The disk image now opens to a laid-out window with the app, an arrow, and the Applications folder, instead of a bare list of two icons.

**Developer**
- The ffmpeg process machinery — watchdog, capture, cancellation, and telling a crash from a cancel — is now one file shared verbatim with the sibling app repos rather than a copy in each. That is the code whose drift produced the two crashes fixed in 1.19.2: the hardening had existed in WaxOnWaxOff for months and never reached here. No behavior change; what a timeout should be and what the output means stay in ClipHack's own runner.
- The DMG tooling is likewise byte-identical across repos, and `release.sh` now refuses to publish when a shared file has diverged from its siblings.

## [1.19.2] — 2026-08-20

**Fixed**
- **Two latent crashes in the FFmpeg runner.** Terminating a process that never launched raises an Objective-C exception Swift cannot catch, and two paths could do exactly that. The watchdog was armed before the process started and was never disarmed when a launch failed, so a missing or unlaunchable ffmpeg left a timer that fired at a dead handle fifteen minutes later. Cancelling a job before its process started did the same thing immediately. Both call sites are now guarded by a flag set only once the process is genuinely running.
- **An ffmpeg crash no longer reports itself as a cancellation.** Every signal-terminated child was surfaced as `CancellationError`, so a real crash — a segfault, an out-of-memory kill — silently aborted the batch with no error shown anywhere. Crashes, timeouts and genuine user cancellations are now told apart. The distinction needs an explicit flag because FFmpeg catches SIGTERM and exits normally with code 255, so the termination reason alone cannot identify who killed the process.

**Documentation**
- **The limiter is described accurately.** 1.19.0 removed the 2× oversampling, which leaves `alimiter` running at the native sample rate — where it constrains *sample* peaks, not true peaks. Six places still promised true-peak limiting, and the theory document contradicted itself inside one section: "prevents any sample from exceeding the configured ceiling" in one paragraph, "uses `alimiter` for true peak control" two paragraphs later, directly under a heading explaining why those differ. Measured with the bundled ffmpeg on a quarter-sample-rate test tone: in at +0.41 dBTP, out at −0.14 dBTP against a −1.0 ceiling, because the limiter never engaged. No processing changed — ClipHack is a prep tool rather than a delivery step, and a fraction of a dB of overshoot on a clip headed into a mix costs nothing. Corrected in the README, the manual, the theory document, and the app's own Ceiling caption, tooltip and Help text.

## [1.19.1] — 2026-08-19

**Documentation**
- Concurrency documentation updated to describe the `cores - 1` scaling introduced in 1.19.0. No code changed.

## [1.19.0] — 2026-08-19

**Performance & Core Processing**
- **Concurrency Scaling:** Batch jobs now scale up to `cores - 1` parallel jobs. The previous 8-core hard cap artificially limited throughput on larger Apple Silicon machines.
- **Filter Graph Fusion:** When loudness normalization is enabled, the second pass (linear gain) and the true peak limiter are now combined into a single, fused FFmpeg filter graph. This eliminates an intermediate WAV file write and read, significantly speeding up the pipeline.
- **Limiter Simplification:** ClipHack now uses a standard sample-rate peak limiter instead of a 2x oversampled limiter. Since ClipHack is an edit-prep tool and does not require delivery-grade true-peak compliance, dropping the oversampling saves significant processing time.
- **Disk Space Preflight:** Reduced the temporary disk space requirements from 5x to 3x the input size to reflect the leaner processing pipeline.

## [1.18.0] — 2026-08-13

- **Trash Originals** — a new setting, on by default: once a file's processed output is written, its source file moves to the Trash. Trash rather than delete, so a result you don't like stays recoverable from the Finder. The output is confirmed on disk and non-empty before anything is moved, and a file that fails to process always keeps its original. Sources are left alone — with a notice on the run summary — when the volume has no Trash. The setting is not part of presets, so switching preset never changes what happens to your files. Note that reusing a download link whose clip has been trashed fetches it again, since "already downloaded" detection looks for the clip's audio
- Fixed the Help window showing literal `**asterisks**` around **Save Current Settings…** and **Delete Preset** instead of rendering them in bold

## [1.17.1] — 2026-08-10

- **`scripts/build-ffmpeg.sh`** — builds the pinned audio-only ffmpeg/ffprobe from SHA-256-verified upstream source (FFmpeg 8.0 + LAME 3.100), with fail-closed gates asserting the binaries execute, carry no `--enable-gpl` / `--enable-nonfree` / `--enable-version3`, link libmp3lame, have no non-system dynamic dependencies, and target the project's deployment target. ClipHack can now produce its own Corresponding Source rather than relying on a third-party build
- **The bundled FFmpeg is now built by this project.** The pin moves from mirrored WaxOnWaxOff artifacts to binaries produced by ClipHack's own `scripts/build-ffmpeg.sh`, so the Corresponding Source recipe covers exactly what ships. The build is **reproducible** — two runs on the same toolchain produce byte-identical binaries, so the pinned SHA-256 can be verified independently rather than taken on trust. Verified equivalent to the previous pin by `parity-check.sh`: 340 gates, all PASS, every null residual `-inf`
- **`scripts/parity-check.sh`** and **`scripts/parity-corpus-gen.sh`** — old-binary vs new-binary parity over a generated corpus, running the app's real multi-pass pipeline (mono extract → high-pass/all-pass → mirror-padded dynaudnorm → two-pass loudnorm → 2× oversampled limiter → dithered downsample) as separate stages, exactly as `AudioProcessor` runs it. Gates on null residual, LUFS, true peak, format, and sample count with frozen thresholds and PASS/FAIL/INCOMPLETE states, where INCOMPLETE never counts as a pass. Verified against an independently built binary: 340 gates, all PASS, every null `-inf`

## [1.17.0] — 2026-08-10

- **Switched to an audio-only LGPL FFmpeg build.** The previous pin was a third-party GPL build (OSXExperts.NET, linking x264/x265/libvidstab). Its assets were withdrawn from distribution because the exact Corresponding Source for that build could not be obtained, so the GPL obligations that come with distributing it could not be met — which also left `fetch-ffmpeg.sh` returning 404, making the project unbuildable from a clean checkout. The replacement is built from pinned, SHA-256-verified upstream source with no `--enable-gpl`, no `--enable-nonfree`, no `--enable-version3`, and no video or image libraries; libmp3lame is the only external library, and full Corresponding Source is available. Output is **bit-identical** to the old build across ClipHack's processing chain, with matching loudnorm measurements. Bundled binaries drop from 51.5 MB to 21.9 MB each
- The pinned FFmpeg binaries are now mirrored in ClipHack's own releases repo, so building no longer depends on another project's release lifecycle

- **One folder per download** — each clip now lands in its own folder named after the file (`Some Title/Some Title.m4a`) inside the download destination, so its audio, notes, and processed output stay together. A repeated title gets `-2`, `-3`, … rather than overwriting the earlier download
- **Save clip list** is now **Save clip notes** — instead of appending to a daily `clip-list-YYYY-MM-DD.txt`, each clip gets its own `Some Title.txt` beside the audio. The file body is unchanged (file name / notes / source URL), so concatenating the sidecars reproduces the old clip-list format. Existing clip lists are left alone; the preference carries over
- The download popover's **Notes** box is now resizable — drag the grip in its bottom-right corner, and the height is remembered across launches
- **Notes survive the session** — they're read back from the clip's notes file whenever it is added, so a clip re-added days later still knows what it is, and they're shown under the file name in the list (point at them for the full text)
- **Folder drops** — dropping a folder adds every audio file inside it, at any depth, so one clip folder or a whole show's worth can be added at once. Dropping the same file twice no longer doubles the row
- **Cross-session duplicate downloads** — downloading a link you already used adds the clip you have instead of fetching a second copy under a `-2` name. ClipHack reads the notes files in the destination, so it works in a new session days later; deleting a clip's audio lets the link download again

## [1.16.3] — 2026-08-04

**Developer**
- Swift 6 concurrency warnings cleared in `KitBundle` and `YtDlpService`. The project still builds in Swift 5 language mode; these were the diagnostics that become hard errors under Swift 6.
- The README was rewritten to the ASD-STE100 simplified-English standard.

## [1.16.2] — 2026-07-29

**Interface**
- The Notes field in the download popover grows with its content, from four lines up to twelve, instead of staying fixed at four.

## [1.16.1] — 2026-07-20

- Fixed file-browser rows sometimes needing repeated clicks to select (a double-click gesture on each row was intermittently swallowing single clicks)
- Rename is now right-click → Rename… or select + press Return (Finder-style); double-click no longer renames

## [1.16.0] — 2026-07-06

- **Configurable download destination** — pick any folder for downloaded audio from the "Destination" row in the Add-from-URL popover; the choice is remembered for future downloads. Defaults to ~/Music/ClipHack, so nothing changes until you choose a folder. If a chosen folder is missing at download time (moved, deleted, drive unmounted), ClipHack asks for a new one rather than silently falling back

## [1.15.2] — 2026-07-06

- X-post Notes auto-fill now triggers when you paste a link straight into the URL field (⌘V), not only when it arrives by drag-and-drop, clipboard prefill, or pressing Return
- Changing the URL to a different X post now refreshes Notes with the new post's text instead of leaving the previous post's text behind — while notes you've typed or edited yourself are still never touched

## [1.15.1] — 2026-07-05

- The **Add from URL** download popover no longer closes when you click outside it. It stays open through typing, a failed download (so the error stays visible for a retry), and idle/prefilled states — closing only on a successful download or its new Close (✕) button

## [1.15.0] — 2026-07-05

- X/Twitter post links dropped or pasted into the download popover auto-fill Notes with the post's text (best-effort; silently skipped if unavailable, and never overwrites text you've typed)

## [1.14.1] — 2026-07-04

- Updated app icon (no functional changes)

## [1.14.0] — 2026-07-04

- **Download from URL** — paste or drop a web link (toolbar button, ⌘L) to pull a clip's audio into the file list. yt-dlp is bundled and pinned (official universal2 standalone, signed with hardened-runtime entitlements at release) — no external install. Video sources are saved as audio only (native codec, no re-encode) into `~/Music/ClipHack`
- Optional custom file name for downloads — stem only, sanitized, auto-uniquified against the download folder
- Optional per-download notes, kept on the file row
- **Save clip list** — appends file name / notes / source URL to a daily `clip-list-YYYY-MM-DD.txt` next to downloads. Entries are a point-in-time log and are not rewritten when a file is renamed later (by design)
- **Rename** any file-list row (right-click → Rename…, or double-click) — renames on disk; stem only, extension fixed. Busy rows (analyzing/processing) refuse rename; name collisions are rejected, not auto-suffixed
- Duplicate-URL downloads select the already-added row instead of re-downloading
- Fixed a macOS 15 abort when view models deallocate (back-deployed isolated-deinit runtime bug; opted affected deinits out of MainActor isolation)

## [1.13.0] — 2026-06-11

**Structural**
- **Releases moved to a separate public repository.** `release.sh` now distinguishes a private source repo, which holds the tags and the code, from a public `ClipHack-releases` repo, which holds the DMG artifacts. `UpdateChecker` queries the public repo, so the in-app updater keeps working once the source repo is private.
- The Pages publication step was dropped along with the hosted manual site.

## [1.12.0] — 2026-05-31

- Apple Silicon only (`arm64`); README and docs aligned with bundled FFmpeg
- CI workflow (macOS 15, Xcode 16.4, arm64 tests)
- High-quality resampling (`filter_size=512`), triangular HP dither on final export, `-map_metadata 0`
- Skip loudnorm pass 2 on silent/near-silent sources; ffprobe audio-stream validation
- Update checker: app `v*` tag filter with GitHub fallback list
- Re-process warning for `*clipped*.wav` outputs; output-directory fallback notices
- Cancel in-flight processing on app quit
- **Zoom 48 kHz** built-in preset
- Expanded unit and FFmpeg integration tests
