import Foundation
import VIMarkdownEditorCore

struct VIMarkdownTextTransaction {
    struct Snapshot {
        var range: NSRange
        var attributedSlice: NSAttributedString
        var document: VIMarkdownDocument
        var selection: NSRange
    }

    var actionName: String
    var before: Snapshot
    var after: Snapshot
}
