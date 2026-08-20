# Architecture

## Data flow

```text
Markdown
  -> swift-markdown / cmark-gfm AST
  -> VIMarkdownDocument
  -> attributed native projection
  -> UITextView / NSTextView
```

`VIMarkdownDocument` is the business source of truth. Markdown source and native attributed text are boundary representations.

Each projected block carries a stable semantic block ID. Reverse projection groups the complete attributed range by that ID before rebuilding blocks, so internal newlines in code blocks are not mistaken for separate top-level blocks.

## Editing and preview

`VIMarkdownEditorMode` has two values:

- `editing`: the native text view accepts input and exposes editing UI.
- `readOnly`: the same view becomes non-editable while retaining selection and copy support.

Changing modes must not replace the native view, its text layout manager, content storage, scroll position, theme, or font scale.

## Editing transactions

Inline and heading commands are local attributed-text transactions rather than full-document projections:

```text
selection + command
  -> mutate semantic attributes in the affected range
  -> restyle only that range
  -> rebuild VIMarkdownDocument from native semantics
  -> register before/after snapshots with native UndoManager
```

Each snapshot records the affected attributed slice, semantic document, selection, and platform scroll position. Undo and redo restore that slice in the existing text storage, so TextKit identity and layout continuity are preserved.

An external `load(markdown:)` is a new document boundary and clears the native undo history. Theme, appearance, and font-scale changes are visual-only updates and preserve undo history, selection, scrolling, and semantic attributes.

## Input methods and external state

While the native text view has marked text, formatting commands and projections are queued. After composition ends, `VIMarkdownCompositionConflictPolicy` resolves an external-load conflict:

- `preserveUserInput` (default): keep the committed composition and synchronize it back to the semantic document.
- `preferExternalDocument`: replace the composed text with the most recently loaded external document.

Generated-prefix and protected-content attributes are removed from typing attributes at the caret. This prevents ordinary user input from accidentally inheriting non-editable metadata.

Paragraph-end input rules run before the native newline insertion. A heading marker such as `## ` is consumed together with Return, converted to heading semantics, followed by a plain paragraph, and registered as one native undo transaction. Task checkbox taps use the same semantic transaction boundary and only intercept touches inside the generated checkbox glyph.

Table, image, and math runs remain protected TextKit attachments in the document projection. Platform hit testing intercepts a touch only when it lands inside one of those attachment glyph rectangles; all other touches continue through the native text system so selection, copy, drag handles, and system edit menus remain available. An attachment hit resolves its stable block or inline node ID, presents one item-driven SwiftUI editing session, applies the semantic mutation, reprojects the same document, and registers the whole operation as one native undo transaction. The editing session never receives or displays Markdown delimiters.

The native views do not expose system rich-text/font editing. A visual-only `.font` mutation would not have a corresponding Markdown semantic attribute, so application format controls and future platform shortcuts must route through `VIMarkdownEditorCommand`.

## External insertion boundary

Paste and external text drop are treated as native editing operations, but their payloads never enter text storage directly:

```text
UIKit paste delegate / AppKit pasteboard reader
  -> prefer plain-text representation
  -> decode RTF or HTML only when plain text is unavailable
  -> normalize line endings and remove unsafe controls/attachments
  -> rebuild text from destination semantic typing context
  -> native TextKit insertion and native UndoManager
  -> block normalization and reverse projection
```

The first safe policy intentionally discards external fonts, colors, paragraph styles, and rich-text links. Pasted images, files, unsupported pasteboard types, protected-range replacement, each encoded RTF/HTML representation over 8 MB, and combined sanitized text over 2,000,000 UTF-16 code units are rejected. This is separate from Markdown images already present in the semantic document, which receive a protected native content projection. The boundary keeps visible content and exported Markdown consistent until native attachment editing is implemented.

On iOS, `UITextPasteDelegate` also covers text drops. On macOS, a narrow `NSTextView` subclass restricts readable and draggable pasteboard types to string, RTF, and HTML, then forwards them to the shared sanitizer.

iOS asynchronous item-provider results carry one paste-session token from item transformation through combination and final insertion. The result is accepted only while that token and the same state object, document revision, editor mode, selection, and composition state remain active; a rejected session returns the original text range without mutating the selected content. Paste is rejected while marked text exists. Multi-line paste into a list item is also rejected until native list-prefix insertion can update visible prefixes and semantics atomically. Generated list prefixes are protected at both their contents and insertion boundary.

## Native-only rendering

The project does not produce HTML and does not use `WKWebView`. TextKit handles text layout in both editing and read-only modes. Custom `NSTextLayoutFragment` subclasses draw full-width code, quote, image, and web-content backgrounds behind the same native text fragments. Tables draw only their own configurable cells, header, and grid; they do not receive an additional code-block-style background.

Tables project structured rows into protected `NSTextAttachment` content with native-drawn headers, borders, cells, and alignment. Markdown images use the same attachment path and can resolve app assets, data URIs, and local file URLs while retaining source, title, and alt metadata. Inline and block LaTeX are semantic nodes rendered through SwiftMath into native attachments. Theme, font scale, and content-width changes rebuild only the visual attachment descriptors; reverse projection reads the semantic attributes rather than screen pixels.

CommonMark/GFM do not define math syntax, so `$...$` and `$$...$$` are an explicit VIMarkdownEditor extension. Code spans and fenced code blocks are excluded from formula recognition. Direct table-cell/formula editing is implemented; built-in asynchronous HTTP(S) image loading remains later work.

Raw HTML projects into a protected card containing only sanitized visible text. These projections round-trip back to their original semantic nodes without executing HTML or scripts.

Raw HTML is preserved in the semantic document and never executed. Supported safe tags can later receive richer native semantic mappings; unsupported HTML remains an opaque protected block.

## Host extension boundaries

Localization, color themes, and custom formats are state-owned configuration rather than globals. A host can replace `VIMarkdownLocalization`, supply a light/dark `VIMarkdownTheme`, and register `[VIMarkdownCustomFormat]` for one editor without changing other editor instances.

Custom format matchers run at the Markdown import boundary. Matching source is replaced with a per-decode randomized internal marker, decoded into a `.custom` semantic block, projected as protected marker-free native text, and exported using the original source. The random token prevents ordinary user HTML from being confused with an internal marker. The current public renderer is text-card based; interactive custom attachments remain a future extension.

Search and section navigation do not rebuild the document. Search enumerates visible native text ranges, moves cyclically through them, applies a temporary background color, and restores the underlying semantic visual style when the highlight clears. Section entries are derived from stable heading block IDs and scroll the same native container in editing or read-only mode. Both navigation paths support top, middle, and bottom viewport alignment, default to middle, and clamp against the native scroll container's real document boundaries.

## Source fidelity

The first implementation guarantees semantic round-trip, not byte-for-byte source preservation after editing. Export may normalize whitespace, delimiter choice, and list markers.
