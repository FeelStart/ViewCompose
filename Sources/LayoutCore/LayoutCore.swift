import CoreGraphics

public struct SizeConstraints: Hashable, Sendable {
    public var minWidth: CGFloat
    public var maxWidth: CGFloat
    public var minHeight: CGFloat
    public var maxHeight: CGFloat

    public init(
        minWidth: CGFloat = 0,
        maxWidth: CGFloat = .infinity,
        minHeight: CGFloat = 0,
        maxHeight: CGFloat = .infinity
    ) {
        self.minWidth = minWidth
        self.maxWidth = maxWidth
        self.minHeight = minHeight
        self.maxHeight = maxHeight
    }

    public func constrain(_ size: CGSize) -> CGSize {
        CGSize(
            width: min(max(size.width, minWidth), maxWidth),
            height: min(max(size.height, minHeight), maxHeight)
        )
    }
}

public struct LayoutResult: Sendable {
    public var frame: CGRect
    public var children: [LayoutResult]
    public var payload: (any Sendable)?

    public init(
        frame: CGRect = .zero,
        children: [LayoutResult] = [],
        payload: (any Sendable)? = nil
    ) {
        self.frame = frame
        self.children = children
        self.payload = payload
    }
}

public protocol Layout {
    func layout(in constraints: SizeConstraints) -> LayoutResult
}
