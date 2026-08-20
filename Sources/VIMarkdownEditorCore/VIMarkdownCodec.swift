import Foundation
import Markdown

public enum VIMarkdownCodec {
    private static let escapedDollarMarker = "\u{E000}"

    public static func decode(
        _ source: String,
        customMarkerToken: String? = nil
    ) -> VIMarkdownDocument {
        let mathMarkerToken = UUID().uuidString
        let parsed = Markdown.Document(parsing: protectingEscapedDollars(
            in: replacingMathBlocks(in: source, markerToken: mathMarkerToken)
        ))
        return VIMarkdownDocument(blocks: parsed.children.compactMap {
            convertBlock(
                $0,
                mathMarkerToken: mathMarkerToken,
                customMarkerToken: customMarkerToken
            )
        })
    }

    public static func encode(_ document: VIMarkdownDocument) -> String {
        document.blocks.map(encodeBlock).joined(separator: "\n\n")
    }

    public static func decodeSingleImage(_ source: String) -> VIMarkdownInline.Kind? {
        let markdown = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !markdown.isEmpty else { return nil }

        let parsed = Markdown.Document(parsing: markdown)
        guard parsed.childCount == 1,
              let paragraph = parsed.child(at: 0) as? Paragraph,
              paragraph.childCount == 1,
              let image = paragraph.child(at: 0) as? Image,
              image.range == sourceRangeCovering(markdown) else {
            return nil
        }
        return .image(source: image.source, title: image.title, alt: image.plainText)
    }

    private static func sourceRangeCovering(_ source: String) -> SourceRange {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        let end = SourceLocation(
            line: lines.count,
            column: (lines.last?.utf8.count ?? 0) + 1,
            source: nil
        )
        return SourceLocation(line: 1, column: 1, source: nil)..<end
    }

    private static func convertBlock(
        _ markup: Markup,
        mathMarkerToken: String,
        customMarkerToken: String?
    ) -> VIMarkdownBlock? {
        switch markup {
        case let paragraph as Paragraph:
            return VIMarkdownBlock(kind: .paragraph(convertInlines(paragraph.children)))
        case let heading as Heading:
            return VIMarkdownBlock(kind: .heading(
                level: heading.level,
                content: convertInlines(heading.children)
            ))
        case let quote as BlockQuote:
            return VIMarkdownBlock(kind: .blockQuote(quote.children.compactMap {
                convertBlock($0, mathMarkerToken: mathMarkerToken, customMarkerToken: customMarkerToken)
            }))
        case let list as UnorderedList:
            return VIMarkdownBlock(kind: .unorderedList(list.children.compactMap {
                convertListItem($0, mathMarkerToken: mathMarkerToken, customMarkerToken: customMarkerToken)
            }))
        case let list as OrderedList:
            return VIMarkdownBlock(kind: .orderedList(
                start: Int(list.startIndex),
                items: list.children.compactMap {
                    convertListItem($0, mathMarkerToken: mathMarkerToken, customMarkerToken: customMarkerToken)
                }
            ))
        case let code as CodeBlock:
            return VIMarkdownBlock(kind: .codeBlock(language: code.language, code: code.code))
        case is ThematicBreak:
            return VIMarkdownBlock(kind: .thematicBreak)
        case let html as HTMLBlock:
            if let latex = decodeMathBlockMarker(html.rawHTML, markerToken: mathMarkerToken) {
                return VIMarkdownBlock(kind: .mathBlock(latex))
            }
            if let customMarkerToken,
               let custom = decodeCustomBlockMarker(html.rawHTML, markerToken: customMarkerToken) {
                return VIMarkdownBlock(kind: .custom(
                    identifier: custom.identifier,
                    payload: custom.payload,
                    source: custom.source
                ))
            }
            return VIMarkdownBlock(kind: .rawHTML(html.rawHTML))
        case let table as Table:
            return VIMarkdownBlock(kind: .table(convertTable(table)))
        default:
            let source = markup.format()
            guard !source.isEmpty else { return nil }
            return VIMarkdownBlock(kind: .unsupported(source: source))
        }
    }

    private static func convertListItem(
        _ markup: Markup,
        mathMarkerToken: String,
        customMarkerToken: String?
    ) -> VIMarkdownListItem? {
        guard let item = markup as? ListItem else { return nil }
        let checkbox: Bool?
        switch item.checkbox {
        case .checked?: checkbox = true
        case .unchecked?: checkbox = false
        case nil: checkbox = nil
        }
        return VIMarkdownListItem(
            checkbox: checkbox,
            blocks: item.children.compactMap {
                convertBlock($0, mathMarkerToken: mathMarkerToken, customMarkerToken: customMarkerToken)
            }
        )
    }

    private static func convertTable(_ table: Table) -> VIMarkdownTable {
        let header = VIMarkdownTableRow(
            isHeader: true,
            cells: table.head.children.compactMap(convertTableCell)
        )
        let body = table.body.rows.map { row in
            VIMarkdownTableRow(
                cells: row.children.compactMap(convertTableCell)
            )
        }
        let alignments = table.columnAlignments.map { alignment -> VIMarkdownTableAlignment? in
            switch alignment {
            case .left?: return .left
            case .center?: return .center
            case .right?: return .right
            case nil: return nil
            }
        }
        return VIMarkdownTable(alignments: alignments, rows: [header] + body)
    }

    private static func convertTableCell(_ markup: Markup) -> VIMarkdownTableCell? {
        guard let cell = markup as? Table.Cell else { return nil }
        return VIMarkdownTableCell(content: convertInlines(cell.children))
    }

    private static func convertInlines(_ children: MarkupChildren) -> [VIMarkdownInline] {
        children.flatMap(convertInline)
    }

    private static func convertInline(_ markup: Markup) -> [VIMarkdownInline] {
        switch markup {
        case let text as Markdown.Text:
            return splitInlineMath(in: text.string)
        case let strong as Strong:
            return [VIMarkdownInline(kind: .strong(convertInlines(strong.children)))]
        case let emphasis as Emphasis:
            return [VIMarkdownInline(kind: .emphasis(convertInlines(emphasis.children)))]
        case let strikethrough as Strikethrough:
            return [VIMarkdownInline(kind: .strikethrough(convertInlines(strikethrough.children)))]
        case let code as InlineCode:
            return [VIMarkdownInline(kind: .inlineCode(code.code))]
        case let link as Link:
            return [VIMarkdownInline(kind: .link(
                destination: link.destination,
                title: link.title,
                content: convertInlines(link.children)
            ))]
        case let image as Image:
            return [VIMarkdownInline(kind: .image(
                source: image.source,
                title: image.title,
                alt: image.plainText
            ))]
        case is SoftBreak:
            return [VIMarkdownInline(kind: .softBreak)]
        case is LineBreak:
            return [VIMarkdownInline(kind: .hardBreak)]
        case let html as InlineHTML:
            return [VIMarkdownInline(kind: .rawHTML(html.rawHTML))]
        default:
            let text = (markup as? InlineMarkup)?.plainText ?? ""
            return text.isEmpty ? [] : [VIMarkdownInline(kind: .text(text))]
        }
    }

    private static func encodeBlock(_ block: VIMarkdownBlock) -> String {
        switch block.kind {
        case let .paragraph(content):
            return encodeInlines(content)
        case let .heading(level, content):
            return String(repeating: "#", count: min(max(level, 1), 6)) + " " + encodeInlines(content)
        case let .blockQuote(blocks):
            return blocks.map(encodeBlock).joined(separator: "\n\n")
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { "> " + $0 }
                .joined(separator: "\n")
        case let .unorderedList(items):
            return encodeList(items: items, start: nil)
        case let .orderedList(start, items):
            return encodeList(items: items, start: start)
        case let .codeBlock(language, code):
            let fence = codeFence(for: code)
            return "\(fence)\(language ?? "")\n\(code)\n\(fence)"
        case .thematicBreak:
            return "---"
        case let .table(table):
            return encodeTable(table)
        case let .mathBlock(latex):
            return "$$\n\(latex)\n$$"
        case let .rawHTML(html):
            return html
        case let .custom(_, _, source):
            return source
        case let .unsupported(source):
            return source
        }
    }

    private static func encodeList(items: [VIMarkdownListItem], start: Int?) -> String {
        items.enumerated().map { offset, item in
            let marker: String
            if let start {
                let checkbox = item.checkbox.map { "[\($0 ? "x" : " ")] " } ?? ""
                marker = "\(start + offset). \(checkbox)"
            } else if let checkbox = item.checkbox {
                marker = "- [\(checkbox ? "x" : " ")] "
            } else {
                marker = "- "
            }
            let body = item.blocks.map(encodeBlock).joined(separator: "\n\n")
            let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
            guard let first = lines.first else { return marker }
            let continuation = lines.dropFirst().map { "  " + $0 }.joined(separator: "\n")
            return continuation.isEmpty ? marker + first : marker + first + "\n" + continuation
        }.joined(separator: "\n")
    }

    private static func encodeTable(_ table: VIMarkdownTable) -> String {
        guard let header = table.rows.first else { return "" }
        let columnCount = max(header.cells.count, table.alignments.count)
        let headerLine = tableLine(cells: header.cells, columnCount: columnCount)
        let delimiterCells = (0..<columnCount).map { index -> String in
            switch index < table.alignments.count ? table.alignments[index] : nil {
            case .left?: return ":---"
            case .center?: return ":---:"
            case .right?: return "---:"
            case nil: return "---"
            }
        }
        let delimiter = "| " + delimiterCells.joined(separator: " | ") + " |"
        let body = table.rows.dropFirst().map { tableLine(cells: $0.cells, columnCount: columnCount) }
        return ([headerLine, delimiter] + body).joined(separator: "\n")
    }

    private static func tableLine(cells: [VIMarkdownTableCell], columnCount: Int) -> String {
        let values = (0..<columnCount).map { index -> String in
            guard index < cells.count else { return "" }
            return encodeInlines(cells[index].content)
                .replacingOccurrences(of: "|", with: "\\|")
                .replacingOccurrences(of: "\n", with: "<br>")
        }
        return "| " + values.joined(separator: " | ") + " |"
    }

    private static func encodeInlines(_ inlines: [VIMarkdownInline]) -> String {
        inlines.map(encodeInline).joined()
    }

    private static func encodeInline(_ inline: VIMarkdownInline) -> String {
        switch inline.kind {
        case let .text(value):
            return escapeText(value)
        case let .strong(children):
            return "**\(encodeInlines(children))**"
        case let .emphasis(children):
            return "*\(encodeInlines(children))*"
        case let .strikethrough(children):
            return "~~\(encodeInlines(children))~~"
        case let .inlineCode(code):
            let fence = inlineCodeFence(for: code)
            return "\(fence)\(code)\(fence)"
        case let .link(destination, title, content):
            let label = encodeInlines(content)
            let suffix = title.map { " \"\(escapeTitle($0))\"" } ?? ""
            return "[\(label)](\(escapeDestination(destination ?? ""))\(suffix))"
        case let .image(source, title, alt):
            let suffix = title.map { " \"\(escapeTitle($0))\"" } ?? ""
            return "![\(escapeLabel(alt))](\(escapeDestination(source ?? ""))\(suffix))"
        case let .math(latex):
            return "$\(latex)$"
        case .softBreak:
            return "\n"
        case .hardBreak:
            return "  \n"
        case let .rawHTML(html):
            return html
        }
    }

    private static func splitInlineMath(in source: String) -> [VIMarkdownInline] {
        guard source.contains("$") else {
            return [VIMarkdownInline(kind: .text(restoringEscapedDollars(in: source)))]
        }
        let characters = Array(source)
        var result: [VIMarkdownInline] = []
        var plain = ""
        var index = 0

        func flushPlain() {
            guard !plain.isEmpty else { return }
            result.append(VIMarkdownInline(kind: .text(restoringEscapedDollars(in: plain))))
            plain.removeAll(keepingCapacity: true)
        }

        while index < characters.count {
            guard characters[index] == "$",
                  (index == 0 || characters[index - 1] != "\\"),
                  index + 1 < characters.count,
                  characters[index + 1] != "$",
                  !characters[index + 1].isWhitespace else {
                plain.append(characters[index])
                index += 1
                continue
            }

            var closing = index + 1
            while closing < characters.count {
                if characters[closing] == "$",
                   characters[closing - 1] != "\\",
                   !characters[closing - 1].isWhitespace {
                    break
                }
                closing += 1
            }
            guard closing < characters.count else {
                plain.append(characters[index])
                index += 1
                continue
            }

            flushPlain()
            let latex = String(characters[(index + 1)..<closing])
            result.append(VIMarkdownInline(kind: .math(latex)))
            index = closing + 1
        }
        flushPlain()
        return result
    }

    private static func protectingEscapedDollars(in source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        var fencedCode: CodeFence?
        return lines.map { line in
            if updateCodeFence(for: line, current: &fencedCode) {
                return line
            }
            guard fencedCode == nil, !isIndentedCodeLine(line) else { return line }

            let characters = Array(line)
            var output = ""
            var index = 0
            var inlineFenceLength: Int?
            while index < characters.count {
                if characters[index] == "`" {
                    var end = index
                    while end < characters.count, characters[end] == "`" { end += 1 }
                    let length = end - index
                    if inlineFenceLength == nil {
                        inlineFenceLength = length
                    } else if inlineFenceLength == length {
                        inlineFenceLength = nil
                    }
                    output.append(contentsOf: characters[index..<end])
                    index = end
                    continue
                }
                if inlineFenceLength == nil,
                   characters[index] == "\\",
                   index + 1 < characters.count,
                   characters[index + 1] == "$" {
                    output.append(escapedDollarMarker)
                    index += 2
                    continue
                }
                output.append(characters[index])
                index += 1
            }
            return output
        }.joined(separator: "\n")
    }

    private static func restoringEscapedDollars(in source: String) -> String {
        source.replacingOccurrences(of: escapedDollarMarker, with: "$")
    }

    private static func replacingMathBlocks(in source: String, markerToken: String) -> String {
        let lines = source.components(separatedBy: "\n")
        var output: [String] = []
        var index = 0
        var codeFence: CodeFence?

        while index < lines.count {
            let line = lines[index]
            if updateCodeFence(for: line, current: &codeFence) {
                output.append(line)
                index += 1
                continue
            }
            guard codeFence == nil, isMathBlockDelimiter(line) else {
                output.append(line)
                index += 1
                continue
            }

            var closing = index + 1
            while closing < lines.count,
                  !isMathBlockDelimiter(lines[closing]) {
                closing += 1
            }
            guard closing < lines.count, closing > index + 1 else {
                output.append(line)
                index += 1
                continue
            }
            let latex = lines[(index + 1)..<closing].joined(separator: "\n")
            let encoded = Data(latex.utf8).base64EncodedString()
            output.append("<!-- vimath-block:\(markerToken):\(encoded) -->")
            index = closing + 1
        }
        return output.joined(separator: "\n")
    }

    private static func decodeMathBlockMarker(_ source: String, markerToken: String) -> String? {
        let prefix = "<!-- vimath-block:\(markerToken):"
        let suffix = " -->"
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(prefix), trimmed.hasSuffix(suffix) else { return nil }
        let encoded = String(trimmed.dropFirst(prefix.count).dropLast(suffix.count))
        guard let data = Data(base64Encoded: encoded) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeCustomBlockMarker(
        _ source: String,
        markerToken: String
    ) -> (identifier: String, payload: String, source: String)? {
        let prefix = "<!-- vimarkdown-custom:\(markerToken):"
        let suffix = " -->"
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(prefix), trimmed.hasSuffix(suffix) else { return nil }
        let body = trimmed.dropFirst(prefix.count).dropLast(suffix.count)
        let components = body.split(separator: ":", omittingEmptySubsequences: false)
        guard components.count == 3,
              let identifierData = Data(base64Encoded: String(components[0])),
              let payloadData = Data(base64Encoded: String(components[1])),
              let sourceData = Data(base64Encoded: String(components[2])),
              let identifier = String(data: identifierData, encoding: .utf8),
              let payload = String(data: payloadData, encoding: .utf8),
              let originalSource = String(data: sourceData, encoding: .utf8) else { return nil }
        return (identifier, payload, originalSource)
    }

    private struct CodeFence {
        var character: Character
        var length: Int
    }

    @discardableResult
    private static func updateCodeFence(
        for line: String,
        current: inout CodeFence?
    ) -> Bool {
        let leadingSpaces = line.prefix(while: { $0 == " " }).count
        guard leadingSpaces <= 3 else { return false }
        let candidate = line.dropFirst(leadingSpaces)
        guard let first = candidate.first, first == "`" || first == "~" else { return false }
        let runLength = candidate.prefix(while: { $0 == first }).count

        if let active = current {
            guard first == active.character, runLength >= active.length else { return false }
            let remainder = candidate.dropFirst(runLength)
            guard remainder.allSatisfy(\.isWhitespace) else { return false }
            current = nil
            return true
        }

        guard runLength >= 3 else { return false }
        if first == "`", candidate.dropFirst(runLength).contains("`") { return false }
        current = CodeFence(character: first, length: runLength)
        return true
    }

    private static func isIndentedCodeLine(_ line: String) -> Bool {
        line.hasPrefix("    ") || line.hasPrefix("\t")
    }

    private static func isMathBlockDelimiter(_ line: String) -> Bool {
        !isIndentedCodeLine(line)
            && line.trimmingCharacters(in: .whitespaces) == "$$"
    }

    private static func escapeText(_ value: String) -> String {
        var result = value.replacingOccurrences(of: "\\", with: "\\\\")
        for marker in ["*", "_", "`", "[", "]", "$"] {
            result = result.replacingOccurrences(of: marker, with: "\\" + marker)
        }
        return result
            .components(separatedBy: "\n")
            .map(escapeBlockOpening)
            .joined(separator: "\n")
    }

    private static func escapeBlockOpening(_ line: String) -> String {
        let leadingSpaces = line.prefix(while: { $0 == " " })
        guard leadingSpaces.count <= 3 else { return line }
        let remainder = line.dropFirst(leadingSpaces.count)
        guard !remainder.isEmpty else { return line }

        if remainder.hasPrefix("---") {
            return String(leadingSpaces) + "\\-\\-\\-" + remainder.dropFirst(3)
        }
        if remainder.hasPrefix("===") {
            return String(leadingSpaces) + "\\=\\=\\=" + remainder.dropFirst(3)
        }

        let shouldEscapeFirstCharacter = remainder.hasPrefix("# ")
            || remainder.hasPrefix("> ")
            || remainder.hasPrefix("- ")
            || remainder.hasPrefix("+ ")
            || remainder.hasPrefix("<")
        if shouldEscapeFirstCharacter {
            return String(leadingSpaces) + "\\" + remainder
        }

        var digitCount = 0
        for character in remainder {
            guard character.isNumber, digitCount < 9 else { break }
            digitCount += 1
        }
        guard digitCount > 0 else { return line }
        let markerIndex = remainder.index(remainder.startIndex, offsetBy: digitCount)
        guard markerIndex < remainder.endIndex,
              remainder[markerIndex] == "." || remainder[markerIndex] == ")" else { return line }
        let afterMarker = remainder.index(after: markerIndex)
        guard afterMarker < remainder.endIndex, remainder[afterMarker] == " " else { return line }

        return String(leadingSpaces)
            + remainder[..<markerIndex]
            + "\\"
            + remainder[markerIndex...]
    }

    private static func escapeLabel(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
    }

    private static func escapeDestination(_ value: String) -> String {
        value.replacingOccurrences(of: " ", with: "%20")
            .replacingOccurrences(of: ")", with: "\\)")
    }

    private static func escapeTitle(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func inlineCodeFence(for code: String) -> String {
        var longest = 0
        var current = 0
        for character in code {
            if character == "`" {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        return String(repeating: "`", count: max(1, longest + 1))
    }

    private static func codeFence(for code: String) -> String {
        var longest = 0
        var current = 0
        for character in code {
            if character == "`" {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }
}
