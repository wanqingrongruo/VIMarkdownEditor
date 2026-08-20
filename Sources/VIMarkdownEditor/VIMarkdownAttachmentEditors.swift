import SwiftUI
import VIMarkdownEditorCore

struct VIMarkdownAttachmentEditorSheet: View {
    let state: VIMarkdownEditorState
    let session: VIMarkdownAttachmentEditorSession

    @ViewBuilder
    var body: some View {
        switch session {
        case let .table(target, table):
            VIMarkdownTableEditor(state: state, target: target, initialValue: table)
        case let .formula(target, latex, display):
            VIMarkdownFormulaEditor(
                state: state,
                target: target,
                initialLatex: latex,
                display: display
            )
        case let .image(target, markdown):
            VIMarkdownImageEditor(
                state: state,
                target: target,
                initialMarkdown: markdown
            )
        }
    }
}

private struct VIMarkdownTableEditor: View {
    @Environment(\.dismiss) private var dismiss

    let state: VIMarkdownEditorState
    let target: VIMarkdownAttachmentTarget

    @State private var table: VIMarkdownTable
    @State private var selectedRow = 0
    @State private var selectedColumn = 0

    init(
        state: VIMarkdownEditorState,
        target: VIMarkdownAttachmentTarget,
        initialValue: VIMarkdownTable
    ) {
        self.state = state
        self.target = target
        _table = State(initialValue: Self.normalized(initialValue))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.vertical) {
                    ScrollView(.horizontal) {
                        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                            ForEach(table.rows.indices, id: \.self) { row in
                                GridRow {
                                    ForEach(0..<columnCount, id: \.self) { column in
                                        cell(row: row, column: column)
                                    }
                                }
                            }
                        }
                        .padding(16)
                        .accessibilityIdentifier("VIMarkdownTableGrid")
                    }
                }

                Divider()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        alignmentMenu
                        Divider().frame(height: 20)
                        tableButton(state.localized(.addRowBelow), systemImage: "plus.rectangle.on.rectangle") {
                            addRow(after: selectedRow)
                        }
                        tableButton(state.localized(.moveRowUp), systemImage: "arrow.up") {
                            moveRow(selectedRow, offset: -1)
                        }
                        .disabled(selectedRow <= 1)
                        tableButton(state.localized(.moveRowDown), systemImage: "arrow.down") {
                            moveRow(selectedRow, offset: 1)
                        }
                        .disabled(selectedRow == 0 || selectedRow >= table.rows.count - 1)
                        tableButton(state.localized(.deleteRow), systemImage: "trash", role: .destructive) {
                            deleteRow(selectedRow)
                        }
                        .disabled(selectedRow == 0)
                        Divider().frame(height: 20)
                        tableButton(state.localized(.addColumnRight), systemImage: "rectangle.stack.badge.plus") {
                            addColumn(after: selectedColumn)
                        }
                        tableButton(state.localized(.moveColumnLeft), systemImage: "arrow.left") {
                            moveColumn(selectedColumn, offset: -1)
                        }
                        .disabled(selectedColumn == 0)
                        tableButton(state.localized(.moveColumnRight), systemImage: "arrow.right") {
                            moveColumn(selectedColumn, offset: 1)
                        }
                        .disabled(selectedColumn >= columnCount - 1)
                        tableButton(state.localized(.deleteColumn), systemImage: "trash", role: .destructive) {
                            deleteColumn(selectedColumn)
                        }
                        .disabled(columnCount <= 1)
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .navigationTitle(state.localized(.editTable))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(state.localized(.cancel)) {
                        state.cancelAttachmentEditing()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(state.localized(.done)) {
                        state.commitAttachmentEdit(.table(target: target, value: table))
                        dismiss()
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 520, minHeight: 360)
#endif
    }

    private var columnCount: Int {
        max(table.alignments.count, table.rows.map(\.cells.count).max() ?? 1, 1)
    }

    private func cell(row: Int, column: Int) -> some View {
        let isSelected = selectedRow == row && selectedColumn == column
        let alignment = alignment(at: column)
        return TextField(state.localized(.tableCell), text: cellText(row: row, column: column))
            .textFieldStyle(.plain)
            .font(row == 0 ? .body.weight(.semibold) : .body)
            .multilineTextAlignment(textAlignment(alignment))
            .padding(.horizontal, 10)
            .frame(width: 150)
            .frame(minHeight: 44)
            .background(row == 0 ? Color.accentColor.opacity(0.10) : Color.clear)
            .overlay {
                Rectangle()
                    .stroke(
                        isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
                        lineWidth: isSelected ? 2 : 0.5
                    )
            }
            .simultaneousGesture(TapGesture().onEnded {
                selectedRow = row
                selectedColumn = column
            })
            .accessibilityLabel(state.localized(.tableCellAccessibility, replacements: [
                "row": "\(row + 1)", "column": "\(column + 1)",
            ]))
    }

    private var alignmentMenu: some View {
        Menu {
            alignmentButton(state.localized(.alignLeft), value: .left)
            alignmentButton(state.localized(.alignCenter), value: .center)
            alignmentButton(state.localized(.alignRight), value: .right)
        } label: {
            Image(systemName: alignmentIcon(alignment(at: selectedColumn)))
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel(state.localized(.changeAlignment))
        .help(state.localized(.changeAlignment))
    }

    private func tableButton(
        _ title: String,
        systemImage: String,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            Image(systemName: systemImage)
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel(title)
        .help(title)
    }

    private func alignmentButton(
        _ title: String,
        value: VIMarkdownTableAlignment
    ) -> some View {
        Button {
            table.alignments[selectedColumn] = value
        } label: {
            if alignment(at: selectedColumn) == value {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func cellText(row: Int, column: Int) -> Binding<String> {
        Binding {
            table.rows[row].cells[column].plainText
        } set: { value in
            table.rows[row].cells[column].content = [
                VIMarkdownInline(kind: .text(value)),
            ]
        }
    }

    private func addRow(after row: Int) {
        let newRow = VIMarkdownTableRow(
            cells: (0..<columnCount).map { _ in
                VIMarkdownTableCell(content: [VIMarkdownInline(kind: .text(""))])
            }
        )
        let insertion = min(row + 1, table.rows.count)
        table.rows.insert(newRow, at: insertion)
        selectedRow = insertion
    }

    private func deleteRow(_ row: Int) {
        guard row > 0, row < table.rows.count else { return }
        table.rows.remove(at: row)
        selectedRow = min(max(row - 1, 0), table.rows.count - 1)
    }

    private func moveRow(_ row: Int, offset: Int) {
        let destination = row + offset
        guard row > 0, destination > 0, destination < table.rows.count else { return }
        table.rows.swapAt(row, destination)
        selectedRow = destination
    }

    private func addColumn(after column: Int) {
        let insertion = min(column + 1, columnCount)
        for row in table.rows.indices {
            table.rows[row].cells.insert(
                VIMarkdownTableCell(content: [VIMarkdownInline(kind: .text(""))]),
                at: insertion
            )
        }
        table.alignments.insert(.left, at: insertion)
        selectedColumn = insertion
    }

    private func deleteColumn(_ column: Int) {
        guard columnCount > 1, column < columnCount else { return }
        for row in table.rows.indices where column < table.rows[row].cells.count {
            table.rows[row].cells.remove(at: column)
        }
        if column < table.alignments.count { table.alignments.remove(at: column) }
        selectedColumn = min(max(column - 1, 0), columnCount - 1)
    }

    private func moveColumn(_ column: Int, offset: Int) {
        let destination = column + offset
        guard column >= 0, destination >= 0, destination < columnCount else { return }
        for row in table.rows.indices {
            table.rows[row].cells.swapAt(column, destination)
        }
        table.alignments.swapAt(column, destination)
        selectedColumn = destination
    }

    private func alignment(at column: Int) -> VIMarkdownTableAlignment {
        guard column < table.alignments.count else { return .left }
        return table.alignments[column] ?? .left
    }

    private func textAlignment(_ alignment: VIMarkdownTableAlignment) -> TextAlignment {
        switch alignment {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    private func alignmentIcon(_ alignment: VIMarkdownTableAlignment) -> String {
        switch alignment {
        case .left: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .right: return "text.alignright"
        }
    }

    private static func normalized(_ value: VIMarkdownTable) -> VIMarkdownTable {
        var value = value
        if value.rows.isEmpty {
            value.rows = [VIMarkdownTableRow(
                isHeader: true,
                cells: [VIMarkdownTableCell(content: [VIMarkdownInline(kind: .text(""))])]
            )]
        }
        let columns = max(value.alignments.count, value.rows.map(\.cells.count).max() ?? 1, 1)
        while value.alignments.count < columns { value.alignments.append(.left) }
        for row in value.rows.indices {
            while value.rows[row].cells.count < columns {
                value.rows[row].cells.append(
                    VIMarkdownTableCell(content: [VIMarkdownInline(kind: .text(""))])
                )
            }
        }
        value.rows[0].isHeader = true
        return value
    }
}

private struct VIMarkdownFormulaEditor: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let state: VIMarkdownEditorState
    let target: VIMarkdownAttachmentTarget
    let display: Bool

    @State private var latex: String

    init(
        state: VIMarkdownEditorState,
        target: VIMarkdownAttachmentTarget,
        initialLatex: String,
        display: Bool
    ) {
        self.state = state
        self.target = target
        self.display = display
        _latex = State(initialValue: initialLatex)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(state.localized(.formulaPreview))
                        .font(.headline)
                    formulaPreview
                        .frame(maxWidth: .infinity)
                        .frame(height: 112)
                        .padding(.horizontal, 12)
                        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .clipped()

                    Text(state.localized(.formulaContent))
                        .font(.headline)
                    TextEditor(text: $latex)
                        .font(.system(.body, design: .monospaced))
                        .frame(height: 132)
                        .padding(8)
                        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityIdentifier("VIMarkdownFormulaInput")

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            formulaButton(state.localized(.fraction), insertion: "\\frac{}{}") { fractionSymbol }
                            formulaButton(state.localized(.squareRoot), insertion: "\\sqrt{}") { Text("√") }
                            formulaButton(state.localized(.superscript), insertion: "^{}") { Text("x²") }
                            formulaButton(state.localized(.subscriptSymbol), insertion: "_{}") { Text("x₂") }
                            formulaButton(state.localized(.integral), insertion: "\\int_{}^{}") { Text("∫") }
                            formulaButton(state.localized(.summation), insertion: "\\sum_{}^{}") { Text("∑") }
                            formulaButton("π", insertion: "\\pi") { Text("π") }
                            formulaButton("α", insertion: "\\alpha") { Text("α") }
                            formulaButton("β", insertion: "\\beta") { Text("β") }
                        }
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(state.localized(display ? .editDisplayFormula : .editInlineFormula))
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(state.localized(.cancel)) {
                        state.cancelAttachmentEditing()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(state.localized(.done)) {
                        state.commitAttachmentEdit(.formula(
                            target: target,
                            latex: latex.trimmingCharacters(in: .whitespacesAndNewlines)
                        ))
                        dismiss()
                    }
                    .disabled(latex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
#endif
    }

    @ViewBuilder
    private var formulaPreview: some View {
        let descriptor = VIMarkdownNativeAttachmentFactory.math(
            latex: latex,
            display: display,
            maximumWidth: 520,
            theme: state.theme,
            fontScale: state.fontScale,
            dark: colorScheme == .dark
        )
        if let image = VIMarkdownNativeAttachmentRenderer.image(for: descriptor) {
#if os(iOS)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
#elseif os(macOS)
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
#endif
        } else {
            ContentUnavailableView(state.localized(.formulaRenderFailed), systemImage: "function")
        }
    }

    private var fractionSymbol: some View {
        VStack(spacing: 0) {
            Text("□")
            Rectangle().frame(width: 18, height: 1)
            Text("□")
        }
        .font(.caption2)
    }

    private func formulaButton<Label: View>(
        _ title: String,
        insertion: String,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button {
            if !latex.isEmpty, !latex.hasSuffix(" ") { latex.append(" ") }
            latex.append(insertion)
        } label: {
            label()
                .frame(minWidth: 24, minHeight: 24)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(title)
        .help(title)
    }
}

private struct VIMarkdownImageEditor: View {
    @Environment(\.dismiss) private var dismiss

    let state: VIMarkdownEditorState
    let target: VIMarkdownAttachmentTarget

    @State private var markdown: String

    init(
        state: VIMarkdownEditorState,
        target: VIMarkdownAttachmentTarget,
        initialMarkdown: String
    ) {
        self.state = state
        self.target = target
        _markdown = State(initialValue: initialMarkdown)
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $markdown)
                .font(.system(.body, design: .monospaced))
                .padding(12)
#if os(iOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
#endif
                .accessibilityLabel(state.localized(.editImage))
                .accessibilityIdentifier("VIMarkdownImageFormatInput")
                .scrollDismissesKeyboard(.interactively)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(state.localized(.cancel)) {
                            state.cancelAttachmentEditing()
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(state.localized(.done)) {
                            state.commitAttachmentEdit(.image(
                                target: target,
                                markdown: markdown
                            ))
                            dismiss()
                        }
                    }
                }
        }
#if os(macOS)
        .frame(minWidth: 440, minHeight: 220)
#endif
    }
}
