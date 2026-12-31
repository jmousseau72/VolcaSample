import AppKit
import SwiftUI
import VolcaCore

/// The song's name. One text view both shows and edits it, so the letters stay exactly as they are when typing starts.
struct SongTitle: View {
    @ObservedObject var document: SongDocument
    /// Returns the keyboard to the grid.
    let finished: () -> Void

    private var isEditing: Bool { document.nameDraft != nil }

    var body: some View {
        let text = document.nameDraft ?? document.song.displayName
        TitleText(text: text, isEditing: isEditing,
                  begin: { document.nameDraft = document.song.name },
                  change: { if document.nameDraft != nil { document.nameDraft = $0 } },
                  submit: { document.commitName(); finished() },
                  cancel: { document.nameDraft = nil; finished() },
                  end: document.commitName)
            .frame(width: Theme.Layout.leftColumn, height: TitleLayout.height(of: text, truncates: !isEditing))
            .overlay(alignment: .bottom) {
                if isEditing { Rectangle().fill(Theme.ink).frame(height: Theme.Stroke.strong) }
            }
        .onDisappear(perform: document.commitName)
    }
}

/// The text system behind the title, set up the same way for measuring and for showing.
@MainActor
private enum TitleLayout {
    static let role = Theme.Text.title

    static func attributes(color: NSColor = .textColor) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = role.lineSpacing
        return [.font: role.platformFont, .kern: role.kerning, .paragraphStyle: paragraph, .foregroundColor: color]
    }

    static func makeTextSystem() -> (storage: NSTextStorage, manager: NSLayoutManager, container: NSTextContainer) {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: Theme.Layout.leftColumn, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        return (storage, manager, container)
    }

    /// Long names end in an ellipsis on the second line, except while they are typed.
    static func setTruncation(_ truncates: Bool, in container: NSTextContainer) {
        container.maximumNumberOfLines = truncates ? 2 : 0
        container.lineBreakMode = truncates ? .byTruncatingTail : .byWordWrapping
    }

    static func height(of text: String, truncates: Bool) -> CGFloat {
        let (storage, manager, container) = makeTextSystem()
        setTruncation(truncates, in: container)
        // An empty name still takes a line.
        storage.setAttributedString(NSAttributedString(string: text.isEmpty ? " " : text, attributes: attributes()))
        manager.ensureLayout(for: container)
        var height: CGFloat = 0
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, used, _, _, _ in height = used.maxY }
        return ceil(height)
    }
}

private struct TitleText: NSViewRepresentable {
    let text: String
    let isEditing: Bool
    let begin: () -> Void
    let change: (String) -> Void
    let submit: () -> Void
    let cancel: () -> Void
    let end: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> TitleTextView {
        let system = TitleLayout.makeTextSystem()
        context.coordinator.storage = system.storage
        let view = TitleTextView(frame: .zero, textContainer: system.container)
        view.delegate = context.coordinator
        TitleLayout.setTruncation(true, in: system.container)
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.isEditable = false
        view.isSelectable = false
        view.isRichText = false
        view.importsGraphics = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        return view
    }

    func updateNSView(_ view: TitleTextView, context: Context) {
        context.coordinator.parent = self
        let attributes = TitleLayout.attributes(color: NSColor(Color(Theme.ink.resolve(in: context.environment))))
        if let container = view.textContainer, (container.maximumNumberOfLines == 0) != isEditing {
            TitleLayout.setTruncation(!isEditing, in: container)
        }
        let changed = view.string != text
        if changed { view.string = text }
        // Playback redraws this view many times a second, so leave unchanged text alone.
        let color = attributes[.foregroundColor] as? NSColor ?? .textColor
        if changed || view.insertionPointColor != color {
            view.textStorage?.setAttributes(attributes, range: NSRange(location: 0, length: (view.string as NSString).length))
            view.typingAttributes = attributes
            view.insertionPointColor = color
        }
        view.begin = begin
        let tip = isEditing ? nil : "\(text)\nClick to rename"
        if view.toolTip != tip { view.toolTip = tip }
        guard view.isEditable != isEditing || view.isSelectable != isEditing else { return }
        view.isEditable = isEditing
        view.isSelectable = isEditing
        // Changing the focus here would change state during a view update.
        Task { @MainActor in
            guard let window = view.window else { return }
            if view.isEditable {
                window.makeFirstResponder(view)
                view.selectAll(nil)
            } else if window.firstResponder === view {
                window.makeFirstResponder(nil)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TitleText
        /// A text view does not keep a text system it was given.
        var storage: NSTextStorage?

        init(_ parent: TitleText) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.change(view.string)
        }

        func textDidEndEditing(_ notification: Notification) { parent.end() }

        /// Keeps the name on one line of text and within the limit.
        func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            guard let replacementString, !replacementString.isEmpty else { return true }
            let kept = (view.string as NSString).replacingCharacters(in: range, with: "").utf8.count
            let room = max(0, VolcaSong.maximumNameLength - kept)
            var fitted = replacementString.components(separatedBy: .newlines).joined(separator: " ")
            while fitted.utf8.count > room { fitted.removeLast() }
            if fitted == replacementString { return true }
            if fitted.isEmpty { NSSound.beep() } else { view.insertText(fitted, replacementRange: range) }
            return false
        }

        func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                parent.submit()
            case #selector(NSResponder.cancelOperation(_:)):
                parent.cancel()
            default: return false
            }
            return true
        }
    }
}

/// Starts editing when it is clicked.
private final class TitleTextView: NSTextView {
    var begin: () -> Void = {}

    override func mouseDown(with event: NSEvent) {
        if isEditable { super.mouseDown(with: event) } else { begin() }
    }

    override func accessibilityRole() -> NSAccessibility.Role? { isEditable ? .textField : .button }
    override func accessibilityLabel() -> String? { isEditable ? "Song name" : "\(string), song name" }

    override func accessibilityPerformPress() -> Bool {
        guard !isEditable else { return false }
        begin()
        return true
    }
}
