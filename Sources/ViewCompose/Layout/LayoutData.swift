import CoreGraphics
import LayoutCore

// MARK: - 1. 开放的子项元数据通道（对标 SwiftUI LayoutValueKey / Compose ParentData）

/// 自定义布局数据键：允许子节点通过 `.layoutData(_:_:)` 向父容器传递元数据，
/// 并自动穿透 `.padding(...)`、`.background(...)`、`.onTap(...)` 等透明包装器。
public protocol LayoutDataKey {
    associatedtype Value: Sendable
    static var defaultValue: Value { get }
}

/// 内部统一元数据提供协议，允许内置包装器与开放的 `LayoutData` 共享同一穿透通道。
protocol _LayoutDataProviding {
    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value?
}

func _resolveLayoutDataOptional<K: LayoutDataKey>(_ key: K.Type, on layout: any Layout) -> K.Value? {
    if let provider = layout as? any _LayoutDataProviding,
       let value = provider._layoutDataValue(for: key)
    {
        return value
    }
    if let wrapper = layout as? any _TransparentLayoutWrapper {
        return _resolveLayoutDataOptional(key, on: wrapper._wrappedLayout)
    }
    return nil
}

/// 从任意 `Layout` 节点（含透明修饰包装器）读取指定 `LayoutDataKey` 的值。
public func resolveLayoutData<K: LayoutDataKey>(_ key: K.Type, on layout: any Layout) -> K.Value {
    _resolveLayoutDataOptional(key, on: layout) ?? K.defaultValue
}

/// 通用子项元数据包装器（同时支持 `Layout` 与声明式 `View`）。
public struct LayoutData<Key: LayoutDataKey, Child> {
    public var value: Key.Value
    public var child: Child

    public init(_ key: Key.Type = Key.self, value: Key.Value, child: Child) {
        self.value = value
        self.child = child
    }
}

extension LayoutData: Layout, _LayoutDataProviding, _TransparentLayoutWrapper where Child: Layout {
    var _wrappedLayout: any Layout { child }

    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        if K.self == Key.self {
            return value as? K.Value
        }
        return nil
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        child.layout(in: constraints)
    }
}

extension LayoutData: Sendable where Child: Sendable {}

public extension Layout {
    /// 为当前布局节点附加可穿透修饰器的自定义元数据，供父容器通过 `resolveLayoutData(_:on:)` 读取。
    func layoutData<K: LayoutDataKey>(_ key: K.Type, _ value: K.Value) -> LayoutData<K, Self> {
        LayoutData(key, value: value, child: self)
    }
}

// MARK: - 内置 LayoutDataKey

public enum WeightKey: LayoutDataKey {
    public static let defaultValue: CGFloat = 0
}

public enum LayoutPriorityKey: LayoutDataKey {
    public static let defaultValue: Double = 0
}

public enum SpacerMinLengthKey: LayoutDataKey {
    public static let defaultValue: CGFloat? = nil
}

// MARK: - 2. 布局环境上下文（对标 Compose MeasureScope 的 density / layoutDirection）

public enum LayoutDirection: Hashable, Sendable {
    case leftToRight
    case rightToLeft
}

/// 线程安全的轻量布局环境（通过 `@TaskLocal` 隐式透传，不污染 `LayoutCore` 签名）。
public struct LayoutEnvironment: Hashable, Sendable {
    public var displayScale: CGFloat
    public var layoutDirection: LayoutDirection

    public init(displayScale: CGFloat = 1, layoutDirection: LayoutDirection = .leftToRight) {
        self.displayScale = max(1, displayScale)
        self.layoutDirection = layoutDirection
    }

    @TaskLocal public static var current = LayoutEnvironment()
}

public extension Layout {
    /// 在指定 `LayoutEnvironment` 上下文中执行单遍布局求解。
    func layout(in constraints: SizeConstraints, environment: LayoutEnvironment) -> LayoutResult {
        LayoutEnvironment.$current.withValue(environment) {
            layout(in: constraints)
        }
    }
}

public extension View {
    /// 在指定 `LayoutEnvironment` 上下文中求解声明式 `View` 树。
    func layout(
        in constraints: SizeConstraints,
        rootID: ViewID = .root,
        environment: LayoutEnvironment
    ) -> LayoutResult {
        LayoutEnvironment.$current.withValue(environment) {
            layout(in: constraints, rootID: rootID)
        }
    }
}

// MARK: - 3. 节点固有尺寸探测协议（对标 Compose IntrinsicMeasurable）

/// 可选协议：允许自定义叶子或容器在不执行完整子节点排布的情况下报告固有最小/最大尺寸。
public protocol IntrinsicSizeProviding {
    func minIntrinsicWidth(for height: CGFloat) -> CGFloat
    func maxIntrinsicWidth(for height: CGFloat) -> CGFloat
    func minIntrinsicHeight(for width: CGFloat) -> CGFloat
    func maxIntrinsicHeight(for width: CGFloat) -> CGFloat
}

public extension Layout {
    /// 查询节点的最小固有宽度（默认通过 `SizeConstraints(minWidth: 0, maxWidth: 0, maxHeight: height)` 探测）。
    func minIntrinsicWidth(for height: CGFloat = .infinity) -> CGFloat {
        if let provider = self as? any IntrinsicSizeProviding {
            return provider.minIntrinsicWidth(for: height)
        }
        return layout(in: SizeConstraints(minWidth: 0, maxWidth: 0, minHeight: 0, maxHeight: height)).frame.width
    }

    /// 查询节点的最大固有宽度（默认通过无界宽度约束探测）。
    func maxIntrinsicWidth(for height: CGFloat = .infinity) -> CGFloat {
        if let provider = self as? any IntrinsicSizeProviding {
            return provider.maxIntrinsicWidth(for: height)
        }
        return layout(in: SizeConstraints(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: height)).frame.width
    }

    /// 查询节点的最小固有高度。
    func minIntrinsicHeight(for width: CGFloat = .infinity) -> CGFloat {
        if let provider = self as? any IntrinsicSizeProviding {
            return provider.minIntrinsicHeight(for: width)
        }
        return layout(in: SizeConstraints(minWidth: 0, maxWidth: width, minHeight: 0, maxHeight: 0)).frame.height
    }

    /// 查询节点的最大固有高度。
    func maxIntrinsicHeight(for width: CGFloat = .infinity) -> CGFloat {
        if let provider = self as? any IntrinsicSizeProviding {
            return provider.maxIntrinsicHeight(for: width)
        }
        return layout(in: SizeConstraints(minWidth: 0, maxWidth: width, minHeight: 0, maxHeight: .infinity)).frame.height
    }
}

// MARK: - 4. 开放的对齐线协议（对标 Compose AlignmentLine / SwiftUI explicitAlignment）

public struct AlignmentLine: Hashable, Sendable {
    public let id: String

    public init(_ id: String) {
        self.id = id
    }

    public static let firstBaseline = AlignmentLine("ViewCompose.firstBaseline")
}

/// 允许节点在不覆盖现有 `MountSpec` / `TextLayoutArtifact` 的情况下附加多份 `payload`。
struct _PayloadGroup: Sendable {
    let items: [any Sendable]
}

/// 在 `LayoutResult.payload` 中携带的显式对齐线偏移（相对于节点自身顶部）。
public struct AlignmentLineValues: Sendable {
    public var values: [AlignmentLine: CGFloat]

    public init(_ values: [AlignmentLine: CGFloat]) {
        self.values = values
    }
}

public extension LayoutResult {
    /// 在保留既有 `payload`（如 `MountSpec` / `TextLayoutArtifact`）的前提下附加显式对齐线偏移。
    func addingAlignmentLines(_ values: [AlignmentLine: CGFloat]) -> LayoutResult {
        var copy = self
        copy.payload = _appendPayload(copy.payload, AlignmentLineValues(values))
        return copy
    }

    /// 在保留既有 `payload` 的前提下附加单条显式对齐线偏移。
    func addingAlignmentLine(_ line: AlignmentLine, value: CGFloat) -> LayoutResult {
        addingAlignmentLines([line: value])
    }
}

func _appendPayload(_ existing: (any Sendable)?, _ extra: any Sendable) -> any Sendable {
    guard let existing else { return extra }
    if let group = existing as? _PayloadGroup {
        return _PayloadGroup(items: group.items + [extra])
    }
    return _PayloadGroup(items: [existing, extra])
}

func _extractPayload<T>(of type: T.Type, from payload: (any Sendable)?) -> T? {
    if let typed = payload as? T { return typed }
    if let group = payload as? _PayloadGroup {
        for item in group.items {
            if let typed = item as? T { return typed }
        }
    }
    return nil
}

/// 递归提取指定对齐线偏移（相对于节点自身顶部）。
public func resolveAlignmentLine(_ line: AlignmentLine, in result: LayoutResult) -> CGFloat? {
    if let explicit = _extractPayload(of: AlignmentLineValues.self, from: result.payload),
       let value = explicit.values[line]
    {
        return value
    }
    #if canImport(CoreText)
    if line == .firstBaseline {
        if let artifact = _extractPayload(of: TextLayoutArtifact.self, from: result.payload),
           let baseline = artifact.firstBaseline
        {
            return baseline
        }
        if let artifact = _extractPayload(of: RichTextLayoutArtifact.self, from: result.payload),
           let baseline = artifact.firstBaseline
        {
            return baseline
        }
        if let spec = _extractPayload(of: MountSpec.self, from: result.payload) {
            if let artifact = spec.artifact as? TextLayoutArtifact,
               let baseline = artifact.firstBaseline
            {
                return baseline
            }
            if let artifact = spec.artifact as? RichTextLayoutArtifact,
               let baseline = artifact.firstBaseline
            {
                return baseline
            }
        }
    }
    #endif
    for child in result.children {
        if let childValue = resolveAlignmentLine(line, in: child) {
            return child.frame.minY + childValue
        }
    }
    return nil
}
