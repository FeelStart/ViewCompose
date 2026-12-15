#if canImport(UIKit)
import UIKit

public extension ViewLayout {
  /// 保留视图的静态类型，支持通过可写键路径连续配置属性。
  static func props<View: UIView>(_ view: View) -> LayoutProperties<View> {
    LayoutProperties(view: view)
  }
}

/// 只接受可写的真实属性。赋值发生于主线程，不记录待执行闭包。
@dynamicMemberLookup @MainActor
public struct LayoutProperties<View: UIView> {
  public let view: View

  public subscript<Value>(dynamicMember path: ReferenceWritableKeyPath<View, Value>) -> @MainActor (Value) -> Self {
    { [view] value in
      view[keyPath: path] = value

      return Self(view: view)
    }
  }

  public var layout: LayoutLeaf<View> { ViewLayout.leaf(view) }
}

public extension LayoutProperties where View: UILabel {
  @discardableResult
  func themeColor(_ color: UIColor) -> Self {
    view.textColor = color

    return self
  }
}
#endif
