import SwiftUI

public struct VIMarkdownEditor: View {
    @Bindable private var state: VIMarkdownEditorState

    public init(state: VIMarkdownEditorState) {
        self.state = state
    }

    public var body: some View {
        VIMarkdownPlatformView(
            state: state,
            mode: state.mode,
            theme: state.theme,
            fontScale: state.fontScale,
            showsTaskCheckboxes: state.showsTaskCheckboxes
        )
        .accessibilityLabel(state.localized(
            state.mode == .editing ? .editorAccessibilityLabel : .previewAccessibilityLabel
        ))
        .sheet(item: $state.attachmentEditorSession, onDismiss: {
            state.cancelAttachmentEditing()
        }) { session in
            VIMarkdownAttachmentEditorSheet(state: state, session: session)
        }
    }
}

public struct VIMarkdownEditorToolbar: View {
    private let state: VIMarkdownEditorState

    public init(state: VIMarkdownEditorState) {
        self.state = state
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Button(state.localized(.body)) { state.perform(.setHeading(nil)) }
                    ForEach(1...6, id: \.self) { level in
                        Button(state.localized(.headingLevel, replacements: ["level": "\(level)"])) {
                            state.perform(.setHeading(level))
                        }
                    }
                } label: {
                    Label(state.localized(.heading), systemImage: "textformat.size")
                }
                button(state.localized(.bold), image: "bold", command: .toggleStrong)
                button(state.localized(.italic), image: "italic", command: .toggleEmphasis)
                button(state.localized(.strikethrough), image: "strikethrough", command: .toggleStrikethrough)
                Divider().frame(height: 20)
                button(state.localized(.undo), image: "arrow.uturn.backward", command: .undo)
                    .disabled(!state.canUndo)
                button(state.localized(.redo), image: "arrow.uturn.forward", command: .redo)
                    .disabled(!state.canRedo)
            }
            .buttonStyle(.borderless)
            .labelStyle(.iconOnly)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    private func button(
        _ title: String,
        image: String,
        command: VIMarkdownEditorCommand
    ) -> some View {
        Button { state.perform(command) } label: {
            Label(title, systemImage: image)
        }
        .help(title)
    }
}
