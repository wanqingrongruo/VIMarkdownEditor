import Foundation
import CoreGraphics

enum VIMarkdownBlockDecorationKind: Hashable {
    case code
    case quote
    case webContent
    case image
}

struct VIMarkdownBlockDecoration: Equatable {
    var range: NSRange
    var kind: VIMarkdownBlockDecorationKind
}

enum VIMarkdownBlockDecorationGeometry {
    private static let leadingOutset: CGFloat = 7
    static let verticalOutset: CGFloat = 4
    private static let trailingInset: CGFloat = 12

    static func trailingEdge(for contentWidth: CGFloat) -> CGFloat {
        max(contentWidth - trailingInset, 1)
    }

    static func rect(
        origin: CGPoint,
        trailingEdge: CGFloat,
        contentBounds: CGRect,
        fragmentHeight: CGFloat,
        continuesBefore: Bool,
        continuesAfter: Bool
    ) -> CGRect {
        let minimumX = origin.x - leadingOutset
        let minimumY = continuesBefore
            ? origin.y
            : origin.y + contentBounds.minY - verticalOutset
        let maximumY = continuesAfter
            ? origin.y + max(contentBounds.maxY, fragmentHeight)
            : origin.y + contentBounds.maxY + verticalOutset
        return CGRect(
            x: minimumX,
            y: minimumY,
            width: max(trailingEdge - minimumX, 1),
            height: max(maximumY - minimumY, 1)
        )
    }

    static func roundedEdges(
        continuesBefore: Bool,
        continuesAfter: Bool
    ) -> (top: Bool, bottom: Bool) {
        (!continuesBefore, !continuesAfter)
    }

    static func path(
        in rect: CGRect,
        radius requestedRadius: CGFloat,
        roundsTop: Bool,
        roundsBottom: Bool
    ) -> CGPath {
        let rect = rect.standardized
        let radius = min(max(requestedRadius, 0), rect.width / 2, rect.height / 2)
        let topRadius = roundsTop ? radius : 0
        let bottomRadius = roundsBottom ? radius : 0
        let path = CGMutablePath()

        path.move(to: CGPoint(x: rect.minX + topRadius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - topRadius, y: rect.minY))
        if topRadius > 0 {
            path.addArc(
                tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                tangent2End: CGPoint(x: rect.maxX, y: rect.minY + topRadius),
                radius: topRadius
            )
        } else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }

        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomRadius))
        if bottomRadius > 0 {
            path.addArc(
                tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
                tangent2End: CGPoint(x: rect.maxX - bottomRadius, y: rect.maxY),
                radius: bottomRadius
            )
        } else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }

        path.addLine(to: CGPoint(x: rect.minX + bottomRadius, y: rect.maxY))
        if bottomRadius > 0 {
            path.addArc(
                tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
                tangent2End: CGPoint(x: rect.minX, y: rect.maxY - bottomRadius),
                radius: bottomRadius
            )
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }

        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + topRadius))
        if topRadius > 0 {
            path.addArc(
                tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                tangent2End: CGPoint(x: rect.minX + topRadius, y: rect.minY),
                radius: topRadius
            )
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        }
        path.closeSubpath()
        return path
    }
}

enum VIMarkdownBlockDecorationResolver {
    static func decorations(in value: NSAttributedString) -> [VIMarkdownBlockDecoration] {
        guard value.length > 0 else { return [] }
        var result: [VIMarkdownBlockDecoration] = []
        let entireRange = NSRange(location: 0, length: value.length)
        value.enumerateAttribute(.viBlockID, in: entireRange) { blockID, range, _ in
            guard blockID != nil, range.length > 0,
                  let rawKind = value.attribute(.viBlockKind, at: range.location, effectiveRange: nil) as? String,
                  let kind = VIBlockProjectionKind(rawValue: rawKind) else { return }
            let decorationKind: VIMarkdownBlockDecorationKind?
            switch kind {
            case .codeBlock: decorationKind = .code
            case .blockQuote: decorationKind = .quote
            case .rawHTML, .unsupported, .custom: decorationKind = .webContent
            default: decorationKind = nil
            }
            if let decorationKind {
                result.append(VIMarkdownBlockDecoration(range: range, kind: decorationKind))
            }
        }

        value.enumerateAttribute(.viContentKind, in: entireRange) { rawKind, range, _ in
            guard rawKind as? String == VIProjectedContentKind.image.rawValue,
                  range.length > 0 else { return }
            let paragraph = (value.string as NSString).paragraphRange(for: range)
            result.append(VIMarkdownBlockDecoration(range: paragraph, kind: .image))
        }
        return result
    }
}
