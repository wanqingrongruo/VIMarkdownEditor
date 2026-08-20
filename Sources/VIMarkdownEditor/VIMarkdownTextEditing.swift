import Foundation
import VIMarkdownEditorCore

struct VIMarkdownTextEditResult: Equatable {
    var selection: NSRange
    var affectedRange: NSRange
    var actionName: String
}

struct VIMarkdownTaskTextLocation: Equatable {
    var id: String
    var selection: NSRange
    var scrollRange: NSRange
}

struct VIMarkdownSectionTextLocation: Equatable {
    var selection: NSRange
    var scrollRange: NSRange
}

enum VIMarkdownTextEditing {
    static func sectionLocation(
        id: VIMarkdownNodeID,
        storage: NSAttributedString
    ) -> VIMarkdownSectionTextLocation? {
        guard storage.length > 0 else { return nil }
        var result: VIMarkdownSectionTextLocation?
        storage.enumerateAttribute(
            .viBlockID,
            in: NSRange(location: 0, length: storage.length)
        ) { value, range, stop in
            guard value as? String == id.description,
                  storage.attribute(.viHeadingLevel, at: range.location, effectiveRange: nil) != nil else { return }
            result = VIMarkdownSectionTextLocation(
                selection: NSRange(location: range.location, length: 0),
                scrollRange: NSRange(location: range.location, length: min(range.length, 1))
            )
            stop.pointee = true
        }
        return result
    }

    static func searchRanges(
        query: String,
        options: VIMarkdownSearchOptions,
        storage: NSAttributedString
    ) -> [NSRange] {
        guard !query.isEmpty, storage.length > 0 else { return [] }
        let source = storage.string as NSString
        let compareOptions: NSString.CompareOptions = options.isCaseSensitive ? [] : [.caseInsensitive]
        var ranges: [NSRange] = []
        var searchRange = NSRange(location: 0, length: source.length)
        while searchRange.length > 0 {
            let match = source.range(of: query, options: compareOptions, range: searchRange)
            guard match.location != NSNotFound, match.length > 0 else { break }
            ranges.append(match)
            let next = NSMaxRange(match)
            searchRange = NSRange(location: next, length: source.length - next)
        }
        return ranges
    }

    static func taskLocation(
        for command: VIMarkdownEditorCommand,
        storage: NSAttributedString,
        selection: NSRange
    ) -> VIMarkdownTaskTextLocation? {
        let locations = taskLocations(in: storage)
        guard !locations.isEmpty else { return nil }
        switch command {
        case let .focusTask(id):
            return locations.first { $0.id == id.description }
        case .focusNextTask:
            return locations.first { $0.selection.location > selection.location } ?? locations.first
        case .focusPreviousTask:
            return locations.last { $0.selection.location < selection.location } ?? locations.last
        default:
            return nil
        }
    }

    private static func taskLocations(in storage: NSAttributedString) -> [VIMarkdownTaskTextLocation] {
        guard storage.length > 0 else { return [] }
        var result: [VIMarkdownTaskTextLocation] = []
        storage.enumerateAttribute(
            .viListCheckbox,
            in: NSRange(location: 0, length: storage.length)
        ) { value, markerRange, _ in
            guard value != nil else { return }
            var itemRange = NSRange(location: 0, length: 0)
            guard let itemID = storage.attribute(
                .viListItemID,
                at: markerRange.location,
                longestEffectiveRange: &itemRange,
                in: NSRange(location: 0, length: storage.length)
            ) as? String else { return }

            var contentLocation = itemRange.location
            while contentLocation < NSMaxRange(itemRange) {
                var generatedRange = NSRange(location: 0, length: 0)
                let generated = storage.attribute(
                    .viGeneratedPrefix,
                    at: contentLocation,
                    longestEffectiveRange: &generatedRange,
                    in: itemRange
                )
                guard generated != nil else { break }
                contentLocation = NSMaxRange(generatedRange)
            }
            let visibleLength = max(min(NSMaxRange(itemRange) - contentLocation, 1), 0)
            result.append(VIMarkdownTaskTextLocation(
                id: itemID,
                selection: NSRange(location: contentLocation, length: 0),
                scrollRange: NSRange(location: contentLocation, length: visibleLength)
            ))
        }
        return result
    }

    static func taskCheckboxRange(
        at proposedLocation: Int,
        storage: NSAttributedString
    ) -> NSRange? {
        guard storage.length > 0 else { return nil }
        let candidates = [proposedLocation, proposedLocation - 1]
        for location in candidates where location >= 0 && location < storage.length {
            var effectiveRange = NSRange(location: 0, length: 0)
            let value = storage.attribute(
                .viTaskCheckboxHitTarget,
                at: location,
                longestEffectiveRange: &effectiveRange,
                in: NSRange(location: 0, length: storage.length)
            )
            if value != nil, effectiveRange.length > 0 {
                return effectiveRange
            }
        }
        return nil
    }

    static func toggleTask(
        at proposedLocation: Int,
        storage: NSMutableAttributedString,
        selection: NSRange,
        localization: VIMarkdownLocalization = .system
    ) -> VIMarkdownTextEditResult? {
        guard let range = taskCheckboxRange(at: proposedLocation, storage: storage),
              range.length == 1 else { return nil }
        let attributes = storage.attributes(at: range.location, effectiveRange: nil)
        guard let current = attributes[.viListCheckbox] as? NSNumber else { return nil }

        var replacementAttributes = attributes
        replacementAttributes[.viListCheckbox] = NSNumber(value: !current.boolValue)
        let replacement = NSAttributedString(
            string: current.boolValue ? "☐" : "☑",
            attributes: replacementAttributes
        )
        storage.replaceCharacters(in: range, with: replacement)
        return VIMarkdownTextEditResult(
            selection: selection,
            affectedRange: range,
            actionName: localization.text(current.boolValue ? .markIncomplete : .markComplete)
        )
    }

    static func perform(
        _ command: VIMarkdownEditorCommand,
        storage: NSMutableAttributedString,
        selection: NSRange,
        localization: VIMarkdownLocalization = .system
    ) -> VIMarkdownTextEditResult? {
        let range = effectiveRange(selection, in: storage)
        let affectedRange: NSRange
        let actionName: String
        switch command {
        case .toggleStrong:
            guard !containsProtectedContent(in: range, storage: storage) else { return nil }
            toggle(.viStrong, range: range, storage: storage)
            affectedRange = range
            actionName = localization.text(.bold)
        case .toggleEmphasis:
            guard !containsProtectedContent(in: range, storage: storage) else { return nil }
            toggle(.viEmphasis, range: range, storage: storage)
            affectedRange = range
            actionName = localization.text(.italic)
        case .toggleStrikethrough:
            guard !containsProtectedContent(in: range, storage: storage) else { return nil }
            toggle(.viStrikethrough, range: range, storage: storage)
            affectedRange = range
            actionName = localization.text(.strikethrough)
        case let .setHeading(level):
            let paragraphs = paragraphRanges(selection, storage: storage)
            guard let first = paragraphs.first, let last = paragraphs.last else { return nil }
            affectedRange = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
            guard !containsProtectedContent(in: affectedRange, storage: storage) else { return nil }
            for paragraph in paragraphs {
                storage.removeAttribute(.viHeadingLevel, range: paragraph)
                storage.addAttribute(
                    .viBlockKind,
                    value: level == nil ? VIBlockProjectionKind.paragraph.rawValue : VIBlockProjectionKind.heading.rawValue,
                    range: paragraph
                )
                if let level { storage.addAttribute(.viHeadingLevel, value: level, range: paragraph) }
            }
            if let level {
                actionName = localization.text(.headingLevel, replacements: ["level": "\(level)"])
            } else {
                actionName = localization.text(.body)
            }
        case .focusTask, .focusPreviousTask, .focusNextTask, .focusSection,
             .search, .focusPreviousSearchResult, .focusNextSearchResult,
             .clearSearchHighlight, .undo, .redo:
            return nil
        }
        return VIMarkdownTextEditResult(
            selection: selection,
            affectedRange: affectedRange,
            actionName: actionName
        )
    }

    private static func toggle(
        _ key: NSAttributedString.Key,
        range: NSRange,
        storage: NSMutableAttributedString
    ) {
        guard range.length > 0 else { return }
        var allEnabled = true
        storage.enumerateAttribute(key, in: range) { value, _, stop in
            if value == nil {
                allEnabled = false
                stop.pointee = true
            }
        }
        if allEnabled {
            storage.removeAttribute(key, range: range)
        } else {
            storage.addAttribute(key, value: true, range: range)
        }
    }

    private static func containsProtectedContent(
        in range: NSRange,
        storage: NSAttributedString
    ) -> Bool {
        guard range.length > 0 else { return false }
        var result = false
        for key in [NSAttributedString.Key.viProtected, .viGeneratedPrefix] where !result {
            storage.enumerateAttribute(key, in: range) { value, _, stop in
                if value != nil {
                    result = true
                    stop.pointee = true
                }
            }
        }
        return result
    }

    private static func effectiveRange(_ selection: NSRange, in storage: NSAttributedString) -> NSRange {
        let location = min(max(selection.location, 0), storage.length)
        let length = min(max(selection.length, 0), storage.length - location)
        if length > 0 { return NSRange(location: location, length: length) }
        guard storage.length > 0 else { return NSRange(location: 0, length: 0) }
        return NSRange(location: min(location, storage.length - 1), length: 1)
    }

    private static func paragraphRanges(
        _ selection: NSRange,
        storage: NSAttributedString
    ) -> [NSRange] {
        guard storage.length > 0 else { return [] }
        let source = storage.string as NSString
        let safe = effectiveRange(selection, in: storage)
        var result: [NSRange] = []
        var cursor = safe.location
        let end = max(NSMaxRange(safe), safe.location + 1)
        while cursor < min(end, source.length) {
            let range = source.paragraphRange(for: NSRange(location: cursor, length: 0))
            result.append(range)
            cursor = max(NSMaxRange(range), cursor + 1)
        }
        return result
    }
}
