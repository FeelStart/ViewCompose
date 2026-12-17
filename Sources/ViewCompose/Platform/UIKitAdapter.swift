#if canImport(UIKit)
import UIKit
import LayoutCore

// MARK: - 安全回写（处理 transform 与隐藏状态）

@MainActor
public func applyLayoutFrame(_ rect: CGRect, to view: UIView) {
    view.isHidden = false
    if view.transform.isIdentity {
        view.frame = rect
    } else {
        view.bounds.size = rect.size
        view.center = CGPoint(x: rect.midX, y: rect.midY)
    }
}

// MARK: - 1. 主线程直连现有 UIView（刻意非 Sendable，防止误传去后台）

struct ApplyViewPayload: Sendable {
    let run: @MainActor @Sendable (CGRect) -> UIView
}

public struct ViewLeaf: Layout {
    private let _view: UIView

    @MainActor
    public var view: UIView { _view }

    @MainActor
    public init(_ view: UIView) {
        self._view = view
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        let target = _view
        return MainActor.assumeIsolated {
            let maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : .greatestFiniteMagnitude
            let maxH = constraints.maxHeight.isFinite ? constraints.maxHeight : .greatestFiniteMagnitude
            let size = constraints.constrain(target.sizeThatFits(CGSize(width: maxW, height: maxH)))
            return LayoutResult(
                frame: CGRect(origin: .zero, size: size),
                payload: ApplyViewPayload { rect in
                    applyLayoutFrame(rect, to: target)
                    return target
                }
            )
        }
    }
}

@available(*, unavailable)
extension ViewLeaf: Sendable {}

public extension LayoutBuilder {
    /// 允许在 @LayoutBuilder 中直接写入存量 UIView（包装为非 Sendable 的 ViewLeaf，仅主线程可用）
    @MainActor
    static func buildExpression(_ view: UIView) -> ViewLeaf {
        ViewLeaf(view)
    }
}

public extension Layout {
    @MainActor
    @discardableResult
    func apply(in bounds: CGRect, scale: CGFloat = 1) -> [UIView] {
        let result = layout(in: .exact(width: bounds.width, height: bounds.height))
        var applied: [UIView] = []
        result.visitFrames(origin: bounds.origin, scale: scale) { rect, payload in
            if let view = (payload as? ApplyViewPayload)?.run(rect) {
                applied.append(view)
            }
        }
        return applied
    }
}

public extension UIView {
    /// 在当前 UIView 的 bounds 内直接应用声明式布局（自动读取屏幕 displayScale，并自动隐藏上轮出现但本轮缺席的视图）
    @MainActor
    func applyLayout<L: Layout>(@LayoutBuilder _ build: () -> L) {
        let scale = max(1, traitCollection.displayScale)
        let current = build().apply(in: bounds, scale: scale)
        let currentIDs = Set(current.map(ObjectIdentifier.init))

        if let previous = objc_getAssociatedObject(self, &appliedViewsAssociationKey) as? [WeakViewBox] {
            for box in previous {
                if let view = box.view, !currentIDs.contains(ObjectIdentifier(view)) {
                    view.isHidden = true
                }
            }
        }

        let nextBoxes = current.map(WeakViewBox.init)
        objc_setAssociatedObject(self, &appliedViewsAssociationKey, nextBoxes, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// 便捷链式修饰符：直接对存量 UIView 调用 .size / .padding / .weight，保持非 Sendable 编译期守卫
    @MainActor
    func size(width: CGFloat? = nil, height: CGFloat? = nil) -> Sized<ViewLeaf> {
        ViewLeaf(self).size(width: width, height: height)
    }

    @MainActor
    func padding(_ inset: CGFloat) -> Padding<ViewLeaf> {
        ViewLeaf(self).padding(inset)
    }

    @MainActor
    func padding(_ insets: EdgeInsets) -> Padding<ViewLeaf> {
        ViewLeaf(self).padding(insets)
    }

    @MainActor
    func weight(_ value: CGFloat) -> Weight<ViewLeaf> {
        ViewLeaf(self).weight(value)
    }
}

// MARK: - 2. 后台预排绑定现有 Cell / UIView（Sendable，自动处理复用显隐）

struct BindTargetPayload<Target: UIView>: Sendable {
    let apply: @MainActor @Sendable (Target, CGRect) -> UIView
}

public struct Bound<Target: UIView, Child: Layout>: Layout {
    public let child: Child
    public let view: @MainActor @Sendable (Target) -> UIView

    public init(child: Child, view: @escaping @MainActor @Sendable (Target) -> UIView) {
        self.child = child
        self.view = view
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = child.layout(in: constraints)
        let getter = self.view
        r.payload = BindTargetPayload<Target> { target, rect in
            let subview = getter(target)
            applyLayoutFrame(rect, to: subview)
            return subview
        }
        return r
    }
}

extension Bound: Sendable where Child: Sendable {}

/// 透明穿透权重，避免 `.weight(1).bind(...)` 顺序导致权重被遮蔽
extension Bound: _WeightProviding where Child: _WeightProviding {
    var _layoutWeight: CGFloat { child._layoutWeight }
}

public extension Layout {
    func bind<Target: UIView>(_ view: @escaping @MainActor @Sendable (Target) -> UIView) -> Bound<Target, Self> {
        Bound(child: self, view: view)
    }
}

private final class WeakViewBox {
    weak var view: UIView?
    init(_ view: UIView) { self.view = view }
}

@MainActor
private var appliedViewsAssociationKey: UInt8 = 0

public extension LayoutResult {
    /// 将后台预排结果应用到目标容器（如 UITableViewCell），并自动隐藏上一轮出现但本轮缺席的视图。
    @MainActor
    func apply<Target: UIView>(to target: Target, origin: CGPoint = .zero, scale: CGFloat? = nil) {
        let resolvedScale = scale ?? max(1, target.traitCollection.displayScale)
        var currentViews: [ObjectIdentifier: UIView] = [:]

        visitFrames(origin: origin, scale: resolvedScale) { rect, payload in
            if let binder = payload as? BindTargetPayload<Target> {
                let v = binder.apply(target, rect)
                currentViews[ObjectIdentifier(v)] = v
            }
        }

        if let previous = objc_getAssociatedObject(target, &appliedViewsAssociationKey) as? [WeakViewBox] {
            for box in previous {
                if let view = box.view, currentViews[ObjectIdentifier(view)] == nil {
                    view.isHidden = true
                }
            }
        }

        let nextBoxes = currentViews.values.map(WeakViewBox.init)
        objc_setAssociatedObject(target, &appliedViewsAssociationKey, nextBoxes, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}
#endif
