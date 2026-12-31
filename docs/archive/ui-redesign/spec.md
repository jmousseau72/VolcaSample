# VolcaSample UI redesign spec ("Dots")

Design reference: https://claude.ai/code/artifact/9ca13430-2335-4450-8b9c-c736bbd36c4d
Reference images are in [boards](boards), and the icon board is in [docs/design](../../design/README.md): `patterns-dark.png`, `patterns-light.png`, `samples-dark.png`, `samples-light.png`, `device-dark.png`, `device-light.png`, `edit-sheet-dark.png`, `edit-sheet-light.png`, `icons.png`. They are exported at 2×: halve any pixel measurement taken from them to get points. All sizes in this spec are in points.

This spec replaces the current look of every screen. It does not change behaviour: MIDI, SysEx transfer, library file format, audio conversion and playback stay as they are. Where the spec and the reference boards disagree, the spec wins. Where the spec is silent, match the boards.

## 1. Principles

1. **One colour per window.** The whole window is a single ground colour. No sidebar tint, no panels, no cards, no shadows. Structure comes from 1 px hairlines and spacing.
2. **One accent, one job per view.** Amber marks the single live thing: hits on Patterns, the selected sample's duration line on Samples, the trim handles in the edit sheet. Never use it for buttons, toggles, focus fills, status or decoration.
3. **Dots and lanes.** Rows are lanes separated by hairlines. Values are dots on those lanes. Controls that would be a square thumb or cell elsewhere are round here.
4. **Show exceptions, not defaults.** A value that is the same on every row (Level 100%, Speed 1.00×, "Ready", 16/16) is not shown. Show it only when it differs from the default.
5. **Say each thing once.** Connection state, slot counts and playback time each appear in exactly one place.
6. **Light, dark and onyx are the same layout** with swapped tokens. Follow the system appearance unless the user picks one. Onyx is a near-black dark theme and is only ever chosen by hand.

## 2. Tokens

### Colour

| Token | Dark | Light | Onyx | Use |
|---|---|---|---|---|
| `bg` | `#1f1e1c` | `#f2f2f2` | `#0a0a0a` | window ground, text on filled buttons |
| `ink` | `#f2f2f2` | `#1f1e1c` | `#f2f2f2` | primary text, filled buttons, waveform, slider thumbs |
| `muted` | `#bab6b5` | `#5e5a59` | `#b4b1b0` | secondary text, unselected names, quiet buttons |
| `soft` | `#9a9694` | `#5e5a59` | `#949190` | small labels, mono captions, slot numbers |
| `faint` | `#7d7978` | `#8e8a89` | `#767271` | disabled text, control outlines, beat dots, unselected duration lines |
| `line` | `#343230` | `#d7d3d2` | `#272625` | 1 px lane rules, inactive slider track |
| `fill` | `#2f2d2b` | `#e2dfde` | `#1c1b1a` | unselected pattern pads |
| `dot` | `#4a4745` | `#c9c5c4` | `#413f3d` | off-step dots |
| `accent` | `#f0a63a` | `#b86e00` | `#f0a63a` | the one live thing (see Principle 2) |

Define these once (asset catalog colours with Any/Dark appearances, or one theme type) and reference them by name. No hard-coded colour values in views. The light accent is darker on purpose so it keeps 3:1 against the light ground.

The user can change the color of the live thing in Settings or the Appearance menu. `accent` takes the chosen color everywhere it is used. Amber is the default, and each choice keeps at least 3:1 against its ground:

| Dot color | Dark and Onyx | Light |
|---|---|---|
| Amber | `#f0a63a` | `#b86e00` |
| Coral | `#ff7a66` | `#c8412c` |
| Pink | `#f580b4` | `#c03478` |
| Violet | `#b79cff` | `#7650d4` |
| Blue | `#6fb3ff` | `#1f6fc4` |
| Green | `#5fcf8f` | `#1b8351` |

Window traffic lights are the system's own; do not draw them.

### Type

| Role | Face | Size / line | Weight | Notes |
|---|---|---|---|---|
| Title | Archivo | 32 / 36 | 800 | tracking −0.02em; 28 pt in the edit sheet and on Device |
| Body, labels, buttons | Inter | 13 | 400; 600 for primary buttons. Selection never changes the weight | sentence case everywhere |
| Small | Inter | 12 | 400 | counts, hints, section labels |
| Readout | JetBrains Mono | 12 | 500 | all numbers with units, slot numbers, timestamps; tabular |
| Step number | JetBrains Mono | 11 | 500 | the 1–16 header only |

Archivo, Inter and JetBrains Mono are all SIL Open Font License, so they can ship in an open-source app. Bundle them. If bundling is not wanted, fall back to SF Pro (same weights) and SF Mono.

Units always follow a space: `0.231 s`, `14 KB`, `120 BPM`. Same decimals for the same kind of value (seconds: three).

### Space and shape

- Scale: 4, 8, 12, 16, 20, 24, 28, 32, 36, 48.
- Design size 1120 × 640 pt. The window is resizable; the left column is fixed width and the right column takes the rest.
- Window padding: 24 top, 40 sides, 32 bottom.
- Corners: 4 pt on pattern pads; fully round on pills (Loop, Reverse, Look again, Apply) and on every dot and play button. No other rounded shapes.
- Rules: 1 pt, `line`. Selected-sample duration line and filled slider track: 2 pt.

## 3. Window shell (all screens)

- **No sidebar.** Replace it with one top row, 28 pt high, inside the window's title-bar area: `Samples`, `Patterns`, `Device` as text buttons, 24 pt apart. Each has a 13 pt icon before its name in the same color: a waveform, a grid of dots and piano keys. Current section: `ink`. Others: `muted`. The weight stays 400. No underline, no background.
- **Right side of the same row** (12 pt text): a hollow 7 pt ring plus "Volca Sample 2 not connected" in `soft`; when connected, a filled ring and "Volca Sample 2 connected" in `ink`. Then `Receive` and `Send` text buttons: `faint` and disabled while disconnected, `ink` when connected.
- This row is the only place connection state appears. Remove the sidebar device card, the bottom status bar and the unlabelled toolbar glyphs.
- 36 pt below the row, every main screen is two columns: a **left column** 220 pt wide and a **right column** filling the rest, 48 pt apart.
- **Left column pattern:** mono caption (12, `soft`) → title (Archivo 32) 6 pt below → meta line (13, `soft`) 8 pt below → primary action row 28 pt below → quiet text actions 20 pt below → a block pinned to the bottom of the column.
- **Right column pattern:** a 28 pt header row, then lanes. Each lane has a 1 pt `line` rule on top. Lanes share the available height equally where the count is fixed (Patterns), otherwise use a fixed lane height.

## 4. Patterns

Left column:
- Caption `Pattern 01`, title = pattern name, meta `4 hits · 16 steps`.
- Primary row: 44 pt round Play button (`ink` fill, `bg` triangle, nudged 3 pt right for optical centre), `120 BPM` readout (click to edit), then a `Loop` pill pushed to the right edge (28 pt high, 1 pt `faint` outline when on; `line` outline and `muted` text when off).
- Quiet actions: `Rename`, `Clear hits`.
- Bottom block: a 4 × 4 pad of the 16 patterns. Each pad 49 pt high, 8 pt gaps, 4 pt corners, mono two-digit number centred. Unselected: `fill` ground, `muted` text. Selected: `ink` ground, `bg` text. The pad replaces the pattern table; pattern names show in the title when selected and in a tooltip on hover.

Right column:
- Header row: `Part` label (12, `soft`) over a 160 pt name column, then step numbers 1–16 in 16 equal columns. Numbers on beats 1, 5, 9, 13 are `ink`; the rest `soft`. Clicking a number skips or un-skips that step; a skipped step's number and its whole column drop to `faint` with a strike-through on the number.
- Ten lanes, one per part. Name column: slot number (mono 12, `soft`) then the sample name. The selected part is `ink`; others `muted`, all at weight 400. The name column is 160 pt and shows names in full where they fit; truncate with an ellipsis only beyond that, with the full name in a tooltip.
- Each step is a cell the full column width and 36 pt high (the click target) with a centred dot:
  - off: 4 pt, `dot`
  - off, on a beat (steps 1, 5, 9, 13): 6 pt, `faint`
  - hit: 20 pt, `accent`
- The playhead, when playing, is a 1 pt `ink` vertical line through the current step column. It is not amber.
- Selecting a part (click its name) is how its sound parameters are reached. Their layout is not designed yet: keep the existing parameter UI, restyled with these tokens, in a sheet or popover from the part name.

Removed from this screen: the pattern table and its `Active steps` and `Status` columns, the legend, the hint line, undo/redo buttons (they stay in the Edit menu with ⌘Z / ⇧⌘Z), `Compare with Volca` (see section 9).

## 5. Samples

Left column (the selected sample):
- Caption `Slot 000`, title = sample name, meta `0.231 s · 14 KB`.
- Primary row: 44 pt round Play button, then `0.000 / 0.231 s` readout. This is the only place playback time is shown.
- Quiet actions: `Edit`, `Replace`.
- Bottom block: the waveform, 220 × 120 pt (see section 8).

Right column:
- Header row: a search field 220 pt wide drawn as an underline only (1 pt `faint`, 12 pt text, placeholder "Search samples or slot"); at the right `151 of 200 slots · 49 free` (12, `soft`) and an `Import audio` text button (12, 600).
- One lane per occupied slot, fixed height 34 pt, the list scrolls. Its scrollbar sits in the window's side margin, never over the times. Lane contents:
  - Name column, 200 pt: slot number (mono 12, `soft`) and name.
  - Duration lane, flexible: a horizontal line from the column's left edge whose length is `duration ÷ longest duration in the library`, ending in a dot. Unselected: 1 pt line and 6 pt dot in `faint`. Selected: 2 pt line and 12 pt dot in `accent`.
  - Readout, 72 pt, right-aligned mono: `0.231 s`.
  - Level and speed appear as extra mono readouts before the duration readout **only** when they are not 100% and 1.00×.
  - A sample whose audio is missing shows `No audio` in `muted` in place of the duration line. There is no `Audio` column.
- The selected lane has `ink` text; others `muted`. The weight stays 400.
- The whole right column is the drop target for audio files. While a drag is over it, show a 1 pt `ink` outline around the column and replace the count text with "Drop to import · 49 free". There is no permanent drop band. Conversion details (31,250 Hz, 16-bit mono) move to the import progress message.
- `Audition on select` and `Show empty slots` move to the View menu as checkable items.

## 6. Device

Left column:
- Caption `USB MIDI`, title `Volca Sample 2` (28 pt, one line), meta `Not connected` or `Connected`.
- One paragraph (13 / 20, `muted`), 28 pt below: "Plug it into your Mac with a USB cable and turn it on. The app finds it on its own." Hidden when connected.
- A `Look again` pill (32 pt high, 1 pt `faint` outline, 600), always enabled.

Right column:
- Header `MIDI ports` with `1 input · 1 output` at the right.
- Three lanes, 48 pt: `Input`, `Output`, `Channel`. Label column 160 pt in `muted`; value in `ink`. Show the actual port names whenever CoreMIDI lists ports, connected or not. `Channel` shows `Not set` until known. Never show a bare dash.
- 36 pt gap, header `Activity`, then log lanes (48 pt): timestamp in mono 12 `muted` in the 160 pt column, message in `ink`. Newest first. Close the list with one final rule.
- "Verified sample transfers" becomes a log line after each verified transfer, not a standing label.
- The screen is named `Device` everywhere (navigation and title area).

## 7. Edit sample sheet

Sheet 720 × 600 pt, `bg` ground, 1 pt `line` border, 10 pt corners, 32 pt padding.

- Header: caption `Slot 000 · name` (mono 12, `soft`) above the name field. The field is the title: Archivo 28, underline only (1 pt `faint`), 24 characters max. To its right, bottom-aligned: `10/24 · 31,250 Hz · 16-bit mono` (mono 12, `soft`).
- Waveform, full width × 120 pt, 28 pt below. Trim handles are 1 pt `accent` vertical lines with an 11 pt `accent` dot on top; both drag. The region outside the handles is drawn in `faint`.
- Four slider lanes, 44 pt each, hairline on top and one closing rule: `Trim start`, `Trim end`, `Level`, `Speed`.
  - Label column 120 pt. Readout column 150 pt, right-aligned mono. **Every track is the same length** and starts and ends on the same x.
  - Thumb: 12 pt `ink` dot. Filled part: 2 pt `ink`. Rest: 1 pt `line`.
  - Trim readouts give samples then seconds: `7,210 · 0.231 s`. Clicking a readout edits it as a number.
  - Speed fills from the 1.00× position outward, not from the left, so an untouched speed has no fill. Double-click the thumb to return to 1.00×; there is no separate `1×` button.
- Toggles, 16 pt below: `Reverse` and `Normalize peak` as pills (28 pt). Off: `line` outline, `muted` text. On: `ink` fill, `bg` text. At the right of that row: resulting `14 KB · 0.231 s` (mono 12, `soft`).
- Footer, pinned to the bottom: a 36 pt round outlined Audition button with the word `Audition`, then `Reset` 16 pt further right; at the far right `Cancel` (text) and `Apply edit` (32 pt pill, `ink` fill, `bg` text, 600). `Apply edit` is the only filled control in the sheet. Return applies, Escape cancels.

## 8. Waveform

- Traditional waveform: one filled shape of the signal around a centre line, in `ink`, with a 1 pt `ink` centre line. Not bars, not a stroke-only line.
- Compute min/max per horizontal point from the 16-bit mono PCM and fill between them.
- No background box behind it; it sits directly on the window ground.
- Playback position: a 1 pt `ink` vertical line. Trim handles: section 7.

## 9. Decisions to confirm before building

These were on the old screens and have no drawn home yet. The defaults below are what to build unless told otherwise.

1. **Compare with Volca**: a third text button, `Compare`, beside `Receive` and `Send` in the top row, disabled while disconnected.
2. **Open library / save**: File menu only (⌘O, ⌘S); the library file name shows in the window title.
3. **Per-part sound parameters on Patterns**: keep the existing controls, restyled, in a popover from the part name.
4. **Empty slots on Samples** (when `Show empty slots` is on): a lane with the slot number and `Empty` in `faint`, no duration line.

## 10. States and accessibility

- Hover on any text button or lane name: text goes to `ink`. Pressed: 80% opacity.
- Keyboard focus: a 2 pt `ink` ring, 2 pt offset. Not amber.
- Disabled: `faint` text, no outline change, not focusable.
- Every dot, pad, pill and round button is a real control with an accessibility label ("Part 1, step 5, hit"), a role and a value. Step cells toggle with Space. Arrow keys move between steps and parts.
- Minimum click target 24 × 24 pt; step cells are full column width × 36 pt.
- Nothing is conveyed by colour alone: a hit is also larger; the selected sample's line is also thicker, with a larger dot.
- Respect Reduce Motion: no animated playhead easing, no dot scale animation.

## 11. Icons

- Motif: a 4 × 4 grid of dots on a rounded-square tile; four amber hits at row/column (1,1), (2,3), (3,2), (4,4); the other twelve are small neutral dots.
- Tile: light appearance `#f2f2f2` with a `#d7d3d2` hairline; dark appearance `#1f1e1c` with a `#3d3a38` hairline. Hits `#b86e00` on light, `#f0a63a` on dark.
- Sizes: 128 and 64 use the full 4 × 4. 32 uses the 4 × 4 with larger neutral dots. 16 uses a 2 × 2 of four equal dots, one amber (top left) and three neutral, on whole pixels.
- Document icon (`.vlcspllib`): a page with a folded corner, the same dot grid, and an ink band along the bottom reading `LIB` in mono. At 32 and 16 the band drops and the grid becomes the 2 × 2.
- Export from the Icons board; build the `.icns` and the document icon from those.

## 12. Acceptance checklist

- [ ] No view contains a hard-coded colour; every colour is a token and both appearances render correctly.
- [ ] The window has one ground colour edge to edge; no sidebar, panel, card, shadow or status bar remains.
- [ ] Exactly one kind of thing is amber on each screen.
- [ ] Connection state, slot counts and playback time each appear once.
- [ ] No column or readout shows a value that is identical on every row.
- [ ] Numeric readouts are mono, right-aligned and share a right edge; labels share a left edge.
- [ ] Left column is 220 pt on every screen; the right column's lanes start and end on the same x on every screen.
- [ ] All four edit-sheet tracks are the same length.
- [ ] Waveforms are filled traditional waveforms.
- [ ] VoiceOver reads every control with a name, role and value; the whole UI works from the keyboard.
- [ ] Behaviour is unchanged: import, edit, replace, audition, pattern editing, send, receive and compare all still work.
