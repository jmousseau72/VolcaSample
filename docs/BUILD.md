# Building VolcaSample

## Build the native macOS app

The [Swift package](../macOS/Package.swift) targets macOS 14 and later. The `VolcaCore` target handles Volca data, file formats and preview rendering. `VolcaSample` provides the SwiftUI application and CoreMIDI device connection. The macOS app uses system frameworks and three bundled fonts. It requires no separate audio conversion executable or Windows MIDI helper.

Install Xcode 26 or later with the macOS SDK and XCTest. The app icon needs that version. Run these commands from the repository root, with the full Xcode toolchain selected:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test --package-path macOS
./macOS/build-app.sh
open build/macOS/VolcaSample.app
```

Adjust `DEVELOPER_DIR` if Xcode is installed elsewhere. It can be omitted when the full Xcode installation is already selected. The test suite has 89 tests and can run without connecting the instrument.

### Work in Xcode

Open `macOS/VolcaSample.xcodeproj` and choose the `VolcaSample` scheme. Command-R builds and runs the complete app, with its icons and file types, and Command-U runs the tests. The project and `Package.swift` build the same files. The source folders are synchronized, so files added on disk or in Xcode appear in both without editing the project.

The project signs the app to run locally and has no development team. Choose your own under **Signing & Capabilities** if you need one. Apps built by Xcode have the same identifier as an installed VolcaSample, so they share its settings.

### Build with the script

The build script uses Swift's release configuration by default, creates `build/macOS/VolcaSample.app`, includes the project license, and ad-hoc signs the bundle. Use `CONFIGURATION=debug` for a debug bundle. To validate the signature after building:

```sh
codesign --verify --deep --strict --verbose=2 build/macOS/VolcaSample.app
```

The current macOS milestone (0.1.0) is a source build for local use. Distribution signing, notarization and a packaged Mac release are separate from this build. See the [macOS guide](../macOS/README.md) for features and [hardware testing](TESTING.md#native-macos-validation) for validation details. Generated application bundles, libraries and media exports are excluded from the repository.

## Original Windows 0.2.75 build

The [main project](../src/VolcaDesk.csproj) is a Windows Forms application written in C#. The .NET SDK compiler also builds VolcaPort.exe as a deterministic x86 executable against the Windows .NET Framework 4.x libraries. Keep both executables in the same directory.

## Build and test

Start PowerShell at the repository root on Windows x64. Install the .NET 10 SDK with Windows desktop support. The first restore needs access to NuGet. Put ffmpeg.exe and ffprobe.exe on PATH to run the audio tests.

```powershell
dotnet build .\src -c Release -warnaserror
dotnet run --project .\tests -c Release
```

The test app opens actual desktop windows. Leave the mouse and modifier keys alone until it closes. It uses a simulated MIDI transport and generated samples. You do not need a Volca. The optional command below also renders previews in a new directory. It only uses generated examples when no library file arguments are supplied.

```powershell
New-Item -ItemType Directory -Force .\build\previews
dotnet run --project .\tests -c Release -- .\build\previews\example.png
```

The two screenshots in the README use [ReadmePreview.cs](../tests/ReadmePreview.cs). Other test output may show machine-specific information. Check any image before sharing it.

## Package the release

Install Inno Setup 6.5 or later in the 6.x series with Polish, German and Spanish language files. The [build script](../installer/Build.ps1) downloads the Simplified Chinese language file from a pinned Inno Setup revision on the first run and verifies its SHA-256 checksum. You can pass `-Compiler` with the full path to ISCC.exe.

```powershell
.\installer\Build.ps1 -Portable
Get-Content .\build\0.2.75\SHA256SUMS.txt
```

The installer and ZIP use the same self-contained win-x64 publish directory. To exercise installer language selection, reinstallation and removal, run `.\installer\Test-Setup.ps1`. It builds a separate test installer in the build directory, with no registration or Start menu shortcuts. The production installer is for the current Windows user.

The script writes `SHA256SUMS.txt` and `MD5SUMS.txt` next to the finished packages. [Compare your build](../installer/README.md) with the published SHA-256 values from the [0.2.75 release](https://github.com/SimonArrowhead/VolcaDesk/releases/tag/v0.2.75). Building with a different SDK, runtime patch or packaging tool can produce different files. The packages are unsigned. The ZIP runs without installation but still stores user preferences on the PC.

## Third-party components

- The VolcaSample code, MIDI helper, example beat and build scripts are released under the [MIT license](../LICENSE).
- The macOS application uses Apple's SwiftUI, AppKit, CoreMIDI, AVFoundation and CryptoKit frameworks, and system zlib for deflated archives. It bundles the Archivo, Inter and JetBrains Mono fonts under the [SIL Open Font License](../macOS/Sources/VolcaSampleApp/Resources/Fonts). See the [macOS design system guide](../macOS/README.md#design-system).
- [NAudio.WinMM](https://www.nuget.org/packages/NAudio.WinMM/2.2.1) and [NAudio.Wasapi](https://www.nuget.org/packages/NAudio.Wasapi/2.2.1) 2.2.1 handle audio output and Windows audio-session information. See the [NAudio notice](../src/NAudio-LICENSE.txt).
- The Windows packages include the .NET 10 runtime and Windows Desktop components with the license and third-party notices supplied by the runtime packages.
- [Inno Setup](https://jrsoftware.org/isinfo.php) builds the installer. [FFmpeg and ffprobe](https://ffmpeg.org/download.html) are separate tools used for audio conversion. Neither FFmpeg nor a KORG driver is distributed in these packages.
- All product names belong to their respective owners. VolcaSample is an independent implementation. No KORG installer, firmware, factory library or sample pack is included.
