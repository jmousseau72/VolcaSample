import AppKit
import SwiftUI
import VolcaCore

enum LibrarySection: String, CaseIterable, Identifiable {
    case samples = "Samples"
    case patterns = "Patterns"
    case song = "Song"
    case device = "Device"
    var id: Self { self }

    /// Device has a drawn icon instead, DeviceIcon.
    var symbol: String? {
        switch self {
        case .samples: "waveform"
        case .patterns: "circle.grid.3x3.fill"
        case .song: "music.note.list"
        case .device: nil
        }
    }
}

/// What the window is showing. Shared so the menus can act on the current selection.
@MainActor
final class WorkspaceState: ObservableObject {
    enum Request { case newPattern, importMIDI, pastePattern }

    @Published var section: LibrarySection = .samples
    @Published var sampleID: Int?
    @Published var patternID: Int? = 0
    /// A command chosen in the menu bar, carried out by the Patterns screen.
    @Published var request: Request?
    /// Kept as it was when copied, so later edits and another library do not change it.
    @Published var copiedPattern: VolcaPattern?
    @Published var showsPreviewLevels = false
    @Published var confirmsSend = false
    /// Audio import progress and result, shown in the status lane.
    @Published var conversionStatus: String?
    @Published var importSummary: String?

    var isConverting: Bool { conversionStatus != nil }

    func ask(_ request: Request) {
        section = .patterns
        self.request = request
    }

    /// The Edit menu's text commands act on whatever is being edited, except in Patterns,
    /// where Copy and Paste take the whole pattern.
    func copy(connection: MIDIConnection) {
        guard section == .patterns, isPatternScreenActive,
              let pattern = connection.library?.patterns.first(where: { $0.id == patternID }) else { return Self.send("copy:") }
        copiedPattern = connection.current(pattern)
    }

    func paste() {
        guard section == .patterns, isPatternScreenActive else { return Self.send("paste:") }
        if copiedPattern == nil { NSSound.beep() } else { ask(.pastePattern) }
    }

    static func send(_ action: String) { NSApp.sendAction(Selector((action)), to: nil, from: nil) }

    /// False in a text field, a sheet, the part editor and the help window.
    private var isPatternScreenActive: Bool {
        guard let window = NSApp.keyWindow else { return true }
        return window.identifier?.rawValue.hasPrefix("connection") == true && window.attachedSheet == nil && !(window.firstResponder is NSText)
    }

    /// A closing menu also closes a popover opened in the same moment, so wait for it.
    func openPreviewLevels() {
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            showsPreviewLevels = true
        }
    }

    /// Pattern and song history belong to their own screens. Everywhere else, and in
    /// any text field, undo goes to whatever is being edited.
    func undo(redo: Bool, connection: MIDIConnection, song: SongDocument) {
        let window = NSApp.keyWindow
        let isEditingText = window?.sheetParent != nil || window?.firstResponder is NSText
        if section == .patterns, let patternID, !isEditingText {
            if redo { connection.redoPattern(patternID) } else { connection.undoPattern(patternID) }
        } else if section == .song, !isEditingText {
            if redo { song.redo() } else { song.undo() }
        } else {
            NSApp.sendAction(Selector((redo ? "redo:" : "undo:")), to: nil, from: nil)
        }
    }
}
