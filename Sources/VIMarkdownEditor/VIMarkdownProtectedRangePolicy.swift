import Foundation

enum VIMarkdownProtectedRangePolicy {
    static func canReplace(_ requestedRange: NSRange, in storage: NSAttributedString) -> Bool {
        guard requestedRange.location != NSNotFound else { return false }
        guard storage.length > 0 else { return true }
        let location = min(max(requestedRange.location, 0), storage.length)
        let length = min(max(requestedRange.length, 0), storage.length - location)
        let range = NSRange(location: location, length: length)

        if range.length == 0 {
            guard range.location < storage.length else { return true }
            for key in protectedKeys {
                var effectiveRange = NSRange()
                let value = storage.attribute(
                    key,
                    at: range.location,
                    effectiveRange: &effectiveRange
                )
                if value != nil {
                    if key == .viGeneratedPrefix {
                        guard range.location == NSMaxRange(effectiveRange) else { return false }
                    } else if range.location != effectiveRange.location,
                              range.location != NSMaxRange(effectiveRange) {
                        return false
                    }
                }
            }
            return true
        }

        var intersectsProtectedContent = false
        for key in protectedKeys where !intersectsProtectedContent {
            storage.enumerateAttribute(key, in: range) { value, _, stop in
                if value != nil {
                    intersectsProtectedContent = true
                    stop.pointee = true
                }
            }
        }
        return !intersectsProtectedContent
    }

    private static let protectedKeys: [NSAttributedString.Key] = [
        .viProtected,
        .viGeneratedPrefix,
    ]
}
