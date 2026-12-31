# UI redesign: audit and plan

Output of Prompt 0 in [prompts.md](prompts.md). The source of truth is [spec.md](spec.md). No source file changed in this step.

**Scope:** the native macOS app in `macOS/Sources/VolcaSampleApp`. The Windows app (`src/`), the web player (`web/`) and `VolcaCore` are not touched.

**Baseline (2026-12-30):** the app builds with no warnings and all 67 tests pass. The build needs full Xcode; the standalone Command Line Tools lack the SwiftUI macro plugin and XCTest:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path macOS
```

The tests cover `VolcaCore` only. Nothing tests the views, so each step also needs a visual check.

## Status

**Decisions (2026-12-30):** every proposal in section 4 and every recommended answer in section 6 was accepted.

| Step | State |
|---|---|
| Prompt 0: audit | Done |
| Prompt 1: tokens and fonts | Done. See the notes below |
| Prompt 2: window shell | Done |
| Prompt 3: Patterns | Done |
| Prompt 4: Samples | Done |
| Prompt 5: Device | Done |
| Prompt 6: edit sample sheet | Done |
| New Pattern, Import MIDI and Rename sheets (U21) | Done |
| Prompt 7: icons | Done |
| Prompt 8: review | Done, see section 8 |

Sections 1 and 2 describe the app before Prompt 1.

### Notes from Prompt 1

- **No matching colour token.** The old theme had panel, inset, success, warning and red signal colours. Panels use `fill` and insets use `bg` until the panels go. Success, warning, progress and playheads use `ink`, `muted` or `faint`.
- **No matching spacing step.** The old 6 pt gap became 8.
- **No matching type role.** The 18 pt heading became body 600, and uppercase mono legends became `small` in sentence case. Screen titles use the 28 pt role until the new left column brings in 32.
- **Extra tokens.** `Size` (16, 20, 40, 44) covers icons and controls in the old layout, and `Opacity` covers pressed and trimmed states. Remove whatever is unused at Prompt 8.
- **Left in the views.** Frame widths and heights of the current layouts, because Prompts 2 to 6 replace those layouts.
- **Still system-drawn.** Sidebar and table backgrounds, bordered buttons, checkboxes, sliders, steppers and pickers. macOS tints some of these with the wallpaper colour.
- **Not checked on screen.** Increase Contrast, and the Import MIDI and Rename sheets.

### Notes from Prompts 2 to 5

- **Status line.** One line fits in the gap under the top row, so nothing below moves. Two or more at once push the screen down.
- **Sample lanes are 34 pt**, as the spec says. The board draws them at about 45 pt.
- **Traffic lights** stay in the system position, so the top row sits slightly higher than on the boards.
- **Placed as accepted:** exports, New Pattern and Import MIDI in the File menu and context menus; undo and redo in Edit; audition and empty slots in View; Stop and preview levels (volume and reverb) in Playback; mute in the part popover and the part's context menu.
- **Keyboard on Patterns.** Arrow keys move over steps, part names and step numbers. Space toggles there and plays everywhere else.
- **Checked off-screen only,** with made-up state: disconnected, staged, sending and error displays. Nothing was sent to a Volca.
- **Not checked:** dropping audio files, Increase Contrast, VoiceOver.

### Notes from Prompt 6

- **Sheet shape.** macOS draws the outer corners and edge, as section 5 expected.
- **Stop.** The sheet's own Stop button is gone. Audition pauses, any change stops playback, and Stop Preview is still in the Playback menu.
- **Typing a trim number.** Return and Escape finish the number first. After that they apply or close the sheet.
- **Added from section 8:** the playhead shows on the sheet's waveform while auditioning.
- **Reset gap.** `Reset` is 16 pt from `Audition`, as the spec says. The board draws 32.

### Notes from the other sheets

- **Shared parts.** `SheetParts.swift` holds the title field, footer, pills, menus and steppers. The edit sheet uses them too.
- **Same controls.** Every control from the old sheets is still there. Segmented pickers and the tempo checkbox are now pills.
- **Import MIDI size.** The sheet is 880 × 710 pt, close to the old 950 × 708.
- **Staging.** The conversion runs when Stage is pressed, because SwiftUI can run Return with an out-of-date action.

### Notes from Prompt 7

- **App icon.** It is an Icon Composer document, because the asset catalog drops dark versions of Mac icons. It has no separate 16 and 32 pt drawings.
- **Document icon.** Light only. macOS ignores a dark version inside an `.icns`, which settles question 11.
- **KORG's Librarian** is the default owner of `.vlcspllib` where it is installed, so its icon shows there. Changing that priority is a behaviour change, so it was left alone.
- [docs/design/README.md](../../design/README.md) has the sources and the rebuild steps.

## 1. Current UI

Everything is SwiftUI (macOS 14+), with AppKit used for open/save panels, colours and fonts.

| Screen or component | Type | File |
|---|---|---|
| App, window, menus, Settings | `VolcaSampleApp`, `Appearance` | `VolcaSampleApp.swift` |
| Shell: sidebar, device card, toolbar, banners, footer, empty state | `LibraryWorkspace`, `LibrarySection` | `LibraryWorkspace.swift` |
| Samples: header, drop band, table, waveform panel | `SampleLibraryView` | `SampleLibraryView.swift` |
| Waveform (shared by Samples and the edit sheet) | `SampleWaveform` | `SampleLibraryView.swift` |
| Edit sample sheet | `SampleEditorView` | `SampleEditorView.swift` |
| Patterns: header, transport, table | `PatternLibraryView` | `PatternLibraryView.swift` |
| Step grid and legend | `PatternGrid` (private) | `PatternLibraryView.swift` |
| Part editor sheet | `PatternPartEditor` | `PatternPartEditor.swift` |
| Rename sheet | `PatternNameEditor` | `PatternPartEditor.swift` |
| New pattern sheet | `NewPatternView` | `NewPatternView.swift` |
| MIDI import sheet | `MIDIPatternImportView` | `MIDIPatternImportView.swift` |
| Connection screen | `ConnectionView` | `ConnectionView.swift` |
| Play/Stop, volume, reverb mix | `PreviewControls`, `PreviewVolume`, `PreviewReverbMix` | `PreviewControls.swift` |
| Theme | `FacettePalette`, `Facette` | `FacetteTokens.swift` |

State and logic, which stay as they are: `MIDIConnection`, `AudioPreviewPlayer`, `SysExTransmission`, and all of `VolcaCore`.

## 2. Where colours, fonts and spacing come from

- **Colours:** `FacettePalette` has dark, light and contrast variants. Nine views each repeat the same line to choose one from `colorScheme` and `colorSchemeContrast`, then wrap values in `Color(nsColor:)`.
- **Type:** `Facette.Style` through `.facetteType(_:)`.
- **Fonts are not bundled.** `Facette.registerFonts` exists but nothing calls it, and `build-app.sh` copies no font files. The theme asks for the families `Archivo` and `Inter Variable`. Neither resolves on the development Mac, so titles and body text currently show the system face.
- **Spacing and sizes:** `Facette.Space`, `Radius`, `Stroke`, `Size`. The scale differs from the spec's (it has 2, 3, 6, 40, 64 and 96, and lacks 20, 28, 32, 36 and 48).
- **System styling that bypasses the theme:** `.borderedProminent`, `.bordered`, `.checkbox`, `.roundedBorder`, segmented pickers, `Stepper`, `Slider`, `ProgressView`, `Table`.

### Hard-coded values

No view contains a raw colour value. Two apply a raw opacity, and the rest are sizes.

| File | Lines | Values |
|---|---|---|
| `VolcaSampleApp.swift` | 44, 48, 102 | window minimum 880 × 680, default 1120 × 760, Settings width 400 |
| `LibraryWorkspace.swift` | 50, 248 | sidebar 180/210/260, system font for the icon |
| `ConnectionView.swift` | 70, 96 | content width 820, system font for the icon |
| `SampleLibraryView.swift` | 72, 78–84, 111, 185, 291, 362, 369–372 | search width, table column widths, minimum height, dash 5/4, waveform height 105, opacity 0.7, handle width 2 |
| `SampleEditorView.swift` | 42–70, 99 | label 82, field 72, readout 76, sheet 680 |
| `PatternLibraryView.swift` | 69–73, 105, 121, 347–349, 396, 411, 440, 452 | table column widths, heights, grid 148/21/20, 10 pt system font, 266/275, hit size 10 |
| `PatternPartEditor.swift` | 44, 77, 97, 163 | 190, 240, 680, 420 |
| `NewPatternView.swift` | 115 | 660 |
| `MIDIPatternImportView.swift` | 77, 113, 122, 143–152, 164, 181, 193–201 | 950 sheet, column widths, 10 × 15 step marks |
| `PreviewControls.swift` | 49, 65, 69 | 96, 76, 38 |

## 3. Changes by spec section

| Spec | Files | Add | Remove |
|---|---|---|---|
| 2 Tokens (Prompt 1) | new `Theme.swift`; `Resources/Fonts/`; `build-app.sh`; every view | nine colours that adapt to appearance, five type roles, spacing scale, named layout sizes, font registration at launch | `FacetteTokens.swift`, the nine repeated `palette` lines |
| 3 Shell (Prompt 2) | `VolcaSampleApp`, `LibraryWorkspace`; new `TopBar.swift`, `Layout.swift` (columns, lane row, left header, pill, round button, text button) | top row, View and Edit menu items, shared selection state, unsaved-changes dot | `NavigationSplitView`, device card, toolbar, footer, filled backgrounds |
| 4 Patterns (Prompt 3) | `PatternLibraryView`, `PatternPartEditor`, `PreviewControls`; new `PatternLanes.swift`, `PatternPad.swift` | dot lanes, pad, playhead overlay, part popover | table, legend, hint, history buttons |
| 5 Samples (Prompt 4) | `SampleLibraryView`; new `SampleLane.swift` | duration lanes, underline search field, column-wide drop target | table, drop band, waveform panel, checkboxes |
| 6 Device (Prompt 5) | `ConnectionView` becomes `DeviceView` | port and activity lanes, Look again | card, disclosure, status bar |
| 7 Edit sheet (Prompt 6) | `SampleEditorView`; new `LaneSlider.swift` | draggable trim handles, custom slider, pills | `1×` button, checkboxes, panel |
| 8 Waveform (Prompt 4) | `SampleWaveform` moves to its own file | trim handles, 1 pt playhead, `faint` outside the trim | background box, time labels |
| 11 Icons (Prompt 7) | `Info.plist`, `build-app.sh`; new `docs/design/icon-src/`, asset catalog | app and document icons | nothing (there is no icon today) |

Three things the spec asks for already exist and need no logic change:

- Each verified sample or pattern write is already logged (`MIDIConnection.swift:623` and `:654`). Only the standing label goes.
- `waveformEnvelope(count:)` already returns min/max per bucket from the PCM.
- `refresh()` rescans the ports and identifies the device, which is what **Look again** needs. `checkConnection()` does nothing when no ports are found, so it cannot back a button that is always enabled.

## 4. Unplaced

Existing features that neither the spec nor its section 9 gives a home. **None will be removed.** The last column is a proposal and needs a decision.

### Messages and progress

| # | Feature | Proposed home |
|---|---|---|
| U1 | Library read progress, counts and **Cancel** | One status lane under the top row, on window ground with a hairline, shown only while there is something to say. U1 to U5 share it. |
| U2 | Transfer progress and **Stop after current write**; "waiting for CoreMIDI" notice | Status lane |
| U3 | Transfer result or failure; read error with **Retry audio** | Status lane |
| U4 | Export progress with **Cancel Export**; result with **Show in Finder** and dismiss | Status lane |
| U5 | Playback error; import conversion progress and summary | Status lane |
| U6 | Connection problems: only one port found, several Volcas found, CoreMIDI failed, identifying | The Device paragraph, replacing the "Plug it in" text while the problem lasts |

### Unsent and unsaved changes

| # | Feature | Proposed home |
|---|---|---|
| U7 | Staged change count with **Discard Changes…** (samples and patterns) | Status lane: `3 changes not sent` and a `Discard` text button |
| U8 | Per-row state: Staged, Edited, Unverified, Incomplete, Pending | A word in `muted` before the duration on Samples; in the meta line and pad tooltip on Patterns. Hidden when Ready, per Principle 4 |
| U9 | Library file name with "Edited", or "Unsaved library · Last read" | File name in the window title; unsaved state as the system dot in the close button |
| U10 | Sample memory used against the device limit | Status lane, beside the staged count |

### Samples

| # | Feature | Proposed home |
|---|---|---|
| U11 | **Export WAV**: preview, or source PCM | File menu and the lane's context menu |
| U12 | **Clear Slot**, **Discard Slot Change**, Audition | Lane context menu, as today |
| U13 | **Import here** when an empty slot is selected | `Replace` reads `Import here` for an empty slot |
| U14 | Total PCM size and "audio available" count | Drop the total. Show the audio count in the status lane only when some is missing |

### Patterns

| # | Feature | Proposed home |
|---|---|---|
| U15 | **New Pattern…** and **Import MIDI…** | File menu and the pad's context menu |
| U16 | Export: mix WAV, part stems, MIDI, batch MIDI | File menu and the pad's context menu |
| U17 | **Mute** per part (speaker button on every row) | The part popover, which already has a Mute toggle, plus the part name's context menu. A muted part's name and hits show in `faint` |
| U18 | **Reverb** mix for local preview | Playback menu, opening a small popover with U19 |
| U19 | **Preview volume** (both screens) | As U18 |

### Whole screens and sheets with no drawing

| # | Feature | Proposed home |
|---|---|---|
| U20 | Empty state when no library is open (Open Library, Read from Volca) | Same two columns: title and one sentence on the left, two text buttons |
| U21 | New pattern, Import MIDI and Rename pattern sheets | Keep the layouts and restyle them with the tokens and the edit sheet's footer |
| U22 | Stop button | Keep in the Playback menu (⌘.). The round button plays and pauses |
| U23 | Appearance setting (System, Light, Dark) in the menu and Settings | Keep, with System as the default |
| U24 | Full list of MIDI ports | Tooltip on `1 input · 1 output` |

## 5. Risks

1. **Lists are native tables today.** `Table` cannot draw the duration lane across columns. Use a `LazyVStack` of lanes in a scroll view. Arrow keys, scroll-to-selection, double-click to play and context menus must then be rebuilt by hand and tested.
2. **Undo is not in the Edit menu yet.** The spec says it "stays" there, but ⌘Z exists only on the buttons being removed. The menu items need the selected pattern, which is private to `PatternLibraryView`, so it moves into shared view state. They must still leave ⌘Z working for text fields.
3. **Space has two jobs.** Space is the play/pause shortcut on both screens, and section 10 gives it to step cells. See Q5.
4. **Traffic lights.** The boards place them 40 pt in and level with a row 24 pt down. macOS puts them closer to the corner. Moving them relies on unsupported window tweaks that can break on resize and in full screen. Use an empty unified toolbar to get a taller title bar and accept the system position.
5. **Long names.** Archivo 32 fits roughly 12 to 14 characters in 220 pt, but sample names can have 24 characters and pattern names 32. See Q4.
6. **160 step controls.** `AudioPreviewPlayer` already limits redraws because redrawing the grid is expensive. Draw the playhead as a separate overlay so a step change does not rebuild the lanes.
7. **Playhead over the waveform.** A 1 pt `ink` line disappears where it crosses an `ink` waveform. Draw it at the full 120 pt height so its ends stay visible.
8. **Window size.** The current minimum height (680) is taller than the design (640). The Patterns column needs about 600 pt with a two-line title, and step columns stay above 24 pt from about 900 pt wide. Use a 900 × 600 minimum and a 1120 × 640 default.
9. **Edit sheet corners.** macOS draws the sheet's outer shape, so the exact 10 pt corner and border may not be possible with a standard sheet. Keep the system shape.
10. **Longest trim readout.** `4,062,500 · 130.000 s` is 21 characters, about 151 pt in the 150 pt column. Let that text tighten slightly.
11. **Icons.** The package has no asset catalog and `build-app.sh` compiles none. Light and dark app icons need `actool` from Xcode added to that script. An `.icns` holds one appearance, so a dark document icon may not be possible. Confirm this at Prompt 7.
12. **Resources.** `build-app.sh` copies only the binary, so fonts must be copied there too. An app started with `swift run` has no bundle and will show the system faces.
13. **Amber is also today's warning colour.** `palette.caution` is used for staged, failed and invalid states. All of these change to `ink` or `muted` with words, because amber may not show status.

## 6. Questions

Each has a recommended default.

| # | Question | Recommended |
|---|---|---|
| Q1 | May I download Archivo, Inter and JetBrains Mono with their OFL licences? Archivo is not on this Mac. | Yes, from the Google Fonts repository |
| Q2 | Is one status lane under the top row acceptable for U1 to U5, U7 and U10? The boards show nothing there. | Yes. It is hidden when idle, so the boards still match |
| Q3 | `Send` works per screen today: samples from Samples, patterns from Patterns. What should it do on Device? | Keep the per-screen behaviour and disable it on Device. Sending both at once would be a logic change |
| Q4 | How should a title too long for 220 pt behave? | Wrap to two lines, then truncate with a tooltip |
| Q5 | Which wins, Space to play or Space to toggle a step? | Toggle while a step has keyboard focus, otherwise play |
| Q6 | The spec wants the file name in the window title, but the drawn window shows no title text. | Set it anyway (Window menu, Mission Control) and do not draw it |
| Q7 | The app has a high-contrast palette and the spec has only dark and light. | Keep Increase Contrast by strengthening `soft`, `faint`, `line` and `dot` |
| Q8 | `Receive`, `Send` and `Compare` are also disabled when, for example, nothing is staged or changes are unsent. The spec mentions only the connection. | Keep today's rules and explain the reason in a tooltip |
| Q9 | With other MIDI gear attached, which port names should Device show? | The Volca pair when found, otherwise all port names |
| Q10 | The spec limits sample names to 24 characters. Today longer text can be typed, and Apply rejects it. | Keep today's behaviour and show the count in `ink` 600 when over |
| Q11 | 40 (window padding), 6 (title gap) and 10 (sheet corner) are used by the spec but are not in its spacing scale. | Name them as layout tokens and leave the scale as written |
| Q12 | `faint` on the light ground is 3.05:1. It is used for the search placeholder and empty slots, which are text people read. | Use `soft` for the placeholder and keep `faint` for disabled items |

## 7. Order of work

Prompts 1 to 8 as written, one commit each on `ui-dots`, building and testing before every commit.

- Prompt 1 needs Q1, Q7 and Q11.
- Prompt 2 needs Q2, Q3, Q6 and Q8, and the decisions on U1 to U10.
- Prompt 3 needs Q4 and Q5, and U15 to U19.
- The rest can be settled when their step comes up.

## 8. Final review (2026-12-30)

| Checklist item | Result | Where |
|---|---|---|
| No hard-coded colour; both appearances render | Fixed | Colours exist only in [Theme.swift:11](../../../macOS/Sources/VolcaSampleApp/Theme.swift#L11). Settings had an unthemed form and a fixed width; it now uses tokens ([VolcaSampleApp.swift:149](../../../macOS/Sources/VolcaSampleApp/VolcaSampleApp.swift#L149)) |
| One ground, edge to edge; no panels, cards, shadows or status bar | Pass | [LibraryWorkspace.swift:16](../../../macOS/Sources/VolcaSampleApp/LibraryWorkspace.swift#L16) |
| One kind of thing is amber per screen | Pass | Hits [PatternLanes.swift:194](../../../macOS/Sources/VolcaSampleApp/PatternLanes.swift#L194), selected duration [SampleLibraryView.swift:363](../../../macOS/Sources/VolcaSampleApp/SampleLibraryView.swift#L363), trim handles [SampleEditorView.swift:177](../../../macOS/Sources/VolcaSampleApp/SampleEditorView.swift#L177) |
| Connection state, slot counts and playback time appear once | Pass | Top row [TopBar.swift:9](../../../macOS/Sources/VolcaSampleApp/TopBar.swift#L9). Device also says Connected, because section 6 asks for it |
| No readout is identical on every row | Pass | Rows show number, name and duration only |
| Readouts mono and right-aligned; labels share a left edge | Pass | [SampleLibraryView.swift:336](../../../macOS/Sources/VolcaSampleApp/SampleLibraryView.swift#L336) |
| Left column 220 pt; lanes share the same edges | Pass | [Layout.swift:19](../../../macOS/Sources/VolcaSampleApp/Layout.swift#L19) |
| Four edit-sheet tracks of equal length | Pass | [SampleEditorView.swift:117](../../../macOS/Sources/VolcaSampleApp/SampleEditorView.swift#L117) |
| Filled traditional waveforms | Pass | Seen on Samples and in the edit sheet |
| Every control has a name, role and value; keyboard works | Fixed | Sliders had no slider role ([DotSlider.swift:61](../../../macOS/Sources/VolcaSampleApp/DotSlider.swift#L61)); search and number fields had no reliable name ([SampleLibraryView.swift:185](../../../macOS/Sources/VolcaSampleApp/SampleLibraryView.swift#L185)). Checked in the running app's accessibility tree, not by listening to VoiceOver |
| Behaviour unchanged | Partly checked | 67 tests pass and the sheets were driven with simulated input. Import by dropping files, Replace, Send, Receive and Compare were not run |

### Also fixed

- The part popover still had the old layout. It now uses the sheet parts, with every control kept.
- Return in the popover's search field did nothing. It now ends the search, and the next Return applies the edit.
- macOS drew search placeholders at about half the strength of their token.
- The Play triangle was smaller than on the board.
- Increase Contrast now strengthens `muted` as well.
- Removed the unused `Theme.Size` tokens and the old filled button style.

There are no animations, so Reduce Motion changes nothing. Increase Contrast was checked by simulating the setting in a test window.

### In the spec but not built as written

| Spec | App | Why |
|---|---|---|
| Triangle nudged 3 pt right | 1 pt offset, close to the board | The board itself shows about 1.25 pt |
| Edit sheet with a 10 pt corner and border | System sheet shape | macOS draws it |
| Traffic lights where the boards show them | System position | Moving them needs unsupported window changes |
| Dark document icon | Light page only | macOS ignores dark document icons |
| Separate small app icon | One drawing at every size | macOS 27 reframes legacy sizes |
| Visible focus on every control | The Samples list shows only its selected lane | A ring around the whole list would read as a panel |

## 9. Added after the review (2026-12-30)

- **Onyx:** a near-black appearance beside System, Light and Dark. Tokens now read the theme from the view environment, so a change repaints open windows and sheets.
- **Dot color:** Amber (default), Coral, Pink, Violet, Blue or Green, in Settings and the Appearance menu.
- **Icons:** a waveform, a dot grid and piano keys beside Samples, Patterns and Device. A speaker shows beside a sample's name while it plays.
- **Selection:** only the color changes. Selected names and tabs keep the same weight.
- **Sample previews:** the row and its speaker are drawn before the sound starts. The audio output stays open for 30 seconds after a preview, so the next one starts without a delay. This changed playback code, with the owner's approval.
- **Scrollbars:** they sit in the side margin on Samples and Device, clear of the values at the right edge.

The redesign is complete and this file is archived. Line numbers in section 8 refer to the code at the time of the review.
