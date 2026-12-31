// FacetteTokens.swift
// Generated from Facette's tokens.json by facette-gen. Do not edit by hand:
// change the design system and regenerate, so every app stays in step.
// Facette tokens version 1.

import AppKit
import CoreText
import SwiftUI

/// Facette's three colour variants. Dark and Light follow the system;
/// Contrast is the high-contrast black set (apps map Onyx onto it).
enum FacetteVariant: String, CaseIterable, Sendable {
    case dark
    case light
    case contrast
}

/// Every Facette colour role, resolved for one variant.
struct FacettePalette: Equatable, @unchecked Sendable {
    /// Window, page and sheet background.
    let ground: NSColor
    /// Panels and sections that sit on ground (Quarry's sections, Render's inspector groups).
    let surface: NSColor
    /// Popovers, menus, message bubbles from the person, the active segment.
    let surfaceRaised: NSColor
    /// Inset fields: text inputs, steppers, step-grid cells and waveform strips.
    let well: NSColor
    /// Primary text, icons, solid anchors and handles.
    let ink: NSColor
    /// Secondary text, values in readouts and captions.
    let inkMuted: NSColor
    /// Disabled controls, placeholders shown next to a visible label, and decorative tick labels.
    let inkFaint: NSColor
    /// Decorative hairlines between rows and in tables.
    let rule: NSColor
    /// Outlines of resting controls (fields, segmented controls, empty steps).
    let edgeQuiet: NSColor
    /// The 2px rule on top of every section, and outlines of buttons and selected controls.
    let edge: NSColor
    /// The pale grey circle in the mark.
    let stone100: NSColor
    /// The grey block and triangle in the mark.
    let stone200: NSColor
    /// The darkest stone.
    let stone300: NSColor
    /// Facette red, sampled from the mark.
    let signal: NSColor
    /// Red for text and focus rings, such as section numbers ('01') and the active label.
    let signalText: NSColor
    /// Red that carries words: section tags such as '1a', the destructive button and badges.
    let signalFill: NSColor
    /// Text and glyphs on signal-fill.
    let onSignal: NSColor
    /// Keyboard and gaze focus ring: 2px, offset 2px, square.
    let focus: NSColor
    /// Done, connected or within range.
    let positive: NSColor
    /// Needs attention, such as an above-target warning or a clipping meter.
    let caution: NSColor
    /// Data series 1 (coral).
    let track1: NSColor
    /// Data series 2 (cyan).
    let track2: NSColor
    /// Data series 3 (green).
    let track3: NSColor
    /// Data series 4 (violet).
    let track4: NSColor
    /// Background of selected text and ranges, such as a cut region on a strip.
    let selection: NSColor
    /// Behind modal sheets and spatial focus panels.
    let scrim: NSColor

    static func of(_ variant: FacetteVariant) -> FacettePalette {
        switch variant {
        case .dark: dark
        case .light: light
        case .contrast: contrast
        }
    }

    static let dark = FacettePalette(
        ground: .facette(31, 30, 28, 1),
        surface: .facette(43, 42, 40, 1),
        surfaceRaised: .facette(53, 52, 50, 1),
        well: .facette(25, 24, 22, 1),
        ink: .facette(242, 242, 242, 1),
        inkMuted: .facette(186, 182, 181, 1),
        inkFaint: .facette(143, 139, 137, 1),
        rule: .facette(67, 66, 64, 1),
        edgeQuiet: .facette(125, 121, 120, 1),
        edge: .facette(242, 242, 242, 1),
        stone100: .facette(58, 57, 55, 1),
        stone200: .facette(93, 91, 89, 1),
        stone300: .facette(125, 121, 120, 1),
        signal: .facette(236, 48, 19, 1),
        signalText: .facette(255, 114, 88, 1),
        signalFill: .facette(196, 38, 12, 1),
        onSignal: .facette(255, 255, 255, 1),
        focus: .facette(255, 114, 88, 1),
        positive: .facette(112, 231, 82, 1),
        caution: .facette(242, 179, 61, 1),
        track1: .facette(237, 108, 103, 1),
        track2: .facette(96, 196, 230, 1),
        track3: .facette(112, 231, 82, 1),
        track4: .facette(139, 139, 216, 1),
        selection: .facette(236, 48, 19, 0.18),
        scrim: .facette(0, 0, 0, 0.6)
    )

    static let light = FacettePalette(
        ground: .facette(242, 242, 242, 1),
        surface: .facette(233, 232, 230, 1),
        surfaceRaised: .facette(255, 255, 255, 1),
        well: .facette(255, 255, 255, 1),
        ink: .facette(31, 30, 28, 1),
        inkMuted: .facette(95, 92, 90, 1),
        inkFaint: .facette(125, 121, 120, 1),
        rule: .facette(215, 211, 210, 1),
        edgeQuiet: .facette(125, 121, 120, 1),
        edge: .facette(31, 30, 28, 1),
        stone100: .facette(215, 211, 210, 1),
        stone200: .facette(186, 182, 181, 1),
        stone300: .facette(125, 121, 120, 1),
        signal: .facette(236, 48, 19, 1),
        signalText: .facette(196, 38, 12, 1),
        signalFill: .facette(196, 38, 12, 1),
        onSignal: .facette(255, 255, 255, 1),
        focus: .facette(196, 38, 12, 1),
        positive: .facette(26, 107, 44, 1),
        caution: .facette(138, 90, 0, 1),
        track1: .facette(200, 66, 60, 1),
        track2: .facette(31, 127, 163, 1),
        track3: .facette(46, 138, 28, 1),
        track4: .facette(91, 91, 184, 1),
        selection: .facette(236, 48, 19, 0.14),
        scrim: .facette(31, 30, 28, 0.45)
    )

    static let contrast = FacettePalette(
        ground: .facette(0, 0, 0, 1),
        surface: .facette(15, 15, 15, 1),
        surfaceRaised: .facette(26, 26, 26, 1),
        well: .facette(0, 0, 0, 1),
        ink: .facette(255, 255, 255, 1),
        inkMuted: .facette(224, 224, 224, 1),
        inkFaint: .facette(166, 166, 166, 1),
        rule: .facette(92, 92, 92, 1),
        edgeQuiet: .facette(192, 192, 192, 1),
        edge: .facette(255, 255, 255, 1),
        stone100: .facette(51, 51, 51, 1),
        stone200: .facette(102, 102, 102, 1),
        stone300: .facette(153, 153, 153, 1),
        signal: .facette(236, 48, 19, 1),
        signalText: .facette(255, 138, 112, 1),
        signalFill: .facette(255, 138, 112, 1),
        onSignal: .facette(0, 0, 0, 1),
        focus: .facette(255, 255, 255, 1),
        positive: .facette(125, 255, 92, 1),
        caution: .facette(255, 201, 77, 1),
        track1: .facette(255, 138, 133, 1),
        track2: .facette(127, 217, 255, 1),
        track3: .facette(140, 255, 110, 1),
        track4: .facette(169, 169, 255, 1),
        selection: .facette(255, 107, 80, 0.35),
        scrim: .facette(0, 0, 0, 0.8)
    )

}

extension NSColor {
    fileprivate static func facette(_ r: Int, _ g: Int, _ b: Int, _ a: Double) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a))
    }
}

/// Facette's spacing, radius, stroke, size, type and motion tokens.
enum Facette {
    /// Spacing scale.
    enum Space {
        /// Hairline gap: between a badge and its label, inside a segmented track, between a stack of tight text lines.
        static let s0_5: CGFloat = 2
        /// Meter segment gaps and the focus-ring room around scrolled grids.
        static let s0_75: CGFloat = 3
        /// Gap inside a control: icon to label, handle to value.
        static let s1: CGFloat = 4
        /// Between a small icon or dot and its text; breadcrumb separators; inner padding of keycaps.
        static let s1_5: CGFloat = 6
        /// Between related controls in a row, and segmented gaps.
        static let s2: CGFloat = 8
        /// Padding inside buttons and fields; grid gap of step cells.
        static let s3: CGFloat = 12
        /// Panel padding in dense app chrome.
        static let s4: CGFloat = 16
        /// Between control groups; panel padding in roomy layouts.
        static let s5: CGFloat = 24
        /// Section padding on web and in Quarry-style tool pages.
        static let s6: CGFloat = 40
        /// Between sections on web and materials.
        static let s7: CGFloat = 64
        /// Hero and cover margins.
        static let s8: CGFloat = 96
    }

    /// Corner radii. Controls 4, containers 6, window-level 10.
    enum Radius {
        /// Tiny marks: meter caps, dots, note blocks, the tab underline.
        static let xxs: CGFloat = 1
        /// Small square parts: slider handles, step cells, swatches, progress bars.
        static let xs: CGFloat = 2
        /// Controls: buttons, icon buttons, fields, steppers, the composer, source-list rows.
        static let sm: CGFloat = 4
        /// Containers: panels, inspector groups, action cards, the person's message, resizable stacks.
        static let md: CGFloat = 6
        /// Window-level containers only: the app window, floating sheets, popovers.
        static let lg: CGFloat = 10
        /// Pills: segmented tracks and options, chips, filter chips, tokens, badges, tags, switch tracks and the divider grip.
        static let pill: CGFloat = 999
        /// Lock-screen accessory widgets.
        static let accessory: CGFloat = 18
        /// Home-screen widgets and notifications, matching the platform.
        static let widget: CGFloat = 22
    }

    /// Line widths. Hairline 1, rule 2, signal 3.
    enum Stroke {
        /// Rules between rows; handles' stems; icon strokes at 16px.
        static let hairline: CGFloat = 1
        /// Section top rules, control outlines and selected outlines.
        static let rule: CGFloat = 2
        /// The red curve, playhead or active fader: the single heavy stroke in a view.
        static let signal: CGFloat = 3
        /// Glyph-weight strokes drawn in CSS: breadcrumb chevrons, state rings, mnemonic underlines, the Clear icon rim.
        static let mid: CGFloat = 1.5
        /// Accent bars: the infobar edge and progress bar thickness.
        static let bar: CGFloat = 4
        /// Gap between a control and its focus ring.
        static let focusOffset: CGFloat = 2
        /// Text underline offset for mnemonics and search matches.
        static let underlineOffset: CGFloat = 3
    }

    /// Fixed sizes: controls, dots, icons, panels.
    enum Size {
        /// Square slider and curve handle, outer size including its 2px border (was 18px before the 25% reduction).
        static let handle: CGFloat = 14
        /// Pills: segmented options, chips and the switch track inside dense chrome.
        static let controlXs: CGFloat = 16
        /// Compact pointer-only chrome (toolbars) with 44px hit area padding.
        static let controlS: CGFloat = 28
        /// Default control height on web and in apps.
        static let controlM: CGFloat = 40
        /// Primary transport (Play) and touch-first layouts.
        static let controlL: CGFloat = 56
        /// Smallest hit area: 44px on desktop pointer, gaze and switch; 44pt on iOS; 48dp on Android.
        static let targetMin: CGFloat = 44
        /// Spinner and progress dots.
        static let dotXs: CGFloat = 4
        /// Status dots, unread markers, live indicators.
        static let dotS: CGFloat = 6
        /// Larger status dots and level LEDs.
        static let dotM: CGFloat = 8
        /// Record and clip-state dots.
        static let dotL: CGFloat = 10
        /// Inline icons in chips, stars and table rows.
        static let iconXs: CGFloat = 14
        /// Small icons, check and radio boxes, menu icons.
        static let iconS: CGFloat = 16
        /// Default icon size.
        static let iconM: CGFloat = 20
        /// Large icons in empty states and pads.
        static let iconL: CGFloat = 24
        /// App icons in notifications and drop zones.
        static let iconXl: CGFloat = 32
        /// Tiny buttons and keycaps inside dense grids.
        static let control2xs: CGFloat = 24
        /// Short instrument panes: meters, composer max height.
        static let panelXs: CGFloat = 160
        /// Popover and menu minimum width; drop zone height.
        static let panelS: CGFloat = 200
        /// Tooltips, sidebars, list max heights.
        static let panelM: CGFloat = 240
        /// Popovers and narrow sheets.
        static let panelL: CGFloat = 320
        /// Side sheets and notifications.
        static let panelXl: CGFloat = 360
        /// Dialog width.
        static let dialog: CGFloat = 440
        /// Wide sheets such as the shortcuts sheet.
        static let sheetL: CGFloat = 760
        /// Minimum table width before it scrolls.
        static let tableMin: CGFloat = 560
        /// Meter bar thickness.
        static let meter: CGFloat = 6
        /// Scrollbar thickness in a ScrollArea.
        static let scrollbar: CGFloat = 10
        /// Height of clip thumbnails (note blocks and mini waveforms).
        static let thumbH: CGFloat = 18
        /// App icon in a notification or Live Activity.
        static let noticeIcon: CGFloat = 38
        /// Tall rows: toasts and palette options on touch.
        static let rowL: CGFloat = 48
        /// The palette search row; rail items.
        static let rowXl: CGFloat = 52
        /// Smallest a collapsed path segment gets.
        static let crumbMin: CGFloat = 52
        /// Scene and clip cells in a clip matrix.
        static let cellH: CGFloat = 64
        /// Width of a navigation rail item.
        static let railItem: CGFloat = 64
        /// Navigation rail width.
        static let rail: CGFloat = 72
        /// Leading artwork column in a table.
        static let leadW: CGFloat = 72
        /// Mixer channel strip width.
        static let strip: CGFloat = 80
        /// Smallest an inline input gets before it wraps; the last path segment.
        static let fieldMin: CGFloat = 96
        /// Smallest a clip column gets.
        static let clipMin: CGFloat = 112
        /// Smallest a progress bar gets.
        static let progressMin: CGFloat = 120
        /// Small widget, and the width of an accessory widget.
        static let widgetS: CGFloat = 158
        /// Card grid minimum column; clip-matrix track header.
        static let columnMin: CGFloat = 168
        /// Carousel slide minimum height.
        static let slideMin: CGFloat = 180
        /// Pad grid minimum column.
        static let padMin: CGFloat = 184
        /// Search field basis in a sheet header.
        static let searchMin: CGFloat = 220
        /// Inspector aside in a split view.
        static let sidebar: CGFloat = 280
        /// Tray panel width; shortcut sheet column; full-layout aside.
        static let columnW: CGFloat = 300
        /// Medium and large widget width.
        static let widgetM: CGFloat = 338
        /// Large widget height.
        static let widgetL: CGFloat = 354
        /// Toast stack width.
        static let toastW: CGFloat = 420
        /// Command palette max height.
        static let paletteH: CGFloat = 520
        /// Command palette width.
        static let paletteW: CGFloat = 600
        /// Shortcuts sheet max height.
        static let sheetH: CGFloat = 640
        /// Accessory widget height.
        static let widgetAccessory: CGFloat = 72
    }

    /// Animation durations, in seconds.
    enum Motion {
        static let motionPress: Double = 0.08
        static let motionFast: Double = 0.12
        static let motionPanel: Double = 0.2
        static let loopBeat: Double = 0.5
        static let loopPulse: Double = 0.9
        static let loopBlink: Double = 1
        static let loopSweep: Double = 1.2
        static let loopSlide: Double = 1.4
    }

    /// The three Facette faces. Bundle the fonts and call `registerFonts`
    /// once at launch; without them the system faces stand in.
    enum Family: Sendable {
        case display, text, mono

        /// The family name macOS reports for the bundled font.
        var name: String {
            switch self {
            case .display: "Archivo"
            case .text: "Inter Variable"
            case .mono: "JetBrains Mono"
            }
        }

        /// How the bundled font's PostScript names begin, to tell it from a fallback.
        var postScriptPrefix: String {
            switch self {
            case .display: "archivo"
            case .text: "inter"
            case .mono: "jetbrainsmono"
            }
        }
    }

    /// A Facette type style: size and line height in points, weight 100–900,
    /// tracking in em.
    struct TypeStyle: Sendable {
        let family: Family
        let size: CGFloat
        let lineHeight: CGFloat
        let weight: CGFloat
        let tracking: CGFloat
        let uppercase: Bool

        var nsFont: NSFont { Facette.font(family, size: size, weight: weight) }
        var font: Font { Font(nsFont) }
        /// Tracking in points, for `.kerning(_:)` and `.kern`.
        var kerning: CGFloat { tracking * size }
        /// Extra space between lines to reach the style's line height.
        var lineSpacing: CGFloat {
            let f = nsFont
            return max(0, lineHeight - (f.ascender - f.descender + f.leading))
        }

        func with(size: CGFloat? = nil, weight: CGFloat? = nil) -> TypeStyle {
            TypeStyle(family: family, size: size ?? self.size, lineHeight: lineHeight,
                      weight: weight ?? self.weight, tracking: tracking, uppercase: uppercase)
        }
    }

    enum Style {
        static let displayXl = TypeStyle(family: .display, size: 64, lineHeight: 60, weight: 800, tracking: -0.02, uppercase: false)
        static let displayL = TypeStyle(family: .display, size: 40, lineHeight: 42, weight: 800, tracking: -0.015, uppercase: false)
        static let title = TypeStyle(family: .display, size: 28, lineHeight: 32, weight: 800, tracking: -0.01, uppercase: false)
        static let heading = TypeStyle(family: .display, size: 18, lineHeight: 24, weight: 700, tracking: 0, uppercase: false)
        static let bodyL = TypeStyle(family: .text, size: 17, lineHeight: 26, weight: 400, tracking: 0, uppercase: false)
        static let body = TypeStyle(family: .text, size: 14, lineHeight: 20, weight: 400, tracking: 0, uppercase: false)
        static let bodyStrong = TypeStyle(family: .text, size: 14, lineHeight: 20, weight: 600, tracking: 0, uppercase: false)
        static let label = TypeStyle(family: .text, size: 13, lineHeight: 18, weight: 600, tracking: 0, uppercase: false)
        static let caption = TypeStyle(family: .text, size: 12, lineHeight: 16, weight: 400, tracking: 0, uppercase: false)
        static let legend = TypeStyle(family: .mono, size: 11, lineHeight: 14, weight: 500, tracking: 0.08, uppercase: true)
        static let readout = TypeStyle(family: .mono, size: 13, lineHeight: 16, weight: 500, tracking: 0, uppercase: false)
        static let micro = TypeStyle(family: .mono, size: 10, lineHeight: 12, weight: 500, tracking: 0.06, uppercase: true)
    }

    /// A font from one of the Facette families at any size and weight.
    /// Falls back to the matching system face if the font isn't registered.
    static func font(_ family: Family, size: CGFloat, weight: CGFloat = 400) -> NSFont {
        let wght = NSNumber(value: 0x7767_6874) // 'wght'
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: family.name,
            .variation: [wght: weight],
            .traits: [NSFontDescriptor.TraitKey.weight: systemWeight(weight).rawValue],
        ])
        if let font = NSFont(descriptor: descriptor, size: size), font.fontName.lowercased().hasPrefix(family.postScriptPrefix) {
            return font
        }
        switch family {
        case .mono: return .monospacedSystemFont(ofSize: size, weight: systemWeight(weight))
        case .display, .text: return .systemFont(ofSize: size, weight: systemWeight(weight))
        }
    }

    static func systemWeight(_ weight: CGFloat) -> NSFont.Weight {
        switch weight {
        case ..<150: .ultraLight
        case ..<250: .thin
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        case ..<850: .heavy
        default: .black
        }
    }

    /// Registers every .ttf/.otf in the bundle (top level and Fonts/) for this
    /// process. Safe to call more than once.
    static func registerFonts(in bundle: Bundle = .main) {
        var urls: [URL] = []
        for ext in ["ttf", "otf"] {
            urls += bundle.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? []
            urls += bundle.urls(forResourcesWithExtension: ext, subdirectory: "Fonts") ?? []
        }
        for url in Set(urls) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

extension View {
    /// Applies a Facette type style: font, tracking, line spacing and case.
    func facetteType(_ style: Facette.TypeStyle) -> some View {
        self.font(style.font)
            .kerning(style.kerning)
            .lineSpacing(style.lineSpacing)
            .textCase(style.uppercase ? .uppercase : nil)
    }
}
