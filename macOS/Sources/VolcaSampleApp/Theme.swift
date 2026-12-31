import AppKit
import CoreText
import SwiftUI

/// The only source of colour, type, spacing and shape in the interface.
/// This is the only place they are defined. docs/archive/ui-redesign has the original spec.
enum Theme {
    // MARK: Colour

    /// Window ground, and text on filled buttons.
    static let bg = Token(dark: 0x1f1e1c, light: 0xf2f2f2, onyx: 0x0a0a0a)
    /// Primary text, filled buttons and slider thumbs.
    static let ink = Token(dark: 0xf2f2f2, light: 0x1f1e1c, onyx: 0xf2f2f2)
    /// Secondary text, unselected names and quiet buttons.
    static let muted = Token(dark: 0xbab6b5, light: 0x5e5a59, onyx: 0xb4b1b0, contrastDark: 0xd7d3d2, contrastLight: 0x343230, contrastOnyx: 0xd7d3d2)
    /// Small labels, mono captions and slot numbers.
    static let soft = Token(dark: 0x9a9694, light: 0x5e5a59, onyx: 0x949190, contrastDark: 0xbab6b5, contrastLight: 0x343230, contrastOnyx: 0xbab6b5)
    /// Disabled text, control outlines, beat dots and unselected duration lines.
    static let faint = Token(dark: 0x7d7978, light: 0x8e8a89, onyx: 0x767271, contrastDark: 0xa8a4a2, contrastLight: 0x5e5a59, contrastOnyx: 0xa8a4a2)
    /// Lane rules and the inactive slider track.
    static let line = Token(dark: 0x343230, light: 0xd7d3d2, onyx: 0x272625, contrastDark: 0x7d7978, contrastLight: 0x8e8a89, contrastOnyx: 0x7d7978)
    /// Unselected pattern pads.
    static let fill = Token(dark: 0x2f2d2b, light: 0xe2dfde, onyx: 0x1c1b1a)
    /// Off-step dots, and the waveforms in the sample list.
    static let dot = Token(dark: 0x4a4745, light: 0xc9c5c4, onyx: 0x413f3d, contrastDark: 0x8e8a89, contrastLight: 0x7d7978, contrastOnyx: 0x8e8a89)
    /// The one live thing on a screen. Never buttons, focus or status.
    /// Follows the chosen dot color.
    static let accent = Token(dark: DotColor.amber.token.dark, light: DotColor.amber.token.light,
                              onyx: DotColor.amber.token.onyx, followsDotColor: true)

    /// A colour that follows the appearance. It reads the theme from the
    /// environment, so a change repaints open windows, sheets and popovers.
    /// Increase Contrast uses the contrast values where a token has them.
    struct Token: ShapeStyle {
        let dark: Int
        let light: Int
        let onyx: Int
        var contrastDark: Int?
        var contrastLight: Int?
        var contrastOnyx: Int?
        var followsDotColor = false

        func resolve(in environment: EnvironmentValues) -> Color.Resolved {
            if followsDotColor { return environment.dotColor.token.resolve(in: environment) }
            let (normal, contrast) = environment.isOnyx ? (onyx, contrastOnyx)
                : environment.colorScheme == .dark ? (dark, contrastDark) : (light, contrastLight)
            let isIncreased = environment.colorSchemeContrast == .increased
                || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            let hex = isIncreased ? contrast ?? normal : normal
            return Color.Resolved(colorSpace: .sRGB, red: Float(hex >> 16 & 0xff) / 255,
                                  green: Float(hex >> 8 & 0xff) / 255, blue: Float(hex & 0xff) / 255)
        }
    }

    // MARK: Space and shape

    /// The spacing scale, in points.
    enum Space {
        static let x4: CGFloat = 4
        static let x8: CGFloat = 8
        static let x12: CGFloat = 12
        static let x16: CGFloat = 16
        static let x20: CGFloat = 20
        static let x24: CGFloat = 24
        static let x28: CGFloat = 28
        static let x32: CGFloat = 32
        static let x36: CGFloat = 36
        static let x48: CGFloat = 48
    }

    /// Sizes the spec gives for particular parts of the window.
    enum Layout {
        /// Wide enough for the song grid, the widest thing in the window: 16 cells beside the left column.
        static let windowMinimum = CGSize(width: side * 2 + leftColumn + Space.x48 + songRow + songCellMinimum * 16, height: 660)
        static let windowDefault = CGSize(width: windowMinimum.width, height: 660)
        /// The system title bar, which the content extends under.
        static let titleBar: CGFloat = 52
        static let side: CGFloat = 40
        /// The part of the side margin that holds a list's scrollbar.
        static let scrollGutter: CGFloat = 24
        /// Centres the top row on the system traffic lights.
        static let topRowInset: CGFloat = 12
        static let topRow: CGFloat = 28
        /// Clears the system traffic lights.
        static let navigationLeading: CGFloat = 112
        static let leftColumn: CGFloat = 220
        static let titleGap: CGFloat = 6
        static let headerRow: CGFloat = 28
        static let playButton: CGFloat = 44
        static let playGlyph: CGFloat = 16
        /// Previous, stop and next beside the play button.
        static let transportButton: CGFloat = 28
        static let transportGlyph: CGFloat = 11
        /// The dice beside the Song label.
        static let titleGlyph: CGFloat = 9
        /// The icon beside a section name in the top row.
        static let sectionIcon: CGFloat = 13
        /// The drawn Volca beside Device, sized to match the symbols.
        static let deviceIcon = CGSize(width: 18, height: 12)
        /// The speaker beside the sample that is playing.
        static let speakerIcon: CGFloat = 11
        static let pill: CGFloat = 28
        static let primaryPill: CGFloat = 32
        /// The controls of a compact popover, which sets a small control size.
        static let smallPill: CGFloat = 18
        static let smallPrimaryPill: CGFloat = 22
        static let smallSlider: CGFloat = 18
        static let deviceLane: CGFloat = 48
        static let recentLane: CGFloat = 48
        static let target: CGFloat = 24
        static let statusRing: CGFloat = 7
        static let progress: CGFloat = 160
        /// Slot number before a name in a lane.
        static let slotNumber: CGFloat = 32
        static let partName: CGFloat = 188
        static let partNumber: CGFloat = 24
        static let stepCell: CGFloat = 36
        /// A hit at full level. Quieter hits are smaller, down to the next size.
        static let hitDot: CGFloat = 24
        static let quietestHitDot: CGFloat = 6
        /// A choice of dot color in Settings.
        static let colorDot: CGFloat = 20
        /// The keyboard cursor around a step, with a gap around the largest dot.
        static let cursorRing: CGFloat = 34
        static let beatDot: CGFloat = 6
        static let offDot: CGFloat = 4
        static let pad: CGFloat = 49
        /// Around the number of a pattern that has hits, on the pads in Song.
        static let padRing: CGFloat = 33
        static let sliderThumb: CGFloat = 12
        static let smallSliderThumb: CGFloat = 8
        static let partPopover: CGFloat = 380
        static let partSearch: CGFloat = 128
        static let levelsPopover: CGFloat = 330
        static let levelLabel: CGFloat = 48
        static let levelReadout: CGFloat = 36
        static let settings: CGFloat = 440
        static let sampleSearch: CGFloat = 220
        static let sampleLane: CGFloat = 34
        static let sampleName: CGFloat = 200
        static let sampleReadout: CGFloat = 72
        /// The waveform behind a duration line.
        static let laneWaveform: CGFloat = 26
        static let durationDot: CGFloat = 6
        /// The section number before each row of the song grid.
        static let songRow: CGFloat = 28
        static let songDot: CGFloat = 23
        /// How far the dot of the playing section draws in, for the ring and a gap.
        static let lapInset: CGFloat = 3
        /// The part of the ring that is lit.
        static let lapLength = 0.3
        /// The narrowest song cell with room for the dot and two-digit repeats.
        /// The minimum window width follows from it.
        static let songCellMinimum: CGFloat = 56
        static let songDetail: CGFloat = 36
        static let helpWindow = CGSize(width: 860, height: 640)
        static let helpMinimum = CGSize(width: 680, height: 420)
        static let helpTopics: CGFloat = 180
        /// The label or shortcut before a help entry.
        static let helpTerm: CGFloat = 160
        static let waveform: CGFloat = 120
        static let editSheet = CGSize(width: 720, height: 600)
        static let editLane: CGFloat = 44
        static let editLabel: CGFloat = 120
        static let editReadout: CGFloat = 150
        static let trimDot: CGFloat = 11
        static let auditionButton: CGFloat = 36
        static let numberField: CGFloat = 40
        static let newPatternSheet: CGFloat = 720
        static let importSheet: CGFloat = 880
        static let importLane: CGFloat = 28
        static let midiLane: CGFloat = 270
        static let previewStep: CGFloat = 13
        static let previewHit: CGFloat = 8
    }

    enum Radius {
        /// Pattern pads. Every other rounded shape is a circle or capsule.
        static let pad: CGFloat = 4
    }

    enum Opacity {
        static let pressed = 0.8
        /// A control that has no effect right now.
        static let unused = 0.35
        /// Keeps the duration line visible on the waveform.
        static let playingWaveform = 0.5
    }

    enum Stroke {
        /// Lane rules, outlines and playheads.
        static let rule: CGFloat = 1
        /// The selected duration line and the filled part of a slider track.
        static let strong: CGFloat = 2
    }

    // MARK: Type

    struct TypeRole {
        let font: Font
        /// The same font for AppKit text.
        let platformFont: NSFont
        let kerning: CGFloat
        let lineSpacing: CGFloat

        fileprivate init(_ face: Face, size: CGFloat, line: CGFloat, weight: CGFloat, tracking: CGFloat = 0) {
            let base = face.font(size: size, weight: weight)
            font = Font(base)
            platformFont = base
            kerning = tracking * size
            lineSpacing = max(0, line - (base.ascender - base.descender + base.leading))
        }
    }

    enum Text {
        static let title = TypeRole(.archivo, size: 32, line: 36, weight: 800, tracking: -0.02)
        /// The title on Device and in sheets.
        static let titleSmall = TypeRole(.archivo, size: 28, line: 32, weight: 800, tracking: -0.02)
        static let body = TypeRole(.inter, size: 13, line: 20, weight: 400)
        /// Primary buttons and headings. Never for selection, which changes only the color.
        static let bodyStrong = TypeRole(.inter, size: 13, line: 20, weight: 600)
        static let small = TypeRole(.inter, size: 12, line: 16, weight: 400)
        /// The pills of a compact popover.
        static let pill = TypeRole(.inter, size: 11, line: 14, weight: 400)
        /// The one primary action set in small text.
        static let smallStrong = TypeRole(.inter, size: 12, line: 16, weight: 600)
        static let readout = TypeRole(.jetBrainsMono, size: 12, line: 16, weight: 500)
        /// A readout that is over its limit.
        static let readoutStrong = TypeRole(.jetBrainsMono, size: 12, line: 16, weight: 600)
        /// The 1–16 step header.
        static let step = TypeRole(.jetBrainsMono, size: 11, line: 14, weight: 500)
    }

    /// The bundled typefaces. Fonts are made from the bundled files, so a
    /// different copy installed on the Mac is never used instead.
    fileprivate enum Face: String {
        case archivo = "Archivo"
        case inter = "Inter"
        case jetBrainsMono = "JetBrainsMono"

        func font(size: CGFloat, weight: CGFloat) -> NSFont {
            guard let descriptor = Self.bundled[self] else { return systemFont(size: size, weight: weight) }
            let weightAxis = NSNumber(value: 0x7767_6874) // 'wght'
            let weighted = CTFontDescriptorCreateCopyWithAttributes(descriptor, [
                kCTFontVariationAttribute: [weightAxis: weight],
            ] as CFDictionary)
            return CTFontCreateWithFontDescriptor(weighted, size, nil) as NSFont
        }

        private func systemFont(size: CGFloat, weight: CGFloat) -> NSFont {
            let systemWeight: NSFont.Weight = switch weight {
            case ..<450: .regular
            case ..<550: .medium
            case ..<700: .semibold
            default: .heavy
            }
            return self == .jetBrainsMono ? .monospacedSystemFont(ofSize: size, weight: systemWeight)
                                          : .systemFont(ofSize: size, weight: systemWeight)
        }

        private static let bundled: [Face: CTFontDescriptor] = {
            var found: [Face: CTFontDescriptor] = [:]
            for face in [Face.archivo, .inter, .jetBrainsMono] {
                guard let url = fontURL("\(face.rawValue).ttf") else { continue }
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
                found[face] = descriptors?.first
            }
            return found
        }()

        /// The app bundle keeps fonts in Resources/Fonts. A build run straight
        /// from the package keeps them in the package's resource bundle.
        private static func fontURL(_ file: String) -> URL? {
            let packageBundle = Bundle.main.url(forResource: "VolcaSample_VolcaSampleApp", withExtension: "bundle").flatMap(Bundle.init(url:))
            return [Bundle.main.resourceURL, packageBundle?.resourceURL]
                .compactMap { $0?.appendingPathComponent("Fonts").appendingPathComponent(file) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
    }
}

/// The appearances a person can choose.
enum Appearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    /// Dark on a near-black ground.
    case onyx = "Onyx"

    var id: Self { self }

    /// Sets the whole app's appearance. SwiftUI's preferredColorScheme does not
    /// go back to the system's once a window has been forced to another.
    @MainActor func apply() {
        NSApplication.shared.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark, .onyx: NSAppearance(named: .darkAqua)
        }
    }
}

/// The colors a person can choose for hits, the selected duration line and the
/// trim handles. Each keeps at least 3:1 against every ground.
enum DotColor: String, CaseIterable, Identifiable {
    case amber = "Amber"
    case coral = "Coral"
    case pink = "Pink"
    case violet = "Violet"
    case blue = "Blue"
    case green = "Green"

    var id: Self { self }

    var token: Theme.Token {
        switch self {
        case .amber: Theme.Token(dark: 0xf0a63a, light: 0xb86e00, onyx: 0xf0a63a)
        case .coral: Theme.Token(dark: 0xff7a66, light: 0xc8412c, onyx: 0xff7a66)
        case .pink: Theme.Token(dark: 0xf580b4, light: 0xc03478, onyx: 0xf580b4)
        case .violet: Theme.Token(dark: 0xb79cff, light: 0x7650d4, onyx: 0xb79cff)
        case .blue: Theme.Token(dark: 0x6fb3ff, light: 0x1f6fc4, onyx: 0x6fb3ff)
        case .green: Theme.Token(dark: 0x5fcf8f, light: 0x1b8351, onyx: 0x5fcf8f)
        }
    }
}

private struct DotColorKey: EnvironmentKey {
    static let defaultValue = DotColor.amber
}

private struct OnyxKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var dotColor: DotColor {
        get { self[DotColorKey.self] }
        set { self[DotColorKey.self] = newValue }
    }
    var isOnyx: Bool {
        get { self[OnyxKey.self] }
        set { self[OnyxKey.self] = newValue }
    }
}

extension View {
    /// Applies the chosen appearance and dot color to a window and everything it opens.
    func themeAppearance(_ appearance: Appearance, dotColor: DotColor) -> some View {
        onChange(of: appearance, initial: true) { appearance.apply() }
            .environment(\.isOnyx, appearance == .onyx)
            .environment(\.dotColor, dotColor)
    }

    func themeText(_ role: Theme.TypeRole) -> some View {
        font(role.font).kerning(role.kerning).lineSpacing(role.lineSpacing)
    }

    /// The ground, text colour, tint and default type of a window or sheet.
    func themeGround() -> some View {
        font(Theme.Text.body.font)
            .foregroundStyle(Theme.ink)
            .tint(Theme.ink)
            .background(Theme.bg)
    }
}
