import AppKit
import SwiftUI
import VolcaCore

enum LibrarySection: String, CaseIterable, Identifiable {
    case samples = "Samples"
    case patterns = "Patterns"
    case device = "Device"
    var id: Self { self }

    var symbol: String {
        switch self {
        case .samples: "waveform"
        case .patterns: "circle.grid.3x3.fill"
        case .device: "pianokeys"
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

    /// Pattern history belongs to the Patterns screen. Everywhere else, and in
    /// any text field, undo goes to whatever is being edited.
    func undo(redo: Bool, connection: MIDIConnection) {
        let window = NSApp.keyWindow
        if section == .patterns, let patternID, window?.sheetParent == nil, !(window?.firstResponder is NSText) {
            if redo { connection.redoPattern(patternID) } else { connection.undoPattern(patternID) }
        } else {
            NSApp.sendAction(Selector((redo ? "redo:" : "undo:")), to: nil, from: nil)
        }
    }
}
