import CoreGraphics

enum VIMarkdownScrollGeometry {
    static func verticalOffset(
        targetRect: CGRect,
        viewportHeight: CGFloat,
        leadingInset: CGFloat = 0,
        trailingInset: CGFloat = 0,
        position: VIMarkdownScrollPosition,
        minimumOffset: CGFloat,
        maximumOffset: CGFloat
    ) -> CGFloat {
        let visibleHeight = max(viewportHeight - leadingInset - trailingInset, 0)
        let proposedOffset: CGFloat
        switch position {
        case .top:
            proposedOffset = targetRect.minY - leadingInset
        case .middle:
            proposedOffset = targetRect.midY - leadingInset - visibleHeight * 0.5
        case .bottom:
            proposedOffset = targetRect.maxY - viewportHeight + trailingInset
        }
        let upperBound = max(maximumOffset, minimumOffset)
        return min(max(proposedOffset, minimumOffset), upperBound)
    }
}
