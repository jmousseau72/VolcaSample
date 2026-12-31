## UI redesign in progress
- The source of truth is docs/ui-redesign-spec.md. Reference images are in docs/design/.
- This is a visual and layout change only. Do not change MIDI, SysEx, file format, audio conversion or playback logic. If a layout change seems to need a logic change, stop and ask.
- Every colour, font and spacing value comes from the theme tokens. Never hard-code one in a view.
- Amber (accent) is used for one thing per screen, as the spec lists. Never for buttons, focus or status.
- Build after every change. Do not leave the app in a non-building state.
- Do not delete a feature because the new layout has no place for it. List it in docs/ui-redesign-plan.md under "Unplaced" and ask.
