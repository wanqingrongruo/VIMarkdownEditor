#if os(macOS)
import AppKit
import SwiftUI
import VIMarkdownEditorCore

@MainActor
final class VIMarkdownDecoratedLayoutFragment: NSTextLayoutFragment {
    private let decorationKind: VIMarkdownBlockDecorationKind?
    private let blockStartOffset: Int?
    private let blockEndOffset: Int?
    private weak var contentManager: NSTextContentManager?
    private let styleProvider: () -> (
        fill: NSColor,
        accent: NSColor,
        scale: CGFloat,
        trailingEdge: CGFloat
    )

    init(
        textElement: NSTextElement,
        range: NSTextRange?,
        decorationKind: VIMarkdownBlockDecorationKind?,
        blockStartOffset: Int?,
        blockEndOffset: Int?,
        contentManager: NSTextContentManager?,
        styleProvider: @escaping () -> (
            fill: NSColor,
            accent: NSColor,
            scale: CGFloat,
            trailingEdge: CGFloat
        )
    ) {
        self.decorationKind = decorationKind
        self.blockStartOffset = blockStartOffset
        self.blockEndOffset = blockEndOffset
        self.contentManager = contentManager
        self.styleProvider = styleProvider
        super.init(textElement: textElement, range: range)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var renderingSurfaceBounds: CGRect {
        guard decorationKind != nil else { return super.renderingSurfaceBounds }
        let style = styleProvider()
        return super.renderingSurfaceBounds.union(VIMarkdownBlockDecorationGeometry.rect(
            origin: .zero,
            trailingEdge: style.trailingEdge - layoutFragmentFrame.minX,
            contentBounds: decorationContentBounds,
            fragmentHeight: layoutFragmentFrame.height,
            continuesBefore: continuesBefore,
            continuesAfter: continuesAfter
        ))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        if let decorationKind {
            let style = styleProvider()
            let relativeTrailingEdge = style.trailingEdge - layoutFragmentFrame.minX
            let blockRect = VIMarkdownBlockDecorationGeometry.rect(
                origin: point,
                trailingEdge: point.x + relativeTrailingEdge,
                contentBounds: decorationContentBounds,
                fragmentHeight: layoutFragmentFrame.height,
                continuesBefore: continuesBefore,
                continuesAfter: continuesAfter
            )
            let edges = VIMarkdownBlockDecorationGeometry.roundedEdges(
                continuesBefore: continuesBefore,
                continuesAfter: continuesAfter
            )
            context.saveGState()
            context.setFillColor(style.fill.cgColor)
            context.addPath(VIMarkdownBlockDecorationGeometry.path(
                in: blockRect,
                radius: 8 * style.scale,
                roundsTop: edges.top,
                roundsBottom: edges.bottom
            ))
            context.fillPath()
            if decorationKind == .quote {
                context.setFillColor(style.accent.cgColor)
                context.addPath(VIMarkdownBlockDecorationGeometry.path(
                    in: CGRect(
                        x: blockRect.minX,
                        y: blockRect.minY,
                        width: max(3 * style.scale, 3),
                        height: blockRect.height
                    ),
                    radius: 2,
                    roundsTop: edges.top,
                    roundsBottom: edges.bottom
                ))
                context.fillPath()
            }
            context.restoreGState()
        }
        super.draw(at: point, in: context)
    }

    private var decorationContentBounds: CGRect {
        guard let first = textLineFragments.first else {
            return CGRect(x: 0, y: 0, width: 1, height: max(layoutFragmentFrame.height, 1))
        }
        return textLineFragments.dropFirst().reduce(first.typographicBounds) { bounds, line in
            bounds.union(line.typographicBounds)
        }
    }

    private var continuesAfter: Bool {
        guard let blockEndOffset, let contentManager else { return false }
        let fragmentEnd = contentManager.offset(
            from: contentManager.documentRange.location,
            to: rangeInElement.endLocation
        )
        return fragmentEnd < blockEndOffset
    }

    private var continuesBefore: Bool {
        guard let blockStartOffset, let contentManager else { return false }
        let fragmentStart = contentManager.offset(
            from: contentManager.documentRange.location,
            to: rangeInElement.location
        )
        return fragmentStart > blockStartOffset
    }
}

@MainActor
class VIMarkdownNativeTextView: NSTextView {
    var sanitizedPasteHandler: ((NSPasteboard) -> Bool)?
    var taskToggleHandler: ((NSPoint) -> Bool)?
    var attachmentEditHandler: ((NSPoint) -> Bool)?
    var decorationTheme: VIMarkdownTheme = .paper
    var decorationFontScale = 1.0

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if taskToggleHandler?(point) == true { return }
        if attachmentEditHandler?(point) == true { return }
        super.mouseDown(with: event)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.string, .rtf, .html]
    }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        [.string, .rtf, .html]
    }

    override func preferredPasteboardType(
        from availableTypes: [NSPasteboard.PasteboardType],
        restrictedToTypesFrom allowedTypes: [NSPasteboard.PasteboardType]?
    ) -> NSPasteboard.PasteboardType? {
        let allowed = Set(allowedTypes ?? readablePasteboardTypes)
        return [.string, .rtf, .html].first { availableTypes.contains($0) && allowed.contains($0) }
    }

    override func readSelection(
        from pasteboard: NSPasteboard,
        type: NSPasteboard.PasteboardType
    ) -> Bool {
        sanitizedPasteHandler?(pasteboard) ?? false
    }

    override func readSelection(from pasteboard: NSPasteboard) -> Bool {
        sanitizedPasteHandler?(pasteboard) ?? false
    }

    override func paste(_ sender: Any?) {
        _ = sanitizedPasteHandler?(NSPasteboard.general)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        paste(sender)
    }

    override func pasteAsRichText(_ sender: Any?) {
        paste(sender)
    }
}

struct VIMarkdownPlatformView: NSViewRepresentable {
    let state: VIMarkdownEditorState
    let mode: VIMarkdownEditorMode
    let theme: VIMarkdownTheme
    let fontScale: Double
    let showsTaskCheckboxes: Bool

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false

        let textView = VIMarkdownNativeTextView(usingTextLayoutManager: true)
        textView.delegate = context.coordinator
        // Programmatic attributed rendering remains available, while system
        // font-panel and rich-text commands cannot bypass Markdown semantics.
        textView.isRichText = false
        textView.usesFontPanel = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 18, height: 20)
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView

        context.coordinator.install(in: textView, theme: theme, fontScale: fontScale)
        applyMode(to: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.update(state: state)
        applyMode(to: textView)
        context.coordinator.applyExternalStateIfNeeded(to: textView, theme: theme, fontScale: fontScale)
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        coordinator.dismantle(from: textView)
    }

    private func applyMode(to textView: NSTextView) {
        textView.isEditable = mode == .editing
        textView.isSelectable = true
        if mode == .readOnly, textView.window?.firstResponder === textView {
            textView.window?.makeFirstResponder(nil)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, @preconcurrency NSTextLayoutManagerDelegate {
        private var state: VIMarkdownEditorState
        private var isApplyingProjection = false
        private var lastAppliedRevision: UInt64 = .max
        private var lastTheme: VIMarkdownTheme?
        private var lastFontScale: Double?
        private var lastDarkAppearance: Bool?
        private var lastContentWidth: CGFloat?
        private var lastShowsTaskCheckboxes: Bool?
        private var lastPresentationRevision: UInt64 = .max
        private var hasPendingExternalDocumentProjection = false
        private var hasPendingVisualProjection = false
        private var pendingCommands: [VIMarkdownEditorCommand] = []
        private var searchRanges: [NSRange] = []
        private var currentSearchIndex: Int?
        private var searchOptions = VIMarkdownSearchOptions()
        private var highlightedSearchRange: NSRange?
        private var searchClearWorkItem: DispatchWorkItem?
        private var navigationScrollRevision: UInt64 = 0
        private weak var installedTextView: NSTextView?

        init(state: VIMarkdownEditorState) {
            self.state = state
        }

        func install(in textView: NSTextView, theme: VIMarkdownTheme, fontScale: Double) {
            installedTextView = textView
            textView.textLayoutManager?.delegate = self
            if let textView = textView as? VIMarkdownNativeTextView {
                textView.sanitizedPasteHandler = { [weak self, weak textView] pasteboard in
                    guard let self, let textView else { return false }
                    return self.insertSanitizedPaste(from: pasteboard, in: textView)
                }
                textView.taskToggleHandler = { [weak self, weak textView] point in
                    guard let self, let textView,
                          self.state.mode == .editing,
                          !textView.hasMarkedText(),
                          let location = self.taskCheckboxLocation(at: point, in: textView) else {
                        return false
                    }
                    self.performTaskToggle(at: location, in: textView)
                    return true
                }
                textView.attachmentEditHandler = { [weak self, weak textView] point in
                    guard let self, let textView,
                          self.state.mode == .editing,
                          !textView.hasMarkedText(),
                          let target = self.attachmentTarget(at: point, in: textView) else {
                        return false
                    }
                    textView.window?.makeFirstResponder(nil)
                    self.state.beginAttachmentEditing(target)
                    return true
                }
            }
            installCommandHandler(textView)
            applyProjection(to: textView, theme: theme, fontScale: fontScale)
        }

        func update(state: VIMarkdownEditorState) {
            guard self.state !== state else { return }
            self.state.commandHandler = nil
            self.state.attachmentEditHandler = nil
            self.state = state
            hasPendingExternalDocumentProjection = false
            hasPendingVisualProjection = false
            pendingCommands.removeAll()
            searchClearWorkItem?.cancel()
            navigationScrollRevision &+= 1
            searchRanges.removeAll()
            currentSearchIndex = nil
            highlightedSearchRange = nil
            lastAppliedRevision = .max
            lastTheme = nil
            lastFontScale = nil
            lastDarkAppearance = nil
            lastContentWidth = nil
            lastShowsTaskCheckboxes = nil
            lastPresentationRevision = .max
        }

        func applyExternalStateIfNeeded(
            to textView: NSTextView,
            theme: VIMarkdownTheme,
            fontScale: Double
        ) {
            installCommandHandler(textView)
            let darkAppearance = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let documentChanged = lastAppliedRevision != state.revision
            let taskMarkersChanged = lastShowsTaskCheckboxes != state.showsTaskCheckboxes
            let presentationChanged = lastPresentationRevision != state.presentationRevision
            let visualsChanged = lastTheme != theme
                    || lastFontScale != fontScale
                    || lastDarkAppearance != darkAppearance
                    || lastContentWidth != contentWidth(for: textView)
            let needsProjection = documentChanged || taskMarkersChanged || presentationChanged || visualsChanged
            guard needsProjection else { return }
            guard !textView.hasMarkedText() else {
                hasPendingExternalDocumentProjection = hasPendingExternalDocumentProjection
                    || documentChanged
                    || taskMarkersChanged
                    || presentationChanged
                hasPendingVisualProjection = hasPendingVisualProjection || visualsChanged
                return
            }
            hasPendingExternalDocumentProjection = false
            hasPendingVisualProjection = false
            if documentChanged || taskMarkersChanged || presentationChanged {
                applyProjection(
                    to: textView,
                    theme: theme,
                    fontScale: fontScale,
                    resetsUndoHistory: documentChanged
                )
            } else {
                applyVisualProjection(to: textView, theme: theme, fontScale: fontScale)
            }
        }

        func dismantle(from textView: NSTextView) {
            state.commandHandler = nil
            state.attachmentEditHandler = nil
            searchClearWorkItem?.cancel()
            navigationScrollRevision &+= 1
            if let nativeTextView = textView as? VIMarkdownNativeTextView {
                nativeTextView.sanitizedPasteHandler = nil
                nativeTextView.taskToggleHandler = nil
                nativeTextView.attachmentEditHandler = nil
            }
            textView.textLayoutManager?.delegate = nil
            installedTextView = nil
            textView.delegate = nil
        }

        func textLayoutManager(
            _ textLayoutManager: NSTextLayoutManager,
            textLayoutFragmentFor location: any NSTextLocation,
            in textElement: NSTextElement
        ) -> NSTextLayoutFragment {
            let decoration = decorationInfo(
                at: location,
                layoutManager: textLayoutManager
            )
            let kind = decoration.kind
            return VIMarkdownDecoratedLayoutFragment(
                textElement: textElement,
                range: textElement.elementRange,
                decorationKind: kind,
                blockStartOffset: decoration.blockStartOffset,
                blockEndOffset: decoration.blockEndOffset,
                contentManager: textLayoutManager.textContentManager
            ) { [weak textView = installedTextView] in
                guard let textView else {
                    return (.clear, .clear, 1, 1)
                }
                let theme = (textView as? VIMarkdownNativeTextView)?.decorationTheme ?? .paper
                let scale = (textView as? VIMarkdownNativeTextView)?.decorationFontScale ?? 1
                let palette = VIMarkdownNativeStyle.palette(
                    theme: theme,
                    dark: textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                )
                let fill: VIMarkdownColor
                let accent: VIMarkdownColor
                switch kind {
                case .quote?:
                    fill = palette.quoteBackground
                    accent = palette.quoteAccent
                case .webContent?:
                    fill = palette.webContentBackground
                    accent = palette.accent
                case .image?:
                    fill = palette.imagePlaceholderBackground
                    accent = palette.accent
                default:
                    fill = palette.codeBackground
                    accent = palette.accent
                }
                return (
                    VIMarkdownNativeStyle.color(fill),
                    VIMarkdownNativeStyle.color(accent),
                    scale,
                    VIMarkdownBlockDecorationGeometry.trailingEdge(for: max(
                        textView.bounds.width - (textView.textContainerInset.width * 2),
                        1
                    ))
                )
            }
        }

        private func decorationInfo(
            at location: any NSTextLocation,
            layoutManager: NSTextLayoutManager
        ) -> (
            kind: VIMarkdownBlockDecorationKind?,
            blockStartOffset: Int?,
            blockEndOffset: Int?
        ) {
            guard let textView = installedTextView,
                  let storage = textView.textStorage,
                  storage.length > 0,
                  let contentManager = layoutManager.textContentManager else { return (nil, nil, nil) }
            let offset = contentManager.offset(
                from: contentManager.documentRange.location,
                to: location
            )
            let index = min(max(offset, 0), storage.length - 1)
            var blockRange = NSRange(location: 0, length: 0)
            _ = storage.attribute(
                .viBlockID,
                at: index,
                longestEffectiveRange: &blockRange,
                in: NSRange(location: 0, length: storage.length)
            )
            let blockStartOffset = blockRange.length > 0 ? blockRange.location : nil
            let blockEndOffset = blockRange.length > 0 ? NSMaxRange(blockRange) : nil
            if storage.attribute(.viContentKind, at: index, effectiveRange: nil) as? String
                == VIProjectedContentKind.image.rawValue {
                return (.image, blockStartOffset, blockEndOffset)
            }
            let rawKind = storage.attribute(.viBlockKind, at: index, effectiveRange: nil) as? String
            switch rawKind.flatMap(VIBlockProjectionKind.init(rawValue:)) {
            case .codeBlock?: return (.code, blockStartOffset, blockEndOffset)
            case .blockQuote?: return (.quote, blockStartOffset, blockEndOffset)
            case .rawHTML?, .unsupported?, .custom?:
                return (.webContent, blockStartOffset, blockEndOffset)
            default: return (nil, nil, nil)
            }
        }

        private func taskCheckboxLocation(at point: NSPoint, in textView: NSTextView) -> Int? {
            let proposed = textView.characterIndexForInsertion(at: point)
            guard let storage = textView.textStorage,
                  let range = VIMarkdownTextEditing.taskCheckboxRange(
                    at: proposed,
                    storage: storage
                  ) else { return nil }
            guard let window = textView.window else { return range.location }
            var actualRange = NSRange(location: NSNotFound, length: 0)
            let screenRect = textView.firstRect(
                forCharacterRange: range,
                actualRange: &actualRange
            )
            let windowRect = window.convertFromScreen(screenRect)
            let localRect = textView.convert(windowRect, from: nil).insetBy(dx: -8, dy: -5)
            return localRect.contains(point) ? range.location : nil
        }

        private func attachmentTarget(
            at point: NSPoint,
            in textView: NSTextView
        ) -> VIMarkdownAttachmentTarget? {
            guard let storage = textView.textStorage, storage.length > 0 else { return nil }
            let proposed = textView.characterIndexForInsertion(at: point)
            for index in [proposed, proposed - 1] where index >= 0 && index < storage.length {
                let attributes = storage.attributes(at: index, effectiveRange: nil)
                guard attributes[.attachment] is NSTextAttachment,
                      let contentKind = attributes[.viContentKind] as? String,
                      let window = textView.window else { continue }
                var actualRange = NSRange(location: NSNotFound, length: 0)
                let screenRect = textView.firstRect(
                    forCharacterRange: NSRange(location: index, length: 1),
                    actualRange: &actualRange
                )
                let windowRect = window.convertFromScreen(screenRect)
                let localRect = textView.convert(windowRect, from: nil).insetBy(dx: -6, dy: -6)
                guard localRect.contains(point) else { continue }
                switch VIProjectedContentKind(rawValue: contentKind) {
                case .table?:
                    guard let id = nodeID(attributes[.viBlockID]) else { continue }
                    return .table(blockID: id)
                case .math?:
                    if attributes[.viMathDisplay] as? Bool == true {
                        guard let id = nodeID(attributes[.viBlockID]) else { continue }
                        return .formulaBlock(blockID: id)
                    }
                    guard let id = nodeID(attributes[.viInlineNodeID]) else { continue }
                    return .formulaInline(inlineID: id)
                case .image?:
                    guard let id = nodeID(attributes[.viInlineNodeID]) else { continue }
                    return .image(inlineID: id)
                default:
                    continue
                }
            }
            return nil
        }

        private func nodeID(_ value: Any?) -> VIMarkdownNodeID? {
            guard let raw = value as? String, let uuid = UUID(uuidString: raw) else { return nil }
            return VIMarkdownNodeID(rawValue: uuid)
        }

        private func insertSanitizedPaste(
            from pasteboard: NSPasteboard,
            in textView: NSTextView
        ) -> Bool {
            guard state.mode == .editing,
                  !textView.hasMarkedText(),
                  let storage = textView.textStorage,
                  let source = Self.attributedPasteSource(from: pasteboard),
                  let sanitized = VIMarkdownPasteSanitizer.sanitize(
                    VIMarkdownPastePayload(value: source),
                    inheriting: textView.typingAttributes
                  ), VIMarkdownPastePlacementPolicy.canInsert(
                    sanitized,
                    replacing: textView.selectedRange(),
                    in: storage
                  ) else { return false }

            textView.insertText(sanitized.string, replacementRange: textView.selectedRange())
            return true
        }

        private static func attributedPasteSource(from pasteboard: NSPasteboard) -> NSAttributedString? {
            if let value = pasteboard.string(forType: .string) {
                return NSAttributedString(string: value)
            }
            if let data = pasteboard.data(forType: .rtf),
               data.count <= VIMarkdownPasteSanitizer.maximumEncodedDataLength,
               let value = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
               ) {
                return value
            }
            if let data = pasteboard.data(forType: .html) {
                return VIMarkdownPasteSanitizer.plainText(fromHTMLData: data)
            }
            return nil
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView,
                  !isApplyingProjection,
                  !textView.hasMarkedText(),
                  let storage = textView.textStorage else { return }
            if hasPendingExternalDocumentProjection {
                hasPendingExternalDocumentProjection = false
                if state.compositionConflictPolicy == .preferExternalDocument {
                    hasPendingVisualProjection = false
                    pendingCommands.removeAll()
                    applyProjection(
                        to: textView,
                        theme: state.theme,
                        fontScale: state.fontScale,
                        resetsUndoHistory: true
                    )
                } else {
                    normalizeTextualBlockBoundaries(in: textView)
                    syncDocument(from: textView)
                    if hasPendingVisualProjection {
                        hasPendingVisualProjection = false
                        applyVisualProjection(to: textView, theme: state.theme, fontScale: state.fontScale)
                    }
                }
                drainPendingCommands(in: textView)
                return
            }
            normalizeTextualBlockBoundaries(in: textView)
            state.replaceDocumentFromNativeEditing(projection(for: textView).makeDocument(from: storage))
            lastAppliedRevision = state.revision
            textView.needsDisplay = true
            if hasPendingVisualProjection {
                hasPendingVisualProjection = false
                applyVisualProjection(to: textView, theme: state.theme, fontScale: state.fontScale)
                drainPendingCommands(in: textView)
                return
            }
            updateUndoState(textView)
            drainPendingCommands(in: textView)
        }

        private func normalizeTextualBlockBoundaries(in textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let projection = projection(for: textView)
            isApplyingProjection = true
            let ranges = projection.normalizeTextualBlockBoundaries(in: storage)
            for range in ranges {
                projection.applyVisualStyles(to: storage, range: range)
            }
            isApplyingProjection = false
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            updateUndoState(textView)
            syncTypingAttributes(in: textView)
        }

        func textView(
            _ textView: NSTextView,
            shouldChangeTextIn affectedCharRange: NSRange,
            replacementString: String?
        ) -> Bool {
            guard let storage = textView.textStorage else { return true }
            guard VIMarkdownProtectedRangePolicy.canReplace(affectedCharRange, in: storage) else {
                return false
            }
            if replacementString == "\n",
               !textView.hasMarkedText(),
               performHeadingReturn(in: textView, selection: affectedCharRange) {
                return false
            }
            return true
        }

        private func performHeadingReturn(in textView: NSTextView, selection: NSRange) -> Bool {
            guard let storage = textView.textStorage else { return false }
            let before = NSAttributedString(attributedString: storage)
            let beforeDocument = state.document
            let beforeSelection = textView.selectedRange()
            let beforeOrigin = textView.enclosingScrollView?.contentView.bounds.origin
            textView.breakUndoCoalescing()
            isApplyingProjection = true
            guard let edit = VIMarkdownInputRuleEngine.applyHeadingReturn(
                in: storage,
                selection: selection,
                localization: state.localization
            ) else {
                isApplyingProjection = false
                return false
            }
            let projection = projection(for: textView)
            projection.applyVisualStyles(to: storage, range: edit.afterRange)
            textView.setSelectedRange(edit.selection)
            restoreScrollOrigin(beforeOrigin, in: textView)
            if edit.afterRange.length > 0 {
                textView.typingAttributes = storage.attributes(
                    at: NSMaxRange(edit.afterRange) - 1,
                    effectiveRange: nil
                )
            }
            isApplyingProjection = false
            let afterDocument = projection.makeDocument(from: storage)
            state.replaceDocumentFromNativeEditing(afterDocument)
            lastAppliedRevision = state.revision
            let transaction = VIMarkdownTextTransaction(
                actionName: edit.actionName,
                before: .init(
                    range: edit.afterRange,
                    attributedSlice: before.attributedSubstring(from: edit.beforeRange),
                    document: beforeDocument,
                    selection: beforeSelection
                ),
                after: .init(
                    range: edit.beforeRange,
                    attributedSlice: storage.attributedSubstring(from: edit.afterRange),
                    document: afterDocument,
                    selection: edit.selection
                )
            )
            registerUndo(
                target: transaction.before,
                inverse: transaction.after,
                targetOrigin: beforeOrigin,
                inverseOrigin: textView.enclosingScrollView?.contentView.bounds.origin,
                actionName: transaction.actionName,
                in: textView
            )
            textView.needsDisplay = true
            updateUndoState(textView)
            return true
        }

        private func performTaskToggle(at location: Int, in textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let before = NSAttributedString(attributedString: storage)
            let beforeDocument = state.document
            let beforeSelection = textView.selectedRange()
            let beforeOrigin = textView.enclosingScrollView?.contentView.bounds.origin
            textView.breakUndoCoalescing()
            isApplyingProjection = true
            guard let edit = VIMarkdownTextEditing.toggleTask(
                at: location,
                storage: storage,
                selection: beforeSelection,
                localization: state.localization
            ) else {
                isApplyingProjection = false
                return
            }
            projection(for: textView).applyVisualStyles(to: storage, range: edit.affectedRange)
            textView.setSelectedRange(edit.selection)
            restoreScrollOrigin(beforeOrigin, in: textView)
            isApplyingProjection = false
            let afterDocument = projection(for: textView).makeDocument(from: storage)
            state.replaceDocumentFromNativeEditing(afterDocument)
            lastAppliedRevision = state.revision
            let transaction = VIMarkdownTextTransaction(
                actionName: edit.actionName,
                before: .init(
                    range: edit.affectedRange,
                    attributedSlice: before.attributedSubstring(from: edit.affectedRange),
                    document: beforeDocument,
                    selection: beforeSelection
                ),
                after: .init(
                    range: edit.affectedRange,
                    attributedSlice: storage.attributedSubstring(from: edit.affectedRange),
                    document: afterDocument,
                    selection: edit.selection
                )
            )
            registerUndo(
                target: transaction.before,
                inverse: transaction.after,
                targetOrigin: beforeOrigin,
                inverseOrigin: textView.enclosingScrollView?.contentView.bounds.origin,
                actionName: transaction.actionName,
                in: textView
            )
            textView.needsDisplay = true
            updateUndoState(textView)
        }

        private func installCommandHandler(_ textView: NSTextView) {
            state.attachmentEditHandler = { [weak self, weak textView] edit in
                guard let self, let textView, self.state.mode == .editing else { return }
                self.performAttachmentEdit(edit, in: textView)
            }
            state.commandHandler = { [weak self, weak textView] command in
                guard let self, let textView else { return }
                if self.performNavigationCommand(command, in: textView) { return }
                guard self.state.mode == .editing else { return }
                guard !textView.hasMarkedText() else {
                    self.pendingCommands.append(command)
                    return
                }
                if textView.selectedRange().length == 0 {
                    switch command {
                    case .toggleStrong, .toggleEmphasis, .toggleStrikethrough:
                        self.toggleTypingAttribute(for: command, in: textView)
                        self.updateUndoState(textView)
                        return
                    default:
                        break
                    }
                }
                switch command {
                case .undo: self.performUndo(in: textView, redo: false)
                case .redo: self.performUndo(in: textView, redo: true)
                default:
                    self.performFormattingCommand(command, in: textView)
                }
                self.updateUndoState(textView)
            }
        }

        private func performNavigationCommand(
            _ command: VIMarkdownEditorCommand,
            in textView: NSTextView
        ) -> Bool {
            switch command {
            case .focusTask, .focusPreviousTask, .focusNextTask, .focusSection,
                 .search, .focusPreviousSearchResult, .focusNextSearchResult,
                 .clearSearchHighlight:
                break
            default:
                return false
            }
            // A newer navigation command must win even when it has no target.
            // This cancels an older queued scroll after a no-result search,
            // highlight clear, or a command deferred for marked text.
            navigationScrollRevision &+= 1
            guard !textView.hasMarkedText() else {
                pendingCommands.append(command)
                return true
            }

            switch command {
            case .focusTask, .focusPreviousTask, .focusNextTask:
                guard let storage = textView.textStorage,
                      let location = VIMarkdownTextEditing.taskLocation(
                        for: command,
                        storage: storage,
                        selection: textView.selectedRange()
                      ) else { return true }
                textView.setSelectedRange(location.selection)
                textView.scrollRangeToVisible(location.scrollRange)
                return true
            case let .focusSection(id, scrollPosition):
                guard let storage = textView.textStorage,
                      let location = VIMarkdownTextEditing.sectionLocation(
                        id: id,
                        storage: storage
                ) else { return true }
                clearSearchHighlight(in: textView)
                textView.setSelectedRange(location.selection)
                scroll(
                    location.scrollRange,
                    to: scrollPosition,
                    in: textView
                )
                return true
            case let .search(query, options):
                guard let storage = textView.textStorage else { return true }
                clearSearchHighlight(in: textView)
                searchOptions = options
                searchRanges = VIMarkdownTextEditing.searchRanges(
                    query: query,
                    options: options,
                    storage: storage
                )
                currentSearchIndex = searchRanges.firstIndex {
                    $0.location >= textView.selectedRange().location
                }
                if currentSearchIndex == nil, options.wraps, !searchRanges.isEmpty {
                    currentSearchIndex = 0
                }
                state.updateSearchResult(query: query, count: searchRanges.count, index: currentSearchIndex)
                showCurrentSearchResult(in: textView)
                return true
            case .focusNextSearchResult:
                moveSearchResult(offset: 1, in: textView)
                return true
            case .focusPreviousSearchResult:
                moveSearchResult(offset: -1, in: textView)
                return true
            case .clearSearchHighlight:
                clearSearchHighlight(in: textView)
                return true
            default:
                return false
            }
        }

        private func moveSearchResult(offset: Int, in textView: NSTextView) {
            guard !searchRanges.isEmpty else { return }
            let proposed = (currentSearchIndex ?? (offset > 0 ? -1 : searchRanges.count)) + offset
            if searchOptions.wraps {
                currentSearchIndex = (proposed % searchRanges.count + searchRanges.count) % searchRanges.count
            } else {
                currentSearchIndex = min(max(proposed, 0), searchRanges.count - 1)
            }
            state.updateSearchResult(
                query: state.searchQuery,
                count: searchRanges.count,
                index: currentSearchIndex
            )
            showCurrentSearchResult(in: textView)
        }

        private func showCurrentSearchResult(in textView: NSTextView) {
            guard let storage = textView.textStorage,
                  let currentSearchIndex,
                  searchRanges.indices.contains(currentSearchIndex) else { return }
            clearSearchHighlight(in: textView)
            let range = searchRanges[currentSearchIndex]
            guard NSMaxRange(range) <= storage.length else { return }
            let palette = VIMarkdownNativeStyle.palette(
                theme: state.theme,
                dark: textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            )
            storage.addAttribute(
                .backgroundColor,
                value: VIMarkdownNativeStyle.color(searchOptions.highlightColor ?? palette.searchHighlight),
                range: range
            )
            highlightedSearchRange = range
            textView.setSelectedRange(NSRange(location: range.location, length: 0))
            scroll(range, to: searchOptions.scrollPosition, in: textView)
            textView.needsDisplay = true
            guard let delay = searchOptions.automaticHighlightRemovalDelay, delay >= 0 else { return }
            let item = DispatchWorkItem { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.clearSearchHighlight(in: textView)
            }
            searchClearWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }

        private func scroll(
            _ range: NSRange,
            to position: VIMarkdownScrollPosition,
            in textView: NSTextView
        ) {
            guard let storage = textView.textStorage,
                  range.location >= 0,
                  NSMaxRange(range) <= storage.length else { return }
            let revision = navigationScrollRevision
            let documentRevision = state.revision
            let expectedStorage = storage

            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView,
                      self.navigationScrollRevision == revision,
                      self.state.revision == documentRevision,
                      textView.textStorage === expectedStorage,
                      range.location >= 0,
                      NSMaxRange(range) <= expectedStorage.length else { return }

                // TextKit 2 lays out around the viewport lazily. Bring a
                // distant result into the viewport first, but only after
                // confirming this is still the newest navigation request.
                textView.scrollRangeToVisible(range)

                DispatchQueue.main.async { [weak self, weak textView] in
                    guard let self, let textView,
                          self.navigationScrollRevision == revision,
                          self.state.revision == documentRevision,
                          textView.textStorage === expectedStorage,
                          range.location >= 0,
                          NSMaxRange(range) <= expectedStorage.length,
                          let scrollView = textView.enclosingScrollView else { return }
                    self.align(
                        range,
                        to: position,
                        in: textView,
                        scrollView: scrollView
                    )
                }
            }
        }

        private func align(
            _ range: NSRange,
            to position: VIMarkdownScrollPosition,
            in textView: NSTextView,
            scrollView: NSScrollView
        ) {
            guard let layoutManager = textView.textLayoutManager,
                  let contentManager = layoutManager.textContentManager,
                  let startLocation = contentManager.location(
                    contentManager.documentRange.location,
                    offsetBy: range.location
                  ), let endLocation = contentManager.location(
                    startLocation,
                    offsetBy: range.length
                  ), let layoutRange = NSTextRange(
                    location: startLocation,
                    end: endLocation
                  ) else {
                textView.scrollRangeToVisible(range)
                return
            }
            layoutManager.ensureLayout(for: layoutRange)
            textView.layoutSubtreeIfNeeded()
            var targetRect = CGRect.null
            layoutManager.enumerateTextSegments(
                in: layoutRange,
                type: .standard,
                options: [.rangeNotRequired]
            ) { _, segmentFrame, _, _ in
                targetRect = targetRect.union(segmentFrame)
                return true
            }
            guard !targetRect.isNull, !targetRect.isInfinite else {
                textView.scrollRangeToVisible(range)
                return
            }
            targetRect = targetRect.offsetBy(
                dx: textView.textContainerOrigin.x,
                dy: textView.textContainerOrigin.y
            )
            let clipView = scrollView.contentView
            let documentRect = clipView.documentRect
            let minimumY = documentRect.minY
            let maximumY = max(
                documentRect.maxY - clipView.bounds.height,
                minimumY
            )
            let targetY = VIMarkdownScrollGeometry.verticalOffset(
                targetRect: targetRect,
                viewportHeight: clipView.bounds.height,
                position: position,
                minimumOffset: minimumY,
                maximumOffset: maximumY
            )
            var proposedBounds = clipView.bounds
            proposedBounds.origin.y = targetY
            let constrainedBounds = clipView.constrainBoundsRect(proposedBounds)
            clipView.scroll(to: constrainedBounds.origin)
            scrollView.reflectScrolledClipView(clipView)
        }

        private func clearSearchHighlight(in textView: NSTextView) {
            searchClearWorkItem?.cancel()
            searchClearWorkItem = nil
            guard let storage = textView.textStorage,
                  let range = highlightedSearchRange else { return }
            highlightedSearchRange = nil
            let length = min(range.length, max(storage.length - range.location, 0))
            guard range.location < storage.length, length > 0 else { return }
            projection(for: textView).applyVisualStyles(
                to: storage,
                range: NSRange(location: range.location, length: length)
            )
            textView.needsDisplay = true
        }

        private func performAttachmentEdit(
            _ edit: VIMarkdownAttachmentEdit,
            in textView: NSTextView
        ) {
            guard !textView.hasMarkedText(),
                  let storage = textView.textStorage,
                  let updatedDocument = state.document.applying(edit) else { return }
            let beforeValue = NSAttributedString(attributedString: storage)
            let beforeDocument = state.document
            let beforeSelection = textView.selectedRange()
            let beforeOrigin = textView.enclosingScrollView?.contentView.bounds.origin
            textView.breakUndoCoalescing()

            state.replaceDocumentFromNativeEditing(updatedDocument)
            applyProjection(
                to: textView,
                theme: state.theme,
                fontScale: state.fontScale
            )

            let afterValue = NSAttributedString(attributedString: storage)
            let afterSelection = textView.selectedRange()
            let transaction = VIMarkdownTextTransaction(
                actionName: edit.actionName(localization: state.localization),
                before: .init(
                    range: NSRange(location: 0, length: afterValue.length),
                    attributedSlice: beforeValue,
                    document: beforeDocument,
                    selection: beforeSelection
                ),
                after: .init(
                    range: NSRange(location: 0, length: beforeValue.length),
                    attributedSlice: afterValue,
                    document: updatedDocument,
                    selection: afterSelection
                )
            )
            registerUndo(
                target: transaction.before,
                inverse: transaction.after,
                targetOrigin: beforeOrigin,
                inverseOrigin: textView.enclosingScrollView?.contentView.bounds.origin,
                actionName: transaction.actionName,
                in: textView
            )
            updateUndoState(textView)
        }

        private func performUndo(in textView: NSTextView, redo: Bool) {
            let revision = state.revision
            if redo {
                textView.undoManager?.redo()
            } else {
                textView.undoManager?.undo()
            }
            if state.revision == revision, !textView.hasMarkedText() {
                syncDocument(from: textView)
            }
            syncTypingAttributes(in: textView)
        }

        private func toggleTypingAttribute(
            for command: VIMarkdownEditorCommand,
            in textView: NSTextView
        ) {
            let key: NSAttributedString.Key
            switch command {
            case .toggleStrong: key = .viStrong
            case .toggleEmphasis: key = .viEmphasis
            case .toggleStrikethrough: key = .viStrikethrough
            default: return
            }
            var attributes = textView.typingAttributes
            if attributes[key] == nil {
                attributes[key] = true
            } else {
                attributes.removeValue(forKey: key)
            }
            attributes[.font] = VIMarkdownNativeStyle.inlineFont(
                strong: attributes[.viStrong] != nil,
                emphasis: attributes[.viEmphasis] != nil,
                theme: state.theme,
                scale: state.fontScale
            )
            if attributes[.viStrikethrough] != nil {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            } else {
                attributes.removeValue(forKey: .strikethroughStyle)
            }
            textView.typingAttributes = attributes
        }

        private func performFormattingCommand(
            _ command: VIMarkdownEditorCommand,
            in textView: NSTextView
        ) {
            guard let storage = textView.textStorage else { return }
            let before = NSAttributedString(attributedString: storage)
            let beforeDocument = state.document
            let beforeSelection = textView.selectedRange()
            let beforeOrigin = textView.enclosingScrollView?.contentView.bounds.origin
            textView.breakUndoCoalescing()
            isApplyingProjection = true
            guard let edit = VIMarkdownTextEditing.perform(
                command,
                storage: storage,
                selection: beforeSelection,
                localization: state.localization
            ) else {
                isApplyingProjection = false
                return
            }
            projection(for: textView).applyVisualStyles(to: storage, range: edit.affectedRange)
            textView.setSelectedRange(edit.selection)
            restoreScrollOrigin(beforeOrigin, in: textView)
            isApplyingProjection = false
            let afterDocument = projection(for: textView).makeDocument(from: storage)
            state.replaceDocumentFromNativeEditing(afterDocument)
            lastAppliedRevision = state.revision
            let transaction = VIMarkdownTextTransaction(
                actionName: edit.actionName,
                before: .init(
                    range: edit.affectedRange,
                    attributedSlice: before.attributedSubstring(from: edit.affectedRange),
                    document: beforeDocument,
                    selection: beforeSelection
                ),
                after: .init(
                    range: edit.affectedRange,
                    attributedSlice: storage.attributedSubstring(from: edit.affectedRange),
                    document: afterDocument,
                    selection: edit.selection
                )
            )
            registerUndo(
                target: transaction.before,
                inverse: transaction.after,
                targetOrigin: beforeOrigin,
                inverseOrigin: textView.enclosingScrollView?.contentView.bounds.origin,
                actionName: transaction.actionName,
                in: textView
            )
        }

        private func syncDocument(from textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let document = projection(for: textView).makeDocument(from: storage)
            state.replaceDocumentFromNativeEditing(document)
            lastAppliedRevision = state.revision
        }

        private func registerUndo(
            target: VIMarkdownTextTransaction.Snapshot,
            inverse: VIMarkdownTextTransaction.Snapshot,
            targetOrigin: NSPoint?,
            inverseOrigin: NSPoint?,
            actionName: String,
            in textView: NSTextView
        ) {
            guard let undoManager = textView.undoManager else { return }
            undoManager.registerUndo(withTarget: self) { [weak textView] coordinator in
                guard let textView else { return }
                coordinator.restore(
                    snapshot: target,
                    scrollOrigin: targetOrigin,
                    in: textView
                )
                coordinator.registerUndo(
                    target: inverse,
                    inverse: target,
                    targetOrigin: inverseOrigin,
                    inverseOrigin: targetOrigin,
                    actionName: actionName,
                    in: textView
                )
            }
            undoManager.setActionName(actionName)
        }

        private func restore(
            snapshot: VIMarkdownTextTransaction.Snapshot,
            scrollOrigin: NSPoint?,
            in textView: NSTextView
        ) {
            guard let storage = textView.textStorage else { return }
            isApplyingProjection = true
            storage.replaceCharacters(in: snapshot.range, with: snapshot.attributedSlice)
            textView.setSelectedRange(clamped(snapshot.selection, length: storage.length))
            restoreScrollOrigin(scrollOrigin, in: textView)
            isApplyingProjection = false
            textView.needsDisplay = true
            state.replaceDocumentFromNativeEditing(snapshot.document)
            lastAppliedRevision = state.revision
            updateUndoState(textView)
        }

        private func restoreScrollOrigin(_ origin: NSPoint?, in textView: NSTextView) {
            guard let origin, let scrollView = textView.enclosingScrollView else { return }
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        private func clamped(_ selection: NSRange, length: Int) -> NSRange {
            let location = min(max(selection.location, 0), length)
            return NSRange(
                location: location,
                length: min(max(selection.length, 0), length - location)
            )
        }

        private func applyProjection(
            to textView: NSTextView,
            theme: VIMarkdownTheme,
            fontScale: Double,
            resetsUndoHistory: Bool = false
        ) {
            navigationScrollRevision &+= 1
            guard let storage = textView.textStorage else { return }
            let selection = resetsUndoHistory ? NSRange(location: 0, length: 0) : textView.selectedRange()
            let origin = resetsUndoHistory ? NSPoint.zero : textView.enclosingScrollView?.contentView.bounds.origin
            let projection = VIMarkdownAttributedProjection(
                theme: theme,
                fontScale: fontScale,
                darkAppearance: textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua,
                contentWidth: contentWidth(for: textView),
                showsTaskCheckboxes: state.showsTaskCheckboxes,
                localization: state.localization,
                customFormats: state.customFormats
            )
            if let nativeTextView = textView as? VIMarkdownNativeTextView {
                nativeTextView.decorationTheme = theme
                nativeTextView.decorationFontScale = fontScale
            }
            isApplyingProjection = true
            storage.setAttributedString(projection.makeAttributedString(from: state.document))
            textView.setSelectedRange(NSRange(
                location: min(selection.location, storage.length),
                length: min(selection.length, max(storage.length - min(selection.location, storage.length), 0))
            ))
            if let origin { textView.enclosingScrollView?.contentView.scroll(to: origin) }
            textView.backgroundColor = VIMarkdownNativeStyle.color(
                VIMarkdownNativeStyle.palette(
                    theme: theme,
                    dark: textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ).background
            )
            textView.needsDisplay = true
            isApplyingProjection = false
            lastAppliedRevision = state.revision
            lastTheme = theme
            lastFontScale = fontScale
            lastDarkAppearance = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            lastContentWidth = contentWidth(for: textView)
            lastShowsTaskCheckboxes = state.showsTaskCheckboxes
            lastPresentationRevision = state.presentationRevision
            if resetsUndoHistory {
                textView.undoManager?.removeAllActions()
            }
            syncTypingAttributes(in: textView)
            updateUndoState(textView)
        }

        private func applyVisualProjection(
            to textView: NSTextView,
            theme: VIMarkdownTheme,
            fontScale: Double
        ) {
            guard let storage = textView.textStorage else { return }
            let selection = textView.selectedRange()
            let origin = textView.enclosingScrollView?.contentView.bounds.origin
            if let nativeTextView = textView as? VIMarkdownNativeTextView {
                nativeTextView.decorationTheme = theme
                nativeTextView.decorationFontScale = fontScale
            }
            isApplyingProjection = true
            let projection = VIMarkdownAttributedProjection(
                theme: theme,
                fontScale: fontScale,
                darkAppearance: textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua,
                contentWidth: contentWidth(for: textView),
                showsTaskCheckboxes: state.showsTaskCheckboxes,
                localization: state.localization,
                customFormats: state.customFormats
            )
            projection.refreshNativeAttachments(in: storage)
            projection.applyVisualStyles(
                to: storage,
                range: NSRange(location: 0, length: storage.length)
            )
            textView.setSelectedRange(clamped(selection, length: storage.length))
            restoreScrollOrigin(origin, in: textView)
            textView.backgroundColor = VIMarkdownNativeStyle.color(
                VIMarkdownNativeStyle.palette(
                    theme: theme,
                    dark: textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ).background
            )
            textView.needsDisplay = true
            isApplyingProjection = false
            lastAppliedRevision = state.revision
            lastTheme = theme
            lastFontScale = fontScale
            lastDarkAppearance = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            lastContentWidth = contentWidth(for: textView)
            lastShowsTaskCheckboxes = state.showsTaskCheckboxes
            syncTypingAttributes(in: textView)
            updateUndoState(textView)
        }

        private func syncTypingAttributes(in textView: NSTextView) {
            guard !textView.hasMarkedText(), textView.selectedRange().length == 0,
                  let storage = textView.textStorage else { return }
            guard storage.length > 0 else {
                let palette = VIMarkdownNativeStyle.palette(
                    theme: state.theme,
                    dark: textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                )
                textView.typingAttributes = [
                    .font: VIMarkdownNativeStyle.bodyFont(theme: state.theme, scale: state.fontScale),
                    .foregroundColor: VIMarkdownNativeStyle.color(palette.text),
                    .paragraphStyle: VIMarkdownNativeStyle.paragraphStyle(
                        kind: .paragraph,
                        theme: state.theme,
                        scale: state.fontScale
                    ),
                ]
                return
            }
            let location = min(textView.selectedRange().location, storage.length - 1)
            var attributes = storage.attributes(at: location, effectiveRange: nil)
            let wasProtected = attributes[.viProtected] != nil
            for key in [
                NSAttributedString.Key.viProtected,
                .viRawSource,
                .viGeneratedPrefix,
                .viListCheckbox,
                .viListNumber,
                .viListItemID,
                .viTaskCheckboxHitTarget,
                .viInlineNodeID,
                .viContentKind,
                .viImageSource,
                .viImageTitle,
                .viImageAlt,
                .viMathLatex,
                .viMathDisplay,
                .viTableHeader,
                .attachment,
            ] {
                attributes.removeValue(forKey: key)
            }
            if wasProtected {
                for key in [
                    NSAttributedString.Key.viBlockID,
                    .viBlockKind,
                    .viHeadingLevel,
                    .viCodeLanguage,
                ] {
                    attributes.removeValue(forKey: key)
                }
            }
            textView.typingAttributes = attributes
        }

        private func drainPendingCommands(in textView: NSTextView) {
            guard !textView.hasMarkedText(), !pendingCommands.isEmpty else { return }
            let commands = pendingCommands
            pendingCommands.removeAll()
            for command in commands {
                state.commandHandler?(command)
            }
        }

        private func projection(for textView: NSTextView) -> VIMarkdownAttributedProjection {
            VIMarkdownAttributedProjection(
                theme: state.theme,
                fontScale: state.fontScale,
                darkAppearance: textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua,
                contentWidth: contentWidth(for: textView),
                showsTaskCheckboxes: state.showsTaskCheckboxes,
                localization: state.localization,
                customFormats: state.customFormats
            )
        }

        private func contentWidth(for textView: NSTextView) -> CGFloat {
            let viewportWidth = textView.enclosingScrollView?.contentView.bounds.width
                ?? textView.bounds.width
            let width = viewportWidth - textView.textContainerInset.width * 2
            return width >= 120 ? width : 560
        }

        private func updateUndoState(_ textView: NSTextView) {
            state.updateUndoState(
                canUndo: textView.undoManager?.canUndo ?? false,
                canRedo: textView.undoManager?.canRedo ?? false
            )
        }
    }
}
#endif
