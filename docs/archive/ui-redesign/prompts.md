# VolcaSample UI redesign: prompts for Claude Code

## Setup (once)

1. Put `VolcaSample-UI-Redesign-Spec.md` in the repo at `docs/ui-redesign-spec.md`.
2. Export the boards from the design canvas as PNG and save them in `docs/design/` with these names: `patterns-dark.png`, `patterns-light.png`, `samples-dark.png`, `samples-light.png`, `device-dark.png`, `device-light.png`, `edit-sheet-dark.png`, `edit-sheet-light.png`, `icons.png`.
3. Work on a branch (`ui-dots`). Run the prompts in order, one per session or one per commit. Review and build after each before moving on.
4. Add the block below to the repo's `CLAUDE.md` so every session carries it.

```markdown
## UI redesign in progress
- The source of truth is docs/ui-redesign-spec.md. Reference images are in docs/design/.
- This is a visual and layout change only. Do not change MIDI, SysEx, file format, audio conversion or playback logic. If a layout change seems to need a logic change, stop and ask.
- Every colour, font and spacing value comes from the theme tokens. Never hard-code one in a view.
- Amber (accent) is used for one thing per screen, as the spec lists. Never for buttons, focus or status.
- Build after every change. Do not leave the app in a non-building state.
- Do not delete a feature because the new layout has no place for it. List it in docs/ui-redesign-plan.md under "Unplaced" and ask.
```

---

## Prompt 0: Audit and plan (no code changes)

```text
Read docs/ui-redesign-spec.md in full and look at every image in docs/design/.

Then read the app's UI code and write docs/ui-redesign-plan.md. Do not change any source file in this step.

The plan must contain:
1. A map of the current UI: each screen, sheet and shared component, with the file and type that implements it, and the UI framework it uses.
2. Where colours, fonts and spacing are defined today, and every place a view hard-codes one.
3. For each section of the spec (3 to 8 and 11), the files that will change, what will be added and what will be removed.
4. "Unplaced": every existing control, menu item or readout that the spec does not give a home to. Check section 9 of the spec first; anything beyond those four goes here.
5. "Risks": anything in the spec that the current architecture makes hard (for example a table view that cannot draw the duration lane), with the approach you recommend.
6. "Questions": anything ambiguous. Ask rather than guess.

Finish by telling me the plan is ready and listing the Unplaced items and Questions in your reply.
```

## Prompt 1: Theme tokens and fonts

```text
Implement section 2 of docs/ui-redesign-spec.md.

- Add the nine colour tokens with dark and light values so they follow the system appearance. Name them exactly as the spec does.
- Add the type roles (title, body, small, readout, step number) as reusable styles. Bundle Archivo (800), Inter (400, 600) and JetBrains Mono (500) with their OFL licence files, register them, and fall back to the system faces if loading fails.
- Add the spacing scale as named constants.
- Replace every hard-coded colour, font and spacing value in the existing views with these tokens, choosing the nearest role. Do not change any layout yet.
- Remove the old colour and font definitions once nothing uses them.

The app should build and look roughly like before with the new palette and type. Tell me any value you could not map to a token.
```

## Prompt 2: Window shell

```text
Implement section 3 of docs/ui-redesign-spec.md, using docs/design/patterns-dark.png as the reference for the top row.

- Remove the sidebar, the sidebar device card, the bottom status bar and the toolbar icon buttons.
- Add the top row: Samples, Patterns, Device on the left; connection status, Receive and Send on the right (plus Compare, per section 9.1). Wire the buttons to the existing actions. Keep the system traffic lights.
- Make the window one ground colour edge to edge, including the title-bar area.
- Add a reusable two-column screen container: 220 pt left column, 48 pt gap, flexible right column, with the window padding from the spec. Add a reusable lane row (1 pt top rule) and the left-column header (caption, title, meta).
- Move "Audition on select" and "Show empty slots" to the View menu, and make sure undo/redo and open/save exist as menu items with their shortcuts.
- Put the existing Samples, Patterns and Device content inside the new container unchanged for now.

Connection state must now appear only in the top row. Build, then tell me what moved to menus.
```

## Prompt 3: Patterns

```text
Implement section 4 of docs/ui-redesign-spec.md. References: docs/design/patterns-dark.png and patterns-light.png.

- Left column: caption, pattern name, meta, the 44 pt round Play button, BPM readout, Loop pill, Rename and Clear hits, and the 4 × 4 pattern pad pinned to the bottom.
- Right column: the step-number header and ten part lanes with dots, exactly to the sizes and colours in the spec. Each step is a full-width, 36 pt high control.
- Remove the pattern table, the legend and the hint line.
- Keep all existing behaviour: selecting a pattern, toggling hits, skipping steps, playback, loop, tempo, rename, clear. The playhead is a 1 pt ink line, not amber.
- Part sound parameters: per section 9.3, open the existing controls from the part name in a popover, restyled with tokens.
- Accessibility per section 10: labels, values, Space to toggle, arrow keys to move.

Check both appearances against the reference images and tell me any difference you could not resolve.
```

## Prompt 4: Samples

```text
Implement sections 5 and 8 of docs/ui-redesign-spec.md. References: docs/design/samples-dark.png and samples-light.png.

- Left column: slot caption, name, meta, Play button with the single time readout, Edit and Replace, and the waveform pinned to the bottom.
- Waveform: a filled traditional waveform computed as min/max per point from the PCM, drawn in ink on the window ground with a centre line. Make this one reusable view; the edit sheet will use it too.
- Right column: the underline search field, the slot count, Import audio, and one 34 pt lane per sample with the duration line and dot. Scale line length to the longest sample in the library.
- Show level and speed readouts only when they differ from 100% and 1.00×. Show "No audio" instead of a line when audio is missing. Remove the Level, Speed, Size and Audio columns.
- Make the whole right column the drop target, with the drag-over state from the spec. Remove the permanent drop band.
- Empty slots per section 9.4 when the View menu item is on.

Keep selection, search, audition-on-select, import, replace and keyboard navigation working. Build and compare with the references.
```

## Prompt 5: Device

```text
Implement section 6 of docs/ui-redesign-spec.md. References: docs/design/device-dark.png and device-light.png.

- Rename the screen to Device everywhere.
- Left column: caption, title, state, the one-paragraph instruction (hidden when connected) and the Look again pill wired to the existing connection check. It is always enabled.
- Right column: MIDI ports lanes with real port names from CoreMIDI whenever ports exist, Channel showing "Not set" until known, then the Activity log as lanes, newest first.
- Turn "Verified sample transfers" into a log entry written after each verified transfer.
- Remove the old card, the collapsed "Available MIDI ports" disclosure and the footer text.
```

## Prompt 6: Edit sample sheet

```text
Implement section 7 of docs/ui-redesign-spec.md. References: docs/design/edit-sheet-dark.png and edit-sheet-light.png.

- Rebuild the sheet at 720 × 600 with the name field as the title, the shared waveform view with draggable amber trim handles, four slider lanes with identical track length, the two toggle pills and the footer.
- Sliders: 12 pt ink dot thumb, 2 pt ink fill, 1 pt rest. Speed fills outward from 1.00×; double-click the thumb resets it. Remove the separate 1× button.
- Trim readouts show samples then seconds and are editable by click.
- Footer order: Audition, Reset on the left; Cancel, Apply edit on the right. Apply edit is the only filled control. Return applies, Escape cancels.
- Draw the waveform outside the trim handles in the faint token.

All existing edit behaviour (trim, level, speed, reverse, normalize, audition, reset, apply) must be unchanged.
```

## Prompt 7: Icons

```text
Implement section 11 of docs/ui-redesign-spec.md using docs/design/icons.png.

- Recreate the app icon as vector art at 16, 32, 64, 128, 256, 512 and 1024 (with @2x where the asset catalog needs it), in light and dark appearances. Use the 2 × 2 mark at 16 and the bolder 4 × 4 at 32, on whole pixels.
- Create the .vlcspllib document icon the same way and register it for the document type in Info.plist.
- Put the vector sources in docs/design/icon-src/ and the generated assets in the asset catalog. Write the generation steps in docs/design/README.md so the icons can be rebuilt.
```

## Prompt 8: Review and clean-up

```text
Go through the acceptance checklist in section 12 of docs/ui-redesign-spec.md one item at a time. For each item, say pass or fail with the file and line that shows it, and fix every failure.

Then:
- Search the UI code for hard-coded colours, font names and numeric paddings that are not from the spacing scale; fix them.
- Delete views, assets and styles that are no longer used.
- Run the app in dark and light, and with Increase Contrast and Reduce Motion on; fix what breaks.
- Run VoiceOver through each screen and the sheet; fix any control without a name, role or value.
- Update the README screenshots and add a short "Design" section pointing to docs/ui-redesign-spec.md.

Finish with a list of anything in the spec you did not implement and why.
```
