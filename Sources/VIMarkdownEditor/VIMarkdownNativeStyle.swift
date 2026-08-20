import Foundation

#if os(iOS)
import UIKit
typealias VIPlatformColor = UIColor
typealias VIPlatformFont = UIFont
typealias VIPlatformImage = UIImage
#elseif os(macOS)
import AppKit
typealias VIPlatformColor = NSColor
typealias VIPlatformFont = NSFont
typealias VIPlatformImage = NSImage
#endif

enum VIMarkdownNativeStyle {
    static func palette(theme: VIMarkdownTheme, dark: Bool) -> VIMarkdownTheme.Palette {
        dark ? theme.dark : theme.light
    }

    static func color(_ value: VIMarkdownColor) -> VIPlatformColor {
        VIPlatformColor(
            red: value.red,
            green: value.green,
            blue: value.blue,
            alpha: value.alpha
        )
    }

    static func bodyFont(theme: VIMarkdownTheme, scale: Double) -> VIPlatformFont {
        VIPlatformFont.systemFont(ofSize: theme.typography.body * scale)
    }

    static func headingFont(level: Int, theme: VIMarkdownTheme, scale: Double) -> VIPlatformFont {
        let sizes = theme.typography.headings
        let index = min(max(level, 1), max(sizes.count, 1)) - 1
        let size = (sizes.indices.contains(index) ? sizes[index] : theme.typography.body) * scale
        return VIPlatformFont.systemFont(ofSize: size, weight: level <= 2 ? .bold : .semibold)
    }

    static func codeFont(theme: VIMarkdownTheme, scale: Double) -> VIPlatformFont {
        VIPlatformFont.monospacedSystemFont(ofSize: theme.typography.code * scale, weight: .regular)
    }

    static func tableHeaderFont(theme: VIMarkdownTheme, scale: Double) -> VIPlatformFont {
        VIPlatformFont.monospacedSystemFont(ofSize: theme.typography.code * scale, weight: .semibold)
    }

    static func inlineFont(
        strong: Bool,
        emphasis: Bool,
        theme: VIMarkdownTheme,
        scale: Double
    ) -> VIPlatformFont {
        let base = bodyFont(theme: theme, scale: scale)
        #if os(iOS)
        var traits: UIFontDescriptor.SymbolicTraits = []
        if strong { traits.insert(.traitBold) }
        if emphasis { traits.insert(.traitItalic) }
        guard let descriptor = base.fontDescriptor.withSymbolicTraits(traits) else { return base }
        return UIFont(descriptor: descriptor, size: base.pointSize)
        #else
        var traits: NSFontDescriptor.SymbolicTraits = []
        if strong { traits.insert(.bold) }
        if emphasis { traits.insert(.italic) }
        let descriptor = base.fontDescriptor.withSymbolicTraits(traits)
        return NSFont(descriptor: descriptor, size: base.pointSize) ?? base
        #endif
    }

    static func paragraphStyle(
        kind: VIBlockProjectionKind,
        theme: VIMarkdownTheme,
        scale: Double,
        hasImageDecoration: Bool = false
    ) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = theme.typography.lineSpacing * scale
        style.paragraphSpacing = theme.typography.paragraphSpacing * scale
        if hasImageDecoration {
            style.paragraphSpacing += Double(VIMarkdownBlockDecorationGeometry.verticalOutset)
        }
        switch kind {
        case .blockQuote:
            style.paragraphSpacing += Double(VIMarkdownBlockDecorationGeometry.verticalOutset)
            style.firstLineHeadIndent = 18 * scale
            style.headIndent = 18 * scale
        case .unorderedList, .orderedList:
            style.firstLineHeadIndent = 12 * scale
            style.headIndent = 32 * scale
            style.tabStops = [NSTextTab(textAlignment: .left, location: 32 * scale)]
        case .codeBlock, .mathBlock, .rawHTML, .unsupported, .custom:
            if kind != .mathBlock {
                style.paragraphSpacing += Double(VIMarkdownBlockDecorationGeometry.verticalOutset)
            }
            style.firstLineHeadIndent = 12 * scale
            style.headIndent = 12 * scale
            style.tailIndent = -12 * scale
        default:
            break
        }
        return style
    }
}
