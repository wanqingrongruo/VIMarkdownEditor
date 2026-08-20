import XCTest
@testable import VIMarkdownEditor
import VIMarkdownEditorCore

final class VIMarkdownPasteSanitizerTests: XCTestCase {
    func testPlainTextNormalizesLineEndingsAndRemovesUnsafeControls() {
        let source = NSAttributedString(string: "中文\r\nEmoji 😀\r下一行\u{0000}\u{0007}\t保留\u{FFFC}")

        let result = VIMarkdownPasteSanitizer.sanitize(
            VIMarkdownPastePayload(value: source),
            inheriting: [.viStrong: true, .viProtected: true, .font: "external"]
        )

        XCTAssertEqual(result?.string, "中文\nEmoji 😀\n下一行\t保留")
        XCTAssertNotNil(result?.attribute(.viStrong, at: 0, effectiveRange: nil))
        XCTAssertNil(result?.attribute(.viProtected, at: 0, effectiveRange: nil))
        XCTAssertNil(result?.attribute(.font, at: 0, effectiveRange: nil))
    }

    func testRichTextAttributesAreDiscardedInsteadOfBecomingVisualOnlyFormatting() {
        let source = NSMutableAttributedString(string: "外部格式")
        source.addAttributes([
            .link: URL(string: "https://example.com")!,
            .foregroundColor: "blue",
            .viProtected: true,
            .viRawSource: "unsafe",
        ], range: NSRange(location: 0, length: source.length))

        let result = VIMarkdownPasteSanitizer.sanitize(
            VIMarkdownPastePayload(value: source),
            inheriting: [:]
        )

        XCTAssertEqual(result?.string, "外部格式")
        XCTAssertEqual(result?.attributes(at: 0, effectiveRange: nil).count, 0)
    }

    func testOversizedOrAttachmentOnlyPayloadIsRejected() {
        let oversized = NSAttributedString(
            string: String(repeating: "a", count: VIMarkdownPasteSanitizer.maximumUTF16Length + 1)
        )
        let attachmentOnly = NSAttributedString(string: "\u{FFFC}")

        XCTAssertNil(VIMarkdownPasteSanitizer.sanitize(
            VIMarkdownPastePayload(value: oversized),
            inheriting: [:]
        ))
        XCTAssertNil(VIMarkdownPasteSanitizer.sanitize(
            VIMarkdownPastePayload(value: attachmentOnly),
            inheriting: [:]
        ))
    }

    func testHTMLFallbackDoesNotExecuteOrExposeScriptAndDecodesTextEntities() {
        let html = """
        <html><head><style>.hidden { display:none }</style><script>alert('x')</script></head>
        <body><p>Hello &amp; world</p><div>第二行 &#x1F600;</div></body></html>
        """

        let result = VIMarkdownPasteSanitizer.plainText(
            fromHTMLData: Data(html.utf8)
        )

        XCTAssertEqual(result?.string, "Hello & world\n\n第二行 😀")
        XCTAssertFalse(result?.string.contains("alert") ?? true)
        XCTAssertFalse(result?.string.contains("display") ?? true)
    }

    func testProtectedRangePolicyRejectsOverlapButAllowsBoundaries() {
        let storage = NSMutableAttributedString(string: "前保护后")
        storage.addAttribute(.viProtected, value: true, range: NSRange(location: 1, length: 2))

        XCTAssertFalse(VIMarkdownProtectedRangePolicy.canReplace(
            NSRange(location: 0, length: 2),
            in: storage
        ))
        XCTAssertFalse(VIMarkdownProtectedRangePolicy.canReplace(
            NSRange(location: 1, length: 1),
            in: storage
        ))
        XCTAssertTrue(VIMarkdownProtectedRangePolicy.canReplace(
            NSRange(location: 1, length: 0),
            in: storage
        ))
        XCTAssertTrue(VIMarkdownProtectedRangePolicy.canReplace(
            NSRange(location: 3, length: 0),
            in: storage
        ))
    }

    @MainActor
    func testGeneratedListPrefixIsProtectedAndMultilineListPasteIsRejected() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let storage = projection.makeAttributedString(
            from: VIMarkdownCodec.decode("- 第一项")
        )
        var prefixRange = NSRange()
        XCTAssertNotNil(storage.attribute(.viGeneratedPrefix, at: 0, effectiveRange: &prefixRange))
        XCTAssertFalse(VIMarkdownProtectedRangePolicy.canReplace(prefixRange, in: storage))
        XCTAssertFalse(VIMarkdownProtectedRangePolicy.canReplace(
            NSRange(location: prefixRange.location, length: 0),
            in: storage
        ))
        XCTAssertTrue(VIMarkdownProtectedRangePolicy.canReplace(
            NSRange(location: NSMaxRange(prefixRange), length: 0),
            in: storage
        ))

        let contentLocation = NSMaxRange(prefixRange)
        XCTAssertFalse(VIMarkdownPastePlacementPolicy.canInsert(
            NSAttributedString(string: "一\n二"),
            replacing: NSRange(location: contentLocation, length: 0),
            in: storage
        ))
        XCTAssertTrue(VIMarkdownPastePlacementPolicy.canInsert(
            NSAttributedString(string: "单行"),
            replacing: NSRange(location: contentLocation, length: 0),
            in: storage
        ))
    }
}

#if os(macOS)
import AppKit

@MainActor
private final class PasteUndoTextView: VIMarkdownNativeTextView {
    let testUndoManager = UndoManager()

    override var undoManager: UndoManager? { testUndoManager }
}

extension VIMarkdownPasteSanitizerTests {
    @MainActor
    func testMacPasteUsesSanitizedPlainTextAndNativeUndo() throws {
        let state = VIMarkdownEditorState(markdown: "正文")
        let textView = PasteUndoTextView(usingTextLayoutManager: true)
        textView.allowsUndo = true
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        state.perform(.toggleStrong)

        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.setString("粘贴\r\n第二行\u{0000}", forType: .string)

        XCTAssertTrue(textView.readSelection(from: pasteboard))
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))

        XCTAssertEqual(textView.string, "正文粘贴\n第二行")
        XCTAssertEqual(state.exportMarkdown(), "正文**粘贴**\n\n**第二行**")
        XCTAssertTrue(textView.testUndoManager.canUndo)

        textView.testUndoManager.undo()
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))

        XCTAssertEqual(textView.string, "正文")
        XCTAssertEqual(state.exportMarkdown(), "正文")
    }

    @MainActor
    func testMacRTFPasteDropsExternalFormattingAndRejectsImages() throws {
        let state = VIMarkdownEditorState(markdown: "")
        let textView = PasteUndoTextView(usingTextLayoutManager: true)
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)

        let rich = NSMutableAttributedString(string: "富文本")
        rich.addAttributes([
            .font: NSFont.boldSystemFont(ofSize: 32),
            .foregroundColor: NSColor.systemRed,
        ], range: NSRange(location: 0, length: rich.length))
        let rtf = try rich.data(
            from: NSRange(location: 0, length: rich.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.setData(rtf, forType: .rtf)

        XCTAssertTrue(textView.readSelection(from: pasteboard))
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        XCTAssertEqual(state.exportMarkdown(), "富文本")
        XCTAssertNil(textView.textStorage?.attribute(.viStrong, at: 0, effectiveRange: nil))

        let before = textView.string
        pasteboard.clearContents()
        pasteboard.setData(Data([0, 1, 2]), forType: .tiff)

        XCTAssertFalse(textView.readSelection(from: pasteboard))
        XCTAssertEqual(textView.string, before)
    }

    @MainActor
    func testMacPasteCannotReplaceProtectedPlaceholder() {
        let state = VIMarkdownEditorState(markdown: "<section>保护</section>")
        let textView = PasteUndoTextView(usingTextLayoutManager: true)
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        textView.setSelectedRange(NSRange(location: 0, length: textView.string.utf16.count))
        let markdownBeforePaste = state.exportMarkdown()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.setString("替换", forType: .string)

        XCTAssertFalse(textView.readSelection(from: pasteboard))
        XCTAssertEqual(state.exportMarkdown(), markdownBeforePaste)
        XCTAssertFalse(textView.testUndoManager.canUndo)
    }

    @MainActor
    func testMacPasteIsRejectedDuringMarkedTextComposition() {
        let state = VIMarkdownEditorState(markdown: "正文")
        let textView = PasteUndoTextView(usingTextLayoutManager: true)
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        textView.setMarkedText(
            "输入",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        let before = textView.string
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.setString("粘贴", forType: .string)

        XCTAssertFalse(textView.readSelection(from: pasteboard))
        XCTAssertEqual(textView.string, before)
        XCTAssertTrue(textView.hasMarkedText())
    }

    @MainActor
    func testMacRejectedMultilineListPasteDoesNotDeleteSelectionOrCreateUndo() {
        let state = VIMarkdownEditorState(markdown: "- 第一项")
        let textView = PasteUndoTextView(usingTextLayoutManager: true)
        let coordinator = VIMarkdownPlatformView.Coordinator(state: state)
        coordinator.install(in: textView, theme: state.theme, fontScale: state.fontScale)
        let contentRange = (textView.string as NSString).range(of: "第一项")
        textView.setSelectedRange(contentRange)
        let before = textView.string
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.setString("替换一\n替换二", forType: .string)

        XCTAssertFalse(textView.readSelection(from: pasteboard))
        XCTAssertEqual(textView.string, before)
        XCTAssertEqual(textView.selectedRange(), contentRange)
        XCTAssertFalse(textView.testUndoManager.canUndo)
    }
}
#endif
