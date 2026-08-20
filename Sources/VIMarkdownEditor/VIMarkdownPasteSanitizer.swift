import Foundation

struct VIMarkdownPastePayload {
    var value: NSAttributedString
}

enum VIMarkdownPasteSanitizer {
    static let maximumEncodedDataLength = 8_000_000
    static let maximumUTF16Length = 2_000_000

    static func sanitize(
        _ payload: VIMarkdownPastePayload,
        inheriting typingAttributes: [NSAttributedString.Key: Any]
    ) -> NSAttributedString? {
        guard payload.value.length <= maximumUTF16Length else { return nil }
        let text = sanitizedText(payload.value)
        guard !text.isEmpty else { return nil }
        return NSAttributedString(
            string: text,
            attributes: semanticAttributes(from: typingAttributes)
        )
    }

    static func plainText(fromHTMLData data: Data) -> NSAttributedString? {
        guard data.count <= maximumEncodedDataLength,
              var html = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .utf16) else { return nil }

        html = replacingMatches(
            in: html,
            pattern: "<!--[\\s\\S]*?-->|<(script|style)\\b[^>]*>[\\s\\S]*?</\\1\\s*>",
            with: "",
            options: [.caseInsensitive]
        )
        html = replacingMatches(
            in: html,
            pattern: "<\\s*br\\b[^>]*>|<\\s*/?\\s*(p|div|li|tr|h[1-6]|blockquote|pre)\\b[^>]*>",
            with: "\n",
            options: [.caseInsensitive]
        )
        html = replacingMatches(
            in: html,
            pattern: "<\\s*/?\\s*(td|th)\\b[^>]*>",
            with: "\t",
            options: [.caseInsensitive]
        )
        html = replacingMatches(in: html, pattern: "<[^>]*>", with: "")
        html = decodeHTMLEntities(in: html)
        html = replacingMatches(in: html, pattern: "\\n{3,}", with: "\n\n")
        let trimmed = html.trimmingCharacters(in: .newlines)
        return trimmed.isEmpty ? nil : NSAttributedString(string: trimmed)
    }

    private static let structuralSemanticKeys: Set<NSAttributedString.Key> = [
        .viBlockID,
        .viBlockKind,
        .viHeadingLevel,
        .viCodeLanguage,
    ]

    private static let inlineSemanticKeys: Set<NSAttributedString.Key> = [
        .viStrong,
        .viEmphasis,
        .viStrikethrough,
        .viInlineCode,
    ]

    private static func semanticAttributes(
        from attributes: [NSAttributedString.Key: Any]
    ) -> [NSAttributedString.Key: Any] {
        attributes.filter { structuralSemanticKeys.contains($0.key) || inlineSemanticKeys.contains($0.key) }
    }

    private static func sanitizedText(_ value: NSAttributedString) -> String {
        let normalized = normalizedLineEndings(value.string)
        let allowedControls: Set<Unicode.Scalar> = ["\t", "\n"]
        let scalars = normalized.unicodeScalars.filter { scalar in
            guard scalar.value != 0xFFFC else { return false }
            return !CharacterSet.controlCharacters.contains(scalar)
                || allowedControls.contains(scalar)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func normalizedLineEndings(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
    }

    private static func replacingMatches(
        in value: String,
        pattern: String,
        with replacement: String,
        options: NSRegularExpression.Options = []
    ) -> String {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: options) else {
            return value
        }
        let range = NSRange(value.startIndex..., in: value)
        return expression.stringByReplacingMatches(
            in: value,
            range: range,
            withTemplate: replacement
        )
    }

    private static func decodeHTMLEntities(in value: String) -> String {
        let expression = try? NSRegularExpression(
            pattern: "&(?:#([0-9]+)|#x([0-9A-Fa-f]+)|([A-Za-z]+));"
        )
        guard let expression else { return value }
        let matches = expression.matches(
            in: value,
            range: NSRange(value.startIndex..., in: value)
        )
        let output = NSMutableString(string: value)
        for match in matches.reversed() {
            let replacement: String?
            if match.range(at: 1).location != NSNotFound,
               let scalarValue = UInt32(output.substring(with: match.range(at: 1))),
               let scalar = Unicode.Scalar(scalarValue) {
                replacement = String(scalar)
            } else if match.range(at: 2).location != NSNotFound,
                      let scalarValue = UInt32(output.substring(with: match.range(at: 2)), radix: 16),
                      let scalar = Unicode.Scalar(scalarValue) {
                replacement = String(scalar)
            } else if match.range(at: 3).location != NSNotFound {
                replacement = [
                    "amp": "&",
                    "apos": "'",
                    "gt": ">",
                    "lt": "<",
                    "nbsp": "\u{00A0}",
                    "quot": "\"",
                ][output.substring(with: match.range(at: 3)).lowercased()]
            } else {
                replacement = nil
            }
            if let replacement {
                output.replaceCharacters(in: match.range, with: replacement)
            }
        }
        return output as String
    }
}

enum VIMarkdownPastePlacementPolicy {
    static func canInsert(
        _ value: NSAttributedString,
        replacing range: NSRange,
        in storage: NSAttributedString
    ) -> Bool {
        guard VIMarkdownProtectedRangePolicy.canReplace(range, in: storage) else {
            return false
        }
        guard value.string.contains("\n"), storage.length > 0 else { return true }
        let location = min(max(range.location, 0), storage.length - 1)
        let rawKind = storage.attribute(.viBlockKind, at: location, effectiveRange: nil) as? String
        let kind = rawKind.flatMap(VIBlockProjectionKind.init(rawValue:))
        return kind != .unorderedList && kind != .orderedList
    }
}
