import XCTest
@testable import VIMarkdownEditorCore

final class VIMarkdownCodecTests: XCTestCase {
    func testCommonMarkAndGFMRoundTripPreservesSemantics() {
        let source = """
        # 标题

        这是 **粗体**、*斜体*、~~删除线~~、`代码` 和 [链接](https://example.com)。

        - [x] 已完成
        - [ ] 未完成

        | 名称 | 数量 |
        | :--- | ---: |
        | 苹果 | 2 |
        """

        let decoded = VIMarkdownCodec.decode(source)
        let encoded = VIMarkdownCodec.encode(decoded)
        let reparsed = VIMarkdownCodec.decode(encoded)

        XCTAssertEqual(decoded.plainText, reparsed.plainText)
        XCTAssertTrue(encoded.contains("| 名称 | 数量 |"))
        XCTAssertTrue(encoded.contains("- [x] 已完成"))
    }

    func testVisibleDocumentDoesNotExposeMarkdownMarkersAsPlainText() {
        let document = VIMarkdownCodec.decode("# 标题\n\n这是 **粗体**。")

        XCTAssertEqual(document.plainText, "标题\n这是 粗体。")
        XCTAssertFalse(document.plainText.contains("#"))
        XCTAssertFalse(document.plainText.contains("**"))
    }

    func testRawHTMLIsPreserved() {
        let source = "<custom-card data-id=\"42\">内容</custom-card>"
        let document = VIMarkdownCodec.decode(source)

        XCTAssertEqual(VIMarkdownCodec.encode(document), source)
        XCTAssertEqual(document.plainText, "内容")
    }

    func testStableNodeIDsSurviveContentMutation() {
        var document = VIMarkdownCodec.decode("# 标题")
        let id = document.blocks[0].id
        document.blocks[0].kind = .heading(
            level: 1,
            content: [VIMarkdownInline(kind: .text("新标题"))]
        )

        XCTAssertEqual(document.blocks[0].id, id)
        XCTAssertEqual(VIMarkdownCodec.encode(document), "# 新标题")
    }

    func testInlineCodeContainingBackticksUsesSafeFence() {
        let document = VIMarkdownDocument(blocks: [
            VIMarkdownBlock(kind: .paragraph([
                VIMarkdownInline(kind: .inlineCode("value``tail")),
            ])),
        ])

        let encoded = VIMarkdownCodec.encode(document)
        let reparsed = VIMarkdownCodec.decode(encoded)

        XCTAssertEqual(encoded, "```value``tail```")
        XCTAssertEqual(reparsed.plainText, "value``tail")
    }

    func testOrderedTaskListPreservesCheckboxes() {
        let document = VIMarkdownDocument(blocks: [
            VIMarkdownBlock(kind: .orderedList(start: 3, items: [
                VIMarkdownListItem(
                    checkbox: true,
                    blocks: [VIMarkdownBlock(kind: .paragraph([VIMarkdownInline(kind: .text("完成"))]))]
                ),
                VIMarkdownListItem(
                    checkbox: false,
                    blocks: [VIMarkdownBlock(kind: .paragraph([VIMarkdownInline(kind: .text("待办"))]))]
                ),
            ])),
        ])

        XCTAssertEqual(VIMarkdownCodec.encode(document), "3. [x] 完成\n4. [ ] 待办")
    }

    func testPlainTextThatLooksLikeBlockSyntaxRemainsAParagraph() {
        for text in ["# 普通文字", "- 普通文字", "> 普通文字", "1. 普通文字", "---", "<tag>"] {
            let document = VIMarkdownDocument(blocks: [
                VIMarkdownBlock(kind: .paragraph([VIMarkdownInline(kind: .text(text))])),
            ])

            let reparsed = VIMarkdownCodec.decode(VIMarkdownCodec.encode(document))

            XCTAssertEqual(reparsed.blocks.count, 1, text)
            guard case .paragraph = reparsed.blocks[0].kind else {
                return XCTFail("Expected paragraph for \(text)")
            }
            XCTAssertEqual(reparsed.plainText, text)
        }
    }

    func testInlineAndBlockMathRoundTrip() {
        let source = """
        行内公式 $E = mc^2$ 会保持在段落中。

        $$
        \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}
        $$
        """

        let document = VIMarkdownCodec.decode(source)

        XCTAssertEqual(document.blocks.count, 2)
        guard case let .paragraph(inlines) = document.blocks[0].kind else {
            return XCTFail("Expected paragraph")
        }
        XCTAssertTrue(inlines.contains { inline in
            if case .math("E = mc^2") = inline.kind { return true }
            return false
        })
        guard case let .mathBlock(latex) = document.blocks[1].kind else {
            return XCTFail("Expected block math")
        }
        XCTAssertEqual(latex, "\\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}")
        XCTAssertEqual(VIMarkdownCodec.encode(document), source)
    }

    func testDollarSyntaxInsideCodeDoesNotBecomeMath() {
        let source = """
        `$notMath$`

        ```text
        $$
        not math
        $$
        ```
        """

        let document = VIMarkdownCodec.decode(source)

        guard case let .paragraph(inlines) = document.blocks[0].kind,
              case let .inlineCode(code) = inlines[0].kind else {
            return XCTFail("Expected inline code")
        }
        XCTAssertEqual(code, "$notMath$")
        guard case let .codeBlock(_, code) = document.blocks[1].kind else {
            return XCTFail("Expected fenced code")
        }
        XCTAssertTrue(code.contains("$$\nnot math\n$$"))
    }

    func testMathBlockSyntaxInsideIndentedAndMismatchedFencesStaysCode() {
        let indented = "    $$\n    indented code\n    $$"
        let longFence = """
        ````text
        $$
        fenced code
        ```
        $$
        ````
        """
        let mismatchedFence = """
        ```text
        ~~~
        $$
        fenced code
        $$
        ```
        """

        for source in [indented, longFence, mismatchedFence] {
            let document = VIMarkdownCodec.decode(source)
            XCTAssertFalse(document.blocks.contains { if case .mathBlock = $0.kind { true } else { false } })
            XCTAssertTrue(document.blocks.contains { if case .codeBlock = $0.kind { true } else { false } })
        }
    }

    func testUserHTMLThatLooksLikeInternalMathMarkerRemainsHTML() {
        let source = "<!-- vimath-block:YWJj -->"
        let document = VIMarkdownCodec.decode(source)

        guard case let .rawHTML(html) = document.blocks.first?.kind else {
            return XCTFail("Expected raw HTML")
        }
        XCTAssertEqual(html.trimmingCharacters(in: .whitespacesAndNewlines), source)
        XCTAssertEqual(
            VIMarkdownCodec.encode(document).trimmingCharacters(in: .whitespacesAndNewlines),
            source
        )
    }

    func testUnclosedAndWhitespaceDelimitedDollarsStayText() {
        let source = "价格 $5 以及未闭合 $value"
        let document = VIMarkdownCodec.decode(source)

        XCTAssertEqual(document.plainText, source)
        let encoded = VIMarkdownCodec.encode(document)
        XCTAssertEqual(encoded, #"价格 \$5 以及未闭合 \$value"#)
        XCTAssertEqual(VIMarkdownCodec.decode(encoded).plainText, source)
    }

    func testEscapedMathDelimitersStayLiteralText() {
        let source = #"\$notMath\$ and `$alsoNotMath$`"#
        let document = VIMarkdownCodec.decode(source)

        XCTAssertEqual(document.plainText, "$notMath$ and $alsoNotMath$")
        guard case let .paragraph(inlines) = document.blocks[0].kind else {
            return XCTFail("Expected paragraph")
        }
        XCTAssertFalse(inlines.contains { if case .math = $0.kind { true } else { false } })
        XCTAssertEqual(VIMarkdownCodec.encode(document), source)
    }
}
