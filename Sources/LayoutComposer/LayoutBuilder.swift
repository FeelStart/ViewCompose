#if canImport(UIKit)
import LayoutCore
import UIKit

/// 纵向页面自上而下提供可用宽度，最小高度仅作用于当前容器。
public struct LayoutProposal: Sendable {
  public var width: CGFloat?
  public var minimumHeight: CGFloat

  public init(width: CGFloat? = nil, minimumHeight: CGFloat = 0) {
    self.width = width
    self.minimumHeight = minimumHeight
  }
}

/// 将强类型表达式一次性展开成值树与主线程引用表。
@MainActor
public protocol LayoutContent {
  func append(to nodes: inout [LayoutSpec<Int>], views: inout [UIView], width: CGFloat?)
}

/// 叶子和容器统一使用固定内框与可累加的外边距。
@MainActor
public protocol ViewLayoutElement: LayoutContent {
  var fixedSize: CGSize? { get set }
  var insets: LayoutInsets { get set }
  func spec(views: inout [UIView], proposal: LayoutProposal) -> LayoutSpec<Int>
}

public extension ViewLayoutElement {
  func append(to nodes: inout [LayoutSpec<Int>], views: inout [UIView], width: CGFloat?) {
    nodes.append(spec(views: &views, proposal: .init(width: width)))
  }

  func size(width: CGFloat, height: CGFloat) -> Self {
    var copy = self
    copy.fixedSize = CGSize(width: width, height: height)

    return copy
  }

  func padding(_ edges: LayoutInsets) -> Self {
    var copy = self
    copy.insets.add(edges)

    return copy
  }

  func padding(_ all: CGFloat) -> Self {
    padding(.init(top: all, left: all, bottom: all, right: all))
  }

  func when(_ enabled: Bool, _ change: (Self) -> Self) -> Self {
    enabled ? change(self) : self
  }
}

/// 保留子类类型，允许对原实例局部更新。
public struct LayoutLeaf<View: UIView>: ViewLayoutElement {
  public let view: View
  var rowHeight: ViewLayout.RowHeight?
  public var fixedSize: CGSize?
  public var insets = LayoutInsets()

  public func spec(views: inout [UIView], proposal: LayoutProposal) -> LayoutSpec<Int> {
    let slot = views.count
    views.append(view)

    if let fixedSize {
      return .leaf(slot, size: fixedSize, insets: insets)
    }

    if let rowHeight {
      guard let available = proposal.width else {
        preconditionFailure("ViewLayout.row 需要有限的容器宽度。横向栈的子项请使用 leaf 或指定 size。")
      }

      let width = max(0, available - insets.width)
      let height = width > 0 ? rowHeight.measure(view, width: width) : 0

      return .leaf(slot, size: CGSize(width: width, height: height), insets: insets)
    }

    let natural = view.intrinsicContentSize
    let size = CGSize(width: max(0, natural.width), height: max(0, natural.height))

    return .leaf(slot, size: size, insets: insets)
  }
}

public struct LayoutStack<Content: LayoutContent>: ViewLayoutElement {
  let axis: LayoutAxis
  let spacing: CGFloat
  let alignment: LayoutAlignment
  let content: Content
  public var fixedSize: CGSize?
  public var insets = LayoutInsets()

  public func spec(views: inout [UIView], proposal: LayoutProposal) -> LayoutSpec<Int> {
    let width = fixedSize?.width ?? proposal.width.map { max(0, $0 - insets.width) }
    let minimum = CGSize(width: width ?? 0, height: max(0, proposal.minimumHeight - insets.height))
    var children: [LayoutSpec<Int>] = []
    content.append(to: &children, views: &views, width: axis == .horizontal ? nil : width)

    return .stack(axis, children, spacing: spacing, fixed: fixedSize, insets: insets,
                  minimum: minimum, alignment: alignment)
  }
}

/// 限定命名空间，允许与 SwiftUI 同文件使用。
@MainActor
public enum ViewLayout {
  /// 将已有视图包装为可应用布局修饰器的强类型叶子。
  public static func leaf<View: UIView>(_ view: View) -> LayoutLeaf<View> {
    LayoutLeaf(view: view)
  }

  /// 在纵向容器中占满可用宽度，按给定策略测量高度。
  public static func row<V: UIView>(_ view: V, height: RowHeight = .fitting) -> LayoutLeaf<V> {
    LayoutLeaf(view: view, rowHeight: height)
  }

  public enum RowHeight {
    case fixed(CGFloat)
    case fitting
    case autoLayout

    @MainActor
    fileprivate func measure(_ view: UIView, width: CGFloat) -> CGFloat {
      switch self {
      case let .fixed(value):
        return value
      case .fitting:
        let limit = CGSize(width: width, height: .greatestFiniteMagnitude)

        return ceil(view.sizeThatFits(limit).height)
      case .autoLayout:
        let size = view.systemLayoutSizeFitting(
          CGSize(width: width, height: 0),
          withHorizontalFittingPriority: .required,
          verticalFittingPriority: .fittingSizeLevel
        )

        return ceil(size.height)
      }
    }
  }

  /// 一次取得多个带有具体视图类型的布局引用。
  public static func leaves<each View: UIView>(_ views: repeat each View) -> (repeat LayoutLeaf<each View>) {
    (repeat leaf(each views))
  }

  public static func VStack<C: LayoutContent>(
    spacing: CGFloat = 0, alignment: LayoutAlignment = .start, @LayoutBuilder _ content: () -> C
  ) -> LayoutStack<C> {
    LayoutStack(axis: .vertical, spacing: spacing, alignment: alignment, content: content())
  }

  public static func HStack<C: LayoutContent>(
    spacing: CGFloat = 0, alignment: LayoutAlignment = .start, @LayoutBuilder _ content: () -> C
  ) -> LayoutStack<C> {
    LayoutStack(axis: .horizontal, spacing: spacing, alignment: alignment, content: content())
  }

  public static func OverlayStack<C: LayoutContent>(
    alignment: LayoutAlignment = .start, @LayoutBuilder _ content: () -> C
  ) -> LayoutStack<C> {
    LayoutStack(axis: .overlay, spacing: 0, alignment: alignment, content: content())
  }

  public struct Spacer: LayoutContent {
    let minimum: CGFloat

    public init(minimum: CGFloat = 0) {
      self.minimum = minimum
    }

    public func append(to nodes: inout [LayoutSpec<Int>], views: inout [UIView], width: CGFloat?) {
      nodes.append(.spacer(minimum: minimum))
    }
  }
}

/// iOS 15 支持函数参数包，但不能实例化存有参数包的泛型类型。
@resultBuilder @MainActor
public enum LayoutBuilder {
  public static func buildExpression<C: LayoutContent>(_ content: C) -> C { content }

  public static func buildExpression<V: UIView>(_ view: V) -> LayoutLeaf<V> {
    ViewLayout.leaf(view)
  }

  public static func buildExpression<V: UIView>(_ view: V?) -> Maybe<LayoutLeaf<V>> {
    Maybe(value: view.map { ViewLayout.leaf($0) })
  }

  public static func buildExpression<V: UIView>(_ views: [V]) -> Many<LayoutLeaf<V>> {
    Many(values: views.map { ViewLayout.leaf($0) })
  }

  public static func buildBlock() -> Empty { Empty() }

  public static func buildPartialBlock<C: LayoutContent>(first value: C) -> C { value }

  public static func buildPartialBlock<L, R>(accumulated: L, next: R) -> Pair<L, R> {
    Pair(left: accumulated, right: next)
  }

  public static func buildArray<C: LayoutContent>(_ values: [C]) -> Many<C> {
    Many(values: values)
  }

  public static func buildOptional<C: LayoutContent>(_ value: C?) -> Maybe<C> {
    Maybe(value: value)
  }

  public static func buildEither<L, R>(first value: L) -> Choice<L, R> { .first(value) }
  public static func buildEither<L, R>(second value: R) -> Choice<L, R> { .second(value) }
  public static func buildLimitedAvailability<C: LayoutContent>(_ value: C) -> C { value }
}

public extension LayoutBuilder {
  struct Empty: LayoutContent {
    public func append(to nodes: inout [LayoutSpec<Int>], views: inout [UIView], width: CGFloat?) {}
  }

  struct Pair<L: LayoutContent, R: LayoutContent>: LayoutContent {
    let left: L
    let right: R

    public func append(to nodes: inout [LayoutSpec<Int>], views: inout [UIView], width: CGFloat?) {
      left.append(to: &nodes, views: &views, width: width)
      right.append(to: &nodes, views: &views, width: width)
    }
  }

  struct Maybe<C: LayoutContent>: LayoutContent {
    let value: C?

    public func append(to nodes: inout [LayoutSpec<Int>], views: inout [UIView], width: CGFloat?) {
      value?.append(to: &nodes, views: &views, width: width)
    }
  }

  struct Many<C: LayoutContent>: LayoutContent {
    let values: [C]

    public func append(to nodes: inout [LayoutSpec<Int>], views: inout [UIView], width: CGFloat?) {
      for value in values {
        value.append(to: &nodes, views: &views, width: width)
      }
    }
  }

  enum Choice<L: LayoutContent, R: LayoutContent>: LayoutContent {
    case first(L)
    case second(R)

    public func append(to nodes: inout [LayoutSpec<Int>], views: inout [UIView], width: CGFloat?) {
      switch self {
      case let .first(value): value.append(to: &nodes, views: &views, width: width)
      case let .second(value): value.append(to: &nodes, views: &views, width: width)
      }
    }
  }
}
#endif
