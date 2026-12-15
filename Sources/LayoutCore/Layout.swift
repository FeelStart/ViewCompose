import CoreGraphics

/// nil 表示该维度由内容决定。列表在入口校验有限宽度，允许高度自适应。
public struct ProposedSize: Sendable, Hashable {
  public let width: CGFloat?
  public let height: CGFloat?

  public init(width: CGFloat? = nil, height: CGFloat? = nil) {
    self.width = width
    self.height = height
  }

  public static let unspecified = Self()
  public static let zero = Self(width: 0, height: 0)
  public static let infinity = Self(width: .infinity, height: .infinity)
}

/// 字号使用宿主解析后的点数，避免重复缩放。
public struct LayoutEnvironment: Sendable, Hashable {
  public enum Direction: Sendable, Hashable {
    case leftToRight, rightToLeft
  }

  public let displayScale: CGFloat
  public let direction: Direction

  public init(displayScale: CGFloat, direction: Direction = .leftToRight) {
    precondition(displayScale.isFinite && displayScale > 0)
    self.displayScale = displayScale
    self.direction = direction
  }

  public func frame(in bounds: CGRect, leading: CGFloat, top: CGFloat, size: CGSize) -> CGRect {
    let x = direction == .leftToRight ? bounds.minX + leading : bounds.maxX - leading - size.width

    return CGRect(x: x, y: bounds.minY + top, width: size.width, height: size.height)
  }
}

public protocol Measurable: Sendable {
  func sizeThatFits(_ proposal: ProposedSize, environment: LayoutEnvironment) -> CGSize
}

/// 测量期间保留子元素尺寸。每次提议产生新值，放置时不再访问原始内容。
public struct LayoutMeasurement<Cache: Sendable>: Sendable {
  public let size: CGSize
  public let cache: Cache

  public init(size: CGSize, cache: Cache) {
    self.size = size
    self.cache = cache
  }
}

/// 只保留总尺寸和最终坐标，Frames 可以是固定字段或有序槽位。
public struct LayoutResult<Frames: Sendable>: Sendable {
  public let size: CGSize
  public let frames: Frames

  public init(size: CGSize, frames: Frames) {
    self.size = size
    self.frames = frames
  }
}

extension LayoutResult: Equatable where Frames: Equatable {}

/// 算法只接收可跨 actor 传递的数据。子元素的类型和坐标结构由具体布局决定。
public protocol Layout: Sendable {
  associatedtype Subviews: Sendable
  associatedtype Cache: Sendable
  associatedtype Frames: Sendable

  func measure(
    _ proposal: ProposedSize, subviews: Subviews, environment: LayoutEnvironment
  ) -> LayoutMeasurement<Cache>

  func placeSubviews(in bounds: CGRect, cache: Cache, environment: LayoutEnvironment) -> Frames
}

/// 绑定算法和子元素。组合后的容器可以继续作为另一个容器的测量对象。
public protocol LayoutElement: Measurable {
  associatedtype Algorithm: Layout
  var algorithm: Algorithm { get }
  var subviews: Algorithm.Subviews { get }
}

public extension LayoutElement {
  func measure(_ proposal: ProposedSize, environment: LayoutEnvironment) -> MeasuredLayout<Algorithm> {
    let layout = algorithm
    let measurement = layout.measure(proposal, subviews: subviews, environment: environment)

    return MeasuredLayout(algorithm: layout, measurement: measurement, environment: environment)
  }

  func sizeThatFits(_ proposal: ProposedSize, environment: LayoutEnvironment) -> CGSize {
    measure(proposal, environment: environment).size
  }

  func layout(
    _ proposal: ProposedSize, environment: LayoutEnvironment, at origin: CGPoint = .zero
  ) -> LayoutResult<Algorithm.Frames> {
    measure(proposal, environment: environment).place(at: origin)
  }
}

/// 绑定这一轮的算法、缓存和环境。父布局可以改变放置原点，改变宽度则必须重新测量。
public struct MeasuredLayout<Algorithm: Layout>: Sendable {
  fileprivate let algorithm: Algorithm
  fileprivate let measurement: LayoutMeasurement<Algorithm.Cache>
  fileprivate let environment: LayoutEnvironment

  public var size: CGSize { measurement.size }

  public func place(at origin: CGPoint) -> LayoutResult<Algorithm.Frames> {
    let bounds = CGRect(origin: origin, size: size)
    let frames = algorithm.placeSubviews(in: bounds, cache: measurement.cache, environment: environment)

    return LayoutResult(size: size, frames: frames)
  }
}

public struct LayoutGroup<Algorithm: Layout>: LayoutElement {
  public let algorithm: Algorithm
  public let subviews: Algorithm.Subviews
}

public extension Layout {
  func callAsFunction(_ subviews: Subviews) -> LayoutGroup<Self> {
    LayoutGroup(algorithm: self, subviews: subviews)
  }
}
