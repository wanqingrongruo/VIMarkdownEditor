import Foundation

extension NSAttributedString.Key {
    static let viBlockID = NSAttributedString.Key("VIMarkdownEditor.blockID")
    static let viBlockKind = NSAttributedString.Key("VIMarkdownEditor.blockKind")
    static let viHeadingLevel = NSAttributedString.Key("VIMarkdownEditor.headingLevel")
    static let viStrong = NSAttributedString.Key("VIMarkdownEditor.strong")
    static let viEmphasis = NSAttributedString.Key("VIMarkdownEditor.emphasis")
    static let viStrikethrough = NSAttributedString.Key("VIMarkdownEditor.strikethrough")
    static let viInlineCode = NSAttributedString.Key("VIMarkdownEditor.inlineCode")
    static let viLinkDestination = NSAttributedString.Key("VIMarkdownEditor.linkDestination")
    static let viLinkTitle = NSAttributedString.Key("VIMarkdownEditor.linkTitle")
    static let viInlineNodeID = NSAttributedString.Key("VIMarkdownEditor.inlineNodeID")
    static let viGeneratedPrefix = NSAttributedString.Key("VIMarkdownEditor.generatedPrefix")
    static let viListCheckbox = NSAttributedString.Key("VIMarkdownEditor.listCheckbox")
    static let viListNumber = NSAttributedString.Key("VIMarkdownEditor.listNumber")
    static let viListItemID = NSAttributedString.Key("VIMarkdownEditor.listItemID")
    static let viTaskCheckboxHitTarget = NSAttributedString.Key("VIMarkdownEditor.taskCheckboxHitTarget")
    static let viCodeLanguage = NSAttributedString.Key("VIMarkdownEditor.codeLanguage")
    static let viBreakKind = NSAttributedString.Key("VIMarkdownEditor.breakKind")
    static let viRawSource = NSAttributedString.Key("VIMarkdownEditor.rawSource")
    static let viContentKind = NSAttributedString.Key("VIMarkdownEditor.contentKind")
    static let viImageSource = NSAttributedString.Key("VIMarkdownEditor.imageSource")
    static let viImageTitle = NSAttributedString.Key("VIMarkdownEditor.imageTitle")
    static let viImageAlt = NSAttributedString.Key("VIMarkdownEditor.imageAlt")
    static let viMathLatex = NSAttributedString.Key("VIMarkdownEditor.mathLatex")
    static let viMathDisplay = NSAttributedString.Key("VIMarkdownEditor.mathDisplay")
    static let viTableHeader = NSAttributedString.Key("VIMarkdownEditor.tableHeader")
    static let viCustomFormatID = NSAttributedString.Key("VIMarkdownEditor.customFormatID")
    static let viCustomFormatPayload = NSAttributedString.Key("VIMarkdownEditor.customFormatPayload")
    static let viProtected = NSAttributedString.Key("VIMarkdownEditor.protected")
    static let viPasteSessionToken = NSAttributedString.Key("VIMarkdownEditor.pasteSessionToken")
}

enum VIProjectedContentKind: String {
    case image
    case math
    case rawHTML
    case table
    case unsupported
    case custom
}

enum VIBlockProjectionKind: String {
    case paragraph
    case heading
    case blockQuote
    case unorderedList
    case orderedList
    case codeBlock
    case thematicBreak
    case table
    case mathBlock
    case rawHTML
    case unsupported
    case custom
}
