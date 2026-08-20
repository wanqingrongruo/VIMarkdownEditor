import XCTest
@testable import VIMarkdownEditor
import VIMarkdownEditorCore
#if os(macOS)
import AppKit
#endif

final class VIMarkdownProjectionTests: XCTestCase {
    @MainActor
    func testProjectionContainsNoMarkdownDelimiters() {
        let document = VIMarkdownCodec.decode("# 标题\n\n这是 **粗体** 和 [链接](https://example.com)。")
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let rendered = projection.makeAttributedString(from: document)

        XCTAssertFalse(rendered.string.contains("#"))
        XCTAssertFalse(rendered.string.contains("**"))
        XCTAssertFalse(rendered.string.contains("](https://"))
        XCTAssertTrue(rendered.string.contains("标题"))
        XCTAssertTrue(rendered.string.contains("链接"))
    }

    @MainActor
    func testEditingAndReadOnlyModesShareTheSameDocument() {
        let state = VIMarkdownEditorState(markdown: "# 标题")
        let original = state.document

        state.mode = .readOnly
        XCTAssertEqual(state.document, original)

        state.mode = .editing
        XCTAssertEqual(state.document, original)
    }

    @MainActor
    func testAttachmentEditingSessionsUpdateSemanticNodesWithoutExposingDelimiters() throws {
        let markdown = """
        | 名称 | 数值 |
        | --- | ---: |
        | 原值 | 1 |

        $$
        x^2
        $$

        行内公式 $a+b$ 和 ![旧替代文字](asset:DemoImage "旧标题")。
        """
        let document = VIMarkdownCodec.decode(markdown)
        guard case let .table(table) = document.blocks[0].kind,
              case .mathBlock = document.blocks[1].kind,
              case let .paragraph(inlines) = document.blocks[2].kind else {
            return XCTFail("测试文档结构不符合预期")
        }
        let inlineMath = try XCTUnwrap(inlines.first { inline in
            if case .math = inline.kind { return true }
            return false
        })
        let image = try XCTUnwrap(inlines.first { inline in
            if case .image = inline.kind { return true }
            return false
        })

        let tableTarget = VIMarkdownAttachmentTarget.table(blockID: document.blocks[0].id)
        let formulaBlockTarget = VIMarkdownAttachmentTarget.formulaBlock(blockID: document.blocks[1].id)
        let formulaInlineTarget = VIMarkdownAttachmentTarget.formulaInline(inlineID: inlineMath.id)
        let imageTarget = VIMarkdownAttachmentTarget.image(inlineID: image.id)

        guard case let .table(_, sessionTable) = document.attachmentEditorSession(for: tableTarget),
              case let .formula(_, blockLatex, true) = document.attachmentEditorSession(for: formulaBlockTarget),
              case let .formula(_, inlineLatex, false) = document.attachmentEditorSession(for: formulaInlineTarget),
              case let .image(_, imageMarkdown) = document.attachmentEditorSession(for: imageTarget) else {
            return XCTFail("未生成正确的附件编辑会话")
        }
        XCTAssertEqual(sessionTable, table)
        XCTAssertEqual(blockLatex, "x^2")
        XCTAssertEqual(inlineLatex, "a+b")
        XCTAssertEqual(imageMarkdown, "![旧替代文字](asset:DemoImage \"旧标题\")")

        var editedTable = table
        editedTable.rows[1].cells[1].content = [VIMarkdownInline(kind: .text("2"))]
        let tableDocument = try XCTUnwrap(document.applying(.table(
            target: tableTarget,
            value: editedTable
        )))
        let formulaDocument = try XCTUnwrap(tableDocument.applying(.formula(
            target: formulaBlockTarget,
            latex: "x^3"
        )))
        let inlineFormulaDocument = try XCTUnwrap(formulaDocument.applying(.formula(
            target: formulaInlineTarget,
            latex: "a-b"
        )))
        let imageDocument = try XCTUnwrap(inlineFormulaDocument.applying(.image(
            target: imageTarget,
            markdown: "![新替代文字](asset:NewImage \"新标题\")"
        )))

        XCTAssertEqual(imageDocument.blocks[0].id, document.blocks[0].id)
        XCTAssertEqual(imageDocument.blocks[1].id, document.blocks[1].id)
        guard case let .paragraph(editedInlines) = imageDocument.blocks[2].kind,
              let editedImage = editedInlines.first(where: { $0.id == image.id }),
              case .image = editedImage.kind else {
            return XCTFail("Image edit should preserve the original inline ID")
        }
        let exported = VIMarkdownCodec.encode(imageDocument)
        XCTAssertTrue(exported.contains("| 原值 | 2 |"))
        XCTAssertTrue(exported.contains("x^3"))
        XCTAssertTrue(exported.contains("$a-b$"))
        XCTAssertTrue(exported.contains("![新替代文字](asset:NewImage \"新标题\")"))
    }

    func testImageFormatUsesCompleteMarkdownAndRequiresExactlyOneImage() {
        let markdown = VIMarkdownImageFormat.markdown(
            source: "asset:Demo Image",
            title: "图片 \"标题\"",
            alt: "图片 [描述]"
        )
        guard case let .image(source, title, alt) = VIMarkdownImageFormat.imageKind(from: markdown) else {
            return XCTFail("Generated Markdown should parse as one image: \(markdown)")
        }
        XCTAssertEqual(source, "asset:Demo%20Image")
        XCTAssertEqual(title, "图片 \"标题\"")
        XCTAssertEqual(alt, "图片 [描述]")

        XCTAssertNotNil(VIMarkdownImageFormat.imageKind(from: "![图片](host-image:cover/42)"))
        XCTAssertNotNil(VIMarkdownImageFormat.imageKind(from: "  ![图片](asset:DemoImage)  "))
        XCTAssertNil(VIMarkdownImageFormat.imageKind(from: "![图片](asset:DemoImage) 后文"))
        XCTAssertNil(VIMarkdownImageFormat.imageKind(from: "![图片][id]\n\n[id]: asset:DemoImage"))
        XCTAssertNil(VIMarkdownImageFormat.imageKind(from: "![图片](asset:DemoImage)\n\n[id]: unused"))
        XCTAssertNil(VIMarkdownImageFormat.imageKind(from: "<!-- 注释 -->\n\n![图片](asset:DemoImage)"))
        XCTAssertNil(VIMarkdownImageFormat.imageKind(from: "![图片]("))
        XCTAssertNil(VIMarkdownImageFormat.imageKind(from: "普通文本"))
    }

    @MainActor
    func testInvalidImageEditDowngradesToOrdinaryTextAndStopsRenderingAttachment() throws {
        let document = VIMarkdownCodec.decode("前文 ![图片描述](asset:DemoImage \"保留标题\") 后文")
        guard case let .paragraph(inlines) = document.blocks[0].kind else {
            return XCTFail("Expected paragraph")
        }
        let image = try XCTUnwrap(inlines.first { inline in
            if case .image = inline.kind { return true }
            return false
        })
        let updated = try XCTUnwrap(document.applying(.image(
            target: .image(inlineID: image.id),
            markdown: "![图片描述]("
        )))

        guard case let .paragraph(updatedInlines) = updated.blocks[0].kind,
              let edited = updatedInlines.first(where: { $0.id == image.id }),
              case let .text(value) = edited.kind else {
            return XCTFail("Invalid image format should become ordinary text")
        }
        XCTAssertEqual(value, "![图片描述](")

        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let rendered = projection.makeAttributedString(from: updated)
        var containsImageAttachment = false
        rendered.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: rendered.length)
        ) { value, _, _ in
            guard let attachment = value as? NSTextAttachment,
                  VIMarkdownNativeAttachmentFactory.decode(attachment)?.kind == .image else { return }
            containsImageAttachment = true
        }
        XCTAssertFalse(containsImageAttachment)
        XCTAssertTrue(rendered.string.contains("![图片描述]("))
    }

    func testEmptyImageFormatRemovesRenderedImage() throws {
        let document = VIMarkdownCodec.decode("![图片描述](asset:DemoImage)")
        guard case let .paragraph(inlines) = document.blocks[0].kind else {
            return XCTFail("Expected paragraph")
        }
        let image = try XCTUnwrap(inlines.first)
        let updated = try XCTUnwrap(document.applying(.image(
            target: .image(inlineID: image.id),
            markdown: ""
        )))
        guard case let .paragraph(updatedInlines) = updated.blocks[0].kind,
              case let .text(value) = updatedInlines[0].kind else {
            return XCTFail("Empty image format should become ordinary text")
        }
        XCTAssertEqual(value, "")
    }

    @MainActor
    func testReadOnlyStateDoesNotOpenAttachmentEditor() {
        let state = VIMarkdownEditorState(
            markdown: "$$\nx^2\n$$",
            mode: .readOnly
        )
        state.beginAttachmentEditing(.formulaBlock(blockID: state.document.blocks[0].id))
        XCTAssertNil(state.attachmentEditorSession)
    }

    @MainActor
    func testModeChangeAndExternalLoadDismissAttachmentEditor() {
        let state = VIMarkdownEditorState(markdown: "$$\nx^2\n$$")
        state.beginAttachmentEditing(.formulaBlock(blockID: state.document.blocks[0].id))
        XCTAssertNotNil(state.attachmentEditorSession)

        state.mode = .readOnly
        XCTAssertNil(state.attachmentEditorSession)

        state.mode = .editing
        state.beginAttachmentEditing(.formulaBlock(blockID: state.document.blocks[0].id))
        XCTAssertNotNil(state.attachmentEditorSession)
        state.load(markdown: "新文档")
        XCTAssertNil(state.attachmentEditorSession)
    }

    @MainActor
    func testTaskListProjectionRoundTripsWithoutMarkersInVisibleText() {
        let document = VIMarkdownCodec.decode("- [x] 完成\n- [ ] 待办")
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let rendered = projection.makeAttributedString(from: document)
        let reconstructed = projection.makeDocument(from: rendered)
        let markdown = VIMarkdownCodec.encode(reconstructed)

        XCTAssertFalse(rendered.string.contains("[x]"))
        XCTAssertFalse(rendered.string.contains("[ ]"))
        XCTAssertEqual(markdown, "- [x] 完成\n- [ ] 待办")
    }

    @MainActor
    func testHiddenTaskCheckboxesKeepTaskSemanticsAndPublicTaskIndex() {
        let state = VIMarkdownEditorState(
            markdown: "- [x] 已完成\n- [ ] 未完成",
            showsTaskCheckboxes: false
        )
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false,
            showsTaskCheckboxes: state.showsTaskCheckboxes
        )

        let rendered = projection.makeAttributedString(from: state.document)
        let reconstructed = projection.makeDocument(from: rendered)

        XCTAssertFalse(rendered.string.contains("☑"))
        XCTAssertFalse(rendered.string.contains("☐"))
        XCTAssertEqual(rendered.string.filter { $0 == "•" }.count, 2)
        XCTAssertEqual(VIMarkdownCodec.encode(reconstructed), "- [x] 已完成\n- [ ] 未完成")
        XCTAssertEqual(state.tasks.map(\.text), ["已完成", "未完成"])
        XCTAssertEqual(state.tasks.map(\.isCompleted), [true, false])
    }

    @MainActor
    func testTaskTogglePreservesListItemIdentityAndMarkdownSemantics() {
        let document = VIMarkdownCodec.decode("- [ ] 可点击任务")
        let originalItemID: VIMarkdownNodeID
        guard case let .unorderedList(items) = document.blocks[0].kind,
              let item = items.first else {
            return XCTFail("Expected task list")
        }
        originalItemID = item.id
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let rendered = NSMutableAttributedString(
            attributedString: projection.makeAttributedString(from: document)
        )
        let checkbox = (rendered.string as NSString).range(of: "☐")

        let edit = VIMarkdownTextEditing.toggleTask(
            at: checkbox.location,
            storage: rendered,
            selection: NSRange(location: rendered.length, length: 0)
        )
        let reconstructed = projection.makeDocument(from: rendered)

        XCTAssertNotNil(edit)
        XCTAssertTrue(rendered.string.contains("☑"))
        XCTAssertEqual(VIMarkdownCodec.encode(reconstructed), "- [x] 可点击任务")
        guard case let .unorderedList(updatedItems) = reconstructed.blocks[0].kind else {
            return XCTFail("Expected task list")
        }
        XCTAssertEqual(updatedItems[0].id, originalItemID)
    }

    @MainActor
    func testTableImageAndHTMLUseNativeContentProjectionWithoutLosingSource() {
        let source = """
        | 名称 | 状态 |
        | :--- | ---: |
        | 表格 | 已渲染 |

        ![示例图片](https://example.com/demo.png "标题")

        <article><strong>网页正文</strong></article>
        """
        let document = VIMarkdownCodec.decode(source)
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let rendered = projection.makeAttributedString(from: document)
        let reconstructed = projection.makeDocument(from: rendered)
        let markdown = VIMarkdownCodec.encode(reconstructed)

        var descriptors: [VIMarkdownNativeAttachmentDescriptor] = []
        rendered.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: rendered.length)
        ) { value, _, _ in
            guard let attachment = value as? NSTextAttachment,
                  let descriptor = VIMarkdownNativeAttachmentFactory.decode(attachment) else {
                return
            }
            descriptors.append(descriptor)
        }
        let table = descriptors.first { $0.kind == .table }
        let image = descriptors.first { $0.kind == .image }

        XCTAssertEqual(table?.rows, [["名称", "状态"], ["表格", "已渲染"]])
        XCTAssertEqual(table?.alignments, ["left", "right"])
        XCTAssertEqual(image?.source, "https://example.com/demo.png")
        XCTAssertEqual(image?.alt, "示例图片")
        XCTAssertFalse(rendered.string.contains("| 名称 |"))
        XCTAssertFalse(rendered.string.contains("!["))
        XCTAssertTrue(rendered.string.contains("网页正文"))
        XCTAssertFalse(rendered.string.contains("<article>"))
        XCTAssertTrue(markdown.contains("![示例图片](https://example.com/demo.png \"标题\")"))
        XCTAssertTrue(markdown.contains("<article><strong>网页正文</strong></article>"))
    }

    @MainActor
    func testInlineAndBlockMathUseNativeAttachmentsAndRoundTrip() {
        let source = """
        质能方程 $E = mc^2$ 是行内公式。

        $$
        x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}
        $$
        """
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let rendered = projection.makeAttributedString(from: VIMarkdownCodec.decode(source))
        let reconstructed = projection.makeDocument(from: rendered)
        var math: [VIMarkdownNativeAttachmentDescriptor] = []
        rendered.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: rendered.length)
        ) { value, _, _ in
            guard let attachment = value as? NSTextAttachment,
                  let descriptor = VIMarkdownNativeAttachmentFactory.decode(attachment),
                  descriptor.kind == .math else { return }
            math.append(descriptor)
        }

        XCTAssertEqual(math.count, 2)
        XCTAssertEqual(math.first?.latex, "E = mc^2")
        XCTAssertEqual(math.first?.displayMath, false)
        XCTAssertEqual(math.last?.latex, "x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}")
        XCTAssertEqual(math.last?.displayMath, true)
        XCTAssertFalse(rendered.string.contains("$"))
        XCTAssertEqual(VIMarkdownCodec.encode(reconstructed), source)
    }

    func testLiveMathSafetyRejectsIncompleteIntermediateInput() {
        XCTAssertFalse(VIMarkdownLatexSafety.isRenderable(""))
        XCTAssertFalse(VIMarkdownLatexSafety.isRenderable("x = \\"))
        XCTAssertFalse(VIMarkdownLatexSafety.isRenderable("x = \\\\ y"))
        XCTAssertFalse(VIMarkdownLatexSafety.isRenderable("x = \\frac"))
        XCTAssertFalse(VIMarkdownLatexSafety.isRenderable("x = \\frac{}"))
        XCTAssertFalse(VIMarkdownLatexSafety.isRenderable("x = \\sqrt{"))
        XCTAssertTrue(VIMarkdownLatexSafety.isRenderable("x = 1 + 2"))
        XCTAssertTrue(VIMarkdownLatexSafety.isRenderable("x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}"))
        XCTAssertTrue(VIMarkdownLatexSafety.isRenderable("\\sum_{i=1}^{n} i"))
    }

    @MainActor
    func testLocalImageAttachmentPreservesNaturalAspectRatio() {
        let pixel = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        let descriptor = VIMarkdownNativeAttachmentFactory.image(
            source: "data:image/png;base64,\(pixel)",
            alt: "square",
            width: 400,
            theme: .paper,
            dark: false
        )

        XCTAssertEqual(descriptor.width, descriptor.height, accuracy: 0.5)
        XCTAssertLessThanOrEqual(descriptor.height, 320)
    }

    @MainActor
    func testAdjacentIdenticalImagesAndInlineHTMLRemainSeparateNodes() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let repeatedImage = VIMarkdownInline(
            kind: .image(source: "same.png", title: nil, alt: "相同图片")
        )
        let repeatedHTML = VIMarkdownInline(kind: .rawHTML("<span>相同内容</span>"))
        let document = VIMarkdownDocument(blocks: [
            VIMarkdownBlock(kind: .paragraph([
                repeatedImage,
                VIMarkdownInline(kind: repeatedImage.kind),
                repeatedHTML,
                VIMarkdownInline(kind: repeatedHTML.kind),
            ])),
        ])

        let rendered = projection.makeAttributedString(from: document)
        let reconstructed = projection.makeDocument(from: rendered)
        let markdown = VIMarkdownCodec.encode(reconstructed)

        XCTAssertEqual(markdown.components(separatedBy: "![相同图片](same.png)").count - 1, 2)
        XCTAssertEqual(markdown.components(separatedBy: "<span>相同内容</span>").count - 1, 2)
    }

    @MainActor
    func testBlockQuotePreservesInlineSemanticsAndProducesDecoration() {
        let source = "> **粗体**、*斜体*、`代码` 和 [链接](https://swift.org)"
        let document = VIMarkdownCodec.decode(source)
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let rendered = projection.makeAttributedString(from: document)
        let reconstructed = projection.makeDocument(from: rendered)

        XCTAssertEqual(VIMarkdownCodec.encode(reconstructed), source)
        XCTAssertEqual(
            VIMarkdownBlockDecorationResolver.decorations(in: rendered).map(\.kind),
            [.quote]
        )
    }

    @MainActor
    func testCodeTableHTMLAndImageProduceBlockDecorations() {
        let source = """
        ```swift
        let value = 1
        ```

        | A | B |
        | --- | --- |
        | 1 | 2 |

        ![图片](demo.png)

        <div>网页</div>
        """
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let rendered = projection.makeAttributedString(from: VIMarkdownCodec.decode(source))

        XCTAssertEqual(
            Set(VIMarkdownBlockDecorationResolver.decorations(in: rendered).map(\.kind)),
            Set([.code, .image, .webContent])
        )
    }

    func testBlockDecorationKeepsTrailingMarginWithoutChangingLeadingOutset() {
        let origin = CGPoint(x: 20, y: 30)
        let trailingEdge = VIMarkdownBlockDecorationGeometry.trailingEdge(for: 352)
        let rect = VIMarkdownBlockDecorationGeometry.rect(
            origin: origin,
            trailingEdge: trailingEdge,
            contentBounds: CGRect(x: 0, y: 0, width: 200, height: 48),
            fragmentHeight: 60,
            continuesBefore: false,
            continuesAfter: false
        )

        XCTAssertEqual(rect.minX, origin.x - 7)
        XCTAssertEqual(trailingEdge, 340)
        XCTAssertEqual(rect.maxX, trailingEdge)
        XCTAssertEqual(rect.minY, origin.y - 4)
        XCTAssertEqual(rect.maxY, origin.y + 52)
        XCTAssertLessThan(rect.maxY, origin.y + 60)
        XCTAssertGreaterThan(
            VIMarkdownBlockDecorationGeometry.rect(
                origin: .zero,
                trailingEdge: -100,
                contentBounds: .zero,
                fragmentHeight: -100,
                continuesBefore: false,
                continuesAfter: false
            ).width,
            0
        )
    }

    func testBlockDecorationKeepsInternalParagraphBackgroundContinuous() {
        let rect = VIMarkdownBlockDecorationGeometry.rect(
            origin: .zero,
            trailingEdge: 300,
            contentBounds: CGRect(x: 0, y: 0, width: 220, height: 40),
            fragmentHeight: 52,
            continuesBefore: false,
            continuesAfter: true
        )

        XCTAssertEqual(rect.minY, -4)
        XCTAssertEqual(rect.maxY, 52)

        let middle = VIMarkdownBlockDecorationGeometry.rect(
            origin: CGPoint(x: 0, y: 52),
            trailingEdge: 300,
            contentBounds: CGRect(x: 0, y: 0, width: 220, height: 40),
            fragmentHeight: 52,
            continuesBefore: true,
            continuesAfter: true
        )
        let last = VIMarkdownBlockDecorationGeometry.rect(
            origin: CGPoint(x: 0, y: 104),
            trailingEdge: 300,
            contentBounds: CGRect(x: 0, y: 0, width: 220, height: 40),
            fragmentHeight: 52,
            continuesBefore: true,
            continuesAfter: false
        )

        XCTAssertEqual(rect.maxY, middle.minY)
        XCTAssertEqual(middle.maxY, last.minY)
        XCTAssertEqual(last.maxY, 148)
    }

    func testConnectedBlockFragmentsOnlyRoundOuterEdges() {
        let first = VIMarkdownBlockDecorationGeometry.roundedEdges(
            continuesBefore: false,
            continuesAfter: true
        )
        let middle = VIMarkdownBlockDecorationGeometry.roundedEdges(
            continuesBefore: true,
            continuesAfter: true
        )
        let last = VIMarkdownBlockDecorationGeometry.roundedEdges(
            continuesBefore: true,
            continuesAfter: false
        )
        let single = VIMarkdownBlockDecorationGeometry.roundedEdges(
            continuesBefore: false,
            continuesAfter: false
        )

        XCTAssertTrue(first.top)
        XCTAssertFalse(first.bottom)
        XCTAssertFalse(middle.top)
        XCTAssertFalse(middle.bottom)
        XCTAssertFalse(last.top)
        XCTAssertTrue(last.bottom)
        XCTAssertTrue(single.top)
        XCTAssertTrue(single.bottom)

        let rect = CGRect(x: 10, y: 20, width: 120, height: 48)
        XCTAssertEqual(
            VIMarkdownBlockDecorationGeometry.path(
                in: rect,
                radius: 8,
                roundsTop: false,
                roundsBottom: false
            ).boundingBoxOfPath,
            rect
        )
    }

    func testDecoratedBlockSpacingCompensatesForBackgroundPadding() {
        let theme = VIMarkdownTheme.paper
        let quote = VIMarkdownNativeStyle.paragraphStyle(kind: .blockQuote, theme: theme, scale: 1)
        let code = VIMarkdownNativeStyle.paragraphStyle(kind: .codeBlock, theme: theme, scale: 1)
        let paragraph = VIMarkdownNativeStyle.paragraphStyle(kind: .paragraph, theme: theme, scale: 1)
        let scaledQuote = VIMarkdownNativeStyle.paragraphStyle(kind: .blockQuote, theme: theme, scale: 2)
        let scaledParagraph = VIMarkdownNativeStyle.paragraphStyle(kind: .paragraph, theme: theme, scale: 2)
        let image = VIMarkdownNativeStyle.paragraphStyle(
            kind: .paragraph,
            theme: theme,
            scale: 2,
            hasImageDecoration: true
        )

        XCTAssertEqual(quote.paragraphSpacing, paragraph.paragraphSpacing + 4)
        XCTAssertEqual(code.paragraphSpacing, paragraph.paragraphSpacing + 4)
        XCTAssertEqual(scaledQuote.paragraphSpacing, scaledParagraph.paragraphSpacing + 4)
        XCTAssertEqual(image.paragraphSpacing, scaledParagraph.paragraphSpacing + 4)
    }

    @MainActor
    func testMultilineCodeBlockRoundTripsAsOneBlock() {
        let source = """
        ```swift
        let first = 1

        let second = 2
        ```
        """
        let document = VIMarkdownCodec.decode(source)
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let rendered = projection.makeAttributedString(from: document)
        let reconstructed = projection.makeDocument(from: rendered)

        XCTAssertEqual(reconstructed.blocks.count, 1)
        guard case let .codeBlock(language, code) = reconstructed.blocks[0].kind else {
            return XCTFail("Expected one code block")
        }
        guard case let .codeBlock(originalLanguage, originalCode) = document.blocks[0].kind else {
            return XCTFail("Expected source code block")
        }
        XCTAssertEqual(language, "swift")
        XCTAssertEqual(language, originalLanguage)
        XCTAssertEqual(code, originalCode)
    }

    @MainActor
    func testProtectedInlineAtParagraphStartDoesNotDropTrailingText() {
        let source = "<span>前缀</span> 后文"
        let document = VIMarkdownCodec.decode(source)
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let rendered = projection.makeAttributedString(from: document)
        let reconstructed = projection.makeDocument(from: rendered)
        let markdown = VIMarkdownCodec.encode(reconstructed)

        XCTAssertTrue(markdown.contains("<span>"))
        XCTAssertTrue(markdown.contains("后文"))
    }

    @MainActor
    func testSoftAndHardBreakSemanticsSurviveProjection() {
        let document = VIMarkdownDocument(blocks: [
            VIMarkdownBlock(kind: .paragraph([
                VIMarkdownInline(kind: .text("第一行")),
                VIMarkdownInline(kind: .softBreak),
                VIMarkdownInline(kind: .text("第二行")),
                VIMarkdownInline(kind: .hardBreak),
                VIMarkdownInline(kind: .text("第三行")),
            ])),
        ])
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let reconstructed = projection.makeDocument(
            from: projection.makeAttributedString(from: document)
        )

        XCTAssertEqual(reconstructed.blocks[0].plainText, document.blocks[0].plainText)
        XCTAssertEqual(VIMarkdownCodec.encode(reconstructed), "第一行\n第二行  \n第三行")
    }

    @MainActor
    func testFirstInputInEmptyDocumentCreatesParagraph() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let reconstructed = projection.makeDocument(from: NSAttributedString(string: "首次输入"))

        XCTAssertEqual(reconstructed.blocks.count, 1)
        XCTAssertEqual(VIMarkdownCodec.encode(reconstructed), "首次输入")
    }

    @MainActor
    func testTypingIntoBlockSeparatorCreatesNewBlock() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let rendered = NSMutableAttributedString(
            attributedString: projection.makeAttributedString(
                from: VIMarkdownCodec.decode("# 标题\n\n末段")
            )
        )
        let separator = (rendered.string as NSString).range(of: "\n")
        rendered.replaceCharacters(in: separator, with: "\n新段落\n")

        let reconstructed = projection.makeDocument(from: rendered)

        XCTAssertEqual(reconstructed.blocks.map(\.plainText), ["标题", "新段落", "末段"])
    }

    @MainActor
    func testTypingBetweenQuoteAndListDoesNotExtendTheQuote() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let rendered = NSMutableAttributedString(
            attributedString: projection.makeAttributedString(
                from: VIMarkdownCodec.decode("> 引用\n\n- 列表")
            )
        )
        let separator = (rendered.string as NSString).range(of: "\n")
        rendered.replaceCharacters(in: separator, with: "\n新段落\n")

        let reconstructed = projection.makeDocument(from: rendered)

        XCTAssertEqual(reconstructed.blocks.map(\.plainText), ["引用", "新段落", "列表"])
        guard case .blockQuote = reconstructed.blocks[0].kind,
              case .paragraph = reconstructed.blocks[1].kind,
              case .unorderedList = reconstructed.blocks[2].kind else {
            return XCTFail("Expected quote, paragraph, and list to remain separate blocks")
        }
    }

    @MainActor
    func testReturnAfterHeadingCreatesParagraphInsteadOfExtendingHeading() {
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )
        let rendered = NSMutableAttributedString(
            attributedString: projection.makeAttributedString(
                from: VIMarkdownCodec.decode("# 标题")
            )
        )
        let inherited = rendered.attributes(at: rendered.length - 1, effectiveRange: nil)
        rendered.append(NSAttributedString(string: "\n正文", attributes: inherited))

        let reconstructed = projection.makeDocument(from: rendered)

        XCTAssertEqual(reconstructed.blocks.count, 2)
        guard case .heading = reconstructed.blocks[0].kind,
              case .paragraph = reconstructed.blocks[1].kind else {
            return XCTFail("Expected heading followed by paragraph")
        }
    }

    @MainActor
    func testOrderedTaskListShowsNumberAndCheckboxWithoutMarkdownMarker() {
        let document = VIMarkdownDocument(blocks: [
            VIMarkdownBlock(kind: .orderedList(start: 2, items: [
                VIMarkdownListItem(
                    checkbox: true,
                    blocks: [VIMarkdownBlock(kind: .paragraph([VIMarkdownInline(kind: .text("完成"))]))]
                ),
            ])),
        ])
        let projection = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        )

        let rendered = projection.makeAttributedString(from: document)

        XCTAssertTrue(rendered.string.contains("2."))
        XCTAssertTrue(rendered.string.contains("☑"))
        XCTAssertFalse(rendered.string.contains("[x]"))
    }

    @MainActor
    func testFontScaleIsClamped() {
        let state = VIMarkdownEditorState(fontScale: 9)
        XCTAssertEqual(state.fontScale, 2)

        state.fontScale = 0.1
        XCTAssertEqual(state.fontScale, 0.7)
    }

#if os(macOS)
    @MainActor
    func testReplacingStateRefreshesTheExistingNativeView() {
        let first = VIMarkdownEditorState(markdown: "# 第一份")
        let second = VIMarkdownEditorState(markdown: "# 第二份")
        let textView = NSTextView(usingTextLayoutManager: true)
        let coordinator = VIMarkdownPlatformView.Coordinator(state: first)

        coordinator.install(in: textView, theme: first.theme, fontScale: first.fontScale)
        let nativeIdentity = ObjectIdentifier(textView)
        coordinator.update(state: second)
        coordinator.applyExternalStateIfNeeded(
            to: textView,
            theme: second.theme,
            fontScale: second.fontScale
        )

        XCTAssertEqual(ObjectIdentifier(textView), nativeIdentity)
        XCTAssertEqual(textView.string, "第二份")
    }
#endif
}
