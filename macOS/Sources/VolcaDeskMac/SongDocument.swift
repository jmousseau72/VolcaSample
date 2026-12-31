import AppKit
import UniformTypeIdentifiers
import VolcaCore

/// The working song: its file, selection and undo history.
@MainActor
final class SongDocument: ObservableObject {
    @Published private(set) var song = VolcaSong()
    @Published private(set) var fileURL: URL?
    @Published var selection: VolcaSong.Section.ID?
    @Published var error: String?
    /// The patterns this song uses have other names in the open library.
    @Published var notice: String?
    @Published private var saved = VolcaSong()
    @Published private var undoStack: [VolcaSong] = []
    @Published private var redoStack: [VolcaSong] = []
    private var contents: VolcaSongFile.Contents?

    static let fileType = UTType(exportedAs: "com.jmousseau.volcadesk.song", conformingTo: .json)

    var hasUnsavedChanges: Bool { song != saved }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canAdd: Bool { song.sections.count < VolcaSong.maximumSections }
    var selectedIndex: Int? { song.sections.firstIndex { $0.id == selection } }

    // MARK: Editing

    func edit(_ change: (inout VolcaSong) -> Void) {
        var next = song
        change(&next)
        guard next != song else { return }
        undoStack.append(song)
        if undoStack.count > 128 { undoStack.removeFirst() }
        redoStack = []
        song = next
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(song)
        restore(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(song)
        restore(next)
    }

    private func restore(_ next: VolcaSong) {
        let index = selectedIndex ?? 0
        song = next
        if selectedIndex == nil { select(index) }
    }

    /// Adds a pattern after the selected section, or at the end.
    func add(_ patternID: Int) {
        insert(VolcaSong.Section(patternID: patternID))
    }

    func duplicateSelection() {
        guard let index = selectedIndex else { return }
        let section = song.sections[index]
        insert(VolcaSong.Section(patternID: section.patternID, repeats: section.repeats))
    }

    private func insert(_ section: VolcaSong.Section) {
        guard canAdd else { return }
        let index = selectedIndex.map { $0 + 1 } ?? song.sections.count
        edit { $0.sections.insert(section, at: index) }
        selection = section.id
    }

    func removeSelection() {
        guard let index = selectedIndex else { return }
        edit { $0.sections.remove(at: index) }
        select(index)
    }

    func moveSelection(by change: Int) {
        guard let selection, let index = selectedIndex else { return }
        move(selection, to: index + change)
    }

    /// Moves a section so that it ends up at an index.
    func move(_ id: VolcaSong.Section.ID, to index: Int) {
        guard let source = song.sections.firstIndex(where: { $0.id == id }), song.sections.indices.contains(index) else { return }
        edit { $0.sections.insert($0.sections.remove(at: source), at: index) }
    }

    func update(_ id: VolcaSong.Section.ID, _ change: (inout VolcaSong.Section) -> Void) {
        guard let index = song.sections.firstIndex(where: { $0.id == id }) else { return }
        edit { change(&$0.sections[index]) }
    }

    func select(_ index: Int) {
        selection = song.sections.isEmpty ? nil : song.sections[max(0, min(song.sections.count - 1, index))].id
    }

    // MARK: Files

    func new(library: VolcaLibrary?) {
        Task {
            guard await confirmReplacement(action: "Create New Song", library: library) else { return }
            replace(with: VolcaSong(), url: nil)
        }
    }

    func open(library: VolcaLibrary?, opened: @escaping () -> Void) {
        let panel = NSOpenPanel()
        panel.title = "Open Song"
        panel.allowedContentTypes = [Self.fileType]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = fileURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url, library: library, opened: opened)
    }

    func open(_ url: URL, library: VolcaLibrary?, opened: @escaping () -> Void) {
        Task {
            guard await confirmReplacement(action: "Open Song", library: library) else { return }
            do {
                let loaded = try VolcaSongFile.read(from: url)
                replace(with: loaded.song, url: url)
                contents = loaded
                checkPatternNames(in: library)
                opened()
            } catch { self.error = error.localizedDescription }
        }
    }

    private func replace(with next: VolcaSong, url: URL?) {
        song = next
        saved = next
        fileURL = url
        contents = nil
        notice = nil
        undoStack = []
        redoStack = []
        select(0)
    }

    /// Sections only hold slot numbers, so say when another library gives them other patterns.
    func checkPatternNames(in library: VolcaLibrary?) {
        guard let library, let contents else { notice = nil; return }
        let slots = contents.renamedPatterns(in: library.patterns).map { String(format: "%02d", $0 + 1) }
        notice = slots.isEmpty ? nil
            : "This library has other names for pattern\(slots.count == 1 ? "" : "s") \(slots.joined(separator: ", ")). The song may have been made with another library."
    }

    @discardableResult
    func save(asNew: Bool = false, library: VolcaLibrary?) -> Bool {
        guard let library else { return false }
        let url: URL
        if !asNew, let fileURL {
            url = fileURL
        } else {
            let panel = NSSavePanel()
            panel.title = "Save Song"
            panel.allowedContentTypes = [Self.fileType]
            panel.canCreateDirectories = true
            panel.directoryURL = fileURL?.deletingLastPathComponent()
            panel.nameFieldStringValue = fileURL?.deletingPathExtension().lastPathComponent ?? WAVExport.fileNameComponent(song.displayName)
            guard panel.runModal() == .OK, let selected = panel.url else { return false }
            url = selected.pathExtension.lowercased() == VolcaSongFile.fileExtension ? selected : selected.appendingPathExtension(VolcaSongFile.fileExtension)
        }
        do {
            try VolcaSongFile.write(song, patterns: library.patterns, to: url)
            contents = try VolcaSongFile.read(from: url)
            fileURL = url
            saved = song
            notice = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Asks about unsaved changes. True when it is fine to go on.
    func confirmReplacement(action: String, library: VolcaLibrary?) async -> Bool {
        guard hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to the song “\(song.displayName)”?"
        alert.informativeText = "The song is kept in its own file, separate from the library."
        if library != nil { alert.addButton(withTitle: "Save and \(action)") }
        alert.addButton(withTitle: "\(action) Without Saving")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + (library == nil ? 1 : 0)
        switch response {
        case 0: return save(library: library)
        case 1: return true
        default: return false
        }
    }
}
