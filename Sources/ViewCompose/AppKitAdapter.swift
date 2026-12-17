#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import LayoutCore

// MARK: - AppKit 极简适配层（支持主线程直连存量 NSView）

struct ApplyNSViewPayload: Sendable {
    let run: @MainActor @Sendable (CGRect) -> NSView
}

/// 包装已有 NSView（刻意非 Sendable，防止误传去后台异步布局）
public struct NSViewLeaf: Layout {
    private let _view: NSView

    @MainActor
    public var view: NSView { _view }

    @MainActor
    public init(_ view: NSView) {
        self._view = view
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        let target = _view
        return MainActor.assumeIsolated {
            let fitting = target.fittingSize
            let width = fitting.width > 0
                ? fitting.width
                : (constraints.maxWidth.isFinite ? constraints.maxWidth : constraints.minWidth)
            let height = fitting.height > 0
                ? fitting.height
                : (constraints.maxHeight.isFinite ? constraints.maxHeight : constraints.minHeight)
            let size = constraints.constrain(CGSize(width: width, height: height))
            return LayoutResult(
                frame: CGRect(origin: .zero, size: size),
                payload: ApplyNSViewPayload { rect in
                    target.isHidden = false
                    target.frame = rect
                    return target
                }
            )
        }
    }
}

@available(*, unavailable)
extension NSViewLeaf: Sendable {}

public extension LayoutBuilder {
    /// 允许在 @LayoutBuilder 中直接写入存量 NSView（包装为非 Sendable 的 NSViewLeaf，仅主线程可用）
    @MainActor
    static func buildExpression(_ view: NSView) -> NSViewLeaf {
        NSViewLeaf(view)
    }
}

public extension Layout {
    @MainActor
    @discardableResult
    func apply(in bounds: CGRect, scale: CGFloat = 2) -> [NSView] {
        let result = layout(in: .exact(width: bounds.width, height: bounds.height))
        var applied: [NSView] = []
        result.visitFrames(origin: bounds.origin, scale: scale) { rect, payload in
            if let view = (payload as? ApplyNSViewPayload)?.run(rect) {
                applied.append(view)
            }
        }
        return applied
    }
}

private final class WeakNSViewBox {
    weak var view: NSView?
    init(_ view: NSView) { self.view = view }
}

@MainActor
private var appliedNSViewsKey: UInt8 = 0

public extension NSView {
    /// 在当前 NSView 的 bounds 内直接应用声明式布局（自动读取屏幕 backingScaleFactor，并自动隐藏上轮出现但本轮缺席的视图）
    @MainActor
    func applyLayout<L: Layout>(@LayoutBuilder _ build: () -> L) {
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let current = build().apply(in: bounds, scale: scale)
        let currentIDs = Set(current.map(ObjectIdentifier.init))

        if let previous = objc_getAssociatedObject(self, &appliedNSViewsKey) as? [WeakNSViewBox] {
            for box in previous {
                if let view = box.view, !currentIDs.contains(ObjectIdentifier(view)) {
                    view.isHidden = true
                }
            }
        }

        let nextBoxes = current.map(WeakNSViewBox.init)
        objc_setAssociatedObject(self, &appliedNSViewsKey, nextBoxes, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// 便捷链式修饰符：直接对存量 NSView 调用 .size / .padding / .weight，保持非 Sendable 编译期守卫
    @MainActor
    func size(width: CGFloat? = nil, height: CGFloat? = nil) -> Sized<NSViewLeaf> {
        NSViewLeaf(self).size(width: width, height: height)
    }

    @MainActor
    func padding(_ inset: CGFloat) -> Padding<NSViewLeaf> {
        NSViewLeaf(self).padding(inset)
    }

    @MainActor
    func padding(_ insets: EdgeInsets) -> Padding<NSViewLeaf> {
        NSViewLeaf(self).padding(insets)
    }

    @MainActor
    func weight(_ value: CGFloat) -> Weight<NSViewLeaf> {
        NSViewLeaf(self).weight(value)
    }
}
#endif
