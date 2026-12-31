#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")" && pwd)"
configuration="${CONFIGURATION:-release}"
app_dir="$project_dir/../build/macOS/VolcaSample.app"

swift build --package-path "$project_dir" -c "$configuration" "$@"
bin_dir="$(swift build --package-path "$project_dir" -c "$configuration" "$@" --show-bin-path)"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$bin_dir/VolcaSample" "$app_dir/Contents/MacOS/VolcaSample"
rm -rf "$app_dir/Contents/Resources/Fonts"
cp -R "$project_dir/Sources/VolcaSampleApp/Resources/Fonts" "$app_dir/Contents/Resources/Fonts"
# The compiled icon carries the light and dark versions; the .icns files are drawn for each size.
icon_dir="$(mktemp -d)"
trap 'rm -rf "$icon_dir"' EXIT
if ! xcrun actool "$project_dir/Icons/AppIcon.icon" --compile "$icon_dir" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 14.0 \
    --output-partial-info-plist "$icon_dir/partial.plist" > "$icon_dir/actool.log"; then
    cat "$icon_dir/actool.log" >&2
    exit 1
fi
cp "$icon_dir/Assets.car" "$project_dir/Icons/AppIcon.icns" "$project_dir/Icons/Library.icns" "$project_dir/Icons/SongFile.icns" "$app_dir/Contents/Resources/"
cp "$project_dir/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/../LICENSE" "$app_dir/Contents/Resources/VolcaSample-LICENSE.txt"
codesign --force --sign - "$app_dir"
# macOS keeps showing an old icon until the bundle's date changes.
touch "$app_dir"
printf '%s\n' "$app_dir"
