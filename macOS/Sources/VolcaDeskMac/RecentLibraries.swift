import SwiftUI

/// The library files opened or saved last, newest first.
enum RecentLibraries {
    static let limit = 5
    private static let key = "recentLibraries"
    /// More are kept than shown, so that a deleted file does not leave the list short.
    private static let kept = 15

    static var files: [URL] {
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        return existing.prefix(limit).map { URL(fileURLWithPath: $0) }
    }

    static func add(_ url: URL) {
        let path = url.standardizedFileURL.path
        UserDefaults.standard.set(Array(([path] + paths.filter { $0 != path }).prefix(kept)), forKey: key)
    }

    private static var paths: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
}

/// The list on the first screen. Clicking a library opens it.
struct RecentLibraryList: View {
    let isEnabled: Bool
    let open: (URL) -> Void
    @State private var files: [URL] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !files.isEmpty {
                Text("Recent libraries").themeText(Theme.Text.small).foregroundStyle(Theme.soft)
                    .frame(height: Theme.Layout.headerRow)
                    .accessibilityAddTraits(.isHeader)
                LaneRule()
                ForEach(files, id: \.self) { file in
                    Button { open(file) } label: { RecentLibraryRow(file: file) }
                        .buttonStyle(.plain)
                        .disabled(!isEnabled)
                    LaneRule()
                }
            }
        }
        // Files can be moved or deleted while another app is in front.
        .onAppear { files = RecentLibraries.files }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in files = RecentLibraries.files }
    }
}

private struct RecentLibraryRow: View {
    let file: URL
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var folder: String {
        file.deletingLastPathComponent().lastPathComponent
    }

    private var modified: String {
        guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return "" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(file.deletingPathExtension().lastPathComponent)
                .themeText(Theme.Text.bodyStrong)
                .foregroundStyle(!isEnabled ? Theme.faint : isHovered ? Theme.ink : Theme.muted)
            Text("\(folder) · \(modified)").themeText(Theme.Text.small).foregroundStyle(Theme.soft)
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Theme.Layout.recentLane)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .focusRing(RoundedRectangle(cornerRadius: Theme.Radius.pad))
        .help(file.path)
    }
}
