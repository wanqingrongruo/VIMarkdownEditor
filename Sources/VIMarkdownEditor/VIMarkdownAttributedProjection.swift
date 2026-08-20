import Foundation
import VIMarkdownEditorCore

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct VIMarkdownAttributedProjection {
    let theme: VIMarkdownTheme
    let fontScale: Double
    let darkAppearance: Bool
    let contentWidth: CGFloat
    let showsTaskCheckboxes: Bool
    let localization: VIMarkdownLocalization
    let customFormats: [VIMarkdownCustomFormat]

    init(
        theme: VIMarkdownTheme,
        fontScale: Double,
        darkAppearance: Bool,
        contentWidth: CGFloat = 320,
        showsTaskCheckboxes: Bool = true,
        localization: VIMarkdownLocalization = .system,
        customFormats: [VIMarkdownCustomFormat] = []
    ) {
        self.theme = theme
        self.fontScale = fontScale
        self.darkAppearance = darkAppearance
        self.contentWidth = max(contentWidth, 120)
        self.showsTaskCheckboxes = showsTaskCheckboxes
        self.localization = localization
        self.customFormats = customFormats
    }

    func makeAttributedString(from document: VIMarkdownDocument) -> NSAttributedString {
        let output = NSMutableAttributedString()
        for (index, block) in document.blocks.enumerated() {
            append(block: block, to: output)
            if index < document.blocks.count - 1 {
                output.append(NSAttributedString(string: "\n", attributes: separatorAttributes()))
            }
        }
        return output
    }

    private func separatorAttributes() -> [NSAttributedString.Key: Any] {
        let palette = VIMarkdownNativeStyle.palette(theme: theme, dark: darkAppearance)
        return [
            .font: VIMarkdownNativeStyle.bodyFont(theme: theme, scale: fontScale),
            .foregroundColor: VIMarkdownNativeStyle.color(palette.text),
            .paragraphStyle: VIMarkdownNativeStyle.paragraphStyle(
                kind: .paragraph,
                theme: theme,
                scale: fontScale
            ),
        ]
    }

    func makeDocument(from attributedString: NSAttributedString) -> VIMarkdownDocument {
        guard attributedString.length > 0 else { return VIMarkdownDocument() }
        var blocks: [VIMarkdownBlock] = []
        attributedString.enumerateAttribute(
            .viBlockID,
            in: NSRange(location: 0, length: attributedString.length)
        ) { value, range, _ in
            guard range.length > 0 else { return }
            guard value != nil else {
                blocks.append(contentsOf: unattributedBlocks(from: attributedString, range: range))
                return
            }
            let attributes = attributedString.attributes(at: range.location, effectiveRange: nil)
            let rawKind = attributes[.viBlockKind] as? String
            let kind = VIBlockProjectionKind(rawValue: rawKind ?? "") ?? .paragraph
            switch kind {
            case .unorderedList, .orderedList:
                blocks.append(listBlock(from: attributedString, range: range, kind: kind))
            case .paragraph, .heading:
                blocks.append(contentsOf: textualBlocks(from: attributedString, range: range, kind: kind))
            case .blockQuote:
                blocks.append(blockQuote(from: attributedString, range: range))
            default:
                blocks.append(block(from: attributedString, range: range))
            }
        }
        return VIMarkdownDocument(blocks: blocks)
    }

    private func unattributedBlocks(
        from value: NSAttributedString,
        range: NSRange
    ) -> [VIMarkdownBlock] {
        paragraphContentRanges(in: value.string as NSString, range: range).map { paragraphRange in
            VIMarkdownBlock(kind: .paragraph(inlineNodes(from: value, range: paragraphRange)))
        }
    }

    private func textualBlocks(
        from value: NSAttributedString,
        range: NSRange,
        kind: VIBlockProjectionKind
    ) -> [VIMarkdownBlock] {
        let attributes = value.attributes(at: range.location, effectiveRange: nil)
        let originalID = (attributes[.viBlockID] as? String)
            .flatMap(UUID.init(uuidString:))
            .map { VIMarkdownNodeID(rawValue: $0) } ?? VIMarkdownNodeID()
        let ranges = paragraphContentRanges(in: value.string as NSString, range: range)

        return ranges.enumerated().map { index, paragraphRange in
            let id = index == 0 ? originalID : VIMarkdownNodeID()
            let inlines = inlineNodes(from: value, range: paragraphRange)
            if kind == .heading, index == 0 {
                let level = attributes[.viHeadingLevel] as? Int ?? 1
                return VIMarkdownBlock(id: id, kind: .heading(level: level, content: inlines))
            }
            return VIMarkdownBlock(id: id, kind: .paragraph(inlines))
        }
    }

    private func blockQuote(
        from value: NSAttributedString,
        range: NSRange
    ) -> VIMarkdownBlock {
        let attributes = value.attributes(at: range.location, effectiveRange: nil)
        let id = (attributes[.viBlockID] as? String)
            .flatMap(UUID.init(uuidString:))
            .map { VIMarkdownNodeID(rawValue: $0) } ?? VIMarkdownNodeID()
        let children = paragraphContentRanges(in: value.string as NSString, range: range).map { paragraphRange in
            VIMarkdownBlock(kind: .paragraph(inlineNodes(from: value, range: paragraphRange)))
        }
        return VIMarkdownBlock(id: id, kind: .blockQuote(children))
    }

    private func paragraphContentRanges(in source: NSString, range: NSRange) -> [NSRange] {
        let rangeEnd = NSMaxRange(range)
        var ranges: [NSRange] = []
        var location = range.location
        while location < rangeEnd {
            var paragraphStart = 0
            var paragraphEnd = 0
            var contentsEnd = 0
            source.getParagraphStart(
                &paragraphStart,
                end: &paragraphEnd,
                contentsEnd: &contentsEnd,
                for: NSRange(location: location, length: 0)
            )
            let contentStart = max(paragraphStart, range.location)
            let contentEnd = min(contentsEnd, rangeEnd)
            let contentRange = NSRange(location: contentStart, length: max(contentEnd - contentStart, 0))
            if contentRange.length > 0 {
                ranges.append(contentRange)
            }
            location = max(min(paragraphEnd, rangeEnd), location + 1)
        }
        return ranges
    }

    private func listBlock(
        from value: NSAttributedString,
        range: NSRange,
        kind: VIBlockProjectionKind
    ) -> VIMarkdownBlock {
        let blockAttributes = value.attributes(at: range.location, effectiveRange: nil)
        let nodeID = (blockAttributes[.viBlockID] as? String)
            .flatMap(UUID.init(uuidString:))
            .map { VIMarkdownNodeID(rawValue: $0) } ?? VIMarkdownNodeID()
        var items: [VIMarkdownListItem] = []
        for itemRange in paragraphContentRanges(in: value.string as NSString, range: range) {
            let itemID = firstAttribute(.viListItemID, in: itemRange, value: value) as? String
            let checkbox = (firstAttribute(.viListCheckbox, in: itemRange, value: value) as? NSNumber)?.boolValue
            items.append(VIMarkdownListItem(
                id: itemID.flatMap(UUID.init(uuidString:)).map(VIMarkdownNodeID.init(rawValue:))
                    ?? VIMarkdownNodeID(),
                checkbox: checkbox,
                blocks: [VIMarkdownBlock(kind: .paragraph(inlineNodes(from: value, range: itemRange)))]
            ))
        }

        if kind == .orderedList {
            let start = (blockAttributes[.viListNumber] as? NSNumber)?.intValue ?? 1
            return VIMarkdownBlock(id: nodeID, kind: .orderedList(start: start, items: items))
        }
        return VIMarkdownBlock(id: nodeID, kind: .unorderedList(items))
    }

    private func firstAttribute(
        _ key: NSAttributedString.Key,
        in range: NSRange,
        value: NSAttributedString
    ) -> Any? {
        var result: Any?
        value.enumerateAttribute(key, in: range) { attribute, _, stop in
            guard let attribute else { return }
            result = attribute
            stop.pointee = true
        }
        return result
    }

    private func append(block: VIMarkdownBlock, to output: NSMutableAttributedString) {
        let start = output.length
        let kind: VIBlockProjectionKind

        switch block.kind {
        case let .paragraph(content):
            kind = .paragraph
            append(inlines: content, to: output, inherited: [:])
        case let .heading(level, content):
            kind = .heading
            append(inlines: content, to: output, inherited: [.viHeadingLevel: level])
        case let .blockQuote(children):
            kind = .blockQuote
            appendBlockQuote(children: children, to: output)
        case let .unorderedList(items):
            kind = .unorderedList
            appendList(items: items, start: nil, to: output)
        case let .orderedList(listStart, items):
            kind = .orderedList
            appendList(items: items, start: listStart, to: output)
        case let .codeBlock(language, code):
            kind = .codeBlock
            var attributes: [NSAttributedString.Key: Any] = [.viInlineCode: true]
            if let language { attributes[.viCodeLanguage] = language }
            output.append(NSAttributedString(string: code, attributes: attributes))
        case .thematicBreak:
            kind = .thematicBreak
            output.append(NSAttributedString(string: "────────", attributes: [.viProtected: true]))
        case let .table(table):
            kind = .table
            output.append(VIMarkdownNativeAttachmentFactory.attributedString(
                descriptor: VIMarkdownNativeAttachmentFactory.table(
                    table,
                    width: contentWidth,
                    theme: theme,
                    fontScale: fontScale,
                    dark: darkAppearance
                ),
                attributes: [
                    .viProtected: true,
                    .viRawSource: VIMarkdownCodec.encode(VIMarkdownDocument(blocks: [block])),
                    .viContentKind: VIProjectedContentKind.table.rawValue,
                ]
            ))
        case let .mathBlock(latex):
            kind = .mathBlock
            output.append(VIMarkdownNativeAttachmentFactory.attributedString(
                descriptor: VIMarkdownNativeAttachmentFactory.math(
                    latex: latex,
                    display: true,
                    maximumWidth: contentWidth,
                    theme: theme,
                    fontScale: fontScale,
                    dark: darkAppearance
                ),
                attributes: [
                    .viProtected: true,
                    .viContentKind: VIProjectedContentKind.math.rawValue,
                    .viMathLatex: latex,
                    .viMathDisplay: true,
                ]
            ))
        case let .rawHTML(source):
            kind = .rawHTML
            output.append(NSAttributedString(
                string: safeHTMLDisplayText(source),
                attributes: [
                    .viProtected: true,
                    .viRawSource: source,
                    .viContentKind: VIProjectedContentKind.rawHTML.rawValue,
                ]
            ))
        case let .unsupported(source):
            kind = .unsupported
            output.append(NSAttributedString(
                string: localization.text(.unsupportedContent),
                attributes: [
                    .viProtected: true,
                    .viRawSource: source,
                    .viContentKind: VIProjectedContentKind.unsupported.rawValue,
                ]
            ))
        case let .custom(identifier, payload, source):
            kind = .custom
            let context = VIMarkdownCustomFormatContext(
                theme: theme,
                fontScale: fontScale,
                isDark: darkAppearance,
                contentWidth: contentWidth
            )
            output.append(NSAttributedString(
                string: VIMarkdownCustomFormatProcessor.presentation(
                    identifier: identifier,
                    payload: payload,
                    context: context,
                    formats: customFormats
                ),
                attributes: [
                    .viProtected: true,
                    .viRawSource: source,
                    .viCustomFormatID: identifier,
                    .viCustomFormatPayload: payload,
                    .viContentKind: VIProjectedContentKind.custom.rawValue,
                ]
            ))
        }

        let range = NSRange(location: start, length: output.length - start)
        guard range.length > 0 else { return }
        output.addAttributes([
            .viBlockID: block.id.description,
            .viBlockKind: kind.rawValue,
            .paragraphStyle: VIMarkdownNativeStyle.paragraphStyle(
                kind: kind,
                theme: theme,
                scale: fontScale,
                hasImageDecoration: hasImageDecoration(
                    in: output,
                    range: range,
                    kind: kind
                )
            ),
        ], range: range)
        restyleRuns(output, range: range, kind: kind)
    }

    func applyVisualStyles(
        to value: NSMutableAttributedString,
        range requestedRange: NSRange
    ) {
        let location = min(max(requestedRange.location, 0), value.length)
        let length = min(max(requestedRange.length, 0), value.length - location)
        guard length > 0 else { return }
        let range = NSRange(location: location, length: length)
        var segments: [(NSRange, VIBlockProjectionKind)] = []
        value.enumerateAttribute(.viBlockKind, in: range) { rawKind, segmentRange, _ in
            let kind = (rawKind as? String).flatMap(VIBlockProjectionKind.init(rawValue:)) ?? .paragraph
            segments.append((segmentRange, kind))
        }
        for (segmentRange, kind) in segments {
            value.addAttribute(
                .paragraphStyle,
                value: VIMarkdownNativeStyle.paragraphStyle(
                    kind: kind,
                    theme: theme,
                    scale: fontScale,
                    hasImageDecoration: hasImageDecoration(
                        in: value,
                        range: segmentRange,
                        kind: kind
                    )
                ),
                range: segmentRange
            )
            restyleRuns(value, range: segmentRange, kind: kind)
        }
    }

    private func hasImageDecoration(
        in value: NSAttributedString,
        range: NSRange,
        kind: VIBlockProjectionKind
    ) -> Bool {
        guard kind == .paragraph, range.length > 0 else { return false }
        return value.attribute(.viContentKind, at: range.location, effectiveRange: nil) as? String
            == VIProjectedContentKind.image.rawValue
    }

    func refreshNativeAttachments(in value: NSMutableAttributedString) {
        guard value.length > 0 else { return }
        var replacements: [(NSRange, NSTextAttachment)] = []
        value.enumerateAttribute(
            .viContentKind,
            in: NSRange(location: 0, length: value.length)
        ) { rawKind, range, _ in
            guard range.length == 1,
                  let rawKind = rawKind as? String,
                  let kind = VIProjectedContentKind(rawValue: rawKind) else { return }
            let attributes = value.attributes(at: range.location, effectiveRange: nil)
            let descriptor: VIMarkdownNativeAttachmentDescriptor?
            switch kind {
            case .table:
                guard let raw = attributes[.viRawSource] as? String,
                      let block = VIMarkdownCodec.decode(raw).blocks.first,
                      case let .table(table) = block.kind else { return }
                descriptor = VIMarkdownNativeAttachmentFactory.table(
                    table,
                    width: contentWidth,
                    theme: theme,
                    fontScale: fontScale,
                    dark: darkAppearance
                )
            case .image:
                descriptor = VIMarkdownNativeAttachmentFactory.image(
                    source: attributes[.viImageSource] as? String,
                    alt: attributes[.viImageAlt] as? String ?? "",
                    width: contentWidth,
                    theme: theme,
                    dark: darkAppearance,
                    localization: localization
                )
            case .math:
                guard let latex = attributes[.viMathLatex] as? String else { return }
                descriptor = VIMarkdownNativeAttachmentFactory.math(
                    latex: latex,
                    display: attributes[.viMathDisplay] as? Bool ?? false,
                    maximumWidth: contentWidth,
                    theme: theme,
                    fontScale: fontScale,
                    dark: darkAppearance
                )
            case .rawHTML, .unsupported, .custom:
                descriptor = nil
            }
            guard let descriptor,
                  let attachment = VIMarkdownNativeAttachmentFactory.attributedString(
                    descriptor: descriptor,
                    attributes: [:]
                  ).attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment else {
                return
            }
            replacements.append((range, attachment))
        }
        for (range, attachment) in replacements {
            value.addAttribute(.attachment, value: attachment, range: range)
        }
    }

    @discardableResult
    func normalizeTextualBlockBoundaries(
        in value: NSMutableAttributedString
    ) -> [NSRange] {
        guard value.length > 0 else { return [] }
        let source = value.string as NSString
        var seenTextualBlockIDs: Set<String> = []
        var affectedRanges: [NSRange] = []
        var location = 0

        while location < source.length {
            var paragraphStart = 0
            var paragraphEnd = 0
            var contentsEnd = 0
            source.getParagraphStart(
                &paragraphStart,
                end: &paragraphEnd,
                contentsEnd: &contentsEnd,
                for: NSRange(location: location, length: 0)
            )
            let contentRange = NSRange(
                location: paragraphStart,
                length: max(contentsEnd - paragraphStart, 0)
            )
            if contentRange.length > 0 {
                let attributes = value.attributes(at: contentRange.location, effectiveRange: nil)
                let rawKind = attributes[.viBlockKind] as? String
                let kind = VIBlockProjectionKind(rawValue: rawKind ?? "")
                let blockID = attributes[.viBlockID] as? String

                if kind == nil || blockID == nil {
                    value.addAttributes([
                        .viBlockID: VIMarkdownNodeID().description,
                        .viBlockKind: VIBlockProjectionKind.paragraph.rawValue,
                    ], range: contentRange)
                    affectedRanges.append(contentRange)
                } else if kind == .paragraph || kind == .heading {
                    if let blockID, seenTextualBlockIDs.contains(blockID) {
                        value.addAttributes([
                            .viBlockID: VIMarkdownNodeID().description,
                            .viBlockKind: VIBlockProjectionKind.paragraph.rawValue,
                        ], range: contentRange)
                        value.removeAttribute(.viHeadingLevel, range: contentRange)
                        affectedRanges.append(contentRange)
                    } else if let blockID {
                        seenTextualBlockIDs.insert(blockID)
                    }
                }

                if paragraphEnd > contentsEnd,
                   kind == .paragraph || kind == .heading {
                    let separatorRange = NSRange(
                        location: contentsEnd,
                        length: paragraphEnd - contentsEnd
                    )
                    for key in [
                        NSAttributedString.Key.viBlockID,
                        .viBlockKind,
                        .viHeadingLevel,
                        .viCodeLanguage,
                    ] {
                        value.removeAttribute(key, range: separatorRange)
                    }
                }
            }
            location = max(paragraphEnd, location + 1)
        }
        return affectedRanges
    }

    private func appendBlockQuote(
        children: [VIMarkdownBlock],
        to output: NSMutableAttributedString
    ) {
        for (index, child) in children.enumerated() {
            if index > 0 { output.append(NSAttributedString(string: "\n")) }
            switch child.kind {
            case let .paragraph(inlines), let .heading(_, inlines):
                append(inlines: inlines, to: output, inherited: [:])
            case let .codeBlock(_, code):
                output.append(NSAttributedString(string: code, attributes: [.viInlineCode: true]))
            case let .blockQuote(nested):
                appendBlockQuote(children: nested, to: output)
            default:
                output.append(NSAttributedString(string: child.plainText))
            }
        }
    }

    private func tableDisplayText(_ table: VIMarkdownTable) -> String {
        let columnCount = table.rows.map(\.cells.count).max() ?? 0
        guard columnCount > 0 else { return localization.text(.emptyTable) }
        let rows = table.rows.map { row in
            (0..<columnCount).map { index in
                guard index < row.cells.count else { return "" }
                return row.cells[index].plainText
                    .replacingOccurrences(of: "\n", with: " ")
            }
        }
        var widths = (0..<columnCount).map { column in
            min(max(rows.map { displayWidth($0[column]) }.max() ?? 0, 4), 18)
        }
        let widthBudget = max(columnCount * 4, 32 - ((columnCount - 1) * 3))
        while widths.reduce(0, +) > widthBudget,
              let widest = widths.indices.max(by: { widths[$0] < widths[$1] }),
              widths[widest] > 4 {
            widths[widest] -= 1
        }
        let renderedRows = rows.enumerated().map { rowIndex, row in
            let cells = row.enumerated().map { column, value in
                alignedTableCell(
                    value,
                    width: widths[column],
                    alignment: column < table.alignments.count ? table.alignments[column] : nil
                )
            }
            let line = cells.joined(separator: " │ ")
            guard rowIndex == 0 else { return line }
            let separator = widths.map { String(repeating: "─", count: $0) }
                .joined(separator: "─┼─")
            return line + "\n" + separator
        }
        return renderedRows.joined(separator: "\n")
    }

    private func alignedTableCell(
        _ value: String,
        width: Int,
        alignment: VIMarkdownTableAlignment?
    ) -> String {
        let clipped = clippedTableCell(value, maximumWidth: width)
        let padding = max(width - displayWidth(clipped), 0)
        switch alignment {
        case .right?:
            return String(repeating: " ", count: padding) + clipped
        case .center?:
            let leading = padding / 2
            return String(repeating: " ", count: leading)
                + clipped
                + String(repeating: " ", count: padding - leading)
        case .left?, nil:
            return clipped + String(repeating: " ", count: padding)
        }
    }

    private func clippedTableCell(_ value: String, maximumWidth: Int) -> String {
        guard displayWidth(value) > maximumWidth else { return value }
        var result = ""
        for character in value {
            let candidate = result + String(character)
            guard displayWidth(candidate + "…") <= maximumWidth else { break }
            result = candidate
        }
        return result + "…"
    }

    private func displayWidth(_ value: String) -> Int {
        value.unicodeScalars.reduce(into: 0) { result, scalar in
            result += scalar.isASCII ? 1 : 2
        }
    }

    private func safeHTMLDisplayText(_ source: String) -> String {
        let visible = VIMarkdownPasteSanitizer.plainText(fromHTMLData: Data(source.utf8))?.string
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = localization.text(.webContent)
        return visible.isEmpty ? title : "\(title)\n\(visible)"
    }

    private func appendList(
        items: [VIMarkdownListItem],
        start: Int?,
        to output: NSMutableAttributedString
    ) {
        for (index, item) in items.enumerated() {
            if index > 0 { output.append(NSAttributedString(string: "\n")) }
            let itemStart = output.length
            let itemID = item.id.description
            let generated: [NSAttributedString.Key: Any] = [
                .viGeneratedPrefix: true,
                .viListItemID: itemID,
            ]
            if let start {
                output.append(NSAttributedString(
                    string: "\(start + index).\t",
                    attributes: generated.merging([
                        .viListNumber: NSNumber(value: start + index),
                    ]) { _, new in new }
                ))
                if let checked = item.checkbox {
                    output.append(taskMarker(checked, itemID: itemID))
                    output.append(NSAttributedString(string: "\t", attributes: generated))
                }
            } else if let checked = item.checkbox {
                output.append(taskMarker(checked, itemID: itemID))
                output.append(NSAttributedString(string: "\t", attributes: generated))
            } else {
                output.append(NSAttributedString(string: "•\t", attributes: generated))
            }
            let content = item.blocks.flatMap { block -> [VIMarkdownInline] in
                switch block.kind {
                case let .paragraph(inlines), let .heading(_, inlines): return inlines
                default: return [VIMarkdownInline(kind: .text(block.plainText))]
                }
            }
            append(inlines: content, to: output, inherited: [:])
            let itemRange = NSRange(location: itemStart, length: output.length - itemStart)
            if itemRange.length > 0 {
                output.addAttribute(.viListItemID, value: itemID, range: itemRange)
            }
        }
    }

    private func taskMarker(_ checked: Bool, itemID: String) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [
            .viGeneratedPrefix: true,
            .viListItemID: itemID,
            .viListCheckbox: NSNumber(value: checked),
        ]
        if showsTaskCheckboxes {
            attributes[.viTaskCheckboxHitTarget] = true
        }
        return NSAttributedString(
            string: showsTaskCheckboxes ? (checked ? "☑" : "☐") : "•",
            attributes: attributes
        )
    }

    private func append(
        inlines: [VIMarkdownInline],
        to output: NSMutableAttributedString,
        inherited: [NSAttributedString.Key: Any]
    ) {
        for inline in inlines {
            switch inline.kind {
            case let .text(value):
                output.append(NSAttributedString(string: value, attributes: inherited))
            case let .strong(children):
                append(inlines: children, to: output, inherited: inherited.merging([.viStrong: true]) { _, new in new })
            case let .emphasis(children):
                append(inlines: children, to: output, inherited: inherited.merging([.viEmphasis: true]) { _, new in new })
            case let .strikethrough(children):
                append(inlines: children, to: output, inherited: inherited.merging([.viStrikethrough: true]) { _, new in new })
            case let .inlineCode(code):
                output.append(NSAttributedString(string: code, attributes: inherited.merging([.viInlineCode: true]) { _, new in new }))
            case let .link(destination, title, content):
                var attributes = inherited
                if let destination { attributes[.viLinkDestination] = destination }
                if let title { attributes[.viLinkTitle] = title }
                append(inlines: content, to: output, inherited: attributes)
            case let .image(source, title, alt):
                var attributes = inherited
                attributes[.viProtected] = true
                attributes[.viContentKind] = VIProjectedContentKind.image.rawValue
                attributes[.viInlineNodeID] = inline.id.description
                attributes[.viImageAlt] = alt
                if let source { attributes[.viImageSource] = source }
                if let title { attributes[.viImageTitle] = title }
                output.append(VIMarkdownNativeAttachmentFactory.attributedString(
                    descriptor: VIMarkdownNativeAttachmentFactory.image(
                        source: source,
                        alt: alt,
                        width: contentWidth,
                        theme: theme,
                        dark: darkAppearance,
                        localization: localization
                    ),
                    attributes: attributes
                ))
            case let .math(latex):
                output.append(VIMarkdownNativeAttachmentFactory.attributedString(
                    descriptor: VIMarkdownNativeAttachmentFactory.math(
                        latex: latex,
                        display: false,
                        maximumWidth: contentWidth,
                        theme: theme,
                        fontScale: fontScale,
                        dark: darkAppearance
                    ),
                    attributes: inherited.merging([
                        .viProtected: true,
                        .viContentKind: VIProjectedContentKind.math.rawValue,
                        .viInlineNodeID: inline.id.description,
                        .viMathLatex: latex,
                        .viMathDisplay: false,
                    ]) { _, new in new }
                ))
            case .softBreak:
                output.append(NSAttributedString(
                    string: "\u{2028}",
                    attributes: inherited.merging([.viBreakKind: "soft"]) { _, new in new }
                ))
            case .hardBreak:
                output.append(NSAttributedString(
                    string: "\u{2028}",
                    attributes: inherited.merging([.viBreakKind: "hard"]) { _, new in new }
                ))
            case let .rawHTML(source):
                output.append(NSAttributedString(
                    string: localization.text(.embeddedContent),
                    attributes: inherited.merging([
                        .viProtected: true,
                        .viRawSource: source,
                        .viContentKind: VIProjectedContentKind.rawHTML.rawValue,
                        .viInlineNodeID: inline.id.description,
                    ]) { _, new in new }
                ))
            }
        }
    }

    private func restyleRuns(
        _ value: NSMutableAttributedString,
        range: NSRange,
        kind: VIBlockProjectionKind
    ) {
        let palette = VIMarkdownNativeStyle.palette(theme: theme, dark: darkAppearance)
        for attribute in [
            NSAttributedString.Key.font,
            .foregroundColor,
            .strikethroughStyle,
            .backgroundColor,
            .underlineStyle,
        ] {
            value.removeAttribute(attribute, range: range)
        }
        value.enumerateAttributes(in: range) { attributes, runRange, _ in
            let strong = attributes[.viStrong] != nil
            let emphasis = attributes[.viEmphasis] != nil
            let inlineCode = attributes[.viInlineCode] != nil
            let heading = attributes[.viHeadingLevel] as? Int
            let contentKind = (attributes[.viContentKind] as? String).flatMap(VIProjectedContentKind.init(rawValue:))
            let font: VIPlatformFont
            if let heading {
                font = VIMarkdownNativeStyle.headingFont(level: heading, theme: theme, scale: fontScale)
            } else if attributes[.viTableHeader] != nil {
                font = VIMarkdownNativeStyle.tableHeaderFont(theme: theme, scale: fontScale)
            } else if inlineCode || kind == .codeBlock || kind == .table {
                font = VIMarkdownNativeStyle.codeFont(theme: theme, scale: fontScale)
            } else {
                font = VIMarkdownNativeStyle.inlineFont(
                    strong: strong,
                    emphasis: emphasis,
                    theme: theme,
                    scale: fontScale
                )
            }
            var visual: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: VIMarkdownNativeStyle.color(
                    attributes[.viProtected] != nil ? palette.secondaryText : palette.text
                ),
            ]
            if attributes[.viStrikethrough] != nil {
                visual[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if inlineCode, kind != .codeBlock {
                visual[.backgroundColor] = VIMarkdownNativeStyle.color(palette.codeBackground)
            }
            if contentKind == .image {
                visual[.backgroundColor] = VIMarkdownNativeStyle.color(palette.codeBackground)
                visual[.foregroundColor] = VIMarkdownNativeStyle.color(palette.accent)
            }
            if attributes[.viTaskCheckboxHitTarget] != nil {
                visual[.foregroundColor] = VIMarkdownNativeStyle.color(palette.accent)
            }
            if attributes[.viLinkDestination] != nil {
                visual[.foregroundColor] = VIMarkdownNativeStyle.color(palette.accent)
                visual[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            value.addAttributes(visual, range: runRange)
        }
    }

    private func block(from value: NSAttributedString, range: NSRange) -> VIMarkdownBlock {
        let attributes = value.attributes(at: range.location, effectiveRange: nil)
        let existingID = (attributes[.viBlockID] as? String)
            .flatMap(UUID.init(uuidString:))
            .map { VIMarkdownNodeID(rawValue: $0) } ?? VIMarkdownNodeID()
        let rawKind = attributes[.viBlockKind] as? String
        let kind = VIBlockProjectionKind(rawValue: rawKind ?? "") ?? .paragraph

        if kind == .mathBlock, let latex = attributes[.viMathLatex] as? String {
            return VIMarkdownBlock(id: existingID, kind: .mathBlock(latex))
        }

        if let raw = attributes[.viRawSource] as? String, attributes[.viProtected] != nil {
            if kind == .rawHTML {
                return VIMarkdownBlock(id: existingID, kind: .rawHTML(raw))
            }
            if kind == .table {
                guard let decoded = VIMarkdownCodec.decode(raw).blocks.first else {
                    return VIMarkdownBlock(id: existingID, kind: .unsupported(source: raw))
                }
                return VIMarkdownBlock(id: existingID, kind: decoded.kind)
            }
            if kind == .unsupported {
                return VIMarkdownBlock(id: existingID, kind: .unsupported(source: raw))
            }
            if kind == .custom,
               let identifier = attributes[.viCustomFormatID] as? String,
               let payload = attributes[.viCustomFormatPayload] as? String {
                return VIMarkdownBlock(id: existingID, kind: .custom(
                    identifier: identifier,
                    payload: payload,
                    source: raw
                ))
            }
        }

        let inlines = inlineNodes(from: value, range: range)
        switch kind {
        case .heading:
            let level = attributes[.viHeadingLevel] as? Int ?? 1
            return VIMarkdownBlock(id: existingID, kind: .heading(level: level, content: inlines))
        case .blockQuote:
            return VIMarkdownBlock(id: existingID, kind: .blockQuote([
                VIMarkdownBlock(kind: .paragraph(inlines)),
            ]))
        case .codeBlock:
            return VIMarkdownBlock(
                id: existingID,
                kind: .codeBlock(
                    language: attributes[.viCodeLanguage] as? String,
                    code: value.attributedSubstring(from: range).string
                )
            )
        case .thematicBreak:
            return VIMarkdownBlock(id: existingID, kind: .thematicBreak)
        default:
            return VIMarkdownBlock(id: existingID, kind: .paragraph(inlines))
        }
    }

    private func inlineNodes(from value: NSAttributedString, range: NSRange) -> [VIMarkdownInline] {
        var result: [VIMarkdownInline] = []
        value.enumerateAttributes(in: range) { attributes, runRange, _ in
            if attributes[.viGeneratedPrefix] != nil { return }
            if attributes[.viContentKind] as? String == VIProjectedContentKind.image.rawValue {
                result.append(VIMarkdownInline(id: inlineNodeID(from: attributes), kind: .image(
                    source: attributes[.viImageSource] as? String,
                    title: attributes[.viImageTitle] as? String,
                    alt: attributes[.viImageAlt] as? String ?? ""
                )))
                return
            }
            if attributes[.viContentKind] as? String == VIProjectedContentKind.math.rawValue,
               (attributes[.viMathDisplay] as? Bool) != true,
               let latex = attributes[.viMathLatex] as? String {
                result.append(VIMarkdownInline(
                    id: inlineNodeID(from: attributes),
                    kind: .math(latex)
                ))
                return
            }
            if let breakKind = attributes[.viBreakKind] as? String {
                result.append(VIMarkdownInline(kind: breakKind == "hard" ? .hardBreak : .softBreak))
                return
            }
            if let raw = attributes[.viRawSource] as? String, attributes[.viProtected] != nil {
                result.append(VIMarkdownInline(
                    id: inlineNodeID(from: attributes),
                    kind: .rawHTML(raw)
                ))
                return
            }
            var node = VIMarkdownInline(kind: .text(value.attributedSubstring(from: runRange).string))
            if attributes[.viInlineCode] != nil {
                node = VIMarkdownInline(kind: .inlineCode(node.plainText))
            }
            if let destination = attributes[.viLinkDestination] as? String {
                node = VIMarkdownInline(kind: .link(
                    destination: destination,
                    title: attributes[.viLinkTitle] as? String,
                    content: [node]
                ))
            }
            if attributes[.viStrikethrough] != nil {
                node = VIMarkdownInline(kind: .strikethrough([node]))
            }
            if attributes[.viEmphasis] != nil {
                node = VIMarkdownInline(kind: .emphasis([node]))
            }
            if attributes[.viStrong] != nil {
                node = VIMarkdownInline(kind: .strong([node]))
            }
            result.append(node)
        }
        return result
    }

    private func inlineNodeID(
        from attributes: [NSAttributedString.Key: Any]
    ) -> VIMarkdownNodeID {
        (attributes[.viInlineNodeID] as? String)
            .flatMap(UUID.init(uuidString:))
            .map(VIMarkdownNodeID.init(rawValue:)) ?? VIMarkdownNodeID()
    }
}
