#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")" && pwd)"
configuration="${CONFIGURATION:-release}"
app_dir="$project_dir/../build/macOS/VolcaDesk.app"

swift build --package-path "$project_dir" -c "$configuration" "$@"
bin_dir="$(swift build --package-path "$project_dir" -c "$configuration" "$@" --show-bin-path)"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$bin_dir/VolcaDeskMac" "$app_dir/Contents/MacOS/VolcaDeskMac"
rm -rf "$app_dir/Contents/Resources/Fonts"
cp -R "$project_dir/Sources/VolcaDeskMac/Resources/Fonts" "$app_dir/Contents/Resources/Fonts"
cp "$project_dir/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/../LICENSE" "$app_dir/Contents/Resources/VolcaDesk-LICENSE.txt"
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
