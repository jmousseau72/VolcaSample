import SwiftUI

/// A sheet's name field, set as its title, with a character count beside it.
struct SheetTitleField: View {
    let caption: String
    let label: String
    @Binding var name: String
    let limit: Int
    var details = ""
    var isFocused: FocusState<Bool>.Binding
    let submit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.titleGap) {
            Text(caption).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
            HStack(alignment: .bottom, spacing: Theme.Space.x16) {
                TextField(label, text: $name, prompt: Text(verbatim: ""))
                    .placeholder("Name", isShown: name.isEmpty)
                    .textFieldStyle(.plain)
                    .themeText(Theme.Text.titleSmall)
                    .focused(isFocused)
                    .onSubmit(submit)
                    .accessibilityLabel(label)
                    .padding(.bottom, Theme.Space.x8)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(isFocused.wrappedValue ? Theme.ink : Theme.faint)
                            .frame(height: isFocused.wrappedValue ? Theme.Stroke.strong : Theme.Stroke.rule)
                    }
                HStack(spacing: 0) {
                    let count = name.utf8.count
                    Text("\(count)/\(limit)").themeText(count > limit ? Theme.Text.readoutStrong : Theme.Text.readout)
                        .foregroundStyle(count > limit ? Theme.ink : Theme.soft)
                        .accessibilityLabel("\(count) of \(limit) characters")
                    Text(details).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                }
                .fixedSize()
                .padding(.bottom, Theme.Space.x8)
            }
        }
    }
}

/// Cancel and the sheet's one primary action, after anything the sheet puts on the left.
struct SheetFooter<Leading: View>: View {
    let action: String
    var isEnabled = true
    /// Off while a field inside the sheet uses Return and Escape itself.
    var ownsKeys = true
    let perform: () -> Void
    let cancel: () -> Void
    @ViewBuilder let leading: Leading

    var body: some View {
        HStack(spacing: Theme.Space.x16) {
            leading
            Spacer()
            Button("Cancel", role: .cancel, action: cancel)
                .buttonStyle(TextButtonStyle())
                .keyboardShortcut(ownsKeys ? .cancelAction : nil)
            Button(action, action: perform)
                .buttonStyle(PillButtonStyle(kind: .filled, height: Theme.Layout.primaryPill, padding: Theme.Space.x16, role: Theme.Text.bodyStrong))
                .keyboardShortcut(ownsKeys ? .defaultAction : nil)
                .disabled(!isEnabled)
        }
    }
}

/// An on or off pill.
struct PillToggle: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button(title) { isOn.toggle() }
            .buttonStyle(PillButtonStyle(kind: isOn ? .filled : .off))
            .accessibilityValue(isOn ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
    }
}

/// One of a few choices, as pills.
struct PillChoice<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: Theme.Space.x8) {
            ForEach(options, id: \.value) { option in
                let isSelected = option.value == selection
                Button(option.title) { if !isSelected { selection = option.value } }
                    .buttonStyle(PillButtonStyle(kind: isSelected ? .filled : .off))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// A pop-up menu drawn as its current value.
struct LaneMenu<Value: Hashable, Options: View>: View {
    let label: String
    let value: String
    @Binding var selection: Value
    @ViewBuilder let options: Options
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @State private var isHovered = false

    var body: some View {
        Menu {
            Picker(label, selection: $selection) { options }
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: Theme.Space.x8) {
                Text(value).themeText(controlSize == .small ? Theme.Text.small : Theme.Text.body).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(!isEnabled ? Theme.faint : isHovered ? Theme.ink : Theme.muted)
                Image(systemName: "chevron.down").font(Theme.Text.step.font)
                    .foregroundStyle(isEnabled ? Theme.soft : Theme.faint)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: Theme.Layout.target)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { isHovered = $0 }
        .help(value)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// Minus and plus around a value.
struct LaneStepper<Value: View>: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    @ViewBuilder let readout: Value

    var body: some View {
        HStack(spacing: Theme.Space.x4) {
            button("minus", "Decrease", change: -1)
            readout.themeText(Theme.Text.readout)
            button("plus", "Increase", change: 1)
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func button(_ symbol: String, _ verb: String, change: Int) -> some View {
        Button { value = min(range.upperBound, max(range.lowerBound, value + change)) } label: {
            Image(systemName: symbol).frame(width: Theme.Layout.target)
        }
        .buttonStyle(TextButtonStyle(role: Theme.Text.small))
        .buttonRepeatBehavior(.enabled)
        .disabled(!range.contains(value + change))
        .accessibilityLabel("\(verb) \(label.lowercased())")
        .accessibilityValue("\(value)")
    }
}

/// A small underlined number. It follows the typing, so nothing unfinished is missed.
struct NumberField: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    @State private var text = ""
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        TextField(label, text: $text)
            .accessibilityLabel(label)
            .textFieldStyle(.plain)
            .themeText(Theme.Text.readout)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Theme.ink : Theme.faint)
            .focused($isFocused)
            .frame(width: Theme.Layout.numberField, height: Theme.Layout.target)
            .overlay(alignment: .bottom) {
                Rectangle().fill(isFocused ? Theme.ink : isEnabled ? Theme.faint : Theme.line)
                    .frame(height: isFocused ? Theme.Stroke.strong : Theme.Stroke.rule)
            }
            .onAppear {
                text = "\(value)"
                // A sheet opens with no number active, so Return performs its action.
                Task { isFocused = false }
            }
            .onChange(of: text) { _, text in
                guard isFocused, let typed = Int(text.filter { !$0.isWhitespace }) else { return }
                let next = min(range.upperBound, max(range.lowerBound, typed))
                if next != value { value = next }
            }
            .onChange(of: value) { _, value in if !isFocused { text = "\(value)" } }
            .onChange(of: isFocused) { _, focused in if !focused { text = "\(value)" } }
            .onSubmit { isFocused = false }
            .accessibilityLabel(label)
    }
}

/// One dot per color. The chosen one has an ink ring.
struct DotColorChoice: View {
    @Binding var selection: DotColor

    var body: some View {
        HStack(spacing: Theme.Space.x12) {
            ForEach(DotColor.allCases) { color in
                let isSelected = color == selection
                Button { selection = color } label: {
                    Circle().fill(color.token)
                        .frame(width: Theme.Layout.colorDot, height: Theme.Layout.colorDot)
                        .overlay {
                            if isSelected { Circle().strokeBorder(Theme.ink, lineWidth: Theme.Stroke.strong).padding(-Theme.Space.x4) }
                        }
                        .frame(width: Theme.Layout.pill, height: Theme.Layout.pill)
                        .contentShape(Circle())
                }
                .buttonStyle(DotStyle())
                .help(color.rawValue)
                .accessibilityLabel(color.rawValue)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        // Lines the first dot up with the controls above it.
        .padding(.leading, -Theme.Space.x4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dot color")
    }

    private struct DotStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .opacity(configuration.isPressed ? Theme.Opacity.pressed : 1)
                .focusRing(Circle())
        }
    }
}

extension View {
    /// Placeholder text in its own token. macOS dims a text field's own prompt to about half strength.
    func placeholder(_ text: String, isShown: Bool) -> some View {
        overlay(alignment: .leading) {
            if isShown {
                Text(text).foregroundStyle(Theme.soft).lineLimit(1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
