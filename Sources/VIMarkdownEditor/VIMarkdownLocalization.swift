import Foundation

public enum VIMarkdownLocalizedStringKey: String, CaseIterable, Sendable {
    case editorAccessibilityLabel
    case previewAccessibilityLabel
    case body
    case heading
    case headingLevel
    case bold
    case italic
    case strikethrough
    case undo
    case redo
    case editTable
    case addRowBelow
    case moveRowUp
    case moveRowDown
    case deleteRow
    case addColumnRight
    case moveColumnLeft
    case moveColumnRight
    case deleteColumn
    case cancel
    case done
    case tableCell
    case tableCellAccessibility
    case alignLeft
    case alignCenter
    case alignRight
    case changeAlignment
    case formulaPreview
    case formulaContent
    case fraction
    case squareRoot
    case superscript
    case subscriptSymbol
    case integral
    case summation
    case editDisplayFormula
    case editInlineFormula
    case editFormula
    case formulaRenderFailed
    case image
    case imageSource
    case imageAlt
    case optionalTitle
    case imageHelp
    case editImage
    case imageLoadFailed
    case unsupportedContent
    case emptyTable
    case webContent
    case embeddedContent
    case markIncomplete
    case markComplete
    case search
    case previousResult
    case nextResult
    case sections
    case noSections
}

/// Resolves every user-facing string owned by the editor. A host app can add
/// any language without modifying this package by supplying `strings` or a
/// resolver backed by its own `Localizable.strings` catalog.
public struct VIMarkdownLocalization {
    private let resolver: (VIMarkdownLocalizedStringKey) -> String?
    private let fallback: [VIMarkdownLocalizedStringKey: String]

    public init(
        localeIdentifier: String = Locale.current.identifier,
        strings: [VIMarkdownLocalizedStringKey: String] = [:]
    ) {
        let builtIn = localeIdentifier.lowercased().hasPrefix("zh")
            ? Self.simplifiedChineseStrings
            : Self.englishStrings
        resolver = { strings[$0] }
        fallback = builtIn
    }

    public init(
        fallbackLocaleIdentifier: String = "en",
        resolver: @escaping (VIMarkdownLocalizedStringKey) -> String?
    ) {
        self.resolver = resolver
        fallback = fallbackLocaleIdentifier.lowercased().hasPrefix("zh")
            ? Self.simplifiedChineseStrings
            : Self.englishStrings
    }

    public func text(
        _ key: VIMarkdownLocalizedStringKey,
        replacements: [String: String] = [:]
    ) -> String {
        var value = resolver(key) ?? fallback[key] ?? key.rawValue
        for (token, replacement) in replacements {
            value = value.replacingOccurrences(of: "{\(token)}", with: replacement)
        }
        return value
    }

    public static let system = VIMarkdownLocalization()
    public static let english = VIMarkdownLocalization(localeIdentifier: "en")
    public static let simplifiedChinese = VIMarkdownLocalization(localeIdentifier: "zh-Hans")

    private static let englishStrings: [VIMarkdownLocalizedStringKey: String] = [
        .editorAccessibilityLabel: "Markdown editor", .previewAccessibilityLabel: "Markdown preview",
        .body: "Body", .heading: "Heading", .headingLevel: "Heading {level}",
        .bold: "Bold", .italic: "Italic", .strikethrough: "Strikethrough", .undo: "Undo", .redo: "Redo",
        .editTable: "Edit Table", .addRowBelow: "Add Row Below", .moveRowUp: "Move Row Up",
        .moveRowDown: "Move Row Down", .deleteRow: "Delete Row", .addColumnRight: "Add Column Right",
        .moveColumnLeft: "Move Column Left", .moveColumnRight: "Move Column Right", .deleteColumn: "Delete Column",
        .cancel: "Cancel", .done: "Done", .tableCell: "Cell",
        .tableCellAccessibility: "Row {row}, column {column}", .alignLeft: "Align Left",
        .alignCenter: "Center", .alignRight: "Align Right", .changeAlignment: "Change Alignment",
        .formulaPreview: "Formula Preview", .formulaContent: "Formula", .fraction: "Fraction",
        .squareRoot: "Square Root", .superscript: "Superscript", .subscriptSymbol: "Subscript",
        .integral: "Integral", .summation: "Summation", .editDisplayFormula: "Edit Display Formula",
        .editInlineFormula: "Edit Inline Formula", .formulaRenderFailed: "Unable to Render Formula",
        .editFormula: "Edit Formula",
        .image: "Image", .imageSource: "Image URL or Resource Name", .imageAlt: "Alternative Text",
        .optionalTitle: "Title (Optional)", .imageHelp: "Supports HTTP(S), asset:, local files, and data URIs. Alternative text is used when the image cannot be displayed.",
        .editImage: "Edit Image", .imageLoadFailed: "Image Failed to Load", .unsupportedContent: "Unsupported Content",
        .emptyTable: "Empty Table", .webContent: "Web Content", .embeddedContent: "Embedded Content",
        .markIncomplete: "Mark Incomplete", .markComplete: "Mark Complete",
        .search: "Search", .previousResult: "Previous Result", .nextResult: "Next Result",
        .sections: "Sections", .noSections: "No Sections",
    ]

    private static let simplifiedChineseStrings: [VIMarkdownLocalizedStringKey: String] = [
        .editorAccessibilityLabel: "Markdown 编辑器", .previewAccessibilityLabel: "Markdown 预览",
        .body: "正文", .heading: "标题", .headingLevel: "标题 {level}",
        .bold: "粗体", .italic: "斜体", .strikethrough: "删除线", .undo: "撤销", .redo: "重做",
        .editTable: "编辑表格", .addRowBelow: "在下方添加行", .moveRowUp: "上移一行",
        .moveRowDown: "下移一行", .deleteRow: "删除行", .addColumnRight: "在右侧添加列",
        .moveColumnLeft: "向左移动列", .moveColumnRight: "向右移动列", .deleteColumn: "删除列",
        .cancel: "取消", .done: "完成", .tableCell: "单元格",
        .tableCellAccessibility: "第 {row} 行第 {column} 列", .alignLeft: "左对齐",
        .alignCenter: "居中", .alignRight: "右对齐", .changeAlignment: "调整对齐",
        .formulaPreview: "公式预览", .formulaContent: "公式内容", .fraction: "分数",
        .squareRoot: "根号", .superscript: "上标", .subscriptSymbol: "下标", .integral: "积分", .summation: "求和",
        .editDisplayFormula: "编辑独立公式", .editInlineFormula: "编辑行内公式", .formulaRenderFailed: "无法渲染公式",
        .editFormula: "编辑公式",
        .image: "图片", .imageSource: "图片地址或资源名", .imageAlt: "替代文字", .optionalTitle: "标题（可选）",
        .imageHelp: "支持 HTTP(S)、asset:、本地文件和 data URI。替代文字会在图片无法显示时使用。",
        .editImage: "编辑图片", .imageLoadFailed: "图片加载失败", .unsupportedContent: "暂不支持的内容",
        .emptyTable: "空表格", .webContent: "网页内容", .embeddedContent: "嵌入内容",
        .markIncomplete: "标记为未完成", .markComplete: "标记为已完成",
        .search: "搜索", .previousResult: "上一个结果", .nextResult: "下一个结果",
        .sections: "章节", .noSections: "暂无章节",
    ]
}
