import CoreGraphics

/// 以点为单位的外边距。
public struct LayoutInsets: Sendable {
  public var top: CGFloat
  public var left: CGFloat
  public var bottom: CGFloat
  public var right: CGFloat

  public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
    self.top = top
    self.left = left
    self.bottom = bottom
    self.right = right
  }

  public var width: CGFloat { left + right }
  public var height: CGFloat { top + bottom }

  public mutating func add(_ other: Self) {
    top += other.top
    left += other.left
    bottom += other.bottom
    right += other.right
  }
}

/// 叶子按绘制顺序排列，所有坐标均相对宿主。
public struct LayoutPlan<Slot: Sendable>: Sendable {
  public let size: CGSize
  public fileprivate(set) var frames: [(slot: Slot, frame: CGRect)]

  public init(size: CGSize, frames: [(slot: Slot, frame: CGRect)] = []) {
    self.size = size
    self.frames = frames
  }
}

/// 与渲染对象分离的不可变几何树。构建时自底向上合并最小尺寸。
public struct LayoutSpec<Slot: Sendable>: Sendable {
  public let size: CGSize
  private let kind: Kind
  private let insets: LayoutInsets
  private let leafCount: Int

  private init(_ kind: Kind, content: CGSize, insets: LayoutInsets, leaves: Int) {
    self.kind = kind
    self.insets = insets
    leafCount = leaves
    size = CGSize(width: content.width + insets.width, height: content.height + insets.height)
    precondition(size.width.isFinite && size.height.isFinite && content.width >= 0 && content.height >= 0)
  }

  public static func leaf(_ slot: Slot, size: CGSize, insets: LayoutInsets = .init()) -> Self {
    Self(.leaf(slot), content: size, insets: insets, leaves: 1)
  }

  public static func spacer(minimum: CGFloat = 0) -> Self {
    precondition(minimum.isFinite && minimum >= 0)

    return Self(.spacer(minimum), content: .zero, insets: .init(), leaves: 0)
  }

  /// 先按内容求最小尺寸，再分配额外空间。显式固定尺寸优先。
  public static func stack(
    _ axis: LayoutAxis, _ children: [Self], spacing: CGFloat = 0,
    fixed: CGSize? = nil, insets: LayoutInsets = .init(),
    minimum: CGSize = .zero, alignment: LayoutAlignment = .start
  ) -> Self {
    precondition(spacing.isFinite && spacing >= 0)

    var measured = CGSize.zero
    var leaves = 0
    var flexible = 0

    for child in children {
      let extent = child.extent(in: axis)
      leaves += child.leafCount

      if case .spacer = child.kind {
        precondition(axis != .overlay, "叠放布局没有分配空白的主轴")
        flexible += 1
      }

      measured.width = axis == .horizontal ? measured.width + extent.width : max(measured.width, extent.width)
      measured.height = axis == .vertical ? measured.height + extent.height : max(measured.height, extent.height)
    }

    let gaps = CGFloat(max(0, children.count - 1)) * spacing
    if axis == .horizontal { measured.width += gaps }
    if axis == .vertical { measured.height += gaps }

    let content = fixed ?? CGSize(width: max(minimum.width, measured.width),
                                  height: max(minimum.height, measured.height))
    let extra = axis == .horizontal ? content.width - measured.width : content.height - measured.height
    let share = flexible == 0 ? 0 : max(0, extra) / CGFloat(flexible)

    return Self(.stack(axis, children, spacing, share, alignment), content: content, insets: insets, leaves: leaves)
  }

  /// 仅分配一份扁平结果缓冲区。
  public func plan() -> LayoutPlan<Slot> {
    var result = LayoutPlan<Slot>(size: size)
    result.frames.reserveCapacity(leafCount)
    place(at: .zero, in: &result)

    return result
  }

  private func extent(in axis: LayoutAxis, share: CGFloat = 0) -> CGSize {
    guard case let .spacer(minimum) = kind else { return size }

    let length = minimum + share

    return axis == .horizontal ? CGSize(width: length, height: 0) : CGSize(width: 0, height: length)
  }

  private func place(at origin: CGPoint, in plan: inout LayoutPlan<Slot>) {
    var point = CGPoint(x: origin.x + insets.left, y: origin.y + insets.top)

    switch kind {
    case let .leaf(slot):
      let content = CGSize(width: size.width - insets.width, height: size.height - insets.height)
      plan.frames.append((slot, CGRect(origin: point, size: content)))
    case .spacer:
      break
    case let .stack(axis, children, spacing, share, alignment):
      for child in children {
        let extent = child.extent(in: axis, share: share)
        var position = point

        if axis != .horizontal {
          position.x += alignment.offset(size.width - insets.width - extent.width)
        }

        if axis != .vertical {
          position.y += alignment.offset(size.height - insets.height - extent.height)
        }

        child.place(at: position, in: &plan)

        if axis == .horizontal { point.x += extent.width + spacing }
        if axis == .vertical { point.y += extent.height + spacing }
      }
    }
  }
}

public enum LayoutAxis: Sendable {
  case horizontal, vertical, overlay
}

/// 沿交叉轴对齐，叠放时两个方向都生效。
public enum LayoutAlignment: Sendable {
  case start, center, end

  fileprivate func offset(_ space: CGFloat) -> CGFloat {
    switch self {
    case .start: 0
    case .center: max(0, space) / 2
    case .end: max(0, space)
    }
  }
}

extension LayoutSpec {
  private enum Kind: Sendable {
    case leaf(Slot)
    case spacer(CGFloat)
    case stack(LayoutAxis, [LayoutSpec<Slot>], CGFloat, CGFloat, LayoutAlignment)
  }
}
