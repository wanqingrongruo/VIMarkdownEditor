import SwiftUI

public struct VIMarkdownSearchBar: View {
    private let state: VIMarkdownEditorState
    private let options: VIMarkdownSearchOptions
    @State private var query: String

    public init(
        state: VIMarkdownEditorState,
        query: String = "",
        options: VIMarkdownSearchOptions = VIMarkdownSearchOptions()
    ) {
        self.state = state
        self.options = options
        _query = State(initialValue: query)
    }

    public var body: some View {
        HStack(spacing: 8) {
            TextField(state.localized(.search), text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit { state.search(query, options: options) }
            if state.searchResultCount > 0 {
                Text("\((state.currentSearchResultIndex ?? 0) + 1)/\(state.searchResultCount)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Button {
                state.focusPreviousSearchResult()
            } label: {
                Label(state.localized(.previousResult), systemImage: "chevron.up")
            }
            .labelStyle(.iconOnly)
            .disabled(state.searchResultCount == 0)
            Button {
                state.focusNextSearchResult()
            } label: {
                Label(state.localized(.nextResult), systemImage: "chevron.down")
            }
            .labelStyle(.iconOnly)
            .disabled(state.searchResultCount == 0)
        }
    }
}

public struct VIMarkdownSectionList: View {
    private let state: VIMarkdownEditorState
    private let scrollPosition: VIMarkdownScrollPosition
    private let onSelect: ((VIMarkdownSection) -> Void)?

    public init(
        state: VIMarkdownEditorState,
        scrollPosition: VIMarkdownScrollPosition = .middle,
        onSelect: ((VIMarkdownSection) -> Void)? = nil
    ) {
        self.state = state
        self.scrollPosition = scrollPosition
        self.onSelect = onSelect
    }

    public var body: some View {
        Group {
            if state.sections.isEmpty {
                ContentUnavailableView(
                    state.localized(.noSections),
                    systemImage: "list.bullet.indent"
                )
            } else {
                List(state.sections) { section in
                    Button {
                        state.focusSection(section.id, scrollPosition: scrollPosition)
                        onSelect?(section)
                    } label: {
                        Text(section.title)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, CGFloat(max(section.level - 1, 0)) * 14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(state.localized(.sections))
    }
}
