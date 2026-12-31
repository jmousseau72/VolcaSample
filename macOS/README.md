# VolcaSample for macOS

Native SwiftUI application targeting macOS 14 and later (version 0.1.0). VolcaSample reads, edits, creates, imports, previews, saves, exports and transfers sample libraries and patterns for the KORG Volca Sample 2 over USB MIDI. It uses CoreMIDI for communication, AVFoundation for local audio, and its own theme, with System, Light, Dark and Onyx appearances and support for Increase Contrast.

## Run locally

Install Xcode with the macOS SDK and XCTest. Open `VolcaSample.xcodeproj` in Xcode and run the VolcaSample scheme, or create a local application bundle from the repository root:

```sh
./macOS/build-app.sh
open build/macOS/VolcaSample.app
```

The script uses the release configuration and signs the application bundle ad hoc for local use. If the standalone Command Line Tools are selected and XCTest is unavailable, select the installed Xcode toolchain for the command with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. See [build instructions](../docs/BUILD.md#build-the-native-macos-app).

Run the tests with `swift test --package-path macOS`. All 94 tests passed for this milestone. They cover identification, stale echoes, fragmented SysEx, MIDI 1.0 Universal MIDI Packet framing, endpoint pairing, KORG 7-bit packing, catalog and PCM reads, sample conversion and editing, library archives, blank pattern initialization, part and step editing, preview effects, WAV mixes and stems, MIDI export/import and verified device writes. The automated suite uses generated fixtures and simulated transfers, so it can run without a connected Volca. See [native macOS validation](../docs/TESTING.md#native-macos-validation) for physical device checks.

## Quick start

1. Connect the device and choose **Receive**. Save a separate complete library with **File → Save Library As…** when downloading finishes. Or use **New Library** to start with empty slots, or **Open Library…** to work offline from an existing `.vlcspllib` archive.
2. In **Samples**, choose **Import Audio** to convert new sounds, and use the waveform and **Edit** controls to prepare them.
3. In **Patterns**, choose **File → New Pattern…** to compose from scratch or **File → Import MIDI…** to convert an existing DAW composition. Select a destination, assign samples, edit the grid and audition with the local transport.
4. Save your edits locally. If working from a local archive, use **Compare** when connected. Review the staged changes, then choose **Send** on any screen. It sends all changed samples first, then all changed patterns. Songs are never sent.
5. In **Song**, chain patterns into an arrangement. See [Arrange songs](#arrange-songs).
6. Use the export commands in the File menu for DAW-ready WAV files or MIDI, one at a time or as a batch.

| Keyboard shortcut | Action |
| --- | --- |
| Command+O | Open a local library |
| Command+D | Read from Volca |
| Command+R | Refresh MIDI ports |
| Command+S / Shift+Command+S | Save library / save a separate copy |
| Option+Command+S | Save song |
| Command+? | Open the help guide |
| Space / Command+Period | Toggle playback / stop preview |
| Command+Z / Shift+Command+Z | Undo / redo the selected pattern edit, or the last song edit in **Song** |
| Command+C / Command+V | Copy / paste a whole pattern in **Patterns** |
| Left / Right, Up / Down, Home / End | Select a song section |
| 0 to 9 | Choose a pattern by number, such as 7 or 12, for the selected section or the end of the song |
| Minus / Plus | Change the repeats of the selected section |
| Option+arrow key | Move the selected section |
| Delete | Remove the selected section |

The Volca has 200 addressable sample slots and 16 stored patterns, each with ten parts and up to 16 active steps. Pattern creation and MIDI import target existing pattern slots in the working library. Device writes require an explicit transfer confirmation.

## Hardware check

1. Turn on the Volca Sample 2 and plug in its USB cable.
2. Open VolcaSample. The app enumerates MIDI input and output ports and attempts the KORG identification exchange automatically when a single matching pair appears.
3. Choose **Device** to inspect the MIDI channel and connection diagnostics.
4. Choose **Receive** or press Command+D. The catalog reads all 200 sample headers and 16 patterns first. Browse sample names and slot numbers, duration, level, speed and size, or inspect the 10-part pattern grid.
5. Audio downloads follow the catalog. Select a sample with audio received to see its traditional filled, signed PCM waveform. Malformed or incomplete replies are retried up to three attempts, with a fresh identification exchange after a timeout. Unavailable audio is labelled in the sample list. Use **Retry Missing Audio** from the Device menu to try those samples again. A cancelled or failed audio pass keeps the catalog and already received audio in memory.

The implemented SysEx commands include identification, sample-header read, sample-audio read, individual pattern read, sample header and audio writes, and individual pattern writes. The app validates model, channel, slot, reply length, packed data and pattern format. The audio pass rechecks each sample header before accepting its PCM.

Hardware smoke test on Apple Silicon: hot-plugging a physical Volca Sample 2 exposed `volca sample IN` and `volca sample OUT`. The model replied on channel 1. The app also identified it again after a temporary additional virtual MIDI pair disappeared and after pressing Check Connection.

## Save and open local libraries

- Choose **File → Save Library** (Command+S) or **Save Library As…** (Shift+Command+S). A complete `.vlcspllib` file includes all 200 slots (including empty ones), the original PCM and sample name, level and speed, and all 16 raw pattern records. Saving requires complete sample audio and is separate from sending changes to the Volca.
- Choose **File → New Library** to work offline from 200 empty sample slots and 16 blank patterns.
- Choose **File → Close Library** to return to the first screen. Unsaved changes prompt to save first. That screen lists the five libraries you used last; click one to open it.
- Choose **File → Full Backup…** to save the library, the open song, saved songs in the same folder as the library or open song, and WAV and MIDI copies in a new dated folder. Restore by opening the library and songs from that folder.
- Choose **File → Open Library…** (Command+O) to browse, edit and audition a local library without the Volca connected. The window title, shown in the Window menu, names the working file, and a dot in the close button marks unsaved edits. Opening another library, reading the device or quitting with unsaved edits prompts to save first. A complete library read from the Volca counts as unsaved until it is saved to a file.
- The format is the KORG Volca Sample 2 ZIP/XML format used by the original Windows and web versions. Stored and deflated ZIP entries are supported. The reader checks entry names, lengths, CRCs, metadata MD5 checksums and complete slot/pattern counts. Sample author/comment and pattern comment fields from existing archives are preserved. Saving verifies the encoded contents and writes atomically.
- A library opened from disk can be compared with a connected Volca using **Compare**. Sample and pattern differences identified by the read-only comparison are staged until you choose **Send**. A slot that is empty in the library is cleared on the Volca.

Hardware and file validation: the complete 151-sample library was saved via the native Save dialog and reopened from Finder. An independent ZIP and XML check confirmed 200 slot records, 6,249,586 PCM bytes, 16 raw patterns, every MD5 and ZIP CRC, and the original complete-library PCM SHA-256 fingerprint. Pattern preview ran from the reopened archive. A full comparison of the reopened file with the connected Volca found zero sample or pattern differences.

## Local audio previews

- In **Samples**, selecting a sample with downloaded audio auditions it automatically. Turn off **View → Audition on Select** to browse quietly. A speaker shows beside the name of the sample that is playing. Use the play button or double-click an occupied sample to hear it again. The waveform playhead and time readout follow playback.
- In **Patterns**, select a pattern and press **Play** or choose **Play Pattern** in the context menu of its pad. Click the tempo to set it from 40 to 240 BPM (120 BPM by default) and enable or disable looping. With looping on, selecting another pattern during playback starts that pattern, from its first step, when the current one reaches its end. A line in the pattern grid marks the running step.
- Both views share play, pause, resume and stop. Volume and reverb are in **Playback → Preview Levels…**. The part editor has the same reverb amount, dimmed while Reverb is off. Press Space to toggle playback and Command+Period to stop.
- **Device → Sync Tempo to Volca**, or **Sync tempo** on the Device screen, sends MIDI timing clock (24 per beat) at the tempo set in Patterns and Song. It sends no Start, Stop or Continue. The Volca follows it when its MIDI Clock Src is Auto, the factory setting. The clock rests during every exchange with the Volca. The Volca cannot store a tempo: KORG's MIDI implementation has no field or message for it.
- The audio output stays open for 30 seconds after a preview ends or pauses, so the next one starts without a delay. Stopping playback releases it at once.

Previews render downloaded PCM locally through AVFoundation at 48 kHz stereo. The pattern mixer follows saved step hits, skipped steps, part mute, sample speed, pitch, level, pan, amplitude envelope, start and length, reverse, looping, motion and trigger delay.

The mixer applies a bipolar pitch envelope on each note, a variable two-pole hi-cut filter on each voice, and a damped stereo digital reverb on parts whose Reverb flag is enabled. Speed, pitch intensity and hi-cut motion are interpolated across the four stored points per step. Pitch attack and decay motion are evaluated when each note starts. The **Reverb** slider in **Preview Levels** sets the global wet/dry balance for preview playback, remembers the local preference, and affects only reverb-enabled parts. Reverb persists across loop boundaries and decays after a one-shot pattern finishes.

The exact DSP curves are unpublished. The preview uses approximate pitch depth (up to two octaves in either direction), envelope timing, logarithmic filter cutoff and stereo reverb. Preview tempo and reverb mix are local settings. See the [KORG Volca Sample 2 owner's manual](https://cdn.korg.com/us/support/download/files/f1a4d55aaf79955cf400a28da7080a7f.pdf) for the hardware controls.

The effects tests verify pitch-rate changes in both directions, four-point motion interpolation, hi-cut frequency attenuation, per-part reverb routing, loop continuity, pause and stop, and tail decay. An optimized render of all 16 patterns in the saved library produced 6,144,000 finite stereo frames across dry and wet playback runs, with reverb affecting all 12 populated patterns.

## Arrange songs

- **Song** shows each section as a dot with its pattern number, 16 to a row. The 16 rows hold the longest possible song. Choose a pattern pad or type its number to add it to the end, at the **+**. Click a section first and the pad or number changes the pattern of that section instead. To insert, use the context menu of a pad. A circle on a pad marks a pattern that has hits. A section is one pattern and how often it repeats, from 1 to 64 times. A song holds up to 256 sections. Drag a section to move it. Its context menu can change its pattern, duplicate or remove it.
- **Play** starts at the selected section. Selecting another one while the song plays or is paused moves the playhead there.
- The song and **Patterns** share one tempo, from 40 to 240 BPM. It is saved with the song, and opening a song restores it. A skipped step takes no time, just as in Patterns, and a fully skipped pattern plays as 16 silent steps. Sounds ring on into the next section unless the part changes its sample there or is muted.
- A song stores pattern slots, not copies. Editing a pattern changes every section that uses it.
- The colored dot is where the song is: it follows playback, and edits go there. While the song plays, a ring runs around it once for each pass of the pattern. Beside Play, the small buttons stop, go to the previous section, and go to the next section. Pause keeps the exact place. Stop keeps the section, and pressing it again goes back to the first one.
- A new song starts with a random name. Click the name to type your own, or the dice for another random one.
- **File → Save Song** (Option+Command+S) writes a separate `.volcasong` file, because the KORG library format has no place for songs. Keep it with the library it was made from. Each song stores the ID of its library and the app warns when another one is open. The ID is written at the end of the first pattern's comment in the `.vlcspllib` file, and copies of a library keep it. Songs saved before this are compared by pattern name.
- The Volca has no song mode that VolcaSample can write to, so songs are never sent to it.

**File → Export Song** has four commands:

| Command | Result |
| --- | --- |
| Mix WAV… | One 48 kHz, 16-bit stereo file of the whole song. |
| Part Stems… | A folder of ten 48 kHz, 32-bit float stereo files, all the same length. Together they give the mix before clipping. |
| MIDI Song… | One format 1 file with a tempo track, ten part tracks and a marker at each section. |
| MIDI Parts… | A folder of ten format 0 files, all as long as the song. |

## Export WAV files

- In **Samples**, select an occupied slot and use **File → Export Sample** or **Export WAV** in its context menu. Choose **Preview (level and speed)** for 48 kHz, 16-bit mono PCM with the current sample's level and playback speed applied. Choose **Source PCM** to export the edited source audio at its native 31,250 Hz, 16-bit mono format with every PCM byte preserved.
- In **Patterns**, select a pattern and choose **File → Export Pattern → Mix WAV…** or use the context menu of its pad. The export renders one full pass of the active steps at the selected preview tempo, followed by the reverb decay tail when audible. The 48 kHz, 16-bit stereo mix uses the same mixer, part parameters, motion and effects as local playback, including the current reverb mix.
- Choose **File → Export Pattern → Part Stems…** to create a folder of ten numbered, time-aligned 48 kHz, 32-bit float stereo WAV files for the selected pattern. Each stem contains its part's sample playback, panning, envelopes, filtering, motion and individual reverb contribution at the current preview tempo and mix. Muted, unused and empty-slot parts render as silence. Every stem starts at the first frame and has the same length, with three seconds of tail space when reverb is used. Import the ten files at the same timeline position in a DAW. Their combined signal reproduces the preview mix before final output clipping and monitoring volume.
- Choose **Batch WAV Export…** in the File menu to export a complete library. Select a destination folder and the sample format (preview or source PCM). VolcaSample creates a new named folder containing **Samples** and **Patterns** subfolders, with numbered WAV files for every occupied sample slot and all 16 pattern slots. A fully skipped pattern exports as one silent 16-step cycle. Every pattern uses the chosen preview tempo and reverb mix.
- Enable **Include 160 pattern stems** in the batch dialog to also create a **Stems** subfolder containing a separate ten-stem folder for each of the 16 patterns. Batch export reports the current file and overall progress, supports cancellation, and shows the completed folder in Finder. An incomplete library must finish downloading first. The finished folder is published only after every WAV succeeds, and repeated exports use numbered folder names to preserve previous exports.
- WAV exports use the current working library, including staged changes. The preview volume is a monitoring control. Exported audio uses the mixer level before that volume control. Export renders in a separate mixer in the background, with cancellation and atomic file replacement.

## Export MIDI files

- In **Patterns**, select a pattern and choose **File → Export Pattern → MIDI Pattern & Parts…**. Select a destination and note mapping. Each new folder contains a standard MIDI format 1 file with a tempo/conductor track and ten named part tracks, and a **Parts** folder with ten standalone format 0 MIDI files. Choose **Batch MIDI Export…** in the File menu to create these sets for all 16 patterns (176 MIDI files).
- **Sampler tracks** use channels 1–10, with MIDI note 60 as the root for a DAW sampler. Part speed and recorded speed motion at the onset determine the nearest semitone, part level and recorded level set note velocity (minimum 1), and pan is written as CC 10. The Volca's part-channel layout is documented in the [KORG multi-channel MIDI chart](https://cdn.korg.com/us/support/download/files/c19d48a599794ff64a25b553e951c2fb.pdf).
- **Drum rack** uses channel 10 and fixed notes 36–45 for parts 1–10, retaining the rhythm and velocity for pad-based instruments. Both mappings name parts by sample slot and sample name and include the selected preview tempo, 4/4 time signature, active-step timing and trigger delay. Notes use sixteenth-note gates, shortened at the next trigger or sequence end. Muted parts produce empty tracks. Programmed triggers for unused sample slots remain editable MIDI notes.
- MIDI encodes sequencer events at 960 ticks per quarter note, with the active steps compressed just as in WAV preview playback. Every part has the same end-of-track tick. An entirely skipped pattern exports a silent 16-step cycle. MIDI includes no sample audio, pitch envelope or audio DSP; use the WAV samples and stems for the rendered sound. The MIDI exporter only requires pattern and sample catalog metadata, and cancellation leaves previous exports intact.

## Import MIDI patterns

1. Read or open a Volca library and select the destination in **Patterns**. Choose **Import MIDI…** (in the File menu and the context menu of a pattern pad), then select a Standard MIDI File exported from a DAW. Format 0 and 1 files with quarter-note tick division are supported, including running status. Embedded MIDI and SysEx messages are parsed or skipped locally and never transmitted.
2. Choose **Sampler tracks** to group notes by MIDI track and channel, including melodic note pitches. Choose **Drum notes** to map each track/channel/note combination to a separate Volca sound. Assign up to ten lanes to the ten parts, select occupied sample slots, and set the sampler root note (60 by default). The importer recognizes part and slot names produced by VolcaSample's MIDI export.
3. Choose **Preserve timing** for sub-step trigger delay, or **Quantize to 1/16** for straight sixteenths. Select the first 16-step section, starting destination slot, and number of consecutive sections to import. A long sequence can be imported in successive selections. The preview shows the first selected section and reports any collisions, omitted notes, timing adjustments or pitches beyond ±24 semitones. Conflicting triggers in a single part/step keep the highest-velocity note.
4. The conversion replaces the selected pattern names, active steps, hits and recorded motion. Velocity, CC 10 pan, trigger delay and sampler pitch are encoded in the Volca's per-step motion data. Imported sections use the first destination's base part sound settings and the chosen sample assignments to keep their sound consistent. The importer uses the first MIDI tempo for local preview if requested. The hardware pattern contains no tempo map, note gates, pitch bend or arbitrary DAW automation.
5. Choose **Stage pattern** or **Stage patterns**, audition and edit them, and save the working library if desired. Each destination has its own undo history. With a connected Volca, **Send** preflights and verifies each changed pattern byte for byte. If a local archive is open, use **Compare** first to establish the device baseline. Sample assignments refer to existing device sample slots, so transfer any staged samples separately.

## Import, edit and transfer samples

1. Read the device or open a local library. In **Samples**, choose **Import Audio** or drop one or more local audio files into the import area to convert them into free slots in ascending order. The native macOS audio decoder supports common formats such as WAV, AIFF, FLAC, MP3 and M4A/AAC. The selected slot also has **Replace** or **Import here** for a specific destination. Dropping a single file on a sample in the list replaces that sample. The converter automatically downmixes and resamples to 31,250 Hz, mono, signed 16-bit little-endian PCM. Files already containing compatible PCM retain their exact samples. Conversion runs in the background, reports each file, and checks the remaining device capacity. A batch is staged only after every file succeeds.
2. Select a sample and choose **Edit** to rename it, trim by source PCM frames, adjust level and speed, reverse, or normalize the selected audio. Audition the edited result before applying it. Use **Clear Slot** in the sample context menu to stage an empty slot.
3. Staged changes are marked in the sample table and used for local sample and pattern previews. **Discard Changes** restores the last downloaded or verified versions. The current working library is held in memory for the session.
4. Choose **Send** and review the listed sample slots and patterns. Every changed pattern is checked for conflicts before the first sample is written. The writer checks all 200 headers for capacity, checks the current contents of each affected slot against its original, then sends only staged samples. A replacement is acknowledged as a header (`4E`) followed by its PCM (`4F`). Clearing a slot sends an empty header. The complete resulting sample is read back and compared. The uploader uses the existing 130-second PCM storage budget and sends size-reducing changes first.
5. **Stop after current write** lets a started write and verification finish before stopping. Verified changes are removed from the staged list. Unverified slots are flagged after a failure, and the local staged samples remain available. If a slot has changed externally or a partial write cannot be matched, discard the affected staged change and read the device again before proceeding.

## Edit and transfer patterns

- Choose **New Pattern…** in Patterns to create a blank sequence. The editor defaults to an unused pattern (empty, still named New Pattern or Init Pattern) when available; choose any of the 16 destinations, give it a name, choose 1–16 active steps, and assign samples to all ten parts. Initial assignments use the Volca's default kit slots when occupied and fall back to the available sample library. Creating the sequence clears hits and recorded motion, enables all parts, and initializes their sound parameters, preserving the destination's reserved bytes. The new sequence is selected in the grid for editing. Undo restores the previous pattern, including its sound settings and motion.
- In **Patterns**, click a grid cell to add or remove a hit. Click a step number to enable or skip that step globally, and mute or unmute a part in its editor or its name's context menu. Click the pattern name, or **Rename**, to edit it in place. **Clear row** removes the hits, sound edits and recorded motion of the selected part. **Clear all** does this for every part and turns skipped steps back on. Both keep the sample assignments. **Copy Pattern** and **Paste Pattern**, in the Edit menu and a pad's context menu, replace one pattern with a copy of another, including its name and samples.
- Click a part's name to hear its sample. Use the sliders button after the name to edit its sample assignment, level, pan, chromatic or continuous speed, amplitude and pitch envelopes, sample start/length, hi cut, trigger delay, and loop/reverse/motion/reverb flags. Recorded motion curves and reserved sequence bytes are retained. Base parameter changes can be overridden by recorded motion.
- Changes are staged in the working library, can be saved with Command+S, and can be undone or redone per pattern (Command+Z and Shift+Command+Z). Local preview follows edited steps and part settings while retaining the current step phase.
- Choose **Send** to review the staged sample slots and pattern numbers. Patterns follow once every sample is verified. If a sample fails or you stop the transfer, no patterns are sent. The app preflights every affected pattern against the device baseline, then sends each 7,936-byte sequence as KORG SysEx `4D`, waits for transport completion and acknowledgement, and reads the complete pattern back. A successful exact readback marks that pattern verified. Patterns reference sample slot numbers, so transfer any necessary staged samples separately.

Hardware validation: the saved library was compared with the Volca and all 16 patterns matched. A part-level edit to pattern 16 was applied and undone locally. A single hit was added, and the complete 7,936-byte sequence was written to the Volca and verified by readback. Undo restored the original hit mask, and a second verified transfer restored the pattern. An independent read of pattern 16 returned the same SHA-256 fingerprint as the original pattern in the saved archive.

MIDI import hardware validation: an exported pattern with 40 notes across nine parts was imported into empty pattern 16, previewed and sent to the instrument. The app verified the entire pattern readback. A separate MIDI read confirmed the stored name and hit mask. The original initialization pattern was restored, and its full SHA-256 fingerprint matched the backup.

New-pattern hardware validation: the creation sheet initialized a new eight-step pattern, selected a different sample for part 1, and allowed a diagnostic trigger to be added directly in the step grid. After local audition, the pattern was uploaded into slot 16. An independent read of all 7,936 bytes matched the expected sequence fingerprint, including the sample assignment and active-step mask. Undo and a second verified write restored the original pattern byte for byte. Creating a blank sequence over a populated pattern and undoing it locally also restored the original 40 hits and part settings. The saved library remained intact.

Large upload timing: CoreMIDI's own SysEx sender (`MIDISendSysex`) holds the Volca to 3,125 bytes/second, the speed of a MIDI cable, so one second of audio took about 23 seconds. The uploader now sends 256-byte packets itself at 40,000 bytes/second, which is about 1.8 seconds for one second of audio. On a physical Volca Sample 2, random PCM of 1 to 10 seconds was written to an empty slot at 6,250 to 100,000 bytes/second and read back exactly each time; the instrument itself accepted up to about 65,900 bytes/second. The acknowledgement timer starts after the last packet. An acknowledgement received before that is retained. If only the final acknowledgement is lost, the app re-identifies the device and compares the full sample readback before accepting the upload. The Volca can answer *busy* for a moment after storing or clearing a sample, so that answer is retried. A failed header acknowledgement or partial transmission is still treated as a failure.

The reported timeout in slot 150 was recovered by reading all 93,750 PCM bytes and comparing them with a fresh conversion of the original local WAV. They matched exactly. To validate that earlier fix, a 2-second stereo WAV was automatically converted and uploaded to empty slot 151. CoreMIDI completed the 142,868-byte SysEx audio message in 46.24 seconds (zero bytes remaining), the instrument acknowledged it with status `23`, and all 125,000 converted PCM bytes matched the readback. The diagnostic slot was then cleared and verified. Full reads before and after the test each returned 151 samples (6,249,586 PCM bytes) and 16 patterns with identical complete-library PCM SHA-256 fingerprints.

Hardware validation: a 48 kHz stereo diagnostic WAV was imported into empty slot 150, converted to 31,250 Hz mono, renamed, trimmed to 11,000 frames and reversed. The Volca acknowledged both writes and the complete 22,000-byte PCM readback matched. The slot was cleared and verified. A subsequent complete download returned all 150 original samples, 6,155,836 PCM bytes and 16 patterns, with the original PCM SHA-256 fingerprint.

## USB SysEx framing recovery

On the tested Volca Sample 2 and macOS 27.3, long sample replies sometimes contain extra end-of-SysEx (`F7`) markers before the declared data has finished. A receive trace showed one start marker, the premature markers, further 7-bit payload, and the final end marker. The sample header supplies the PCM length, which determines the expected encoded reply length using [KORG's MIDI implementation](https://www.korg.live/us/support/download/manual/0/867/4951/).

The receiver now defers an early end marker only after matching the complete expected KORG data-reply prefix, including channel, command and slot. It continues collecting the original payload until the expected length and final terminator arrive. A new start marker resets the accumulator, and standard short status replies retain their normal framing. Genuine incomplete replies still time out and are retried.

Hardware validation: before the fix, a paced pass received only 50 of 150 sample audio files. After the fix, two independent VolcaSample reads each received **150/150 samples, 6,155,836 PCM bytes**, plus 200 headers and 16 patterns, in approximately 41 seconds. They recovered 320 and 330 premature end markers respectively. Both complete PCM SHA-256 fingerprints matched each other and two independently received official KORG libraries exactly. The Device screen records the recovered marker count, audio byte count and complete-library fingerprint.

The fingerprint hashes occupied sample slots in ascending order using their two-byte little-endian slot number, four-byte little-endian PCM length and original PCM bytes. Incomplete libraries do not produce a complete-library fingerprint.

## Design system

`Sources/VolcaSampleApp/Theme.swift` holds every colour, type role, spacing step and line width. The finished [redesign spec](../docs/archive/ui-redesign/README.md) is archived. Views use these tokens and never raw values. The colours follow the Light and Dark appearances, and macOS Increase Contrast strengthens the quieter ones. The Appearance menu and Settings offer System, Light, Dark and Onyx (near-black), plus the dot color used for hits, the selected pattern pad, the selected duration line and the trim handles.

Archivo, Inter and JetBrains Mono are bundled from `Sources/VolcaSampleApp/Resources/Fonts` with their SIL Open Font License files. If a font cannot be loaded, the matching system face is used.

The platform-independent endpoint and SysEx parsing types live in `VolcaCore`. The CoreMIDI client and SwiftUI presentation live in `VolcaSample`.
