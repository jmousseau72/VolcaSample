import AppKit
import UniformTypeIdentifiers
import VolcaCore

/// The working song: its file, selection and undo history.
@MainActor
final class SongDocument: ObservableObject {
    @Published private(set) var song: VolcaSong
    /// The name while it is being typed. Nil when nobody is typing.
    @Published var nameDraft: String?
    @Published private(set) var fileURL: URL?
    /// The one marked section: where the song is, and where edits go.
    @Published var selection: VolcaSong.Section.ID? {
        didSet { if selection != oldValue { lastAdded = nil } }
    }
    /// Whether a chosen pattern is added at the end, rather than given to the selected section.
    @Published var isAppending = true
    /// True while a song plays or is paused. The marker then stays with the playback.
    var isFollowingPlayback = false
    /// The last pattern added while following, so that the next one goes after it.
    private var lastAdded: VolcaSong.Section.ID?
    @Published var error: String?
    /// The open library is not the one this song was made with.
    @Published var notice: String?
    @Published private var saved: VolcaSong
    @Published private var undoStack: [VolcaSong] = []
    @Published private var redoStack: [VolcaSong] = []
    private var contents: VolcaSongFile.Contents?
    /// The open library's file name, kept in the song so that a warning can name it.
    var libraryName: String?

    static let fileType = UTType(exportedAs: "com.jmousseau.volcasample.songfile", conformingTo: .data)

    var hasUnsavedChanges: Bool { song != saved }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canAdd: Bool { song.sections.count < VolcaSong.maximumSections }
    var selectedIndex: Int? { song.sections.firstIndex { $0.id == selection } }

    init() {
        let song = VolcaSong(name: SongName.random())
        self.song = song
        saved = song
    }

    // MARK: Name

    /// Uses the typed name. An empty one leaves the name as it was.
    func commitName() {
        guard let draft = nameDraft?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        nameDraft = nil
        if !draft.isEmpty { edit { $0.name = draft } }
    }

    func randomizeName() {
        nameDraft = nil
        edit { $0.name = SongName.random(replacing: $0.name) }
    }

    /// The song with any name still being typed.
    func current() -> VolcaSong {
        commitName()
        return song
    }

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

    /// Follows the tempo set in Patterns. A song nobody has started stays untouched,
    /// so that there is nothing to save or undo.
    func followTempo(_ tempo: Int) {
        guard tempo != song.tempo else { return }
        if song.sections.isEmpty, fileURL == nil, !hasUnsavedChanges {
            song.tempo = tempo
            saved.tempo = tempo
        } else { edit { $0.tempo = tempo } }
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
        nameDraft = nil
        song = next
        if selectedIndex == nil { select(index) }
    }

    /// The section that takes the next chosen pattern. Nil when it is added at the end.
    var assignedIndex: Int? { isAppending ? nil : selectedIndex }

    /// Gives the pattern to the section picked in the grid, or adds it at the end.
    func choose(_ patternID: Int) {
        if let assignedIndex { update(song.sections[assignedIndex].id) { $0.patternID = patternID }; return }
        isAppending = true
        insert(VolcaSong.Section(patternID: patternID), at: song.sections.count)
    }

    /// Adds a pattern after the selected section, or at the end.
    func add(_ patternID: Int) {
        let previous = song.sections.firstIndex { $0.id == lastAdded } ?? selectedIndex
        insert(VolcaSong.Section(patternID: patternID), at: previous.map { $0 + 1 } ?? song.sections.count)
    }

    func duplicateSelection() {
        if let selection { duplicate(selection) }
    }

    func duplicate(_ id: VolcaSong.Section.ID) {
        guard let index = song.sections.firstIndex(where: { $0.id == id }) else { return }
        let section = song.sections[index]
        insert(VolcaSong.Section(patternID: section.patternID, repeats: section.repeats), at: index + 1)
    }

    private func insert(_ section: VolcaSong.Section, at index: Int) {
        guard canAdd else { return }
        edit { $0.sections.insert(section, at: index) }
        if isFollowingPlayback { lastAdded = section.id } else { selection = section.id }
    }

    func removeSelection() {
        if let selection { remove(selection) }
    }

    func remove(_ id: VolcaSong.Section.ID) {
        guard let index = song.sections.firstIndex(where: { $0.id == id }) else { return }
        edit { $0.sections.remove(at: index) }
        if id == selection { select(index) }
    }

    /// Empties the song. Its name and tempo stay.
    func removeAll() {
        edit { $0.sections = [] }
        selection = nil
        isAppending = true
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
            replace(with: VolcaSong(name: SongName.random(replacing: song.name), tempo: song.tempo), url: nil)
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
                if let library, let warning = loaded.warning(for: library), !confirmOtherLibrary(loaded.song, warning) { return }
                replace(with: loaded.song, url: url)
                contents = loaded
                checkLibrary(library)
                opened()
            } catch { self.error = error.localizedDescription }
        }
    }

    private func replace(with next: VolcaSong, url: URL?) {
        nameDraft = nil
        song = next
        saved = next
        fileURL = url
        contents = nil
        notice = nil
        undoStack = []
        redoStack = []
        isAppending = true
        select(0)
    }

    /// Sections only hold slot numbers, so say when another library gives them other patterns.
    func checkLibrary(_ library: VolcaLibrary?) {
        notice = library.flatMap { contents?.warning(for: $0) }
    }

    private func confirmOtherLibrary(_ song: VolcaSong, _ warning: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Open “\(song.displayName)” with this library?"
        alert.informativeText = warning + " To hear it as it was made, cancel and open its library first."
        alert.addButton(withTitle: "Open Anyway")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    @discardableResult
    func save(asNew: Bool = false, library: VolcaLibrary?) -> Bool {
        guard let library else { return false }
        commitName()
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
            url = VolcaSongFile.isSong(selected) ? selected : selected.appendingPathExtension(VolcaSongFile.fileExtension)
        }
        do {
            try VolcaSongFile.write(song, library: library, libraryName: libraryName, to: url)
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

    /// The open song as it is now, and the saved songs beside it or beside the library.
    func backups(library: VolcaLibrary, libraryURL: URL?) throws -> [LibraryBackup.Song] {
        let open = current()
        var songs: [LibraryBackup.Song] = []
        if !open.sections.isEmpty {
            songs.append(.init(fileName: fileURL?.deletingPathExtension().lastPathComponent ?? open.displayName,
                               data: try VolcaSongFile.encode(open, library: library, libraryName: libraryName), rendered: open))
        }
        let folders = Set([libraryURL, fileURL].compactMap { $0?.deletingLastPathComponent().standardizedFileURL })
        for folder in folders.sorted(by: { $0.path < $1.path }) {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            for url in files.sorted(by: { $0.path < $1.path }) where VolcaSongFile.isSong(url) {
                if !open.sections.isEmpty, url.standardizedFileURL == fileURL?.standardizedFileURL { continue }
                // Something else that only has the extension is not a song.
                if let song = try? LibraryBackup.Song(contentsOf: url, library: library) { songs.append(song) }
            }
        }
        return songs
    }

    /// Asks about unsaved changes. True when it is fine to go on.
    func confirmReplacement(action: String, library: VolcaLibrary?) async -> Bool {
        commitName()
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
