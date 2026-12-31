# Icons

`icons.png` is the reference board. The screen boards from the finished redesign are in the [archive](../archive/ui-redesign/README.md).

## What ships

| File in `macOS/Icons` | Used for | Source |
|---|---|---|
| `AppIcon.icon` | the app icon in light and dark on macOS 26 and later | edit its SVG files and `icon.json` directly, or open it in Icon Composer |
| `AppIcon.icns` | app icon file for tools that read `.icns` | `icon-src/app-light.svg`, `app-32-light.svg`, `app-16-light.svg` |
| `Library.icns` | `.vlcspllib` documents | `icon-src/library-light.svg`, `library-32-light.svg`, `library-16-light.svg` |
| `SongFile.icns` | `.volcasong` and older `.vdsong` documents | `icon-src/song-light.svg`, `song-32-light.svg`, `song-16-light.svg` |

The dark SVG files in `icon-src` record the board's dark versions. No build step uses them: macOS shows no dark version of an `.icns` file.

## Rebuild

After changing an SVG file in `icon-src`, run this from the repository root:

```bash
./docs/design/icon-src/build-icons.sh
```

`macOS/build-app.sh` compiles `AppIcon.icon` with `actool`, which needs Xcode 26 or later, and copies the icons into the app.

## Differences from the board

- macOS draws the app icon's outer shape and edge highlight, in place of the board's hairline.
- `AppIcon.icon` has one drawing for every size. It uses the board's 64 pt version, whose neutral dots are larger, so they stay visible when the icon is small. macOS 27 clipped and reframed the separate 16 and 32 pt drawings when they were tried through an asset catalog.
- Library files show another app's icon if that app is the default owner of `.vlcspllib`, as KORG's Librarian is. Choosing VolcaSample under **Get Info → Open with → Change All…** shows its icon.
