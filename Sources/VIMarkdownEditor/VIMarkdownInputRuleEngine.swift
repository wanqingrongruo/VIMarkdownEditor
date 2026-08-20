import Foundation
import VIMarkdownEditorCore

struct VIMarkdownInputRuleResult {
    var beforeRange: NSRange
    var afterRange: NSRange
    var selection: NSRange
    var actionName: String
}

enum VIMarkdownInputRuleEngine {
    static func applyHeadingReturn(
        in storage: NSMutableAttributedString,
        selection: NSRange,
        localization: VIMarkdownLocalization = .system
    ) -> VIMarkdownInputRuleResult? {
        guard selection.length == 0,
              selection.location > 0,
              selection.location <= storage.length,
              storage.length > 0 else { return nil }

        let source = storage.string as NSString
        let probe = min(selection.location - 1, source.length - 1)
        var paragraphStart = 0
        var paragraphEnd = 0
        var contentsEnd = 0
        source.getParagraphStart(
            &paragraphStart,
            end: &paragraphEnd,
            contentsEnd: &contentsEnd,
            for: NSRange(location: probe, length: 0)
        )
        guard selection.location == contentsEnd else { return nil }

        let paragraphRange = NSRange(
            location: paragraphStart,
            length: contentsEnd - paragraphStart
        )
        guard paragraphRange.length > 0,
              VIMarkdownProtectedRangePolicy.canReplace(paragraphRange, in: storage) else {
            return nil
        }

        let blockKind = storage.attribute(
            .viBlockKind,
            at: paragraphStart,
            effectiveRange: nil
        ) as? String
        guard blockKind == nil || blockKind == VIBlockProjectionKind.paragraph.rawValue else {
            return nil
        }

        let line = source.substring(with: paragraphRange) as NSString
        var headingLevel = 0
        while headingLevel < line.length, line.character(at: headingLevel) == 35 {
            headingLevel += 1
        }
        guard (1...6).contains(headingLevel), headingLevel < line.length else { return nil }

        var contentOffset = headingLevel
        let firstSeparator = line.character(at: contentOffset)
        guard firstSeparator == 32 || firstSeparator == 9 else { return nil }
        while contentOffset < line.length {
            let character = line.character(at: contentOffset)
            guard character == 32 || character == 9 else { break }
            contentOffset += 1
        }
        guard contentOffset < line.length else { return nil }

        let contentRange = NSRange(
            location: paragraphStart + contentOffset,
            length: line.length - contentOffset
        )
        let replacement = NSMutableAttributedString(
            attributedString: storage.attributedSubstring(from: contentRange)
        )
        let existingBlockID = storage.attribute(
            .viBlockID,
            at: paragraphStart,
            effectiveRange: nil
        ) as? String ?? VIMarkdownNodeID().description
        replacement.addAttributes([
            .viBlockID: existingBlockID,
            .viBlockKind: VIBlockProjectionKind.heading.rawValue,
            .viHeadingLevel: headingLevel,
        ], range: NSRange(location: 0, length: replacement.length))

        let nextBlockAttributes: [NSAttributedString.Key: Any] = [
            .viBlockID: VIMarkdownNodeID().description,
            .viBlockKind: VIBlockProjectionKind.paragraph.rawValue,
        ]
        replacement.append(NSAttributedString(string: "\n", attributes: nextBlockAttributes))

        storage.replaceCharacters(in: paragraphRange, with: replacement)
        let afterRange = NSRange(location: paragraphStart, length: replacement.length)
        return VIMarkdownInputRuleResult(
            beforeRange: paragraphRange,
            afterRange: afterRange,
            selection: NSRange(location: NSMaxRange(afterRange), length: 0),
            actionName: localization.text(.headingLevel, replacements: ["level": "\(headingLevel)"])
        )
    }
}
