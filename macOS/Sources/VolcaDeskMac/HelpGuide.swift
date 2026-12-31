/// The text of Help → VolcaDesk Help. Terms match the wording on screen.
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
        HelpTopic("Getting started", "VolcaDesk edits the samples and patterns of a KORG Volca Sample 2. You can work with the instrument connected, or on a saved library without it.", [
            Group("With a Volca", [
                Entry("1. Connect", "Plug the Volca into your Mac with a USB cable, turn it on and stop its sequencer. The top row says when it is connected."),
                Entry("2. Receive", "Choose Receive in the top row, or press ⌘D. The names and patterns arrive first, then the audio of each sample."),
                Entry("3. Keep a backup", "When everything has arrived, choose Save Library As… in the File menu. Do this before you change anything."),
                Entry("4. Edit", "Work in Samples, Patterns and Song. Nothing you do there reaches the Volca on its own."),
                Entry("5. Send", "Choose Send in Samples or in Patterns, check the listed slots and confirm. Each one is read back and compared."),
            ]),
            Group("Without a Volca", [
                Entry("Open a library", "Choose File → Open Library… and pick a .vlcspllib file. Everything except Receive, Compare and Send works."),
            ]),
            Group("Words used in this guide", [
                Entry("Library", "All 200 sample slots and 16 patterns, held in memory while you work and saved as one file."),
                Entry("Part", "One of the ten voices in a pattern. Each plays one sample."),
                Entry("Step", "One sixteenth note. A pattern has up to 16."),
                Entry("Section", "One entry in a song: a pattern and how many times it plays."),
                Entry("Staged", "Changed in the library but not yet sent to the Volca."),
            ]),
        ]),
        HelpTopic("Samples", "The list shows each sample with a line as long as its sound. The selected one is on the left with its waveform.", [
            Group("Find and listen", [
                Entry("Audition", "Click a sample to hear it. Turn this off with View → Audition on Select. Space plays and pauses."),
                Entry("Search", "Type part of a name or a slot number above the list."),
                Entry("Empty slots", "View → Show Empty Slots lists them too, so you can choose exactly where a sound goes."),
            ]),
            Group("Add sounds", [
                Entry("Import audio", "Choose one or more files, or drop them on the list. They fill the free slots in order. WAV, AIFF, FLAC, MP3 and M4A all work."),
                Entry("Replace", "Puts a new file in the selected slot. Patterns that use the slot play the new sound."),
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
        HelpTopic("Patterns", "Ten parts across, sixteen steps along. The pad at the bottom left chooses one of the 16 patterns.", [
            Group("Steps", [
                Entry("Add a hit", "Click a dot to add or remove a hit."),
                Entry("Skip a step", "Click a step number. The step is left out for every part, which makes the pattern shorter. Its hits are kept."),
                Entry("Clear hits", "Removes every hit and keeps the samples and sound settings."),
                Entry("With the keyboard", "Press Tab to reach the steps, use the arrow keys to move and Space to change a hit."),
            ]),
            Group("Parts", [
                Entry("Edit a part", "Click its name to choose its sample and set level, pan, speed, envelopes, start, length, hi cut and trigger delay."),
                Entry("Mute", "In the part editor, or in the context menu of the part's name."),
                Entry("Loop, Reverse, Reverb", "Switches in the part editor. How much reverb you hear is set under Preview Levels… in the Playback menu."),
                Entry("Motion", "Plays knob movements stored in the pattern. They replace the value you set wherever they were recorded."),
            ]),
            Group("Play and create", [
                Entry("Tempo", "Click the BPM to type a tempo from 40 to 240. The Volca does not store it with a pattern."),
                Entry("Loop", "Repeats the pattern until you stop it."),
                Entry("New Pattern…", "In the File menu. Starts an empty pattern in the slot you choose, with a name, a length and ten samples."),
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
                Entry("Files from VolcaDesk", "MIDI exported by this app names its parts and slots, so they are matched for you."),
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
                Entry("Tempo", "Turn on the BPM switch to preview at the file's first tempo. The Volca keeps its own tempo."),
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
        HelpTopic("Song", "Chains patterns into a full arrangement. Songs belong to VolcaDesk and are not sent to the Volca.", [
            Group("Build a song", [
                Entry("Add a pattern", "Click a pad at the bottom left. The pattern is added after the selected section."),
                Entry("Repeats", "Use − and + to play a section up to 64 times in a row. The left and right arrow keys do the same."),
                Entry("Reorder", "Drag a section onto another to put it there. ⌥↑ and ⌥↓ move the selected one."),
                Entry("Duplicate, Remove", "Act on the selected section. Delete also removes it."),
                Entry("Change Pattern", "In a section's context menu. Swaps the pattern and keeps the place and repeats."),
                Entry("Undo", "⌘Z and ⇧⌘Z step through every change to the song."),
            ]),
            Group("Listen", [
                Entry("Play", "The round button or Space plays from the top. The upright line shows where you are."),
                Entry("Play from Here", "Double-click a section, or use its context menu."),
                Entry("Tempo", "Each song has its own tempo, separate from the one in Patterns."),
                Entry("Loop", "Starts again at the top when the song ends."),
            ]),
            Group("How patterns join", [
                Entry("Shared patterns", "A section points to a pattern slot. Edit the pattern and every section that uses it changes."),
                Entry("Length", "Skipped steps are left out, so a 12-step pattern takes 12 steps of the song."),
                Entry("Ringing sounds", "A sound rings into the next section if its part keeps the same sample there. Otherwise it stops at the join."),
                Entry("Silence", "Use an empty pattern for a rest. A pattern with every step skipped counts as 16 silent steps."),
            ]),
            Group("Song files", [
                Entry("Save Song", "⌥⌘S saves the order, repeats, tempo and name as a .vdsong file. Save Library is separate."),
                Entry("Keep both files", "A song does not contain its patterns or samples. Save the library as well, and open both to carry on."),
                Entry("Another library", "If the open library has other pattern names than when the song was saved, a message says which."),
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
                Entry("Compare", "For a library opened from a file. Reads the Volca and stages what is different, without changing your library."),
                Entry("Send", "In Samples it sends samples, in Patterns it sends patterns. Send new samples before the patterns that use them."),
                Entry("Check the slots", "Sending replaces what is in the listed slots on the Volca. The list is shown before you confirm."),
                Entry("Stop after current write", "Finishes and checks the current item, then stops. Items already sent stay on the Volca."),
                Entry("Discard…", "Puts staged items back to how they were last received or checked."),
            ]),
            Group("Timing", [
                Entry("Long samples", "USB MIDI is slow. A three-second sample can take more than a minute."),
            ]),
        ]),
        HelpTopic("Files", "VolcaDesk saves two kinds of file, and never overwrites one without you choosing to save.", [
            Group("Kinds of file", [
                Entry(".vlcspllib", "A library with every sample and pattern. KORG's own librarian uses the same format."),
                Entry(".vdsong", "A song. It refers to patterns by number, so keep it with its library."),
            ]),
            Group("Saving", [
                Entry("Save Library", "Needs the audio of every sample. If some is missing, choose Device → Retry Missing Audio."),
                Entry("Unsaved changes", "You are asked before you quit or open something else."),
            ]),
        ]),
        HelpTopic("Shortcuts", "Every command is also in the menus.", [
            Group("Everywhere", [
                Entry("Space", "Play or pause"),
                Entry("⌘.", "Stop"),
                Entry("⌘Z   ⇧⌘Z", "Undo and redo in the current pattern or song"),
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
                Entry("Space", "Change the hit, skip the step or open the part"),
            ]),
            Group("In Song", [
                Entry("↑   ↓", "Previous or next section"),
                Entry("←   →", "Fewer or more repeats"),
                Entry("⌥↑   ⌥↓", "Move the section"),
                Entry("Delete", "Remove the section"),
            ]),
        ]),
        HelpTopic("Appearance", "In the Appearance menu and in Settings.", [
            Group("Options", [
                Entry("Appearance", "System follows your Mac. Light, Dark and Onyx stay as chosen. Onyx is nearly black."),
                Entry("Dot color", "The color of hits, of the selected line in Samples and Song, and of the trim handles."),
            ]),
        ]),
        HelpTopic("Troubleshooting", "Device shows the MIDI ports and a log of what happened, newest first.", [
            Group("Connection", [
                Entry("Volca not found", "Check that the USB cable carries data, then choose Look again in Device. Try a port on the Mac itself instead of a hub."),
                Entry("More than one Volca", "Connect only one, so the right ports can be used."),
                Entry("The Volca is busy", "Stop its sequencer and try again."),
                Entry("Missing audio", "Some replies arrived incomplete. Choose Device → Retry Missing Audio. What you already have is kept."),
            ]),
            Group("Sending", [
                Entry("Send is dimmed", "There is nothing staged, a transfer is running, or an opened library needs Compare first."),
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
