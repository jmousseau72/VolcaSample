import AppKit
import CoreText
import SwiftUI

/// The only source of colour, type, spacing and shape in the interface.
/// Values come from docs/ui-redesign-spec.md, section 2.
enum Theme {
    // MARK: Colour

    /// Window ground, and text on filled buttons.
    static let bg = color("bg", dark: 0x1f1e1c, light: 0xf2f2f2)
    /// Primary text, filled buttons, waveform and slider thumbs.
    static let ink = color("ink", dark: 0xf2f2f2, light: 0x1f1e1c)
    /// Secondary text, unselected names and quiet buttons.
    static let muted = color("muted", dark: 0xbab6b5, light: 0x5e5a59)
    /// Small labels, mono captions and slot numbers.
    static let soft = color("soft", dark: 0x9a9694, light: 0x5e5a59, contrastDark: 0xbab6b5, contrastLight: 0x343230)
    /// Disabled text, control outlines, beat dots and unselected duration lines.
    static let faint = color("faint", dark: 0x7d7978, light: 0x8e8a89, contrastDark: 0xa8a4a2, contrastLight: 0x5e5a59)
    /// Lane rules and the inactive slider track.
    static let line = color("line", dark: 0x343230, light: 0xd7d3d2, contrastDark: 0x7d7978, contrastLight: 0x8e8a89)
    /// Unselected pattern pads.
    static let fill = color("fill", dark: 0x2f2d2b, light: 0xe2dfde)
    /// Off-step dots.
    static let dot = color("dot", dark: 0x4a4745, light: 0xc9c5c4, contrastDark: 0x8e8a89, contrastLight: 0x7d7978)
    /// The one live thing on a screen. Never buttons, focus or status.
    static let accent = color("accent", dark: 0xf0a63a, light: 0xb86e00)

    /// A colour that follows the appearance. Increase Contrast uses the
    /// contrast values where a token has them.
    private static func color(_ name: String, dark: Int, light: Int, contrastDark: Int? = nil, contrastLight: Int? = nil) -> Color {
        Color(nsColor: NSColor(name: "theme.\(name)") { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let isIncreased = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
                || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            let normal = isDark ? dark : light
            let hex = isIncreased ? (isDark ? contrastDark : contrastLight) ?? normal : normal
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
                           blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        })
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
        static let windowMinimum = CGSize(width: 900, height: 600)
        static let windowDefault = CGSize(width: 1120, height: 640)
        /// The system title bar, which the content extends under.
        static let titleBar: CGFloat = 52
        static let side: CGFloat = 40
        /// Centres the top row on the system traffic lights.
        static let topRowInset: CGFloat = 12
        static let topRow: CGFloat = 28
        /// Clears the system traffic lights.
        static let navigationLeading: CGFloat = 112
        static let leftColumn: CGFloat = 220
        static let titleGap: CGFloat = 6
        static let headerRow: CGFloat = 28
        static let playButton: CGFloat = 44
        static let pill: CGFloat = 28
        static let primaryPill: CGFloat = 32
        static let deviceLane: CGFloat = 48
        static let target: CGFloat = 24
        static let statusRing: CGFloat = 7
        static let progress: CGFloat = 160
        /// Slot number before a name in a lane.
        static let slotNumber: CGFloat = 32
        static let partName: CGFloat = 160
        static let stepCell: CGFloat = 36
        static let hitDot: CGFloat = 20
        static let beatDot: CGFloat = 6
        static let offDot: CGFloat = 4
        static let pad: CGFloat = 49
        static let sliderThumb: CGFloat = 12
        static let partPopover: CGFloat = 600
        static let sampleSearch: CGFloat = 220
        static let sampleLane: CGFloat = 34
        static let sampleName: CGFloat = 200
        static let sampleReadout: CGFloat = 72
        static let selectedDurationDot: CGFloat = 12
        static let durationDot: CGFloat = 6
        static let waveform: CGFloat = 120
        static let editSheet = CGSize(width: 720, height: 600)
        static let editLane: CGFloat = 44
        static let editLabel: CGFloat = 120
        static let editReadout: CGFloat = 150
        static let trimDot: CGFloat = 11
        static let auditionButton: CGFloat = 36
        static let numberField: CGFloat = 40
        static let renameSheet: CGFloat = 560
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

    enum Size {
        static let iconSmall: CGFloat = 16
        static let icon: CGFloat = 20
        static let control: CGFloat = 40
        static let target: CGFloat = 44
    }

    enum Opacity {
        static let pressed = 0.8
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
        let kerning: CGFloat
        let lineSpacing: CGFloat

        fileprivate init(_ face: Face, size: CGFloat, line: CGFloat, weight: CGFloat, tracking: CGFloat = 0) {
            let base = face.font(size: size, weight: weight)
            font = Font(base)
            kerning = tracking * size
            lineSpacing = max(0, line - (base.ascender - base.descender + base.leading))
        }
    }

    enum Text {
        static let title = TypeRole(.archivo, size: 32, line: 36, weight: 800, tracking: -0.02)
        /// The title on Device and in sheets.
        static let titleSmall = TypeRole(.archivo, size: 28, line: 32, weight: 800, tracking: -0.02)
        static let body = TypeRole(.inter, size: 13, line: 20, weight: 400)
        /// Selected or primary body text.
        static let bodyStrong = TypeRole(.inter, size: 13, line: 20, weight: 600)
        static let small = TypeRole(.inter, size: 12, line: 16, weight: 400)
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
            let packageBundle = Bundle.main.url(forResource: "VolcaDeskMac_VolcaDeskMac", withExtension: "bundle").flatMap(Bundle.init(url:))
            return [Bundle.main.resourceURL, packageBundle?.resourceURL]
                .compactMap { $0?.appendingPathComponent("Fonts").appendingPathComponent(file) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
    }
}

extension View {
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

/// The filled button: ink ground with text in the window colour.
struct FilledButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .themeText(Theme.Text.bodyStrong)
            .foregroundStyle(isEnabled ? Theme.bg : Theme.faint)
            .padding(.horizontal, Theme.Space.x16)
            .frame(minHeight: Theme.Space.x28)
            .background { if isEnabled { Capsule().fill(Theme.ink) } }
            .overlay { if !isEnabled { Capsule().strokeBorder(Theme.line, lineWidth: Theme.Stroke.rule) } }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? Theme.Opacity.pressed : 1)
    }
}

extension ButtonStyle where Self == FilledButtonStyle {
    static var filled: FilledButtonStyle { FilledButtonStyle() }
}
