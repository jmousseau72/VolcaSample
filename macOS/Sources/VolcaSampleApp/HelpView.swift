import SwiftUI

/// Replaces the Help menu's default item, which needs a help book the app does not have.
struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("VolcaSample Help") { openWindow(id: HelpView.windowID) }
                .keyboardShortcut("?", modifiers: .command)
        }
    }
}

/// The guide: topics and a search on the left, the chosen topic on the right.
struct HelpView: View {
    static let windowID = "help"
    @State private var selection = HelpTopic.all[0].id
    @State private var search = ""
    @FocusState private var searchFocused: Bool

    private var found: [HelpTopic] {
        HelpTopic.all.compactMap { $0.matching(search.trimmingCharacters(in: .whitespaces)) }
    }

    var body: some View {
        let found = found
        let topic = found.first { $0.id == selection } ?? found.first
        HStack(alignment: .top, spacing: Theme.Space.x48) {
            VStack(alignment: .leading, spacing: Theme.Space.x8) {
                searchField.padding(.bottom, Theme.Space.x16)
                ForEach(found) { item in
                    let isCurrent = item.id == topic?.id
                    Button(item.title) { selection = item.id }
                        .buttonStyle(TextButtonStyle(color: isCurrent ? Theme.ink : Theme.muted))
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
            .frame(width: Theme.Layout.helpTopics, alignment: .leading)
            if let topic {
                ScrollView { content(topic) }
                    .id(topic.id)
            } else {
                Text("Nothing matches your search").themeText(Theme.Text.body).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.leading, Theme.Layout.side)
        .padding(.top, Theme.Space.x24)
        .frame(minWidth: Theme.Layout.helpMinimum.width, maxWidth: .infinity,
               minHeight: Theme.Layout.helpMinimum.height, maxHeight: .infinity, alignment: .topLeading)
        .themeGround()
        .focusEffectDisabled()
        .onAppear { Task { searchFocused = false } }
    }

    private var searchField: some View {
        TextField("Search help", text: $search, prompt: Text(verbatim: ""))
            .placeholder("Search help", isShown: search.isEmpty)
            .accessibilityLabel("Search help")
            .textFieldStyle(.plain)
            .themeText(Theme.Text.small)
            .focused($searchFocused)
            .onExitCommand { search = ""; searchFocused = false }
            .frame(height: Theme.Layout.target)
            .overlay(alignment: .bottom) {
                Rectangle().fill(searchFocused ? Theme.ink : Theme.faint)
                    .frame(height: searchFocused ? Theme.Stroke.strong : Theme.Stroke.rule)
            }
    }

    private func content(_ topic: HelpTopic) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(topic.title).themeText(Theme.Text.titleSmall).accessibilityAddTraits(.isHeader)
            Text(topic.summary).themeText(Theme.Text.body).foregroundStyle(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.x8)
            ForEach(topic.groups) { group in
                Text(group.title).themeText(Theme.Text.bodyStrong).accessibilityAddTraits(.isHeader)
                    .padding(.top, Theme.Space.x28)
                    .padding(.bottom, Theme.Space.x8)
                ForEach(group.entries) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x16) {
                        Text(entry.term).foregroundStyle(Theme.ink)
                            .frame(width: Theme.Layout.helpTerm, alignment: .leading)
                        Text(entry.text).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .themeText(Theme.Text.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, Theme.Space.x8)
                    .overlay(alignment: .top) { LaneRule() }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .textSelection(.enabled)
        .padding(.trailing, Theme.Layout.side)
        .padding(.bottom, Theme.Space.x32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
