@_exported import LayoutCore
import CoreGraphics

public extension LayoutResult {
    /// 展开相对坐标树为绝对坐标，并按边缘对齐物理像素网格以消除相邻缝隙。
    /// 传入 `visibleRect` 时，对与视口不相交的非空子树执行 O(1) 剪枝（Incremental Mount）。
    func visitFrames(
        origin: CGPoint = .zero,
        scale: CGFloat = 1,
        visibleRect: CGRect? = nil,
        _ body: (CGRect, (any Sendable)?) -> Void
    ) {
        let absX = origin.x + frame.origin.x
        let absY = origin.y + frame.origin.y
        let absRect = CGRect(x: absX, y: absY, width: frame.width, height: frame.height)
        if let visibleRect {
            if children.isEmpty {
                if !absRect.intersects(visibleRect) { return }
            } else if !absRect.isEmpty, !absRect.intersects(visibleRect) {
                return
            }
        }

        let minX = (absX * scale).rounded() / scale
        let minY = (absY * scale).rounded() / scale
        let maxX = ((absX + frame.width) * scale).rounded() / scale
        let maxY = ((absY + frame.height) * scale).rounded() / scale

        body(
            CGRect(
                x: minX,
                y: minY,
                width: max(0, maxX - minX),
                height: max(0, maxY - minY)
            ),
            payload
        )

        let childOrigin = CGPoint(x: absX, y: absY)
        for child in children {
            child.visitFrames(origin: childOrigin, scale: scale, visibleRect: visibleRect, body)
        }
    }
}
