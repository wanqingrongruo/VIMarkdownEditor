import Foundation
import VIMarkdownEditorCore

enum VIMarkdownAttachmentTarget: Equatable, Sendable {
    case table(blockID: VIMarkdownNodeID)
    case formulaBlock(blockID: VIMarkdownNodeID)
    case formulaInline(inlineID: VIMarkdownNodeID)
    case image(inlineID: VIMarkdownNodeID)
}

enum VIMarkdownAttachmentEditorSession: Identifiable, Equatable, Sendable {
    case table(target: VIMarkdownAttachmentTarget, value: VIMarkdownTable)
    case formula(target: VIMarkdownAttachmentTarget, latex: String, display: Bool)
    case image(target: VIMarkdownAttachmentTarget, markdown: String)

    var id: String {
        switch self {
        case let .table(target, _), let .formula(target, _, _), let .image(target, _):
            return target.id
        }
    }
}

enum VIMarkdownAttachmentEdit: Equatable, Sendable {
    case table(target: VIMarkdownAttachmentTarget, value: VIMarkdownTable)
    case formula(target: VIMarkdownAttachmentTarget, latex: String)
    case image(target: VIMarkdownAttachmentTarget, markdown: String)

    func actionName(localization: VIMarkdownLocalization) -> String {
        switch self {
        case .table: return localization.text(.editTable)
        case .formula: return localization.text(.editFormula)
        case .image: return localization.text(.editImage)
        }
    }
}

enum VIMarkdownImageFormat {
    static func markdown(source: String?, title: String?, alt: String) -> String {
        VIMarkdownCodec.encode(VIMarkdownDocument(blocks: [
            VIMarkdownBlock(kind: .paragraph([
                VIMarkdownInline(kind: .image(source: source, title: title, alt: alt)),
            ])),
        ]))
    }

    static func imageKind(from markdown: String) -> VIMarkdownInline.Kind? {
        VIMarkdownCodec.decodeSingleImage(markdown)
    }
}

extension VIMarkdownAttachmentTarget {
    fileprivate var id: String {
        switch self {
        case let .table(blockID), let .formulaBlock(blockID):
            return "block-\(blockID)"
        case let .formulaInline(inlineID), let .image(inlineID):
            return "inline-\(inlineID)"
        }
    }
}

extension VIMarkdownDocument {
    func attachmentEditorSession(
        for target: VIMarkdownAttachmentTarget
    ) -> VIMarkdownAttachmentEditorSession? {
        switch target {
        case let .table(blockID):
            guard let block = block(withID: blockID), case let .table(table) = block.kind else {
                return nil
            }
            return .table(target: target, value: table)
        case let .formulaBlock(blockID):
            guard let block = block(withID: blockID), case let .mathBlock(latex) = block.kind else {
                return nil
            }
            return .formula(target: target, latex: latex, display: true)
        case let .formulaInline(inlineID):
            guard let inline = inline(withID: inlineID), case let .math(latex) = inline.kind else {
                return nil
            }
            return .formula(target: target, latex: latex, display: false)
        case let .image(inlineID):
            guard let inline = inline(withID: inlineID),
                  case let .image(source, title, alt) = inline.kind else {
                return nil
            }
            return .image(
                target: target,
                markdown: VIMarkdownImageFormat.markdown(
                    source: source,
                    title: title,
                    alt: alt
                )
            )
        }
    }

    func applying(_ edit: VIMarkdownAttachmentEdit) -> VIMarkdownDocument? {
        var blocks = blocks
        let changed: Bool
        switch edit {
        case let .table(.table(blockID), table):
            changed = Self.updateBlock(id: blockID, in: &blocks) { block in
                guard case .table = block.kind else { return false }
                block.kind = .table(table)
                return true
            }
        case let .formula(.formulaBlock(blockID), latex):
            changed = Self.updateBlock(id: blockID, in: &blocks) { block in
                guard case .mathBlock = block.kind else { return false }
                block.kind = .mathBlock(latex)
                return true
            }
        case let .formula(.formulaInline(inlineID), latex):
            changed = Self.updateInline(id: inlineID, in: &blocks) { inline in
                guard case .math = inline.kind else { return false }
                inline.kind = .math(latex)
                return true
            }
        case let .image(.image(inlineID), markdown):
            changed = Self.updateInline(id: inlineID, in: &blocks) { inline in
                guard case .image = inline.kind else { return false }
                if let imageKind = VIMarkdownImageFormat.imageKind(from: markdown) {
                    inline.kind = imageKind
                } else {
                    inline.kind = .text(markdown)
                }
                return true
            }
        default:
            changed = false
        }
        return changed ? VIMarkdownDocument(blocks: blocks) : nil
    }

    private func block(withID id: VIMarkdownNodeID) -> VIMarkdownBlock? {
        Self.block(withID: id, in: blocks)
    }

    private static func block(
        withID id: VIMarkdownNodeID,
        in blocks: [VIMarkdownBlock]
    ) -> VIMarkdownBlock? {
        for block in blocks {
            if block.id == id { return block }
            switch block.kind {
            case let .blockQuote(children):
                if let match = Self.block(withID: id, in: children) { return match }
            case let .unorderedList(items), let .orderedList(_, items):
                for item in items {
                    if let match = Self.block(withID: id, in: item.blocks) { return match }
                }
            default:
                break
            }
        }
        return nil
    }

    private func inline(withID id: VIMarkdownNodeID) -> VIMarkdownInline? {
        Self.inline(withID: id, in: blocks)
    }

    private static func inline(
        withID id: VIMarkdownNodeID,
        in blocks: [VIMarkdownBlock]
    ) -> VIMarkdownInline? {
        for block in blocks {
            switch block.kind {
            case let .paragraph(content), let .heading(_, content):
                if let match = inline(withID: id, in: content) { return match }
            case let .blockQuote(children):
                if let match = inline(withID: id, in: children) { return match }
            case let .unorderedList(items), let .orderedList(_, items):
                for item in items {
                    if let match = inline(withID: id, in: item.blocks) { return match }
                }
            case let .table(table):
                for row in table.rows {
                    for cell in row.cells {
                        if let match = inline(withID: id, in: cell.content) { return match }
                    }
                }
            default:
                break
            }
        }
        return nil
    }

    private static func inline(
        withID id: VIMarkdownNodeID,
        in inlines: [VIMarkdownInline]
    ) -> VIMarkdownInline? {
        for inline in inlines {
            if inline.id == id { return inline }
            let children: [VIMarkdownInline]
            switch inline.kind {
            case let .strong(value), let .emphasis(value), let .strikethrough(value):
                children = value
            case let .link(_, _, value):
                children = value
            default:
                children = []
            }
            if let match = self.inline(withID: id, in: children) { return match }
        }
        return nil
    }

    private static func updateBlock(
        id: VIMarkdownNodeID,
        in blocks: inout [VIMarkdownBlock],
        update: (inout VIMarkdownBlock) -> Bool
    ) -> Bool {
        for index in blocks.indices {
            if blocks[index].id == id, update(&blocks[index]) { return true }
            switch blocks[index].kind {
            case var .blockQuote(children):
                if updateBlock(id: id, in: &children, update: update) {
                    blocks[index].kind = .blockQuote(children)
                    return true
                }
            case var .unorderedList(items):
                if updateBlock(id: id, in: &items, update: update) {
                    blocks[index].kind = .unorderedList(items)
                    return true
                }
            case let .orderedList(start, currentItems):
                var items = currentItems
                if updateBlock(id: id, in: &items, update: update) {
                    blocks[index].kind = .orderedList(start: start, items: items)
                    return true
                }
            default:
                break
            }
        }
        return false
    }

    private static func updateBlock(
        id: VIMarkdownNodeID,
        in items: inout [VIMarkdownListItem],
        update: (inout VIMarkdownBlock) -> Bool
    ) -> Bool {
        for index in items.indices where updateBlock(id: id, in: &items[index].blocks, update: update) {
            return true
        }
        return false
    }

    private static func updateInline(
        id: VIMarkdownNodeID,
        in blocks: inout [VIMarkdownBlock],
        update: (inout VIMarkdownInline) -> Bool
    ) -> Bool {
        for blockIndex in blocks.indices {
            switch blocks[blockIndex].kind {
            case let .paragraph(current):
                var content = current
                if updateInline(id: id, in: &content, update: update) {
                    blocks[blockIndex].kind = .paragraph(content)
                    return true
                }
            case let .heading(level, current):
                var content = current
                if updateInline(id: id, in: &content, update: update) {
                    blocks[blockIndex].kind = .heading(level: level, content: content)
                    return true
                }
            case var .blockQuote(children):
                if updateInline(id: id, in: &children, update: update) {
                    blocks[blockIndex].kind = .blockQuote(children)
                    return true
                }
            case var .unorderedList(items):
                if updateInline(id: id, in: &items, update: update) {
                    blocks[blockIndex].kind = .unorderedList(items)
                    return true
                }
            case let .orderedList(start, currentItems):
                var items = currentItems
                if updateInline(id: id, in: &items, update: update) {
                    blocks[blockIndex].kind = .orderedList(start: start, items: items)
                    return true
                }
            case var .table(table):
                for rowIndex in table.rows.indices {
                    for cellIndex in table.rows[rowIndex].cells.indices {
                        if updateInline(
                            id: id,
                            in: &table.rows[rowIndex].cells[cellIndex].content,
                            update: update
                        ) {
                            blocks[blockIndex].kind = .table(table)
                            return true
                        }
                    }
                }
            default:
                break
            }
        }
        return false
    }

    private static func updateInline(
        id: VIMarkdownNodeID,
        in items: inout [VIMarkdownListItem],
        update: (inout VIMarkdownInline) -> Bool
    ) -> Bool {
        for index in items.indices where updateInline(id: id, in: &items[index].blocks, update: update) {
            return true
        }
        return false
    }

    private static func updateInline(
        id: VIMarkdownNodeID,
        in inlines: inout [VIMarkdownInline],
        update: (inout VIMarkdownInline) -> Bool
    ) -> Bool {
        for index in inlines.indices {
            if inlines[index].id == id, update(&inlines[index]) { return true }
            switch inlines[index].kind {
            case var .strong(children):
                if updateInline(id: id, in: &children, update: update) {
                    inlines[index].kind = .strong(children)
                    return true
                }
            case var .emphasis(children):
                if updateInline(id: id, in: &children, update: update) {
                    inlines[index].kind = .emphasis(children)
                    return true
                }
            case var .strikethrough(children):
                if updateInline(id: id, in: &children, update: update) {
                    inlines[index].kind = .strikethrough(children)
                    return true
                }
            case let .link(destination, title, currentChildren):
                var children = currentChildren
                if updateInline(id: id, in: &children, update: update) {
                    inlines[index].kind = .link(
                        destination: destination,
                        title: title,
                        content: children
                    )
                    return true
                }
            default:
                break
            }
        }
        return false
    }
}
