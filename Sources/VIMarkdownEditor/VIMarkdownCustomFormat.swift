import Foundation

public struct VIMarkdownCustomFormatMatch: Equatable, Sendable {
    /// UTF-16 range in the complete Markdown source.
    public var range: NSRange
    public var payload: String

    public init(range: NSRange, payload: String) {
        self.range = range
        self.payload = payload
    }
}

public struct VIMarkdownCustomFormatContext: Sendable {
    public var theme: VIMarkdownTheme
    public var fontScale: Double
    public var isDark: Bool
    public var contentWidth: Double

    public init(theme: VIMarkdownTheme, fontScale: Double, isDark: Bool, contentWidth: Double) {
        self.theme = theme
        self.fontScale = fontScale
        self.isDark = isDark
        self.contentWidth = contentWidth
    }
}

/// Extension point for app-defined block formats. The matcher defines the
/// Markdown boundary while the presentation closure provides marker-free text
/// for the shared native editor/preview container.
public struct VIMarkdownCustomFormat {
    public let identifier: String
    let matches: (String) -> [VIMarkdownCustomFormatMatch]
    let presentation: (String, VIMarkdownCustomFormatContext) -> String

    public init(
        identifier: String,
        matches: @escaping (String) -> [VIMarkdownCustomFormatMatch],
        presentation: @escaping (String, VIMarkdownCustomFormatContext) -> String
    ) {
        self.identifier = identifier
        self.matches = matches
        self.presentation = presentation
    }

    /// Convenience syntax for app-defined fenced directives:
    /// `:::identifier`, payload, then a closing `:::` line.
    public static func fencedDirective(
        identifier: String,
        presentation: @escaping (String, VIMarkdownCustomFormatContext) -> String = { payload, _ in payload }
    ) -> VIMarkdownCustomFormat {
        VIMarkdownCustomFormat(identifier: identifier, matches: { source in
            let escaped = NSRegularExpression.escapedPattern(for: identifier)
            let pattern = "(?ms)^:::\\s*\(escaped)\\s*\\n(.*?)\\n:::\\s*$"
            guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
            let fullRange = NSRange(source.startIndex..<source.endIndex, in: source)
            return expression.matches(in: source, range: fullRange).compactMap { result in
                guard result.numberOfRanges > 1,
                      let payloadRange = Range(result.range(at: 1), in: source) else { return nil }
                return VIMarkdownCustomFormatMatch(
                    range: result.range,
                    payload: String(source[payloadRange])
                )
            }
        }, presentation: presentation)
    }
}

enum VIMarkdownCustomFormatProcessor {
    static func decodeSource(
        _ source: String,
        formats: [VIMarkdownCustomFormat],
        markerToken: String
    ) -> String {
        guard !formats.isEmpty else { return source }
        let sourceLength = (source as NSString).length
        var replacements: [(range: NSRange, marker: String)] = []
        for format in formats {
            for match in format.matches(source) {
                guard match.range.location >= 0,
                      match.range.length > 0,
                      NSMaxRange(match.range) <= sourceLength else { continue }
                let original = (source as NSString).substring(with: match.range)
                replacements.append((match.range, marker: marker(
                    markerToken: markerToken,
                    identifier: format.identifier,
                    payload: match.payload,
                    source: original
                )))
            }
        }
        replacements.sort { lhs, rhs in
            lhs.range.location == rhs.range.location
                ? lhs.range.length > rhs.range.length
                : lhs.range.location > rhs.range.location
        }
        let output = NSMutableString(string: source)
        var acceptedUpperBound = sourceLength
        for replacement in replacements {
            guard NSMaxRange(replacement.range) <= acceptedUpperBound else { continue }
            output.replaceCharacters(in: replacement.range, with: replacement.marker)
            acceptedUpperBound = replacement.range.location
        }
        return output as String
    }

    static func presentation(
        identifier: String,
        payload: String,
        context: VIMarkdownCustomFormatContext,
        formats: [VIMarkdownCustomFormat]
    ) -> String {
        formats.first { $0.identifier == identifier }?.presentation(payload, context) ?? payload
    }

    private static func marker(
        markerToken: String,
        identifier: String,
        payload: String,
        source: String
    ) -> String {
        let values = [identifier, payload, source].map { Data($0.utf8).base64EncodedString() }
        return "<!-- vimarkdown-custom:\(markerToken):\(values.joined(separator: ":")) -->"
    }
}
