#if canImport(UIKit)
import LayoutCore
import UIKit

/// 仅管理自己的直接子视图。节点顺序与 UIKit 的后绘制覆盖前绘制一致。
@MainActor
public final class LayoutHost: UIView {
  @discardableResult
  public func render(_ root: some ViewLayoutElement, proposal: LayoutProposal = .init()) -> CGSize {
    var views: [UIView] = []
    let plan = root.spec(views: &views, proposal: proposal).plan()
    apply(plan) { views[$0] }

    return plan.size
  }

  /// 纯值计划通过强类型槽位与当前宿主的视图配对。
  public func apply<Slot: Sendable>(_ plan: LayoutPlan<Slot>, viewFor: (Slot) -> UIView) {
    let desired = plan.frames.map { viewFor($0.slot) }
    let current = subviews

    if !current.elementsEqual(desired, by: { $0 === $1 }) {
      reconcile(current, with: desired)
    }

    for (view, placement) in zip(desired, plan.frames) where view.frame != placement.frame {
      view.frame = placement.frame
    }
  }

  public func clear() {
    for view in subviews {
      view.removeFromSuperview()
    }
  }

  private func reconcile(_ current: [UIView], with desired: [UIView]) {
    let keep = Set(desired.map(ObjectIdentifier.init))
    precondition(keep.count == desired.count, "同一个视图不能占用两个槽位")

    for view in current where !keep.contains(ObjectIdentifier(view)) {
      view.removeFromSuperview()
    }

    for (index, view) in desired.enumerated() {
      precondition(view.superview == nil || view.superview === self, "挂载前请先解除旧容器的布局所有权")

      if view.superview == nil || subviews[index] !== view {
        insertSubview(view, at: index)
      }
    }
  }
}
#endif
