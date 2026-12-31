import AppKit
import SwiftUI

/// A 1 pt lane rule.
struct LaneRule: View {
    var body: some View {
        Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule).accessibilityHidden(true)
    }
}

/// The two columns every main screen shares.
struct TwoColumnScreen<Left: View, Right: View>: View {
    @ViewBuilder let left: Left
    @ViewBuilder let right: Right

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.x48) {
            VStack(alignment: .leading, spacing: 0) { left }
                .frame(width: Theme.Layout.leftColumn, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 0) { right }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, Theme.Layout.side)
        .padding(.bottom, Theme.Space.x32)
        .focusEffectDisabled()
    }
}

/// A scrolling list whose scrollbar sits in the window's side margin, clear of
/// the values at the right edge. The rows keep the width of the column.
struct LaneScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { column in
            ScrollView {
                LazyVStack(spacing: 0) { content }
                    .frame(width: column.size.width)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: column.size.width + Theme.Layout.scrollGutter)
        }
    }
}

/// Caption, title and meta line at the top of the left column.
struct ColumnHeader: View {
    let caption: String
    let title: String
    let meta: String
    var titleRole = Theme.Text.title

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(caption).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
            Text(title).themeText(titleRole)
                .lineLimit(2).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .help(title)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Theme.Layout.titleGap)
            Text(meta).themeText(Theme.Text.body).foregroundStyle(Theme.soft)
                .lineLimit(2)
                .padding(.top, Theme.Space.x8)
        }
    }
}

// MARK: Controls

/// The keyboard focus ring: 2 pt ink, 2 pt outside the control.
private struct FocusRing<Outline: InsettableShape>: ViewModifier {
    let outline: Outline
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content.overlay {
            if isFocused {
                outline.strokeBorder(Theme.ink, lineWidth: Theme.Stroke.strong).padding(-Theme.Space.x4)
            }
        }
    }
}

extension View {
    func focusRing(_ outline: some InsettableShape) -> some View { modifier(FocusRing(outline: outline)) }
}

/// A button that is only its words.
struct TextButtonStyle: ButtonStyle {
    var color = Theme.muted
    var role = Theme.Text.body

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, color: color, role: role)
    }

    private struct Label: View {
        let configuration: Configuration
        let color: Theme.Token
        let role: Theme.TypeRole
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .themeText(role)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(!isEnabled ? Theme.faint : isHovered ? Theme.ink : color)
                .opacity(configuration.isPressed ? Theme.Opacity.pressed : 1)
                .frame(minHeight: Theme.Layout.target)
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
                .focusRing(RoundedRectangle(cornerRadius: Theme.Radius.pad))
        }
    }
}

/// An outlined pill. A toggle pill is quieter when it is off.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case outline, filled, off }
    var kind = Kind.outline
    var height = Theme.Layout.pill
    var padding = Theme.Space.x12
    var role = Theme.Text.body

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, style: self)
    }

    private struct Label: View {
        let configuration: Configuration
        let style: PillButtonStyle
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .themeText(style.role)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(!isEnabled ? Theme.faint : style.kind == .filled ? Theme.bg : style.kind == .off && !isHovered ? Theme.muted : Theme.ink)
                .padding(.horizontal, style.padding)
                .frame(height: style.height)
                .background { if style.kind == .filled && isEnabled { Capsule().fill(Theme.ink) } }
                .overlay { Capsule().strokeBorder(style.kind == .outline ? Theme.faint : style.kind == .off || !isEnabled ? Theme.line : Theme.ink, lineWidth: Theme.Stroke.rule) }
                .opacity(configuration.isPressed ? Theme.Opacity.pressed : 1)
                .contentShape(Capsule())
                .onHover { isHovered = $0 }
                .focusRing(Capsule())
        }
    }
}

/// The round Play button. It plays and pauses; Stop is in the Playback menu.
struct RoundPlayButton: View {
    let isPlaying: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
        }
        .buttonStyle(RoundStyle(isPlaying: isPlaying))
        .help(isPlaying ? "Pause" : label)
        .accessibilityLabel(isPlaying ? "Pause" : label)
    }

    private struct RoundStyle: ButtonStyle {
        let isPlaying: Bool
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: Theme.Layout.playGlyph))
                .foregroundStyle(isEnabled ? Theme.bg : Theme.faint)
                // The triangle's optical centre sits right of its bounds.
                .offset(x: isPlaying ? 0 : Theme.Stroke.rule)
                .frame(width: Theme.Layout.playButton, height: Theme.Layout.playButton)
                .background { if isEnabled { Circle().fill(Theme.ink) } else { Circle().strokeBorder(Theme.line, lineWidth: Theme.Stroke.rule) } }
                .opacity(configuration.isPressed ? Theme.Opacity.pressed : 1)
                .contentShape(Circle())
                .focusRing(Circle())
        }
    }
}

// MARK: Window

/// Gives the window a title bar tall enough for the top row, and keeps the
/// system's unsaved-changes dot up to date.
struct WindowSetup: NSViewRepresentable {
    let title: String
    let isEdited: Bool

    func makeNSView(context: Context) -> SetupView { SetupView() }

    func updateNSView(_ view: SetupView, context: Context) {
        view.title = title
        view.isEdited = isEdited
        view.apply()
    }

    final class SetupView: NSView {
        var title = ""
        var isEdited = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let window else { return }
            if window.toolbar == nil {
                window.toolbar = NSToolbar()
                window.toolbarStyle = .unified
            }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            if window.title != title { window.title = title }
            if window.isDocumentEdited != isEdited { window.isDocumentEdited = isEdited }
        }
    }
}
