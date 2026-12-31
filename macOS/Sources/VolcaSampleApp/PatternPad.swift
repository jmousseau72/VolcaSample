import SwiftUI
import VolcaCore

/// The 4 × 4 pad that chooses one of the 16 patterns.
struct PatternPad<Menu: View>: View {
    let patterns: [VolcaPattern]
    let selection: Int?
    let tooltip: (VolcaPattern) -> String
    var hint = ""
    /// The pattern under the pointer.
    var hovered: Binding<Int?> = .constant(nil)
    let select: (Int) -> Void
    @ViewBuilder let menu: (VolcaPattern) -> Menu

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Theme.Layout.pad), spacing: Theme.Space.x8), count: 4), spacing: Theme.Space.x8) {
            ForEach(patterns) { pattern in
                let isSelected = pattern.id == selection
                Button(String(format: "%02d", pattern.id + 1)) { select(pattern.id) }
                    .buttonStyle(PadStyle(isSelected: isSelected))
                    .help(tooltip(pattern))
                    .onHover { inside in
                        if inside { hovered.wrappedValue = pattern.id } else if hovered.wrappedValue == pattern.id { hovered.wrappedValue = nil }
                    }
                    .contextMenu { menu(pattern) }
                    .accessibilityLabel("Pattern \(pattern.id + 1), \(pattern.displayName)")
                    .accessibilityHint(hint)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private struct PadStyle: ButtonStyle {
        let isSelected: Bool

        func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, isSelected: isSelected) }

        private struct Label: View {
            let configuration: Configuration
            let isSelected: Bool
            @State private var isHovered = false

            var body: some View {
                configuration.label
                    .themeText(Theme.Text.readout)
                    .foregroundStyle(isSelected ? Theme.bg : isHovered ? Theme.ink : Theme.muted)
                    .frame(width: Theme.Layout.pad, height: Theme.Layout.pad)
                    .background(isSelected ? Theme.ink : Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
                    .opacity(configuration.isPressed ? Theme.Opacity.pressed : 1)
                    .contentShape(Rectangle())
                    .onHover { isHovered = $0 }
                    .focusRing(RoundedRectangle(cornerRadius: Theme.Radius.pad))
            }
        }
    }
}
