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
    enum Request { case newPattern, importMIDI }

    @Published var section: LibrarySection = .samples
    @Published var sampleID: Int?
    @Published var patternID: Int? = 0
    /// A command chosen in the menu bar, carried out by the Patterns screen.
    @Published var request: Request?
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
