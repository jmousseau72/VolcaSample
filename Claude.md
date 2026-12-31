## UI
The redesign is complete. Its spec, plan and boards are archived in docs/archive/ui-redesign/. These rules still apply to interface work:
- Keep interface changes to visuals and layout. Do not change MIDI, SysEx, file format, audio conversion or playback logic. If a layout change seems to need a logic change, stop and ask.
- Every colour, font and spacing value comes from the theme tokens. Never hard-code one in a view.
- Amber (accent) is used for one thing per screen, as the archived spec lists. Never for buttons, focus or status.
- Build after every change. Do not leave the app in a non-building state.
- Do not delete a feature because a layout has no place for it. Ask.
