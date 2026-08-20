import Foundation

public struct VIMarkdownNodeID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue.uuidString }
}

public struct VIMarkdownDocument: Equatable, Sendable {
    public var blocks: [VIMarkdownBlock]

    public init(blocks: [VIMarkdownBlock] = []) {
        self.blocks = blocks
    }

    public var isEmpty: Bool { blocks.isEmpty }

    public var plainText: String {
        blocks.map(\.plainText).joined(separator: "\n")
    }
}

public struct VIMarkdownBlock: Identifiable, Equatable, Sendable {
    public let id: VIMarkdownNodeID
    public var kind: Kind

    public init(id: VIMarkdownNodeID = VIMarkdownNodeID(), kind: Kind) {
        self.id = id
        self.kind = kind
    }

    public indirect enum Kind: Equatable, Sendable {
        case paragraph([VIMarkdownInline])
        case heading(level: Int, content: [VIMarkdownInline])
        case blockQuote([VIMarkdownBlock])
        case unorderedList([VIMarkdownListItem])
        case orderedList(start: Int, items: [VIMarkdownListItem])
        case codeBlock(language: String?, code: String)
        case thematicBreak
        case table(VIMarkdownTable)
        case mathBlock(String)
        case rawHTML(String)
        case custom(identifier: String, payload: String, source: String)
        case unsupported(source: String)
    }

    public var plainText: String {
        switch kind {
        case let .paragraph(content), let .heading(_, content):
            return content.map(\.plainText).joined()
        case let .blockQuote(blocks):
            return blocks.map(\.plainText).joined(separator: "\n")
        case let .unorderedList(items), let .orderedList(_, items):
            return items.map(\.plainText).joined(separator: "\n")
        case let .codeBlock(_, code):
            return code
        case .thematicBreak:
            return ""
        case let .table(table):
            return table.rows.map { $0.cells.map(\.plainText).joined(separator: "\t") }.joined(separator: "\n")
        case let .mathBlock(latex):
            return latex
        case .rawHTML:
            return "嵌入内容"
        case let .custom(_, payload, _):
            return payload
        case .unsupported:
            return "暂不支持的内容"
        }
    }
}

public struct VIMarkdownInline: Identifiable, Equatable, Sendable {
    public let id: VIMarkdownNodeID
    public var kind: Kind

    public init(id: VIMarkdownNodeID = VIMarkdownNodeID(), kind: Kind) {
        self.id = id
        self.kind = kind
    }

    public indirect enum Kind: Equatable, Sendable {
        case text(String)
        case strong([VIMarkdownInline])
        case emphasis([VIMarkdownInline])
        case strikethrough([VIMarkdownInline])
        case inlineCode(String)
        case link(destination: String?, title: String?, content: [VIMarkdownInline])
        case image(source: String?, title: String?, alt: String)
        case math(String)
        case softBreak
        case hardBreak
        case rawHTML(String)
    }

    public var plainText: String {
        switch kind {
        case let .text(value), let .inlineCode(value):
            return value
        case let .strong(children), let .emphasis(children), let .strikethrough(children):
            return children.map(\.plainText).joined()
        case let .link(_, _, content):
            return content.map(\.plainText).joined()
        case let .image(_, _, alt):
            return alt
        case let .math(latex):
            return latex
        case .softBreak, .hardBreak:
            return "\n"
        case .rawHTML:
            return ""
        }
    }
}

public struct VIMarkdownListItem: Identifiable, Equatable, Sendable {
    public let id: VIMarkdownNodeID
    public var checkbox: Bool?
    public var blocks: [VIMarkdownBlock]

    public init(
        id: VIMarkdownNodeID = VIMarkdownNodeID(),
        checkbox: Bool? = nil,
        blocks: [VIMarkdownBlock]
    ) {
        self.id = id
        self.checkbox = checkbox
        self.blocks = blocks
    }

    public var plainText: String { blocks.map(\.plainText).joined(separator: "\n") }
}

public struct VIMarkdownTable: Equatable, Sendable {
    public var alignments: [VIMarkdownTableAlignment?]
    public var rows: [VIMarkdownTableRow]

    public init(alignments: [VIMarkdownTableAlignment?] = [], rows: [VIMarkdownTableRow]) {
        self.alignments = alignments
        self.rows = rows
    }
}

public enum VIMarkdownTableAlignment: String, Equatable, Codable, Sendable {
    case left
    case center
    case right
}

public struct VIMarkdownTableRow: Identifiable, Equatable, Sendable {
    public let id: VIMarkdownNodeID
    public var isHeader: Bool
    public var cells: [VIMarkdownTableCell]

    public init(
        id: VIMarkdownNodeID = VIMarkdownNodeID(),
        isHeader: Bool = false,
        cells: [VIMarkdownTableCell]
    ) {
        self.id = id
        self.isHeader = isHeader
        self.cells = cells
    }
}

public struct VIMarkdownTableCell: Identifiable, Equatable, Sendable {
    public let id: VIMarkdownNodeID
    public var content: [VIMarkdownInline]

    public init(id: VIMarkdownNodeID = VIMarkdownNodeID(), content: [VIMarkdownInline]) {
        self.id = id
        self.content = content
    }

    public var plainText: String { content.map(\.plainText).joined() }
}
