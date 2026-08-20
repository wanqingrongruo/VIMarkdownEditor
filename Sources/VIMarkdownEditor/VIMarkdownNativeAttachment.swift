import Foundation
import SwiftMath
import UniformTypeIdentifiers
import VIMarkdownEditorCore

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum VIMarkdownNativeAttachmentKind: String, Codable {
    case table
    case image
    case math

    var fileType: String {
        UTType(
            tag: "vimarkdown-\(rawValue)",
            tagClass: .filenameExtension,
            conformingTo: .data
        )?.identifier ?? "public.data"
    }
}

struct VIMarkdownNativeAttachmentDescriptor: Codable {
    var kind: VIMarkdownNativeAttachmentKind
    var width: Double
    var height: Double
    var rows: [[String]] = []
    var alignments: [String?] = []
    var source: String?
    var alt: String?
    var failureText: String?
    var latex: String?
    var displayMath = false
    var fontSize: Double = 17
    var textColor: [Double] = [0, 0, 0, 1]
    var secondaryTextColor: [Double] = [0.4, 0.4, 0.4, 1]
    var backgroundColor: [Double] = [0.94, 0.94, 0.94, 1]
    var headerBackgroundColor: [Double] = [0.9, 0.9, 0.9, 1]
    var borderColor: [Double] = [0.4, 0.4, 0.4, 1]
    var accentColor: [Double] = [0.1, 0.4, 0.9, 1]
}

final class VIMarkdownRenderedTextAttachment: NSTextAttachment {
    private var cachedRenderedImage: VIPlatformImage?

    override func image(
        for imageBounds: CGRect,
        attributes: [NSAttributedString.Key: Any],
        location: any NSTextLocation,
        textContainer: NSTextContainer?
    ) -> VIPlatformImage? {
        if let cachedRenderedImage { return cachedRenderedImage }
        guard let descriptor = VIMarkdownNativeAttachmentFactory.decode(self) else {
            return super.image(
                for: imageBounds,
                attributes: attributes,
                location: location,
                textContainer: textContainer
            )
        }
        let image = VIMarkdownNativeAttachmentRenderer.image(for: descriptor)
        cachedRenderedImage = image
        return image
    }
}

enum VIMarkdownNativeAttachmentFactory {
    static func table(
        _ table: VIMarkdownTable,
        width: CGFloat,
        theme: VIMarkdownTheme,
        fontScale: Double,
        dark: Bool
    ) -> VIMarkdownNativeAttachmentDescriptor {
        let rowHeight = max(40 * fontScale, 34)
        return descriptor(
            kind: .table,
            width: width,
            height: rowHeight * Double(max(table.rows.count, 1)),
            theme: theme,
            dark: dark,
            fontSize: theme.typography.body * fontScale,
            rows: table.rows.map { $0.cells.map(\.plainText) },
            alignments: table.alignments.map { $0?.rawValue }
        )
    }

    static func image(
        source: String?,
        alt: String,
        width: CGFloat,
        theme: VIMarkdownTheme,
        dark: Bool,
        localization: VIMarkdownLocalization = .system
    ) -> VIMarkdownNativeAttachmentDescriptor {
        let size: CGSize
        if let natural = VIMarkdownNativeAttachmentRenderer.naturalImageSize(for: source),
           natural.width > 0,
           natural.height > 0 {
            let scale = min(width / natural.width, 320 / natural.height)
            size = CGSize(width: natural.width * scale, height: natural.height * scale)
        } else {
            size = CGSize(width: width, height: min(max(width * 0.56, 150), 260))
        }
        return descriptor(
            kind: .image,
            width: size.width,
            height: size.height,
            theme: theme,
            dark: dark,
            source: source,
            alt: alt,
            failureText: localization.text(.imageLoadFailed)
        )
    }

    static func math(
        latex: String,
        display: Bool,
        maximumWidth: CGFloat,
        theme: VIMarkdownTheme,
        fontScale: Double,
        dark: Bool
    ) -> VIMarkdownNativeAttachmentDescriptor {
        let palette = VIMarkdownNativeStyle.palette(theme: theme, dark: dark)
        let fontSize = (display ? theme.typography.body * 1.35 : theme.typography.body) * fontScale
        var renderer = MathImage(
            latex: latex,
            fontSize: fontSize,
            textColor: VIMarkdownNativeStyle.color(palette.text),
            labelMode: display ? .display : .text,
            textAlignment: display ? .center : .left
        )
        let image = renderer.asImage().1
        let naturalSize = image?.size ?? CGSize(width: fontSize * 3, height: fontSize * 1.5)
        let horizontalPadding = display ? 24.0 : 2.0
        let verticalPadding = display ? 20.0 : 2.0
        let availableWidth = max(maximumWidth - horizontalPadding, 1)
        let ratio = min(availableWidth / max(naturalSize.width, 1), 1)
        return descriptor(
            kind: .math,
            width: min(naturalSize.width * ratio + horizontalPadding, maximumWidth),
            height: naturalSize.height * ratio + verticalPadding,
            theme: theme,
            dark: dark,
            fontSize: fontSize * ratio,
            latex: latex,
            displayMath: display
        )
    }

    static func attributedString(
        descriptor: VIMarkdownNativeAttachmentDescriptor,
        attributes: [NSAttributedString.Key: Any]
    ) -> NSAttributedString {
        let data = try? JSONEncoder().encode(descriptor)
        let attachment = VIMarkdownRenderedTextAttachment(data: data, ofType: descriptor.kind.fileType)
        attachment.fileType = descriptor.kind.fileType
        attachment.allowsTextAttachmentView = true
        attachment.bounds = CGRect(
            x: 0,
            y: descriptor.kind == .math && !descriptor.displayMath ? -3 : 0,
            width: descriptor.width,
            height: descriptor.height
        )
        let value = NSMutableAttributedString(attachment: attachment)
        value.addAttributes(attributes, range: NSRange(location: 0, length: value.length))
        return value
    }

    static func decode(_ attachment: NSTextAttachment?) -> VIMarkdownNativeAttachmentDescriptor? {
        guard let data = attachment?.contents else { return nil }
        return try? JSONDecoder().decode(VIMarkdownNativeAttachmentDescriptor.self, from: data)
    }

    private static func descriptor(
        kind: VIMarkdownNativeAttachmentKind,
        width: CGFloat,
        height: CGFloat,
        theme: VIMarkdownTheme,
        dark: Bool,
        fontSize: Double? = nil,
        rows: [[String]] = [],
        alignments: [String?] = [],
        source: String? = nil,
        alt: String? = nil,
        failureText: String? = nil,
        latex: String? = nil,
        displayMath: Bool = false
    ) -> VIMarkdownNativeAttachmentDescriptor {
        let palette = VIMarkdownNativeStyle.palette(theme: theme, dark: dark)
        return VIMarkdownNativeAttachmentDescriptor(
            kind: kind,
            width: width,
            height: height,
            rows: rows,
            alignments: alignments,
            source: source,
            alt: alt,
            failureText: failureText,
            latex: latex,
            displayMath: displayMath,
            fontSize: fontSize ?? theme.typography.body,
            textColor: components(palette.text),
            secondaryTextColor: components(palette.secondaryText),
            backgroundColor: components(kind == .table ? palette.tableBackground : palette.imagePlaceholderBackground),
            headerBackgroundColor: components(palette.tableHeaderBackground),
            borderColor: components(palette.tableBorder),
            accentColor: components(palette.accent)
        )
    }

    private static func components(_ color: VIMarkdownColor) -> [Double] {
        [color.red, color.green, color.blue, color.alpha]
    }
}

enum VIMarkdownNativeAttachmentRenderer {
    static func image(for descriptor: VIMarkdownNativeAttachmentDescriptor) -> VIPlatformImage? {
        switch descriptor.kind {
        case .table:
            return tableImage(descriptor)
        case .image:
            return contentImage(source: descriptor.source) ?? placeholderImage(descriptor)
        case .math:
            guard let latex = descriptor.latex,
                  VIMarkdownLatexSafety.isRenderable(latex) else {
                return nil
            }
            var renderer = MathImage(
                latex: latex,
                fontSize: descriptor.fontSize,
                textColor: descriptor.color(descriptor.textColor),
                labelMode: descriptor.displayMath ? .display : .text,
                textAlignment: descriptor.displayMath ? .center : .left
            )
            return renderer.asImage().1
        }
    }

    static func naturalImageSize(for source: String?) -> CGSize? {
        contentImage(source: source)?.size
    }

#if os(iOS)
    private static func tableImage(_ descriptor: VIMarkdownNativeAttachmentDescriptor) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: descriptor.size)
        return renderer.image { context in
            drawTable(descriptor, context: context.cgContext)
        }
    }

    private static func contentImage(source: String?) -> UIImage? {
        guard let source, !source.isEmpty else { return nil }
        if source.hasPrefix("asset:") {
            return UIImage(named: String(source.dropFirst("asset:".count)))
        }
        if source.hasPrefix("data:image"),
           let comma = source.firstIndex(of: ","),
           let data = Data(base64Encoded: String(source[source.index(after: comma)...])) {
            return UIImage(data: data)
        }
        if let url = URL(string: source), url.isFileURL {
            return UIImage(contentsOfFile: url.path)
        }
        return nil
    }

    private static func placeholderImage(_ descriptor: VIMarkdownNativeAttachmentDescriptor) -> UIImage {
        UIGraphicsImageRenderer(size: descriptor.size).image { context in
            descriptor.color(descriptor.backgroundColor).setFill()
            context.fill(CGRect(origin: .zero, size: descriptor.size))
            drawPlaceholderText(descriptor)
        }
    }

    private static func drawTable(_ descriptor: VIMarkdownNativeAttachmentDescriptor, context: CGContext) {
        guard !descriptor.rows.isEmpty else { return }
        let rowCount = descriptor.rows.count
        let columnCount = max(descriptor.rows.map(\.count).max() ?? 0, 1)
        let rowHeight = descriptor.size.height / CGFloat(rowCount)
        let columnWidth = descriptor.size.width / CGFloat(columnCount)
        context.setFillColor(descriptor.color(descriptor.backgroundColor).cgColor)
        context.fill(CGRect(origin: .zero, size: descriptor.size))
        context.setFillColor(descriptor.color(descriptor.headerBackgroundColor).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: descriptor.size.width, height: rowHeight))
        context.setStrokeColor(descriptor.color(descriptor.borderColor).cgColor)
        context.setLineWidth(1 / UIScreen.main.scale)
        for row in 0...rowCount {
            let y = CGFloat(row) * rowHeight
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: descriptor.size.width, y: y))
        }
        for column in 0...columnCount {
            let x = CGFloat(column) * columnWidth
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: descriptor.size.height))
        }
        context.strokePath()
        drawCells(descriptor, rowHeight: rowHeight, columnWidth: columnWidth)
    }

    private static func drawCells(
        _ descriptor: VIMarkdownNativeAttachmentDescriptor,
        rowHeight: CGFloat,
        columnWidth: CGFloat
    ) {
        for row in descriptor.rows.indices {
            for column in descriptor.rows[row].indices {
                let paragraph = NSMutableParagraphStyle()
                let alignment = column < descriptor.alignments.count ? descriptor.alignments[column] : nil
                paragraph.alignment = alignment == "center" ? .center : alignment == "right" ? .right : .left
                let font = row == 0
                    ? UIFont.systemFont(ofSize: descriptor.fontSize, weight: .semibold)
                    : UIFont.systemFont(ofSize: descriptor.fontSize)
                (descriptor.rows[row][column] as NSString).draw(
                    in: CGRect(
                        x: CGFloat(column) * columnWidth + 8,
                        y: CGFloat(row) * rowHeight + 9,
                        width: max(columnWidth - 16, 1),
                        height: max(rowHeight - 18, 1)
                    ),
                    withAttributes: [
                        .font: font,
                        .foregroundColor: descriptor.color(descriptor.textColor),
                        .paragraphStyle: paragraph,
                    ]
                )
            }
        }
    }

    private static func drawPlaceholderText(_ descriptor: VIMarkdownNativeAttachmentDescriptor) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        ((descriptor.alt?.isEmpty == false ? descriptor.alt! : descriptor.failureText ?? "Image Failed to Load") as NSString).draw(
            in: CGRect(origin: .zero, size: descriptor.size).insetBy(dx: 16, dy: 16),
            withAttributes: [
                .font: UIFont.systemFont(ofSize: descriptor.fontSize),
                .foregroundColor: descriptor.color(descriptor.secondaryTextColor),
                .paragraphStyle: paragraph,
            ]
        )
    }
#elseif os(macOS)
    private static func tableImage(_ descriptor: VIMarkdownNativeAttachmentDescriptor) -> NSImage {
        let image = NSImage(size: descriptor.size)
        image.lockFocus()
        defer { image.unlockFocus() }
        descriptor.color(descriptor.backgroundColor).setFill()
        NSBezierPath(rect: CGRect(origin: .zero, size: descriptor.size)).fill()
        guard !descriptor.rows.isEmpty else { return image }
        let rowCount = descriptor.rows.count
        let columnCount = max(descriptor.rows.map(\.count).max() ?? 0, 1)
        let rowHeight = descriptor.size.height / CGFloat(rowCount)
        let columnWidth = descriptor.size.width / CGFloat(columnCount)
        descriptor.color(descriptor.headerBackgroundColor).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: descriptor.size.height - rowHeight, width: descriptor.size.width, height: rowHeight)).fill()
        let grid = NSBezierPath()
        grid.lineWidth = 1
        descriptor.color(descriptor.borderColor).setStroke()
        for row in 0...rowCount {
            let y = CGFloat(row) * rowHeight
            grid.move(to: CGPoint(x: 0, y: y))
            grid.line(to: CGPoint(x: descriptor.size.width, y: y))
        }
        for column in 0...columnCount {
            let x = CGFloat(column) * columnWidth
            grid.move(to: CGPoint(x: x, y: 0))
            grid.line(to: CGPoint(x: x, y: descriptor.size.height))
        }
        grid.stroke()
        for row in descriptor.rows.indices {
            for column in descriptor.rows[row].indices {
                let paragraph = NSMutableParagraphStyle()
                let alignment = column < descriptor.alignments.count ? descriptor.alignments[column] : nil
                paragraph.alignment = alignment == "center" ? .center : alignment == "right" ? .right : .left
                let font = row == 0
                    ? NSFont.systemFont(ofSize: descriptor.fontSize, weight: .semibold)
                    : NSFont.systemFont(ofSize: descriptor.fontSize)
                let visualRow = rowCount - row - 1
                (descriptor.rows[row][column] as NSString).draw(
                    in: CGRect(
                        x: CGFloat(column) * columnWidth + 8,
                        y: CGFloat(visualRow) * rowHeight + 9,
                        width: max(columnWidth - 16, 1),
                        height: max(rowHeight - 18, 1)
                    ),
                    withAttributes: [
                        .font: font,
                        .foregroundColor: descriptor.color(descriptor.textColor),
                        .paragraphStyle: paragraph,
                    ]
                )
            }
        }
        return image
    }

    private static func contentImage(source: String?) -> NSImage? {
        guard let source, !source.isEmpty else { return nil }
        if source.hasPrefix("asset:") {
            return NSImage(named: NSImage.Name(String(source.dropFirst("asset:".count))))
        }
        if source.hasPrefix("data:image"),
           let comma = source.firstIndex(of: ","),
           let data = Data(base64Encoded: String(source[source.index(after: comma)...])) {
            return NSImage(data: data)
        }
        if let url = URL(string: source), url.isFileURL {
            return NSImage(contentsOf: url)
        }
        return nil
    }

    private static func placeholderImage(_ descriptor: VIMarkdownNativeAttachmentDescriptor) -> NSImage {
        let image = NSImage(size: descriptor.size)
        image.lockFocus()
        defer { image.unlockFocus() }
        descriptor.color(descriptor.backgroundColor).setFill()
        NSBezierPath(rect: CGRect(origin: .zero, size: descriptor.size)).fill()
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        ((descriptor.alt?.isEmpty == false ? descriptor.alt! : descriptor.failureText ?? "Image Failed to Load") as NSString).draw(
            in: CGRect(origin: .zero, size: descriptor.size).insetBy(dx: 16, dy: 16),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: descriptor.fontSize),
                .foregroundColor: descriptor.color(descriptor.secondaryTextColor),
                .paragraphStyle: paragraph,
            ]
        )
        return image
    }
#endif
}

enum VIMarkdownLatexSafety {
    private static let commandArities: [String: Int] = [
        "frac": 2,
        "sqrt": 1,
        "text": 1,
        "mathrm": 1,
        "mathbf": 1,
        "mathit": 1,
        "operatorname": 1,
        "overline": 1,
        "underline": 1,
        "vec": 1,
        "hat": 1,
        "bar": 1,
    ]

    private static let terminalCommands: Set<String> = [
        "alpha", "beta", "gamma", "delta", "epsilon", "theta", "lambda", "mu", "pi", "rho", "sigma", "tau", "phi", "psi", "omega",
        "Gamma", "Delta", "Theta", "Lambda", "Pi", "Sigma", "Phi", "Psi", "Omega",
        "pm", "mp", "times", "div", "cdot", "leq", "geq", "neq", "approx", "infty", "sum", "prod", "int",
    ]

    static func isRenderable(_ source: String) -> Bool {
        let characters = Array(source)
        guard characters.contains(where: { !$0.isWhitespace }) else { return false }

        var braceDepth = 0
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "\\", index + 1 < characters.count,
               characters[index + 1] == "\\" {
                return false
            }
            if character == "\\", index + 1 < characters.count,
               characters[index + 1] == "{" || characters[index + 1] == "}" {
                index += 2
                continue
            }
            if character == "{" {
                braceDepth += 1
            } else if character == "}" {
                braceDepth -= 1
                if braceDepth < 0 { return false }
            }
            index += 1
        }
        guard braceDepth == 0, characters.last != "\\", characters.last != "^", characters.last != "_" else {
            return false
        }

        index = 0
        while index < characters.count {
            guard characters[index] == "\\" else {
                index += 1
                continue
            }
            let commandStart = index + 1
            var commandEnd = commandStart
            while commandEnd < characters.count, characters[commandEnd].isLetter {
                commandEnd += 1
            }
            guard commandEnd > commandStart else {
                index += 2
                continue
            }
            let command = String(characters[commandStart..<commandEnd])
            if commandEnd == characters.count,
               commandArities[command] == nil,
               !terminalCommands.contains(command) {
                return false
            }
            if let arity = commandArities[command],
               !hasRequiredGroups(arity, after: commandEnd, in: characters) {
                return false
            }
            index = commandEnd
        }
        return true
    }

    private static func hasRequiredGroups(
        _ count: Int,
        after commandEnd: Int,
        in characters: [Character]
    ) -> Bool {
        var index = commandEnd
        for _ in 0..<count {
            while index < characters.count, characters[index].isWhitespace { index += 1 }
            guard index < characters.count, characters[index] == "{" else { return false }
            var depth = 0
            repeat {
                if characters[index] == "{" { depth += 1 }
                if characters[index] == "}" { depth -= 1 }
                index += 1
            } while index < characters.count && depth > 0
            guard depth == 0 else { return false }
        }
        return true
    }
}

extension VIMarkdownNativeAttachmentDescriptor {
    var size: CGSize { CGSize(width: width, height: height) }

    func color(_ components: [Double]) -> VIPlatformColor {
        let values = components + [0, 0, 0, 1]
        return VIPlatformColor(
            red: values[0],
            green: values[1],
            blue: values[2],
            alpha: values[3]
        )
    }
}
