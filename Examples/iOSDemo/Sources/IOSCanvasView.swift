import UIKit

// MARK: - iOS Demo 公共辅助函数

func uiColor(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
    UIColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// 调试线框开关：直接为 LayoutMountView 已挂载的真实子视图描边，直观观察 ViewID 复用层级。
@MainActor
func applyWireframeBorders(to container: UIView, enabled: Bool) {
    for subview in container.subviews {
        if enabled {
            subview.layer.borderColor = UIColor.systemRed.withAlphaComponent(0.65).cgColor
            subview.layer.borderWidth = 0.75
        } else {
            if subview.layer.borderColor == UIColor.systemRed.withAlphaComponent(0.65).cgColor {
                subview.layer.borderWidth = 0
                subview.layer.borderColor = nil
            }
        }
    }
}
