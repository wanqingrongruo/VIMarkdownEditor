import XCTest
@testable import VIMarkdownEditor
import VIMarkdownEditorCore

final class VIMarkdownTextTransactionTests: XCTestCase {
    @MainActor
    func testTaskNavigationFindsSpecificNextPreviousAndWraps() throws {
        let document = VIMarkdownCodec.decode("- [ ] 第一个\n- [x] 第二个")
        guard case let .unorderedList(items) = document.blocks[0].kind else {
            return XCTFail("Expected task list")
        }
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false,
            showsTaskCheckboxes: false
        )
        let storage = projection.makeAttributedString(from: document)
        let first = try XCTUnwrap(VIMarkdownTextEditing.taskLocation(
            for: .focusTask(items[0].id),
            storage: storage,
            selection: NSRange(location: 0, length: 0)
        ))
        let next = try XCTUnwrap(VIMarkdownTextEditing.taskLocation(
            for: .focusNextTask,
            storage: storage,
            selection: first.selection
        ))
        let previous = try XCTUnwrap(VIMarkdownTextEditing.taskLocation(
            for: .focusPreviousTask,
            storage: storage,
            selection: next.selection
        ))
        let wrapped = try XCTUnwrap(VIMarkdownTextEditing.taskLocation(
            for: .focusNextTask,
            storage: storage,
            selection: next.selection
        ))

        XCTAssertEqual(first.id, items[0].id.description)
        XCTAssertEqual(next.id, items[1].id.description)
        XCTAssertEqual(previous.id, items[0].id.description)
        XCTAssertEqual(wrapped.id, items[0].id.description)
        XCTAssertEqual((storage.string as NSString).substring(with: next.scrollRange), "第")
    }

    @MainActor
    func testMixedSelectionBecomesUniformlyStrongThenCanBeCleared() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let storage = NSMutableAttributedString(
            attributedString: projection.makeAttributedString(
                from: VIMarkdownCodec.decode("**粗体**普通")
            )
        )
        let selection = NSRange(location: 0, length: storage.length)

        let firstEdit = VIMarkdownTextEditing.perform(
            .toggleStrong,
            storage: storage,
            selection: selection
        )

        XCTAssertNotNil(firstEdit)
        assertAttribute(.viStrong, isPresentThroughout: selection, in: storage)

        let secondEdit = VIMarkdownTextEditing.perform(
            .toggleStrong,
            storage: storage,
            selection: selection
        )

        XCTAssertNotNil(secondEdit)
        storage.enumerateAttribute(.viStrong, in: selection) { value, _, _ in
            XCTAssertNil(value)
        }
    }

    @MainActor
    func testProtectedContentRejectsFormattingTransaction() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let storage = NSMutableAttributedString(
            attributedString: projection.makeAttributedString(
                from: VIMarkdownCodec.decode("<section>受保护</section>")
            )
        )

        let edit = VIMarkdownTextEditing.perform(
            .toggleEmphasis,
            storage: storage,
            selection: NSRange(location: 0, length: storage.length)
        )

        XCTAssertNil(edit)
        XCTAssertEqual(storage.string, "网页内容\n受保护")
    }

    @MainActor
    func testHeadingInputRuleConsumesMarkersAndCreatesBodyTypingLine() {
        let storage = NSMutableAttributedString(
            string: "### 三级标题",
            attributes: [
                .viBlockID: VIMarkdownNodeID().description,
                .viBlockKind: VIBlockProjectionKind.paragraph.rawValue,
            ]
        )
        let edit = VIMarkdownInputRuleEngine.applyHeadingReturn(
            in: storage,
            selection: NSRange(location: storage.length, length: 0)
        )

        XCTAssertNotNil(edit)
        XCTAssertEqual(storage.string, "三级标题\n")
        XCTAssertEqual(
            storage.attribute(.viHeadingLevel, at: 0, effectiveRange: nil) as? Int,
            3
        )
        XCTAssertEqual(
            storage.attribute(.viBlockKind, at: storage.length - 1, effectiveRange: nil) as? String,
            VIBlockProjectionKind.paragraph.rawValue
        )
        let document = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        ).makeDocument(from: storage)
        XCTAssertEqual(VIMarkdownCodec.encode(document), "### 三级标题")
    }

    @MainActor
    func testHeadingInputRuleRejectsInvalidOrNonParagraphSyntax() {
        for source in ["####### 标题", "#无空格", "正文 # 标题", "#   "] {
            let storage = NSMutableAttributedString(
                string: source,
                attributes: [
                    .viBlockID: VIMarkdownNodeID().description,
                    .viBlockKind: VIBlockProjectionKind.paragraph.rawValue,
                ]
            )
            XCTAssertNil(VIMarkdownInputRuleEngine.applyHeadingReturn(
                in: storage,
                selection: NSRange(location: storage.length, length: 0)
            ))
            XCTAssertEqual(storage.string, source)
        }
    }

    @MainActor
    func testVisualRestylePreservesTextSemanticsAndStorageIdentity() {
        let initialProjection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let storage = NSMutableAttributedString(
            attributedString: initialProjection.makeAttributedString(
                from: VIMarkdownCodec.decode("# 标题\n\n**正文**")
            )
        )
        let identity = ObjectIdentifier(storage)
        let markdownBefore = VIMarkdownCodec.encode(initialProjection.makeDocument(from: storage))

        VIMarkdownAttributedProjection(
            theme: .graphite,
            fontScale: 1.4,
            darkAppearance: true
        ).applyVisualStyles(
            to: storage,
            range: NSRange(location: 0, length: storage.length)
        )

        XCTAssertEqual(ObjectIdentifier(storage), identity)
        XCTAssertEqual(
            VIMarkdownCodec.encode(initialProjection.makeDocument(from: storage)),
            markdownBefore
        )
    }

    @MainActor
    func testHeadingReturnNormalizesTheNewParagraphWithoutReplacingStorage() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let storage = NSMutableAttributedString(
            attributedString: projection.makeAttributedString(
                from: VIMarkdownCodec.decode("# 标题")
            )
        )
        let identity = ObjectIdentifier(storage)
        let inherited = storage.attributes(at: storage.length - 1, effectiveRange: nil)
        storage.append(NSAttributedString(string: "\n正文", attributes: inherited))

        let affected = projection.normalizeTextualBlockBoundaries(in: storage)
        for range in affected {
            projection.applyVisualStyles(to: storage, range: range)
        }
        let document = projection.makeDocument(from: storage)

        XCTAssertEqual(ObjectIdentifier(storage), identity)
        XCTAssertEqual(VIMarkdownCodec.encode(document), "# 标题\n\n正文")
        let bodyLocation = (storage.string as NSString).range(of: "正文").location
        XCTAssertEqual(
            storage.attribute(.viBlockKind, at: bodyLocation, effectiveRange: nil) as? String,
            VIBlockProjectionKind.paragraph.rawValue
        )
        XCTAssertNil(storage.attribute(.viHeadingLevel, at: bodyLocation, effectiveRange: nil))
    }

    private func assertAttribute(
        _ key: NSAttributedString.Key,
        isPresentThroughout range: NSRange,
        in value: NSAttributedString
    ) {
        value.enumerateAttribute(key, in: range) { attribute, _, _ in
            XCTAssertNotNil(attribute)
        }
    }
}

#if os(macOS)
import AppKit

@MainActor
private final class TestUndoTextView: NSTextView {
    let testUndoManager = UndoManager()

    override var undoManager: UndoManager? { testUndoManager }
}

extension VIMarkdownTextTransactionTests {
    @MainActor
    func testAttachmentEditIsUndoableAndPreservesOrdinaryTextSelection() throws {
        let state = VIMarkdownEditorState(markdown: """
        正文可选择复制

        | 名称 | 数值 |
        | --- | ---: |
        | 原值 | 1 |
        """)
        let textView = TestUndoTextView(frame: .zero)
        textView.allowsUndo = true
        textView.isSelectable = true
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        let selection = NSRange(location: 0, length: 2)
        textView.setSelectedRange(selection)

        guard case let .table(table) = state.document.blocks[1].kind else {
            return XCTFail("测试表格不存在")
        }
        var edited = table
        edited.rows[1].cells[1].content = [VIMarkdownInline(kind: .text("2"))]
        state.commitAttachmentEdit(.table(
            target: .table(blockID: state.document.blocks[1].id),
            value: edited
        ))

        XCTAssertTrue(textView.isSelectable)
        XCTAssertEqual(textView.selectedRange(), selection)
        XCTAssertTrue(state.exportMarkdown().contains("| 原值 | 2 |"))
        XCTAssertTrue(state.canUndo)

        state.perform(.undo)
        XCTAssertEqual(textView.selectedRange(), selection)
        XCTAssertTrue(state.exportMarkdown().contains("| 原值 | 1 |"))

        state.perform(.redo)
        XCTAssertEqual(textView.selectedRange(), selection)
        XCTAssertTrue(state.exportMarkdown().contains("| 原值 | 2 |"))
    }

    @MainActor
    func testInvalidImageDowngradeIsUndoableAndRedoable() throws {
        let state = VIMarkdownEditorState(
            markdown: "![图片描述](asset:DemoImage \"原标题\")"
        )
        let textView = TestUndoTextView(frame: .zero)
        textView.allowsUndo = true
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)

        guard case let .paragraph(inlines) = state.document.blocks[0].kind,
              let image = inlines.first else {
            return XCTFail("测试图片不存在")
        }
        state.commitAttachmentEdit(.image(
            target: .image(inlineID: image.id),
            markdown: "![图片描述]("
        ))

        guard case let .paragraph(editedInlines) = state.document.blocks[0].kind,
              case let .text(editedMarkdown) = editedInlines[0].kind else {
            return XCTFail("Invalid image format should become ordinary text")
        }
        XCTAssertEqual(editedMarkdown, "![图片描述](")
        XCTAssertTrue(state.canUndo)

        state.perform(.undo)
        XCTAssertEqual(
            state.exportMarkdown(),
            "![图片描述](asset:DemoImage \"原标题\")"
        )

        state.perform(.redo)
        guard case let .paragraph(redoneInlines) = state.document.blocks[0].kind,
              case let .text(redoneMarkdown) = redoneInlines[0].kind else {
            return XCTFail("Redo should restore ordinary text")
        }
        XCTAssertEqual(redoneMarkdown, "![图片描述](")
    }

    @MainActor
    func testHeadingReturnIsOneUndoableNativeTransaction() {
        let state = VIMarkdownEditorState(markdown: "\\# 一级标题")
        let textView = TestUndoTextView(frame: .zero)
        textView.allowsUndo = true
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))

        let shouldAllowSystemReturn = coordinator.textView(
            textView,
            shouldChangeTextIn: textView.selectedRange(),
            replacementString: "\n"
        )

        XCTAssertFalse(shouldAllowSystemReturn)
        XCTAssertEqual(textView.string, "一级标题\n")
        XCTAssertEqual(state.exportMarkdown(), "# 一级标题")
        XCTAssertTrue(state.canUndo)

        state.perform(.undo)
        XCTAssertEqual(textView.string, "# 一级标题")
        XCTAssertEqual(state.exportMarkdown(), "\\# 一级标题")

        state.perform(.redo)
        XCTAssertEqual(textView.string, "一级标题\n")
        XCTAssertEqual(state.exportMarkdown(), "# 一级标题")
    }

    @MainActor
    func testFormattingCommandUsesNativeUndoManagerAndPreservesStorageIdentity() {
        let state = VIMarkdownEditorState(markdown: "正文")
        let textView = TestUndoTextView(frame: .zero)
        textView.allowsUndo = true
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        let storageIdentity = textView.textStorage.map(ObjectIdentifier.init)
        textView.setSelectedRange(NSRange(location: 0, length: 2))

        state.perform(.toggleStrong)

        XCTAssertEqual(state.exportMarkdown(), "**正文**")
        XCTAssertEqual(textView.textStorage.map(ObjectIdentifier.init), storageIdentity)
        XCTAssertTrue(state.canUndo)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 2))

        state.perform(.undo)

        XCTAssertEqual(state.exportMarkdown(), "正文")
        XCTAssertTrue(state.canRedo)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 2))

        state.perform(.redo)

        XCTAssertEqual(state.exportMarkdown(), "**正文**")
        XCTAssertEqual(textView.textStorage.map(ObjectIdentifier.init), storageIdentity)
    }

    @MainActor
    func testExternalLoadClearsOldUndoHistoryButVisualRestyleDoesNot() {
        let state = VIMarkdownEditorState(markdown: "正文")
        let textView = TestUndoTextView(frame: .zero)
        textView.allowsUndo = true
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        textView.setSelectedRange(NSRange(location: 0, length: 2))
        state.perform(.toggleStrong)
        XCTAssertTrue(state.canUndo)

        state.theme = .graphite
        coordinator.applyExternalStateIfNeeded(
            to: textView,
            theme: state.theme,
            fontScale: state.fontScale
        )
        XCTAssertTrue(state.canUndo)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 2))

        state.load(markdown: "新文档")
        coordinator.applyExternalStateIfNeeded(
            to: textView,
            theme: state.theme,
            fontScale: state.fontScale
        )

        XCTAssertEqual(textView.string, "新文档")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))
        XCTAssertFalse(state.canUndo)
        XCTAssertFalse(state.canRedo)
    }

    @MainActor
    func testReadOnlyStateRejectsFormattingCommands() {
        let state = VIMarkdownEditorState(markdown: "正文", mode: .readOnly)
        let textView = TestUndoTextView(frame: .zero)
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        textView.setSelectedRange(NSRange(location: 0, length: 2))

        state.perform(.toggleStrong)

        XCTAssertEqual(state.exportMarkdown(), "正文")
        XCTAssertFalse(state.canUndo)
    }

    @MainActor
    func testMarkedTextDefersVisualUpdateAndFormattingCommand() {
        let state = VIMarkdownEditorState(markdown: "正文")
        let textView = TestUndoTextView(frame: .zero)
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        textView.setMarkedText(
            "输入",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertTrue(textView.hasMarkedText())
        let markedString = textView.string

        state.theme = .graphite
        coordinator.applyExternalStateIfNeeded(
            to: textView,
            theme: state.theme,
            fontScale: state.fontScale
        )
        state.perform(.toggleStrong)

        XCTAssertEqual(textView.string, markedString)
        textView.unmarkText()
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))

        XCTAssertTrue(state.exportMarkdown().contains("输入"))
        XCTAssertNotNil(textView.typingAttributes[.viStrong])
    }

    @MainActor
    func testCompositionConflictPolicyCanPreserveUserInputOrPreferExternalDocument() {
        for policy in [
            VIMarkdownCompositionConflictPolicy.preserveUserInput,
            .preferExternalDocument,
        ] {
            let state = VIMarkdownEditorState(
                markdown: "本地",
                compositionConflictPolicy: policy
            )
            let textView = TestUndoTextView(frame: .zero)
            let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
            coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
            textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
            textView.setMarkedText(
                "输入",
                selectedRange: NSRange(location: 2, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0)
            )
            state.load(markdown: "外部")
            coordinator.applyExternalStateIfNeeded(
                to: textView,
                theme: state.theme,
                fontScale: state.fontScale
            )
            state.perform(.setHeading(1))

            textView.unmarkText()
            coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))

            if policy == .preserveUserInput {
                XCTAssertTrue(state.exportMarkdown().contains("输入"))
                XCTAssertTrue(state.exportMarkdown().hasPrefix("# "))
                XCTAssertNotEqual(textView.string, "外部")
            } else {
                XCTAssertEqual(state.exportMarkdown(), "外部")
                XCTAssertEqual(textView.string, "外部")
            }
        }
    }
}
#endif
