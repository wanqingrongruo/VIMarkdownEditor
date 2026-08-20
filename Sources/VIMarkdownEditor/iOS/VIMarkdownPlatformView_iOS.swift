#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VIMarkdownEditorCore

@MainActor
final class VIMarkdownDecoratedLayoutFragment: NSTextLayoutFragment {
    private let decorationKind: VIMarkdownBlockDecorationKind?
    private let blockStartOffset: Int?
    private let blockEndOffset: Int?
    private weak var contentManager: NSTextContentManager?
    private let styleProvider: () -> (
        fill: UIColor,
        accent: UIColor,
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
            fill: UIColor,
            accent: UIColor,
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
final class VIMarkdownNativeTextView: UITextView {
    var decorationTheme: VIMarkdownTheme = .paper
    var decorationFontScale = 1.0
}

struct VIMarkdownPlatformView: UIViewRepresentable {
    let state: VIMarkdownEditorState
    let mode: VIMarkdownEditorMode
    let theme: VIMarkdownTheme
    let fontScale: Double
    let showsTaskCheckboxes: Bool

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }

    func makeUIView(context: Context) -> UITextView {
        let textView = VIMarkdownNativeTextView(usingTextLayoutManager: true)
        textView.delegate = context.coordinator
        // All formatting must flow through semantic editor commands. Allowing the
        // system rich-text UI would create visual-only attributes that cannot be
        // represented by VIMarkdownDocument or exported as Markdown.
        textView.allowsEditingTextAttributes = false
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.textContainerInset = UIEdgeInsets(top: 20, left: 18, bottom: 28, right: 18)
        textView.adjustsFontForContentSizeCategory = true
        textView.pasteDelegate = context.coordinator
        textView.pasteConfiguration = UIPasteConfiguration(
            acceptableTypeIdentifiers: [
                UTType.plainText.identifier,
                UTType.rtf.identifier,
                UTType.html.identifier,
            ]
        )
        context.coordinator.install(in: textView, theme: theme, fontScale: fontScale)
        applyMode(to: textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.update(state: state)
        applyMode(to: textView)
        context.coordinator.applyExternalStateIfNeeded(to: textView, theme: theme, fontScale: fontScale)
    }

    static func dismantleUIView(_ textView: UITextView, coordinator: Coordinator) {
        coordinator.dismantle(from: textView)
    }

    private func applyMode(to textView: UITextView) {
        textView.isEditable = mode == .editing
        textView.isSelectable = true
        if mode == .readOnly, textView.isFirstResponder {
            textView.resignFirstResponder()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UITextPasteDelegate, UIGestureRecognizerDelegate, @preconcurrency NSTextLayoutManagerDelegate {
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
        private var pendingPasteContext: PendingPasteContext?
        private weak var taskTapRecognizer: UITapGestureRecognizer?
        private weak var installedTextView: UITextView?

        private struct PendingPasteContext {
            var token: String
            var state: VIMarkdownEditorState
            var revision: UInt64
            var selection: NSRange
            var rejected = false
        }

        init(state: VIMarkdownEditorState) {
            self.state = state
        }

        func install(in textView: UITextView, theme: VIMarkdownTheme, fontScale: Double) {
            installedTextView = textView
            textView.textLayoutManager?.delegate = self
            let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleTaskTap(_:)))
            tapRecognizer.delegate = self
            tapRecognizer.cancelsTouchesInView = true
            textView.addGestureRecognizer(tapRecognizer)
            taskTapRecognizer = tapRecognizer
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
            pendingPasteContext = nil
            lastAppliedRevision = .max
            lastTheme = nil
            lastFontScale = nil
            lastDarkAppearance = nil
            lastContentWidth = nil
            lastShowsTaskCheckboxes = nil
            lastPresentationRevision = .max
        }

        func applyExternalStateIfNeeded(
            to textView: UITextView,
            theme: VIMarkdownTheme,
            fontScale: Double
        ) {
            installCommandHandler(textView)
            let darkAppearance = textView.traitCollection.userInterfaceStyle == .dark
            let documentChanged = lastAppliedRevision != state.revision
            let taskMarkersChanged = lastShowsTaskCheckboxes != state.showsTaskCheckboxes
            let presentationChanged = lastPresentationRevision != state.presentationRevision
            let visualsChanged = lastTheme != theme
                    || lastFontScale != fontScale
                    || lastDarkAppearance != darkAppearance
                    || lastContentWidth != contentWidth(for: textView)
            let needsProjection = documentChanged || taskMarkersChanged || presentationChanged || visualsChanged
            guard needsProjection else { return }
            guard textView.markedTextRange == nil else {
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

        func dismantle(from textView: UITextView) {
            state.commandHandler = nil
            state.attachmentEditHandler = nil
            searchClearWorkItem?.cancel()
            navigationScrollRevision &+= 1
            pendingPasteContext = nil
            if let taskTapRecognizer {
                textView.removeGestureRecognizer(taskTapRecognizer)
            }
            taskTapRecognizer = nil
            textView.textLayoutManager?.delegate = nil
            installedTextView = nil
            textView.pasteDelegate = nil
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
                    dark: textView.traitCollection.userInterfaceStyle == .dark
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
                        textView.bounds.width
                            - textView.textContainerInset.left
                            - textView.textContainerInset.right,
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
                  textView.textStorage.length > 0,
                  let contentManager = layoutManager.textContentManager else { return (nil, nil, nil) }
            let offset = contentManager.offset(
                from: contentManager.documentRange.location,
                to: location
            )
            let index = min(max(offset, 0), textView.textStorage.length - 1)
            var blockRange = NSRange(location: 0, length: 0)
            _ = textView.textStorage.attribute(
                .viBlockID,
                at: index,
                longestEffectiveRange: &blockRange,
                in: NSRange(location: 0, length: textView.textStorage.length)
            )
            let blockStartOffset = blockRange.length > 0 ? blockRange.location : nil
            let blockEndOffset = blockRange.length > 0 ? NSMaxRange(blockRange) : nil
            if textView.textStorage.attribute(.viContentKind, at: index, effectiveRange: nil) as? String
                == VIProjectedContentKind.image.rawValue {
                return (.image, blockStartOffset, blockEndOffset)
            }
            let rawKind = textView.textStorage.attribute(.viBlockKind, at: index, effectiveRange: nil) as? String
            switch rawKind.flatMap(VIBlockProjectionKind.init(rawValue:)) {
            case .codeBlock?: return (.code, blockStartOffset, blockEndOffset)
            case .blockQuote?: return (.quote, blockStartOffset, blockEndOffset)
            case .rawHTML?, .unsupported?, .custom?:
                return (.webContent, blockStartOffset, blockEndOffset)
            default: return (nil, nil, nil)
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            guard state.mode == .editing,
                  let textView = gestureRecognizer.view as? UITextView,
                  textView.markedTextRange == nil else { return false }
            let point = touch.location(in: textView)
            return taskCheckboxLocation(at: point, in: textView) != nil
                || attachmentTarget(at: point, in: textView) != nil
        }

        @objc private func handleTaskTap(_ gestureRecognizer: UITapGestureRecognizer) {
            guard state.mode == .editing,
                  gestureRecognizer.state == .ended,
                  let textView = gestureRecognizer.view as? UITextView,
                  textView.isEditable,
                  textView.markedTextRange == nil else { return }
            let point = gestureRecognizer.location(in: textView)
            if let location = taskCheckboxLocation(at: point, in: textView) {
                performTaskToggle(at: location, in: textView)
                return
            }
            if let target = attachmentTarget(at: point, in: textView) {
                textView.resignFirstResponder()
                state.beginAttachmentEditing(target)
            }
        }

        private func taskCheckboxLocation(at point: CGPoint, in textView: UITextView) -> Int? {
            guard let position = textView.closestPosition(to: point) else { return nil }
            let proposed = textView.offset(from: textView.beginningOfDocument, to: position)
            guard let range = VIMarkdownTextEditing.taskCheckboxRange(
                at: proposed,
                storage: textView.attributedText
            ), let start = textView.position(
                from: textView.beginningOfDocument,
                offset: range.location
            ), let end = textView.position(from: start, offset: range.length),
               let textRange = textView.textRange(from: start, to: end) else { return nil }
            let hitRect = textView.firstRect(for: textRange).insetBy(dx: -8, dy: -5)
            return hitRect.contains(point) ? range.location : nil
        }

        private func attachmentTarget(
            at point: CGPoint,
            in textView: UITextView
        ) -> VIMarkdownAttachmentTarget? {
            guard textView.textStorage.length > 0,
                  let position = textView.closestPosition(to: point) else { return nil }
            let proposed = textView.offset(from: textView.beginningOfDocument, to: position)
            let candidates = [proposed, proposed - 1]
            for index in candidates where index >= 0 && index < textView.textStorage.length {
                let attributes = textView.textStorage.attributes(at: index, effectiveRange: nil)
                guard attributes[.attachment] is NSTextAttachment,
                      let contentKind = attributes[.viContentKind] as? String,
                      let start = textView.position(from: textView.beginningOfDocument, offset: index),
                      let end = textView.position(from: start, offset: 1),
                      let range = textView.textRange(from: start, to: end),
                      textView.firstRect(for: range).insetBy(dx: -6, dy: -6).contains(point) else {
                    continue
                }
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

        func textPasteConfigurationSupporting(
            _ textPasteConfigurationSupporting: UITextPasteConfigurationSupporting,
            transform item: UITextPasteItem
        ) {
            guard state.mode == .editing,
                  let textView = textPasteConfigurationSupporting as? UITextView,
                  textView.markedTextRange == nil else {
                item.setNoResult()
                return
            }
            let expectedState = state
            let expectedRevision = state.revision
            let expectedSelection = textView.selectedRange
            let context: PendingPasteContext
            if let existing = pendingPasteContext,
               existing.state === expectedState,
               existing.revision == expectedRevision,
               existing.selection == expectedSelection,
               !existing.rejected {
                context = existing
            } else {
                context = PendingPasteContext(
                    token: UUID().uuidString,
                    state: expectedState,
                    revision: expectedRevision,
                    selection: expectedSelection
                )
                pendingPasteContext = context
            }
            let provider = item.itemProvider
            let supportedTypes = [UTType.plainText, .rtf, .html]
            guard let type = supportedTypes.first(where: {
                provider.hasItemConformingToTypeIdentifier($0.identifier)
            }) else {
                item.setNoResult()
                return
            }

            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) {
                [weak self, weak textView] data, _ in
                guard let data,
                      let source = Self.attributedPasteSource(from: data, type: type),
                      let sanitized = VIMarkdownPasteSanitizer.sanitize(
                        VIMarkdownPastePayload(value: source),
                        inheriting: [:]
                      ) else {
                    item.setNoResult()
                    return
                }
                DispatchQueue.main.async {
                    guard let self, let textView,
                          self.state === expectedState,
                          self.state.revision == expectedRevision,
                          self.state.mode == .editing,
                          textView.selectedRange == expectedSelection,
                          textView.markedTextRange == nil,
                          self.pendingPasteContext?.token == context.token else {
                        item.setNoResult()
                        return
                    }
                    item.setResult(attributedString: NSAttributedString(
                        string: sanitized.string,
                        attributes: [.viPasteSessionToken: context.token]
                    ))
                }
            }
        }

        func textPasteConfigurationSupporting(
            _ textPasteConfigurationSupporting: UITextPasteConfigurationSupporting,
            combineItemAttributedStrings itemStrings: [NSAttributedString],
            for textRange: UITextRange
        ) -> NSAttributedString {
            let combined = itemStrings.map(\.string).joined(separator: "\n")
            let tokens = Set(itemStrings.compactMap { item -> String? in
                guard item.length > 0 else { return nil }
                return item.attribute(.viPasteSessionToken, at: 0, effectiveRange: nil) as? String
            })
            guard state.mode == .editing,
                  let textView = textPasteConfigurationSupporting as? UITextView,
                  textView.markedTextRange == nil,
                  tokens.count == 1,
                  let token = tokens.first,
                  var context = pendingPasteContext,
                  context.token == token,
                  context.state === state,
                  context.revision == state.revision,
                  context.selection == textView.selectedRange else {
                pendingPasteContext?.rejected = true
                return NSAttributedString(string: combined)
            }
            let location = textView.offset(from: textView.beginningOfDocument, to: textRange.start)
            let end = textView.offset(from: textView.beginningOfDocument, to: textRange.end)
            let replacementRange = NSRange(location: location, length: max(end - location, 0))
            guard let sanitized = VIMarkdownPasteSanitizer.sanitize(
                VIMarkdownPastePayload(value: NSAttributedString(string: combined)),
                inheriting: textView.typingAttributes
            ), VIMarkdownPastePlacementPolicy.canInsert(
                sanitized,
                replacing: replacementRange,
                in: textView.attributedText
            ) else {
                context.rejected = true
                pendingPasteContext = context
                return NSAttributedString(
                    string: combined,
                    attributes: [.viPasteSessionToken: token]
                )
            }
            let result = NSMutableAttributedString(attributedString: sanitized)
            result.addAttribute(
                .viPasteSessionToken,
                value: token,
                range: NSRange(location: 0, length: result.length)
            )
            return result
        }

        func textPasteConfigurationSupporting(
            _ textPasteConfigurationSupporting: UITextPasteConfigurationSupporting,
            performPasteOf attributedString: NSAttributedString,
            to textRange: UITextRange
        ) -> UITextRange {
            guard let textView = textPasteConfigurationSupporting as? UITextView else {
                pendingPasteContext = nil
                return textRange
            }
            defer { pendingPasteContext = nil }
            let token = attributedString.length > 0
                ? attributedString.attribute(.viPasteSessionToken, at: 0, effectiveRange: nil) as? String
                : nil
            guard let token,
                  let context = pendingPasteContext,
                  context.token == token,
                  !context.rejected,
                  context.state === state,
                  context.revision == state.revision,
                  state.mode == .editing,
                  context.selection == textView.selectedRange,
                  textView.markedTextRange == nil else { return textRange }

            let location = textView.offset(from: textView.beginningOfDocument, to: textRange.start)
            let end = textView.offset(from: textView.beginningOfDocument, to: textRange.end)
            let replacementRange = NSRange(location: location, length: max(end - location, 0))
            guard let sanitized = VIMarkdownPasteSanitizer.sanitize(
                VIMarkdownPastePayload(value: attributedString),
                inheriting: textView.typingAttributes
            ), VIMarkdownPastePlacementPolicy.canInsert(
                sanitized,
                replacing: replacementRange,
                in: textView.attributedText
            ) else { return textRange }

            let start = textRange.start
            textView.replace(textRange, withText: sanitized.string)
            guard let insertionEnd = textView.position(
                from: start,
                offset: sanitized.string.utf16.count
            ) else { return textRange }
            return textView.textRange(from: start, to: insertionEnd) ?? textRange
        }

        nonisolated private static func attributedPasteSource(
            from data: Data,
            type: UTType
        ) -> NSAttributedString? {
            guard data.count <= VIMarkdownPasteSanitizer.maximumEncodedDataLength else {
                return nil
            }
            if type == .plainText {
                if let value = String(data: data, encoding: .utf8) {
                    return NSAttributedString(string: value)
                }
                if let value = String(data: data, encoding: .utf16) {
                    return NSAttributedString(string: value)
                }
                return nil
            }
            if type == .html {
                return VIMarkdownPasteSanitizer.plainText(fromHTMLData: data)
            }
            return try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            )
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplyingProjection, textView.markedTextRange == nil else { return }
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
            let projection = projection(for: textView)
            state.replaceDocumentFromNativeEditing(projection.makeDocument(from: textView.attributedText))
            lastAppliedRevision = state.revision
            textView.setNeedsDisplay()
            if hasPendingVisualProjection {
                hasPendingVisualProjection = false
                applyVisualProjection(to: textView, theme: state.theme, fontScale: state.fontScale)
                drainPendingCommands(in: textView)
                return
            }
            updateUndoState(textView)
            drainPendingCommands(in: textView)
        }

        private func normalizeTextualBlockBoundaries(in textView: UITextView) {
            let projection = projection(for: textView)
            isApplyingProjection = true
            let ranges = projection.normalizeTextualBlockBoundaries(in: textView.textStorage)
            for range in ranges {
                projection.applyVisualStyles(to: textView.textStorage, range: range)
            }
            isApplyingProjection = false
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            updateUndoState(textView)
            syncTypingAttributes(in: textView)
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            guard VIMarkdownProtectedRangePolicy.canReplace(range, in: textView.attributedText) else {
                return false
            }
            if text == "\n",
               textView.markedTextRange == nil,
               performHeadingReturn(in: textView, selection: range) {
                return false
            }
            return true
        }

        private func performHeadingReturn(in textView: UITextView, selection: NSRange) -> Bool {
            let storage = textView.textStorage
            let before = NSAttributedString(attributedString: storage)
            let beforeDocument = state.document
            let beforeSelection = textView.selectedRange
            let beforeOffset = textView.contentOffset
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
            textView.selectedRange = edit.selection
            textView.contentOffset = beforeOffset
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
                targetOffset: beforeOffset,
                inverseOffset: textView.contentOffset,
                actionName: transaction.actionName,
                in: textView
            )
            textView.setNeedsDisplay()
            updateUndoState(textView)
            return true
        }

        private func performTaskToggle(at location: Int, in textView: UITextView) {
            let storage = textView.textStorage
            let before = NSAttributedString(attributedString: storage)
            let beforeDocument = state.document
            let beforeSelection = textView.selectedRange
            let beforeOffset = textView.contentOffset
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
            textView.selectedRange = edit.selection
            textView.contentOffset = beforeOffset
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
                targetOffset: beforeOffset,
                inverseOffset: textView.contentOffset,
                actionName: transaction.actionName,
                in: textView
            )
            textView.setNeedsDisplay()
            updateUndoState(textView)
        }

        private func installCommandHandler(_ textView: UITextView) {
            state.attachmentEditHandler = { [weak self, weak textView] edit in
                guard let self, let textView, self.state.mode == .editing else { return }
                self.performAttachmentEdit(edit, in: textView)
            }
            state.commandHandler = { [weak self, weak textView] command in
                guard let self, let textView else { return }
                if self.performNavigationCommand(command, in: textView) { return }
                guard self.state.mode == .editing else { return }
                guard textView.markedTextRange == nil else {
                    self.pendingCommands.append(command)
                    return
                }
                if textView.selectedRange.length == 0 {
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
            in textView: UITextView
        ) -> Bool {
            let requiresStableComposition: Bool
            switch command {
            case .focusTask, .focusPreviousTask, .focusNextTask, .focusSection,
                 .search, .focusPreviousSearchResult, .focusNextSearchResult,
                 .clearSearchHighlight:
                requiresStableComposition = true
            default:
                return false
            }
            // A newer navigation command must win even when it has no target.
            // This prevents an already queued scroll from an older command from
            // moving the editor after a no-result search or highlight clear.
            navigationScrollRevision &+= 1
            guard !requiresStableComposition || textView.markedTextRange == nil else {
                pendingCommands.append(command)
                return true
            }

            switch command {
            case .focusTask, .focusPreviousTask, .focusNextTask:
                guard let location = VIMarkdownTextEditing.taskLocation(
                    for: command,
                    storage: textView.textStorage,
                    selection: textView.selectedRange
                ) else { return true }
                textView.selectedRange = location.selection
                textView.scrollRangeToVisible(location.scrollRange)
                DispatchQueue.main.async { [weak textView] in
                    guard let textView,
                          let position = textView.position(
                            from: textView.beginningOfDocument,
                            offset: location.selection.location
                          ) else { return }
                    textView.layoutIfNeeded()
                    let caret = textView.caretRect(for: position)
                    let minimumY = -textView.adjustedContentInset.top
                    let maximumY = max(
                        textView.contentSize.height
                            - textView.bounds.height
                            + textView.adjustedContentInset.bottom,
                        minimumY
                    )
                    let centeredY = textView.contentOffset.y
                        + caret.midY
                        - textView.bounds.height * 0.5
                    textView.setContentOffset(
                        CGPoint(
                            x: textView.contentOffset.x,
                            y: min(max(centeredY, minimumY), maximumY)
                        ),
                        animated: true
                    )
                }
                return true
            case let .focusSection(id, scrollPosition):
                guard let location = VIMarkdownTextEditing.sectionLocation(
                    id: id,
                    storage: textView.textStorage
                ) else { return true }
                clearSearchHighlight(in: textView)
                textView.selectedRange = location.selection
                scroll(
                    location.scrollRange,
                    to: scrollPosition,
                    in: textView
                )
                return true
            case let .search(query, options):
                clearSearchHighlight(in: textView)
                searchOptions = options
                searchRanges = VIMarkdownTextEditing.searchRanges(
                    query: query,
                    options: options,
                    storage: textView.textStorage
                )
                currentSearchIndex = searchRanges.firstIndex {
                    $0.location >= textView.selectedRange.location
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

        private func moveSearchResult(offset: Int, in textView: UITextView) {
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

        private func showCurrentSearchResult(in textView: UITextView) {
            guard let currentSearchIndex, searchRanges.indices.contains(currentSearchIndex) else { return }
            clearSearchHighlight(in: textView)
            let range = searchRanges[currentSearchIndex]
            guard NSMaxRange(range) <= textView.textStorage.length else { return }
            let palette = VIMarkdownNativeStyle.palette(
                theme: state.theme,
                dark: textView.traitCollection.userInterfaceStyle == .dark
            )
            textView.textStorage.addAttribute(
                .backgroundColor,
                value: VIMarkdownNativeStyle.color(searchOptions.highlightColor ?? palette.searchHighlight),
                range: range
            )
            highlightedSearchRange = range
            textView.selectedRange = NSRange(location: range.location, length: 0)
            scroll(range, to: searchOptions.scrollPosition, in: textView)
            textView.setNeedsDisplay()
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
            in textView: UITextView
        ) {
            guard range.location >= 0,
                  NSMaxRange(range) <= textView.textStorage.length else { return }
            let revision = navigationScrollRevision
            let documentRevision = state.revision
            let expectedStorage = textView.textStorage

            let align: @MainActor @Sendable () -> Void = { [weak self, weak textView] in
                guard let self, let textView,
                      self.navigationScrollRevision == revision,
                      self.state.revision == documentRevision,
                      textView.textStorage === expectedStorage,
                      range.location >= 0,
                      NSMaxRange(range) <= textView.textStorage.length else { return }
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
                textView.layoutIfNeeded()
                guard let start = textView.position(
                    from: textView.beginningOfDocument,
                    offset: range.location
                ), let end = textView.position(from: start, offset: range.length),
                   let textRange = textView.textRange(from: start, to: end) else { return }

                let visibleRect = textView.firstRect(for: textRange)
                guard !visibleRect.isNull, !visibleRect.isInfinite else { return }
                let insets = textView.adjustedContentInset
                let minimumY = -insets.top
                let maximumY = max(
                    textView.contentSize.height - textView.bounds.height + insets.bottom,
                    minimumY
                )
                let targetY = VIMarkdownScrollGeometry.verticalOffset(
                    targetRect: visibleRect,
                    viewportHeight: textView.bounds.height,
                    leadingInset: insets.top,
                    trailingInset: insets.bottom,
                    position: position,
                    minimumOffset: minimumY,
                    maximumOffset: maximumY
                )
                textView.setContentOffset(
                    CGPoint(x: textView.contentOffset.x, y: targetY),
                    animated: false
                )
            }
            DispatchQueue.main.async(execute: align)
            // Search is commonly submitted while the keyboard is still
            // dismissing. UIKit may adjust the scroll view again afterwards,
            // so align once more after that viewport transition settles.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: align)
        }

        private func clearSearchHighlight(in textView: UITextView) {
            searchClearWorkItem?.cancel()
            searchClearWorkItem = nil
            guard let range = highlightedSearchRange else { return }
            highlightedSearchRange = nil
            let length = min(range.length, max(textView.textStorage.length - range.location, 0))
            guard range.location < textView.textStorage.length, length > 0 else { return }
            projection(for: textView).applyVisualStyles(
                to: textView.textStorage,
                range: NSRange(location: range.location, length: length)
            )
            textView.setNeedsDisplay()
        }

        private func performAttachmentEdit(
            _ edit: VIMarkdownAttachmentEdit,
            in textView: UITextView
        ) {
            guard textView.markedTextRange == nil,
                  let updatedDocument = state.document.applying(edit) else { return }
            let beforeValue = NSAttributedString(attributedString: textView.attributedText)
            let beforeDocument = state.document
            let beforeSelection = textView.selectedRange
            let beforeOffset = textView.contentOffset

            state.replaceDocumentFromNativeEditing(updatedDocument)
            applyProjection(
                to: textView,
                theme: state.theme,
                fontScale: state.fontScale
            )

            let afterValue = NSAttributedString(attributedString: textView.attributedText)
            let afterSelection = textView.selectedRange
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
                targetOffset: beforeOffset,
                inverseOffset: textView.contentOffset,
                actionName: transaction.actionName,
                in: textView
            )
            updateUndoState(textView)
        }

        private func performUndo(in textView: UITextView, redo: Bool) {
            let revision = state.revision
            if redo {
                textView.undoManager?.redo()
            } else {
                textView.undoManager?.undo()
            }
            if state.revision == revision, textView.markedTextRange == nil {
                syncDocument(from: textView)
            }
            syncTypingAttributes(in: textView)
        }

        private func toggleTypingAttribute(
            for command: VIMarkdownEditorCommand,
            in textView: UITextView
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
            in textView: UITextView
        ) {
            let storage = textView.textStorage
            let before = NSAttributedString(attributedString: storage)
            let beforeDocument = state.document
            let beforeSelection = textView.selectedRange
            let beforeOffset = textView.contentOffset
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
            textView.selectedRange = edit.selection
            textView.contentOffset = beforeOffset
            isApplyingProjection = false
            let afterDocument = projection(for: textView).makeDocument(from: textView.attributedText)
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
                    attributedSlice: textView.attributedText.attributedSubstring(from: edit.affectedRange),
                    document: afterDocument,
                    selection: edit.selection
                )
            )
            registerUndo(
                target: transaction.before,
                inverse: transaction.after,
                targetOffset: beforeOffset,
                inverseOffset: textView.contentOffset,
                actionName: transaction.actionName,
                in: textView
            )
        }

        private func syncDocument(from textView: UITextView) {
            let document = projection(for: textView).makeDocument(from: textView.attributedText)
            state.replaceDocumentFromNativeEditing(document)
            lastAppliedRevision = state.revision
        }

        private func registerUndo(
            target: VIMarkdownTextTransaction.Snapshot,
            inverse: VIMarkdownTextTransaction.Snapshot,
            targetOffset: CGPoint,
            inverseOffset: CGPoint,
            actionName: String,
            in textView: UITextView
        ) {
            guard let undoManager = textView.undoManager else { return }
            undoManager.registerUndo(withTarget: self) { [weak textView] coordinator in
                guard let textView else { return }
                coordinator.restore(
                    snapshot: target,
                    contentOffset: targetOffset,
                    in: textView
                )
                coordinator.registerUndo(
                    target: inverse,
                    inverse: target,
                    targetOffset: inverseOffset,
                    inverseOffset: targetOffset,
                    actionName: actionName,
                    in: textView
                )
            }
            undoManager.setActionName(actionName)
        }

        private func restore(
            snapshot: VIMarkdownTextTransaction.Snapshot,
            contentOffset: CGPoint,
            in textView: UITextView
        ) {
            isApplyingProjection = true
            textView.textStorage.replaceCharacters(in: snapshot.range, with: snapshot.attributedSlice)
            textView.selectedRange = clamped(snapshot.selection, length: textView.textStorage.length)
            textView.contentOffset = contentOffset
            isApplyingProjection = false
            textView.setNeedsDisplay()
            state.replaceDocumentFromNativeEditing(snapshot.document)
            lastAppliedRevision = state.revision
            updateUndoState(textView)
        }

        private func clamped(_ selection: NSRange, length: Int) -> NSRange {
            let location = min(max(selection.location, 0), length)
            return NSRange(
                location: location,
                length: min(max(selection.length, 0), length - location)
            )
        }

        private func applyProjection(
            to textView: UITextView,
            theme: VIMarkdownTheme,
            fontScale: Double,
            resetsUndoHistory: Bool = false
        ) {
            navigationScrollRevision &+= 1
            let selection = resetsUndoHistory ? NSRange(location: 0, length: 0) : textView.selectedRange
            let offset = resetsUndoHistory ? CGPoint.zero : textView.contentOffset
            let projection = VIMarkdownAttributedProjection(
                theme: theme,
                fontScale: fontScale,
                darkAppearance: textView.traitCollection.userInterfaceStyle == .dark,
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
            textView.attributedText = projection.makeAttributedString(from: state.document)
            textView.selectedRange = NSRange(
                location: min(selection.location, textView.attributedText.length),
                length: min(selection.length, max(textView.attributedText.length - min(selection.location, textView.attributedText.length), 0))
            )
            textView.contentOffset = offset
            textView.backgroundColor = VIMarkdownNativeStyle.color(
                VIMarkdownNativeStyle.palette(theme: theme, dark: textView.traitCollection.userInterfaceStyle == .dark).background
            )
            textView.setNeedsDisplay()
            isApplyingProjection = false
            lastAppliedRevision = state.revision
            lastTheme = theme
            lastFontScale = fontScale
            lastDarkAppearance = textView.traitCollection.userInterfaceStyle == .dark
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
            to textView: UITextView,
            theme: VIMarkdownTheme,
            fontScale: Double
        ) {
            let selection = textView.selectedRange
            let offset = textView.contentOffset
            if let nativeTextView = textView as? VIMarkdownNativeTextView {
                nativeTextView.decorationTheme = theme
                nativeTextView.decorationFontScale = fontScale
            }
            isApplyingProjection = true
            let projection = VIMarkdownAttributedProjection(
                theme: theme,
                fontScale: fontScale,
                darkAppearance: textView.traitCollection.userInterfaceStyle == .dark,
                contentWidth: contentWidth(for: textView),
                showsTaskCheckboxes: state.showsTaskCheckboxes,
                localization: state.localization,
                customFormats: state.customFormats
            )
            projection.refreshNativeAttachments(in: textView.textStorage)
            projection.applyVisualStyles(
                to: textView.textStorage,
                range: NSRange(location: 0, length: textView.textStorage.length)
            )
            textView.selectedRange = clamped(selection, length: textView.textStorage.length)
            textView.contentOffset = offset
            textView.backgroundColor = VIMarkdownNativeStyle.color(
                VIMarkdownNativeStyle.palette(
                    theme: theme,
                    dark: textView.traitCollection.userInterfaceStyle == .dark
                ).background
            )
            textView.setNeedsDisplay()
            isApplyingProjection = false
            lastAppliedRevision = state.revision
            lastTheme = theme
            lastFontScale = fontScale
            lastDarkAppearance = textView.traitCollection.userInterfaceStyle == .dark
            lastContentWidth = contentWidth(for: textView)
            lastShowsTaskCheckboxes = state.showsTaskCheckboxes
            syncTypingAttributes(in: textView)
            updateUndoState(textView)
        }

        private func syncTypingAttributes(in textView: UITextView) {
            guard textView.markedTextRange == nil, textView.selectedRange.length == 0 else { return }
            let length = textView.textStorage.length
            guard length > 0 else {
                let palette = VIMarkdownNativeStyle.palette(
                    theme: state.theme,
                    dark: textView.traitCollection.userInterfaceStyle == .dark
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
            let location = min(textView.selectedRange.location, length - 1)
            var attributes = textView.textStorage.attributes(at: location, effectiveRange: nil)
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

        private func drainPendingCommands(in textView: UITextView) {
            guard textView.markedTextRange == nil, !pendingCommands.isEmpty else { return }
            let commands = pendingCommands
            pendingCommands.removeAll()
            for command in commands {
                state.commandHandler?(command)
            }
        }

        private func projection(for textView: UITextView) -> VIMarkdownAttributedProjection {
            VIMarkdownAttributedProjection(
                theme: state.theme,
                fontScale: state.fontScale,
                darkAppearance: textView.traitCollection.userInterfaceStyle == .dark,
                contentWidth: contentWidth(for: textView),
                showsTaskCheckboxes: state.showsTaskCheckboxes,
                localization: state.localization,
                customFormats: state.customFormats
            )
        }

        private func contentWidth(for textView: UITextView) -> CGFloat {
            let width = textView.bounds.width
                - textView.textContainerInset.left
                - textView.textContainerInset.right
            return width >= 120 ? width : 320
        }

        private func updateUndoState(_ textView: UITextView) {
            state.updateUndoState(
                canUndo: textView.undoManager?.canUndo ?? false,
                canRedo: textView.undoManager?.canRedo ?? false
            )
        }
    }
}
#endif
