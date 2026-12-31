#!/bin/bash
# Rebuilds macOS/Icons/AppIcon.icns, Library.icns and SongFile.icns from the SVG files in this folder.
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
icons_dir="$source_dir/../../../macOS/Icons"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

mkdir "$work_dir/app.iconset" "$work_dir/library.iconset" "$work_dir/song.iconset"
xcrun swift "$source_dir/render-icons.swift" "$source_dir" "$work_dir"
iconutil -c icns -o "$icons_dir/AppIcon.icns" "$work_dir/app.iconset"
iconutil -c icns -o "$icons_dir/Library.icns" "$work_dir/library.iconset"
iconutil -c icns -o "$icons_dir/SongFile.icns" "$work_dir/song.iconset"
