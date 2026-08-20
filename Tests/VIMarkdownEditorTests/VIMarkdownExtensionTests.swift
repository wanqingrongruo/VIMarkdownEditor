import XCTest
@testable import VIMarkdownEditor

@MainActor
final class VIMarkdownExtensionTests: XCTestCase {
    func testHostLocalizationOverridesBuiltInStrings() {
        let localization = VIMarkdownLocalization(
            localeIdentifier: "fr",
            strings: [.done: "Terminer"]
        )
        XCTAssertEqual(localization.text(.done), "Terminer")
        XCTAssertEqual(localization.text(.cancel), "Cancel")
    }

    func testCustomDirectiveIsMarkerFreeAndRoundTripsOriginalSource() {
        let format = VIMarkdownCustomFormat.fencedDirective(identifier: "callout") { payload, _ in
            "提示：\(payload)"
        }
        let source = """
        # 标题

        :::callout
        自定义内容
        :::
        """
        let state = VIMarkdownEditorState(markdown: source, customFormats: [format])
        guard case let .custom(identifier, payload, original) = state.document.blocks.last?.kind else {
            return XCTFail("Expected custom block")
        }
        XCTAssertEqual(identifier, "callout")
        XCTAssertEqual(payload, "自定义内容")
        XCTAssertEqual(original, ":::callout\n自定义内容\n:::")

        let rendered = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false,
            customFormats: [format]
        ).makeAttributedString(from: state.document)
        XCTAssertTrue(rendered.string.contains("提示：自定义内容"))
        XCTAssertFalse(rendered.string.contains(":::"))
        XCTAssertEqual(state.exportMarkdown(), source)
    }

    func testSectionsIncludeNestedHeadingsInDocumentOrder() {
        let state = VIMarkdownEditorState(markdown: """
        # 一级

        > ## 引用中的二级

        ### 三级
        """)
        XCTAssertEqual(state.sections.map(\.level), [1, 2, 3])
        XCTAssertEqual(state.sections.map(\.title), ["一级", "引用中的二级", "三级"])
    }

    func testSearchRangesSupportCaseSensitivity() {
        let storage = NSAttributedString(string: "Swift swift SWIFT")
        XCTAssertEqual(
            VIMarkdownTextEditing.searchRanges(
                query: "swift",
                options: VIMarkdownSearchOptions(isCaseSensitive: false),
                storage: storage
            ).count,
            3
        )
        XCTAssertEqual(
            VIMarkdownTextEditing.searchRanges(
                query: "swift",
                options: VIMarkdownSearchOptions(isCaseSensitive: true),
                storage: storage
            ).count,
            1
        )
    }

    func testNavigationScrollPositionDefaultsToMiddleAndIsForwarded() throws {
        XCTAssertEqual(VIMarkdownSearchOptions().scrollPosition, .middle)

        let state = VIMarkdownEditorState(markdown: "# 标题")
        let section = try XCTUnwrap(state.sections.first)
        var receivedCommand: VIMarkdownEditorCommand?
        state.commandHandler = { receivedCommand = $0 }

        state.focusSection(section.id)
        XCTAssertEqual(
            receivedCommand,
            .focusSection(section.id, scrollPosition: .middle)
        )

        state.focusSection(section.id, scrollPosition: .top)
        XCTAssertEqual(
            receivedCommand,
            .focusSection(section.id, scrollPosition: .top)
        )
    }

    func testScrollGeometryAlignsTopMiddleAndBottom() {
        let target = CGRect(x: 0, y: 400, width: 100, height: 40)
        XCTAssertEqual(
            VIMarkdownScrollGeometry.verticalOffset(
                targetRect: target,
                viewportHeight: 200,
                position: .top,
                minimumOffset: 0,
                maximumOffset: 1_000
            ),
            400
        )
        XCTAssertEqual(
            VIMarkdownScrollGeometry.verticalOffset(
                targetRect: target,
                viewportHeight: 200,
                position: .middle,
                minimumOffset: 0,
                maximumOffset: 1_000
            ),
            320
        )
        XCTAssertEqual(
            VIMarkdownScrollGeometry.verticalOffset(
                targetRect: target,
                viewportHeight: 200,
                position: .bottom,
                minimumOffset: 0,
                maximumOffset: 1_000
            ),
            240
        )
    }

    func testScrollGeometryAccountsForInsetsAndClampsAtDocumentEdges() {
        let target = CGRect(x: 0, y: 400, width: 100, height: 40)
        XCTAssertEqual(
            VIMarkdownScrollGeometry.verticalOffset(
                targetRect: target,
                viewportHeight: 200,
                leadingInset: 20,
                trailingInset: 10,
                position: .middle,
                minimumOffset: -20,
                maximumOffset: 500
            ),
            315
        )
        XCTAssertEqual(
            VIMarkdownScrollGeometry.verticalOffset(
                targetRect: CGRect(x: 0, y: 10, width: 100, height: 20),
                viewportHeight: 200,
                leadingInset: 20,
                position: .middle,
                minimumOffset: -20,
                maximumOffset: 500
            ),
            -20
        )
        XCTAssertEqual(
            VIMarkdownScrollGeometry.verticalOffset(
                targetRect: CGRect(x: 0, y: 900, width: 100, height: 40),
                viewportHeight: 200,
                position: .top,
                minimumOffset: 0,
                maximumOffset: 500
            ),
            500
        )
        XCTAssertEqual(
            VIMarkdownScrollGeometry.verticalOffset(
                targetRect: target,
                viewportHeight: 600,
                position: .middle,
                minimumOffset: -20,
                maximumOffset: -20
            ),
            -20
        )
    }

    func testSectionLocationUsesStableHeadingID() throws {
        let state = VIMarkdownEditorState(markdown: "# 第一章\n\n正文\n\n## 第二章")
        let rendered = VIMarkdownAttributedProjection(
            theme: .paper,
            fontScale: 1,
            darkAppearance: false
        ).makeAttributedString(from: state.document)
        let section = try XCTUnwrap(state.sections.last)
        let location = try XCTUnwrap(VIMarkdownTextEditing.sectionLocation(
            id: section.id,
            storage: rendered
        ))
        XCTAssertEqual((rendered.string as NSString).substring(with: NSRange(
            location: location.selection.location,
            length: section.title.utf16.count
        )), section.title)
    }
}
