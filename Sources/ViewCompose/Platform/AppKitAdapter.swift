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
    /// 在当前 NSView 的 bounds 内直接应用声明式布局（自动读取屏幕 backingScaleFactor、自动 addSubview，并自动隐藏上轮出现但本轮缺席的视图）
    @MainActor
    func applyLayout<L: Layout>(
        autoAddSubviews: Bool = true,
        @LayoutBuilder _ build: () -> L
    ) {
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let current = build().apply(in: bounds, scale: scale)
        if autoAddSubviews {
            for view in current where view.superview !== self && view !== self {
                addSubview(view)
            }
        }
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

    /// 按声明式布局计算期望尺寸（等价于 UIKit 的 `measureLayout`）。
    @MainActor
    func measureLayout<L: Layout>(
        in size: CGSize,
        @LayoutBuilder _ build: () -> L
    ) -> CGSize {
        let maxW = size.width > 0 && size.width.isFinite ? size.width : .infinity
        let maxH = size.height > 0 && size.height.isFinite ? size.height : .infinity
        let env = LayoutEnvironment(displayScale: max(1, window?.backingScaleFactor ?? 2))
        return build().layout(in: .atMost(width: maxW, height: maxH), environment: env).frame.size
    }

    /// 便捷链式修饰符：直接对存量 NSView 调用 .size / .frame / .padding / .weight / .aspectRatio / .layoutPriority / .gridSpan / .overlay，保持非 Sendable 编译期守卫
    @MainActor
    func size(width: CGFloat? = nil, height: CGFloat? = nil) -> Sized<NSViewLeaf> {
        NSViewLeaf(self).size(width: width, height: height)
    }

    @MainActor
    func frame(
        minWidth: CGFloat? = nil,
        maxWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil,
        maxHeight: CGFloat? = nil,
        alignment: Alignment = .center
    ) -> Frame<NSViewLeaf> {
        NSViewLeaf(self).frame(
            minWidth: minWidth,
            maxWidth: maxWidth,
            minHeight: minHeight,
            maxHeight: maxHeight,
            alignment: alignment
        )
    }

    @MainActor
    func aspectRatio(_ ratio: CGFloat, contentMode: AspectRatioContentMode = .fit) -> AspectRatio<NSViewLeaf> {
        NSViewLeaf(self).aspectRatio(ratio, contentMode: contentMode)
    }

    @MainActor
    func padding(_ inset: CGFloat) -> Padding<NSViewLeaf> {
        NSViewLeaf(self).padding(inset)
    }

    @MainActor
    func padding(horizontal: CGFloat = 0, vertical: CGFloat = 0) -> Padding<NSViewLeaf> {
        NSViewLeaf(self).padding(horizontal: horizontal, vertical: vertical)
    }

    @MainActor
    func padding(top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0) -> Padding<NSViewLeaf> {
        NSViewLeaf(self).padding(top: top, leading: leading, bottom: bottom, trailing: trailing)
    }

    @MainActor
    func padding(_ insets: EdgeInsets) -> Padding<NSViewLeaf> {
        NSViewLeaf(self).padding(insets)
    }

    @MainActor
    func weight(_ value: CGFloat) -> Weight<NSViewLeaf> {
        NSViewLeaf(self).weight(value)
    }

    @MainActor
    func layoutPriority(_ value: Double) -> LayoutPriority<NSViewLeaf> {
        NSViewLeaf(self).layoutPriority(value)
    }

    @MainActor
    func gridSpan(_ columns: Int) -> LayoutData<GridSpanKey, NSViewLeaf> {
        NSViewLeaf(self).gridSpan(columns)
    }

    @MainActor
    func overlay<O: Layout>(alignment: Alignment = .center, @LayoutBuilder _ content: () -> O) -> OverlayLayout<NSViewLeaf, O> {
        NSViewLeaf(self).overlay(alignment: alignment, content)
    }
}

/// 面向存量 `NSView` 的零样板声明式布局基类（与 iOS `ComposeLayoutView` 保持对称 API）。
@MainActor
open class ComposeLayoutView: NSView {
    open override var isFlipped: Bool { true }

    open var layoutBody: any Layout {
        EmptyLayout()
    }

    open override func layout() {
        super.layout()
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let env = LayoutEnvironment(displayScale: scale)
        let result = layoutBody.layout(in: .exact(width: bounds.width, height: bounds.height), environment: env)
        var current: [NSView] = []
        result.visitFrames(origin: .zero, scale: scale) { rect, payload in
            if let view = (payload as? ApplyNSViewPayload)?.run(rect) {
                current.append(view)
            }
        }
        for view in current where view.superview !== self && view !== self {
            addSubview(view)
        }
        let currentIDs = Set(current.map(ObjectIdentifier.init))
        if let previous = objc_getAssociatedObject(self, &appliedNSViewsKey) as? [WeakNSViewBox] {
            for box in previous {
                if let view = box.view, !currentIDs.contains(ObjectIdentifier(view)) {
                    view.isHidden = true
                }
            }
        }
        objc_setAssociatedObject(
            self,
            &appliedNSViewsKey,
            current.map(WeakNSViewBox.init),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    open func sizeThatFits(_ size: CGSize) -> CGSize {
        let maxW = size.width > 0 && size.width.isFinite ? size.width : .infinity
        let maxH = size.height > 0 && size.height.isFinite ? size.height : .infinity
        let env = LayoutEnvironment(displayScale: max(1, window?.backingScaleFactor ?? 2))
        return layoutBody.layout(in: .atMost(width: maxW, height: maxH), environment: env).frame.size
    }

    open override var fittingSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : CGFloat.infinity
        return sizeThatFits(CGSize(width: width, height: .infinity))
    }
}
#endif
