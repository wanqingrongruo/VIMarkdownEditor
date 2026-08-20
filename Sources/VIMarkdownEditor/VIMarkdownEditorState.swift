import Foundation
import Observation
import VIMarkdownEditorCore

public enum VIMarkdownEditorMode: String, CaseIterable, Sendable {
    case editing
    case readOnly
}

public enum VIMarkdownScrollPosition: String, CaseIterable, Hashable, Sendable {
    case top
    case middle
    case bottom
}

public enum VIMarkdownEditorCommand: Equatable, Sendable {
    case toggleStrong
    case toggleEmphasis
    case toggleStrikethrough
    case setHeading(Int?)
    case focusTask(VIMarkdownNodeID)
    case focusPreviousTask
    case focusNextTask
    case focusSection(
        VIMarkdownNodeID,
        scrollPosition: VIMarkdownScrollPosition = .middle
    )
    case search(String, VIMarkdownSearchOptions)
    case focusPreviousSearchResult
    case focusNextSearchResult
    case clearSearchHighlight
    case undo
    case redo
}

public struct VIMarkdownSearchOptions: Equatable, Sendable {
    public var isCaseSensitive: Bool
    public var wraps: Bool
    public var scrollPosition: VIMarkdownScrollPosition
    /// `nil` uses the active theme's `searchHighlight` token.
    public var highlightColor: VIMarkdownColor?
    /// `nil` keeps the active result highlighted until another search/navigation action clears it.
    public var automaticHighlightRemovalDelay: TimeInterval?

    public init(
        isCaseSensitive: Bool = false,
        wraps: Bool = true,
        scrollPosition: VIMarkdownScrollPosition = .middle,
        highlightColor: VIMarkdownColor? = nil,
        automaticHighlightRemovalDelay: TimeInterval? = 1.5
    ) {
        self.isCaseSensitive = isCaseSensitive
        self.wraps = wraps
        self.scrollPosition = scrollPosition
        self.highlightColor = highlightColor
        self.automaticHighlightRemovalDelay = automaticHighlightRemovalDelay
    }
}

public struct VIMarkdownSection: Identifiable, Equatable, Sendable {
    public let id: VIMarkdownNodeID
    public let level: Int
    public let title: String

    public init(id: VIMarkdownNodeID, level: Int, title: String) {
        self.id = id
        self.level = level
        self.title = title
    }
}

public struct VIMarkdownTask: Identifiable, Equatable, Sendable {
    public let id: VIMarkdownNodeID
    public let text: String
    public let isCompleted: Bool

    public init(id: VIMarkdownNodeID, text: String, isCompleted: Bool) {
        self.id = id
        self.text = text
        self.isCompleted = isCompleted
    }
}

public enum VIMarkdownCompositionConflictPolicy: String, CaseIterable, Sendable {
    case preserveUserInput
    case preferExternalDocument
}

@MainActor
@Observable
public final class VIMarkdownEditorState {
    public private(set) var document: VIMarkdownDocument
    public var mode: VIMarkdownEditorMode {
        didSet {
            if mode == .readOnly {
                attachmentEditorSession = nil
            }
        }
    }
    public var theme: VIMarkdownTheme
    public var localization: VIMarkdownLocalization {
        didSet { presentationRevision &+= 1 }
    }
    public var customFormats: [VIMarkdownCustomFormat] {
        didSet {
            document = Self.decode(exportMarkdown(), customFormats: customFormats)
            revision &+= 1
        }
    }
    public var showsTaskCheckboxes: Bool
    public var compositionConflictPolicy: VIMarkdownCompositionConflictPolicy
    public var fontScale: Double {
        didSet {
            let clamped = min(max(fontScale, 0.7), 2.0)
            if clamped != fontScale {
                fontScale = clamped
            }
        }
    }
    public private(set) var revision: UInt64 = 0
    public private(set) var presentationRevision: UInt64 = 0
    public private(set) var canUndo = false
    public private(set) var canRedo = false
    public private(set) var searchQuery = ""
    public private(set) var searchResultCount = 0
    public private(set) var currentSearchResultIndex: Int?

    public var tasks: [VIMarkdownTask] {
        Self.tasks(in: document.blocks)
    }

    public var sections: [VIMarkdownSection] {
        Self.sections(in: document.blocks)
    }

    var attachmentEditorSession: VIMarkdownAttachmentEditorSession?

    @ObservationIgnored
    var commandHandler: ((VIMarkdownEditorCommand) -> Void)?

    @ObservationIgnored
    var attachmentEditHandler: ((VIMarkdownAttachmentEdit) -> Void)?

    public init(
        markdown: String = "",
        mode: VIMarkdownEditorMode = .editing,
        theme: VIMarkdownTheme = .paper,
        fontScale: Double = 1.0,
        showsTaskCheckboxes: Bool = true,
        localization: VIMarkdownLocalization = .system,
        customFormats: [VIMarkdownCustomFormat] = [],
        compositionConflictPolicy: VIMarkdownCompositionConflictPolicy = .preserveUserInput
    ) {
        document = Self.decode(markdown, customFormats: customFormats)
        self.mode = mode
        self.theme = theme
        self.fontScale = min(max(fontScale, 0.7), 2.0)
        self.showsTaskCheckboxes = showsTaskCheckboxes
        self.localization = localization
        self.customFormats = customFormats
        self.compositionConflictPolicy = compositionConflictPolicy
        attachmentEditorSession = nil
    }

    public func load(markdown: String) {
        attachmentEditorSession = nil
        document = Self.decode(markdown, customFormats: customFormats)
        revision &+= 1
    }

    public func exportMarkdown() -> String {
        VIMarkdownCodec.encode(document)
    }

    public func perform(_ command: VIMarkdownEditorCommand) {
        commandHandler?(command)
    }

    public func localized(
        _ key: VIMarkdownLocalizedStringKey,
        replacements: [String: String] = [:]
    ) -> String {
        localization.text(key, replacements: replacements)
    }

    public func focusTask(_ id: VIMarkdownNodeID) {
        perform(.focusTask(id))
    }

    public func focusPreviousTask() {
        perform(.focusPreviousTask)
    }

    public func focusNextTask() {
        perform(.focusNextTask)
    }

    public func focusSection(
        _ id: VIMarkdownNodeID,
        scrollPosition: VIMarkdownScrollPosition = .middle
    ) {
        perform(.focusSection(id, scrollPosition: scrollPosition))
    }

    public func search(_ query: String, options: VIMarkdownSearchOptions = VIMarkdownSearchOptions()) {
        searchQuery = query
        currentSearchResultIndex = nil
        searchResultCount = 0
        perform(.search(query, options))
    }

    public func focusPreviousSearchResult() {
        perform(.focusPreviousSearchResult)
    }

    public func focusNextSearchResult() {
        perform(.focusNextSearchResult)
    }

    public func clearSearchHighlight() {
        perform(.clearSearchHighlight)
    }

    func replaceDocumentFromNativeEditing(_ document: VIMarkdownDocument) {
        self.document = document
        revision &+= 1
    }

    func updateUndoState(canUndo: Bool, canRedo: Bool) {
        self.canUndo = canUndo
        self.canRedo = canRedo
    }

    func updateSearchResult(query: String, count: Int, index: Int?) {
        searchQuery = query
        searchResultCount = count
        currentSearchResultIndex = index
    }

    func beginAttachmentEditing(_ target: VIMarkdownAttachmentTarget) {
        guard mode == .editing else { return }
        attachmentEditorSession = document.attachmentEditorSession(for: target)
    }

    func commitAttachmentEdit(_ edit: VIMarkdownAttachmentEdit) {
        if let attachmentEditHandler {
            attachmentEditHandler(edit)
        } else if let updated = document.applying(edit) {
            replaceDocumentFromNativeEditing(updated)
        }
        attachmentEditorSession = nil
    }

    func cancelAttachmentEditing() {
        attachmentEditorSession = nil
    }

    private static func tasks(in blocks: [VIMarkdownBlock]) -> [VIMarkdownTask] {
        blocks.flatMap { block -> [VIMarkdownTask] in
            switch block.kind {
            case let .blockQuote(children):
                return tasks(in: children)
            case let .unorderedList(items), let .orderedList(_, items):
                return items.flatMap { item -> [VIMarkdownTask] in
                    let nested = tasks(in: item.blocks)
                    guard let checked = item.checkbox else { return nested }
                    return [VIMarkdownTask(
                        id: item.id,
                        text: item.plainText,
                        isCompleted: checked
                    )] + nested
                }
            default:
                return []
            }
        }
    }

    private static func sections(in blocks: [VIMarkdownBlock]) -> [VIMarkdownSection] {
        blocks.flatMap { block -> [VIMarkdownSection] in
            switch block.kind {
            case let .heading(level, content):
                return [VIMarkdownSection(
                    id: block.id,
                    level: level,
                    title: content.map(\.plainText).joined()
                )]
            case let .blockQuote(children):
                return sections(in: children)
            case let .unorderedList(items), let .orderedList(_, items):
                return items.flatMap { sections(in: $0.blocks) }
            default:
                return []
            }
        }
    }

    private static func decode(
        _ markdown: String,
        customFormats: [VIMarkdownCustomFormat]
    ) -> VIMarkdownDocument {
        let markerToken = UUID().uuidString
        return VIMarkdownCodec.decode(VIMarkdownCustomFormatProcessor.decodeSource(
            markdown,
            formats: customFormats,
            markerToken: markerToken
        ), customMarkerToken: markerToken)
    }
}
