/// The text of Help → VolcaSample Help. Terms match the wording on screen.
struct HelpTopic: Identifiable {
    struct Entry: Identifiable {
        let term: String
        let text: String
        var id: String { term }

        init(_ term: String, _ text: String) {
            self.term = term
            self.text = text
        }
    }

    struct Group: Identifiable {
        let title: String
        let entries: [Entry]
        var id: String { title }

        init(_ title: String, _ entries: [Entry]) {
            self.title = title
            self.entries = entries
        }
    }

    let title: String
    let summary: String
    let groups: [Group]
    var id: String { title }

    init(_ title: String, _ summary: String, _ groups: [Group]) {
        self.title = title
        self.summary = summary
        self.groups = groups
    }

    /// The parts of this topic that contain the search text. A match in a title keeps everything under it.
    func matching(_ search: String) -> HelpTopic? {
        func hit(_ text: String) -> Bool { text.localizedCaseInsensitiveContains(search) }
        if search.isEmpty || hit(title) { return self }
        let found = groups.compactMap { group -> Group? in
            if hit(group.title) { return group }
            let entries = group.entries.filter { hit($0.term) || hit($0.text) }
            return entries.isEmpty ? nil : Group(group.title, entries)
        }
        return found.isEmpty ? nil : HelpTopic(title, summary, found)
    }

    static let all: [HelpTopic] = [
        HelpTopic("Getting started", "VolcaSample edits the samples and patterns of a KORG Volca Sample 2. You can work with the instrument connected, or on a saved library without it.", [
            Group("With a Volca", [
                Entry("1. Connect", "Plug the Volca into your Mac with a USB cable, turn it on and stop its sequencer. The top row says when it is connected."),
                Entry("2. Receive", "Choose Receive in the top row, or press ⌘D. The names and patterns arrive first, then the audio of each sample."),
                Entry("3. Keep a backup", "When everything has arrived, choose Save Library As… in the File menu. Do this before you change anything."),
                Entry("4. Edit", "Work in Samples, Patterns and Song. Nothing you do there reaches the Volca on its own."),
                Entry("5. Send", "Choose Send on any screen, check the listed samples and patterns and confirm. Each one is read back and compared."),
            ]),
            Group("Without a Volca", [
                Entry("New library", "File → New Library starts with 200 empty sample slots and 16 blank patterns, each named New Pattern. Parts 1–10 use slots 000–009, so the first ten samples you add are ready to play."),
                Entry("Open a library", "Choose File → Open Library… and pick a .vlcspllib file. The first screen also lists the five libraries you used last; click one to open it. Everything except Receive, Compare and Send works."),
                Entry("Close Library", "In the File menu. Goes back to the first screen, and asks first if you have unsaved changes. The Volca and an open song stay as they are."),
            ]),
            Group("Words used in this guide", [
                Entry("Library", "All 200 sample slots and 16 patterns, held in memory while you work and saved as one file."),
                Entry("Part", "One of the ten voices in a pattern. Each plays one sample."),
                Entry("Step", "One sixteenth note. A pattern has up to 16."),
                Entry("Section", "One entry in a song: a pattern and how many times it plays."),
                Entry("Staged", "Changed in the library but not yet sent to the Volca."),
            ]),
        ]),
        HelpTopic("Samples", "The list shows each sample with its waveform on a line as long as its sound. It lights up while the sample plays. The selected sample is on the left with a larger waveform.", [
            Group("Find and listen", [
                Entry("Audition", "Click a sample to hear it, and click it again to hear it again. Turn this off with View → Audition on Select; a double-click then plays it. Space plays and pauses."),
                Entry("Search", "Type part of a name or a slot number above the list."),
                Entry("Empty slots", "View → Show Empty Slots lists them too, so you can choose exactly where a sound goes."),
            ]),
            Group("Add sounds", [
                Entry("Import audio", "Choose one or more files, or drop them on the list. They fill the free slots in order. A single file must be dropped beside the samples, not on one: on the row with the search field, or in the left column. WAV, AIFF, FLAC, MP3 and M4A all work."),
                Entry("Replace", "Puts a new file in the selected slot. You can also drop one file on a sample in the list. Patterns that use the slot play the new sound."),
                Entry("Discard Slot Change", "In the context menu of a changed sample. Takes back an import, a replacement or an edit that you have not sent."),
                Entry("Conversion", "Every file becomes 31,250 Hz, 16-bit mono, the Volca's own format. Your original files are not changed."),
                Entry("Space", "The Volca holds about 130 seconds of audio. An import that does not fit is refused as a whole."),
            ]),
            Group("Edit a sample", [
                Entry("Trim", "Drag the two handles on the waveform, use the sliders, or click a value and type it."),
                Entry("Level and Speed", "Stored with the sample and used by the Volca. Double-click the Speed dot to return to 1.00×."),
                Entry("Reverse, Normalize peak", "Applied to the audio when you choose Apply edit. Audition plays the result first."),
                Entry("Clear Slot", "In the sample's context menu. The slot becomes empty in the library, and on the Volca once you send it."),
            ]),
        ]),
        HelpTopic("Patterns", "Ten parts from top to bottom, sixteen steps from left to right. The pads at the bottom left choose one of the 16 patterns.", [
            Group("Steps", [
                Entry("Add a hit", "Click a dot to add or remove a hit."),
                Entry("Size of a hit", "The louder it plays, the bigger the dot. The level comes from the part's Level, or from the velocity of an imported MIDI note. Point at a hit to see the number, 0–127."),
                Entry("Skip a step", "Click a step number. The step is left out for every part, which makes the pattern shorter. Its hits are kept."),
                Entry("Rename a pattern", "Click the big name and type up to 32 plain letters, numbers and symbols, without accents. Return keeps it and Esc puts the old one back. Rename does the same."),
                Entry("Clear row and Clear all", "Clear row removes the hits and all sound edits of the selected part, the one with the bright name: level, pan, speed, envelopes, effects, mute and recorded motion go back to their defaults. Clear all does the same for all ten parts and turns skipped steps back on. The parts keep their samples, and Undo brings everything back."),
                Entry("With the keyboard", "Press Tab to reach the steps, use the arrow keys to move and Space to change a hit."),
            ]),
            Group("Parts", [
                Entry("Row numbers", "Each row is one of the Volca's ten parts, numbered 1 to 10. Point at a name to see which sample slot it uses."),
                Entry("Hear a sample", "Click a part's name. A speaker shows while it plays, and a pattern that is playing stops."),
                Entry("Edit a part", "Click the sliders after its name to choose its sample and set level, pan, speed, envelopes, start, length, hi cut and trigger delay."),
                Entry("Mute", "In the part editor, or in the context menu of the part's name."),
                Entry("Loop, Reverse, Reverb", "Switches in the part editor, sent to the Volca with the pattern."),
                Entry("Reverb amount", "In the part editor, dimmed while Reverb is off. One amount for all parts, used in playback and WAV exports. The Volca keeps its own, so set it there too."),
                Entry("Motion", "Plays knob movements stored in the pattern. They replace the value you set wherever they were recorded."),
            ]),
            Group("Play and create", [
                Entry("Tempo", "Click the BPM to type a tempo from 40 to 240. Song uses the same tempo. The Volca does not store it with a pattern, but it can follow it: see Volca transfers, Tempo sync."),
                Entry("Loop", "Repeats the pattern until you stop it. Select another pattern while it plays and that one starts, from its first step, when the playing one reaches its end. Until then its number is marked next. With Loop off, selecting another pattern stops playback."),
                Entry("New Pattern…", "In the File menu. Starts an empty pattern in the slot you choose, with a name, a length and ten samples."),
                Entry("Copy and paste", "⌘C copies the selected pattern. Select another pad and press ⌘V to replace that pattern with the copy: its name, steps, hits, samples, sound settings and recorded motion. Both are also in the Edit menu and when you right-click a pad. In a text field they copy and paste text as usual."),
                Entry("Undo", "⌘Z and ⇧⌘Z step through the changes to the selected pattern. Each pattern has its own history."),
            ]),
        ]),
        HelpTopic("Import MIDI", "Turns notes from a DAW into Volca patterns. Only a MIDI file is read. No sound comes with it, so you choose which of your samples each part plays.", [
            Group("Before you start", [
                Entry("The right file", "In your DAW, export the clip or arrangement as a Standard MIDI File, .mid or .midi, type 0 or 1. A DAW project file cannot be read."),
                Entry("Start at bar 1", "The file is cut into sections of 16 sixteenth notes, counted from its very beginning. If your clip starts late, move it to the start before you export."),
                Entry("Samples first", "Each part that has notes needs a sample already in the library. Import the audio you need in Samples first."),
                Entry("A pattern to replace", "The import replaces what is in the destination pattern: its name, steps, hits and recorded motion. Undo brings it back."),
            ]),
            Group("Step by step", [
                Entry("1. Choose where it goes", "In Patterns, select the pattern to replace."),
                Entry("2. Open the file", "Choose File → Import MIDI… and pick the file. You can also use the context menu of a pattern pad. Nothing changes yet."),
                Entry("3. Mapping", "Choose how notes become parts: Sampler tracks or Drum notes. Both are explained below."),
                Entry("4. Timing", "Preserve timing keeps notes that fall between steps, using trigger delay. Quantize to 1/16 moves every note to the nearest step."),
                Entry("5. First section", "Which 16 steps of the file to begin with. Section 1 is the first bar in 4/4, section 2 the next."),
                Entry("6. Patterns", "How many sections to import in a row. Each becomes its own pattern, starting at Destination and filling the slots after it."),
                Entry("7. Destination", "The first pattern to replace. Its sound settings are also used for the other imported patterns, so they sound alike."),
                Entry("8. Check the parts", "Each line is a part: the MIDI lane it follows, its sample, and a preview of its hits in the first section. Auto map fills them in again."),
                Entry("9. Stage pattern", "Puts the result in the library, ready to play and edit. It is not on the Volca until you send it."),
            ]),
            Group("Which mapping to choose", [
                Entry("Sampler tracks", "One part for each MIDI track and channel. Use it for melodies, bass lines, or drums with one sound per track. Notes also set the pitch."),
                Entry("Root", "With Sampler tracks, the note that plays the sample at its own pitch. It is 60 to begin with. Pitch can go 24 semitones up or down."),
                Entry("Drum notes", "One part for each different note. Use it when a whole kit is on one track. Pitch is not changed."),
                Entry("Files from VolcaSample", "MIDI exported by this app names its parts and slots, so they are matched for you."),
            ]),
            Group("Reading the result line", [
                Entry("Hits", "Notes that become hits in the selected sections."),
                Entry("Delayed", "Hits kept off the grid with trigger delay."),
                Entry("Timing adjustments", "Notes that had to move, by quantizing or by a tiny rounding."),
                Entry("Merged", "A part plays once per step. When several notes meet, for example a chord, the loudest is kept."),
                Entry("Pitch limits", "Notes more than 24 semitones from the root, held at the limit. Changing Root can bring them back in range."),
                Entry("Unmapped notes", "Notes in lanes no part follows. There are only ten parts."),
                Entry("Outside the sections", "Notes in parts of the file you did not select. Import again with a later first section to get them."),
            ]),
            Group("What is and is not kept", [
                Entry("Kept", "Note positions, velocity as level, pan (controller 10), and pitch with Sampler tracks."),
                Entry("Not kept", "Note lengths, pitch bend, tempo changes, other controllers, plug-ins and instruments."),
                Entry("Tempo", "Turn on the BPM switch to preview at the file's first tempo, which also becomes the song's. The Volca keeps its own tempo."),
            ]),
            Group("A whole arrangement", [
                Entry("Import, then chain", "Import up to 16 sections into 16 patterns, then put them in order in Song. A bar that repeats needs only one pattern."),
            ]),
            Group("If it does not work", [
                Entry("Import MIDI… is dimmed", "Open or receive a library first, and wait for any transfer to finish."),
                Entry("Select an occupied slot", "A part has notes but no sample. Choose one in its Sample slot menu, or set its MIDI lane to Unassigned."),
                Entry("Assign each lane once", "Two parts follow the same lane. Change one of them."),
                Entry("All drums on one part", "The file has the kit on one track. Change Mapping to Drum notes."),
                Entry("Everything is shifted", "The clip did not start at the beginning of the file. Move it to bar 1 in your DAW and export it again."),
            ]),
        ]),
        HelpTopic("Song", "Chains patterns into a full arrangement. Songs belong to VolcaSample and are not sent to the Volca.", [
            Group("Read the grid", [
                Entry("Dots", "Each dot is a section, and the number in it is its pattern. The song runs left to right, 16 sections to a row."),
                Entry("×2, ×3…", "How often the section plays in a row."),
                Entry("Colored dot", "Where the song is. It follows playback, and it marks the section you edit. Its name and repeats are on the left."),
                Entry("Moving ring", "Runs around the dot while the song plays, once for each pass of the pattern. A section with ×4 takes four laps. It holds its place when you pause."),
                Entry("+", "The place of the next section, after the last one. It is bright when the pattern you choose will be added there."),
                Entry("Thin rings", "Other sections with the same pattern. They are hidden while the song plays."),
            ]),
            Group("Build a song", [
                Entry("Add a pattern", "Click a pad at the bottom left and the pattern goes on the end of the song. If you have picked a section, click the + first. A circle marks the patterns that have hits; the others are silent. Point at a pad to see the pattern's name above the pads. Patterns opens on the pattern of the colored section, so you can rename or edit it there. A song holds up to 256 sections."),
                Entry("Change a section", "Click the section, then a pad. The section takes that pattern and keeps its place and repeats. The line above the pads says where the next pattern goes. Change Pattern in the section's context menu does the same."),
                Entry("Insert", "Right-click a pad and choose Insert After Selected Section."),
                Entry("Type numbers", "Numbers work like the pads. Press 2 to 9 for that pattern. For the others type two digits, such as 01 or 12. 1 and Return also chooses pattern 1. A song can be typed in like a phone number."),
                Entry("Repeats", "Use − and + on the left, or the same keys, to play a section up to 64 times in a row."),
                Entry("Reorder", "Drag a section onto another to put it there. ⌥← and ⌥→ move the selected one."),
                Entry("Duplicate, Remove", "Act on the selected section. Delete also removes it. The pattern itself stays in the library."),
                Entry("Clear all", "Removes every section. The song keeps its name and tempo, and Undo brings the sections back."),
                Entry("While it plays", "Click a section and playback moves there. Edits, and pads if you picked a section, then follow the section that is playing. Pause first if you need time. Click the + to add to the end as the song plays."),
                Entry("Undo", "⌘Z and ⇧⌘Z step through every change to the song."),
            ]),
            Group("Listen", [
                Entry("Play", "The round button or Space plays from the selected section. While playing it pauses, and pressing it again continues from the same place."),
                Entry("Stop", "The small square. Press it once to stop; Play then starts from the section you stopped in. Press it again to go back to the first section. ⌘. also stops."),
                Entry("Previous, Next", "The small arrows beside Stop go one section back or forward, and from one end of the song to the other. The song keeps playing or stays paused."),
                Entry("Jump", "Select another section while the song plays and playback moves there. If it is paused, it stays paused at the new place. Home goes back to the top."),
                Entry("Play from Here", "Double-click a section, or use its context menu."),
                Entry("Tempo", "Shared with Patterns: change it in one and the other follows. It is saved with the song, and opening a song brings its tempo back."),
                Entry("Loop", "Starts again at the top when the song ends. Without it, the song stops and goes back to the first section."),
            ]),
            Group("How patterns join", [
                Entry("Shared patterns", "A section points to a pattern slot. Edit the pattern and every section that uses it changes."),
                Entry("Length", "Skipped steps are left out, so a 12-step pattern takes 12 steps of the song."),
                Entry("Ringing sounds", "A sound rings into the next section if its part keeps the same sample there. Otherwise it stops at the join."),
                Entry("Silence", "Use an empty pattern for a rest. A pattern with every step skipped counts as 16 silent steps."),
            ]),
            Group("Name", [
                Entry("Type a name", "Click the big name and type up to 48 characters. Return keeps it and Esc puts the old one back."),
                Entry("Random name", "New songs get one. The dice beside Song picks another, and Undo brings the last one back."),
                Entry("Where it is used", "The name is suggested for the song file and used in the names of exported files."),
            ]),
            Group("Song files", [
                Entry("Save Song", "⌥⌘S saves the order, repeats, tempo and name as a .volcasong file. Save Library is separate."),
                Entry("Keep both files", "A song does not contain its patterns or samples. Save the library as well, and open both to carry on."),
                Entry("Another library", "A song remembers the library it was saved with. Opening it with another one shows a warning, and you can cancel or open it anyway. Saving it then ties it to the open library. Copies made with Save Library As count as the same library."),
            ]),
        ]),
        HelpTopic("Export", "All exports are in the File menu and use the library as it is now, including changes you have not sent.", [
            Group("Song", [
                Entry("Mix WAV…", "The whole song as one 48 kHz, 16-bit stereo file."),
                Entry("Part Stems…", "Ten 48 kHz, 32-bit float stereo files, one for each part, all the same length. Put them at the same position in your DAW."),
                Entry("MIDI Song…", "One MIDI file with ten part tracks and a marker at each section."),
                Entry("MIDI Parts…", "Ten MIDI files, one for each part, all as long as the song."),
            ]),
            Group("Pattern", [
                Entry("Mix WAV…, Part Stems…", "One pass of the selected pattern at the tempo shown in Patterns."),
                Entry("MIDI Pattern & Parts…", "A folder with one multitrack file and ten part files."),
            ]),
            Group("Sample and library", [
                Entry("Export Sample", "Preview applies level and speed. Source PCM is the exact audio in the slot."),
                Entry("Full Backup…", "In the File menu. A dated folder with the library, the open song, the saved songs next to your library or open song, and WAV and MIDI copies. To restore, open the library and songs from it. Nothing goes to the Volca."),
                Entry("Batch exports", "Every sample and pattern as WAV, or every pattern as MIDI, in one new folder."),
            ]),
            Group("Good to know", [
                Entry("Reverb", "The Reverb slider in Playback → Preview Levels… is used in WAV exports. When it is heard, three seconds are added for it to fade."),
                Entry("Volume", "The Volume slider only changes what you hear, never an export."),
                Entry("Stems and the mix", "The ten stems added together give the mix. If the mix is too loud it clips at full level, and the stems do not."),
                Entry("Sampler tracks", "A MIDI mapping. Parts 1–10 are on channels 1–10 around note 60, with pitch and pan."),
                Entry("Drum rack", "A MIDI mapping. Parts 1–10 are notes 36–45 on channel 10."),
                Entry("MIDI has no sound", "It holds notes, velocity and timing. Export samples or stems for the audio."),
            ]),
        ]),
        HelpTopic("Volca transfers", "Receive, Compare and Send are in the top row. Keep the Volca's sequencer stopped, and its power and USB connected.", [
            Group("Transfers", [
                Entry("Receive", "Downloads everything and replaces the library you are working on. You are asked first if it has unsaved changes."),
                Entry("Compare", "For a new library or one opened from a file. Reads the Volca and stages what is different, without changing your library."),
                Entry("Send", "The same on every screen. Sends all changed samples, then all changed patterns. Songs stay on your Mac."),
                Entry("Check the slots", "Sending replaces what is in the listed slots on the Volca. A slot that is empty in your library is erased there. The list is shown before you confirm."),
                Entry("Stop after current write", "Finishes and checks the current item, then stops. Items already sent stay on the Volca."),
                Entry("Discard…", "Puts staged items back to how they were last received or checked."),
            ]),
            Group("Tempo sync", [
                Entry("Turn it on", "Choose Sync tempo in Device, or Device → Sync Tempo to Volca. The Volca then runs at the tempo set in Patterns and Song, and follows as you change it."),
                Entry("Play and stop", "Stay on the Volca. The app sends only the tempo and never starts or stops its sequencer."),
                Entry("On the Volca", "Its MIDI Clock Src setting must be Auto (CL.At), which is how it comes. It is step 6 of the global settings in KORG's manual."),
                Entry("When it rests", "While you receive, compare or send, and when the Volca is not connected."),
            ]),
            Group("Timing", [
                Entry("Long samples", "Every second of audio takes about two seconds to send, and a moment more to check."),
            ]),
        ]),
        HelpTopic("Files", "VolcaSample saves two kinds of file, and never overwrites one without you choosing to save.", [
            Group("Kinds of file", [
                Entry(".vlcspllib", "A library with every sample and pattern. KORG's own librarian uses the same format."),
                Entry(".volcasong", "A song. Older songs that end in .vdsong still open. It refers to patterns by number, so keep it with its library."),
            ]),
            Group("Saving", [
                Entry("Save Library", "Needs the audio of every sample. If some is missing, choose Device → Retry Missing Audio."),
                Entry("Unsaved changes", "You are asked before you quit or open something else. A library you received from the Volca counts as unsaved until you save it to a file."),
            ]),
        ]),
        HelpTopic("Shortcuts", "Every command is also in the menus.", [
            Group("Everywhere", [
                Entry("Space", "Play or pause"),
                Entry("⌘.", "Stop"),
                Entry("⌘Z   ⇧⌘Z", "Undo and redo in the current pattern or song"),
                Entry("⌘C   ⌘V", "Copy and paste a whole pattern in Patterns"),
                Entry("⌘O", "Open a library"),
                Entry("⌘S   ⇧⌘S", "Save the library, or save a copy"),
                Entry("⌥⌘S", "Save the song"),
                Entry("⌘D", "Receive from the Volca"),
                Entry("⌘R", "Look for MIDI ports again"),
                Entry("⌘?", "This guide"),
            ]),
            Group("In Samples", [
                Entry("↑   ↓", "Previous or next sample"),
                Entry("Page Up   Page Down", "Ten samples at a time"),
                Entry("Home   End", "First or last sample"),
            ]),
            Group("In Patterns, on the steps", [
                Entry("Arrow keys", "Move between steps, parts and step numbers"),
                Entry("Space", "Change the hit, skip the step or hear the part's sample"),
                Entry("Return", "Edit the part, with the cursor on its name"),
            ]),
            Group("In Song", [
                Entry("←   →", "Previous or next section. → from the last one goes to the +"),
                Entry("↑   ↓", "One row up or down"),
                Entry("Home   End", "First or last section"),
                Entry("0 to 9", "Choose a pattern by number, for the selected section or the +"),
                Entry("−   +", "Fewer or more repeats"),
                Entry("⌥ with an arrow key", "Move the section"),
                Entry("Delete", "Remove the section"),
            ]),
        ]),
        HelpTopic("Appearance", "In the Appearance menu and in Settings.", [
            Group("Options", [
                Entry("Appearance", "System follows your Mac. Light, Dark and Onyx stay as chosen. Onyx is nearly black."),
                Entry("Dot color", "The color of hits, of the selected pattern pad and the circles on the pads in Song, of the selected sample's line, of the large waveforms and the one that is playing in the list, of the current section in Song and of the trim handles."),
            ]),
        ]),
        HelpTopic("Troubleshooting", "Device shows the MIDI ports and a log of what happened, newest first. Click Activity to hide or show the log.", [
            Group("Connection", [
                Entry("Volca not found", "Check that the USB cable carries data, then choose Look again in Device. Try a port on the Mac itself instead of a hub."),
                Entry("More than one Volca", "Connect only one, so the right ports can be used."),
                Entry("The Volca is busy", "Stop its sequencer and try again."),
                Entry("Missing audio", "Some replies arrived incomplete. Choose Device → Retry Missing Audio. What you already have is kept."),
            ]),
            Group("Sending", [
                Entry("Send is dimmed", "There is nothing staged, a transfer is running, the samples need more memory than the Volca has, or a new or opened library needs Compare first."),
                Entry("Unverified", "A write may have started but could not be checked. Discard the item and receive again to see what the Volca has."),
            ]),
            Group("Sound", [
                Entry("It sounds different", "Playback here is a close copy, not the instrument. Reverb, filter and envelopes differ a little."),
                Entry("No sound", "Check Playback → Preview Levels… and the Mac's sound output."),
                Entry("A pattern will not play", "Every step is skipped, or a sample it uses has not been downloaded."),
            ]),
        ]),
    ]
}
