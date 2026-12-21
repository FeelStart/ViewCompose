import CoreGraphics
import Foundation
import LayoutCore

// MARK: - 1. 稳定身份（ViewID）

/// 视图树节点的稳定身份：按结构路径确定性派生，或通过 `.viewID(_:)` 显式覆盖。
public struct ViewID: Hashable, Sendable {
    public var rawValue: UInt64

    public static let root = ViewID(0x9E37_79B9_7F4A_7C15)

    public init(_ rawValue: UInt64 = 0) {
        self.rawValue = rawValue
    }

    /// 按子节点下标确定性派生新身份（不依赖进程随机种子，跨运行稳定）
    public func child(_ index: Int) -> ViewID {
        ViewID(Self.mix(rawValue, UInt64(bitPattern: Int64(index)) ^ 0xA076_1D64_78BD_642F))
    }

    /// 按分支标签确定性派生新身份（用于 if / else 条件切换时隔离分支身份）
    public func branch(_ tag: UInt64) -> ViewID {
        ViewID(Self.mix(rawValue, tag ^ 0xE703_7ED1_A0B4_28DB))
    }

    /// 按显式业务键派生稳定身份（用于动态列表 / 重排场景；基于 Swift `Hasher`，在同一进程生命周期内稳定）
    public func keyed<K: Hashable>(_ key: K) -> ViewID {
        var hasher = Hasher()
        hasher.combine(rawValue)
        hasher.combine(ObjectIdentifier(K.self))
        hasher.combine(key)
        return ViewID(UInt64(bitPattern: Int64(hasher.finalize())))
    }

    private static func mix(_ a: UInt64, _ b: UInt64) -> UInt64 {
        var x = a ^ (b &+ 0x9E37_79B9_7F4A_7C15 &+ (a << 6) &+ (a >> 2))
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        return x ^ (x >> 31)
    }
}

// MARK: - 2. 渲染与复用蓝图（MountSpec）

/// 线程安全的类型擦除 `Hashable & Sendable` 键，用于 `MountEngine` 在属性未变化时跳过冗余 `update`。
public struct AnyHashableSendable: Hashable, Sendable {
    private let _base: any Hashable & Sendable
    private let _equals: @Sendable (any Hashable & Sendable) -> Bool
    private let _hash: @Sendable (inout Hasher) -> Void

    public var base: any Hashable & Sendable { _base }

    public init<T: Hashable & Sendable>(_ base: T) {
        self._base = base
        self._equals = { other in
            guard let typed = other as? T else { return false }
            return base == typed
        }
        self._hash = { hasher in
            hasher.combine(ObjectIdentifier(T.self))
            hasher.combine(base)
        }
    }

    public static func == (lhs: AnyHashableSendable, rhs: AnyHashableSendable) -> Bool {
        lhs._equals(rhs._base)
    }

    public func hash(into hasher: inout Hasher) {
        _hash(&hasher)
    }
}

/// 宿主级统一命中测试区域（由 `.onTap` 或 `RichText` 链接产出，不创建任何原生控件或常驻高亮视图）。
struct _TapRegionSpec: Sendable {
    let id: ViewID
    let cornerRadius: CGFloat
    let accessibilityLabel: String?
    /// 同一逻辑交互块（如跨行富文本链接）共享同一个分组键，按下时同组所有矩形联动高亮。
    let highlightGroupID: String?
    /// 自定义按下背景高亮色；`nil` 时使用适配深浅色的默认按压高亮。
    let highlightColor: ComposeColor?
    /// 高亮绘制时的额外外扩内边距（正值表示向外扩展，如富文本链接左右微扩 2pt）。
    let highlightOutsets: EdgeInsets
    /// 可选关联视图 ID：当非 nil 时，宿主将背景高亮插到该视图图层正下方，并向其推送按压态 token（支持按下变字色）。
    let highlightTargetViewID: ViewID?
    /// 推送给 `highlightTargetViewID` 对应视图的按压态标识（如 `RichText` 的 `spanIndex`）。
    let highlightToken: AnyHashableSendable?
    let action: (@MainActor @Sendable () -> Void)?
    /// 可选长按回调（按压超过 `minimumLongPressDuration` 后触发，触发后本次松手不再重复触发 `action`）。
    let longPressAction: (@MainActor @Sendable () -> Void)?
    let minimumLongPressDuration: TimeInterval

    init(
        id: ViewID,
        cornerRadius: CGFloat,
        accessibilityLabel: String?,
        highlightGroupID: String? = nil,
        highlightColor: ComposeColor? = nil,
        highlightOutsets: EdgeInsets = EdgeInsets(all: 0),
        highlightTargetViewID: ViewID? = nil,
        highlightToken: AnyHashableSendable? = nil,
        action: (@MainActor @Sendable () -> Void)? = nil,
        longPressAction: (@MainActor @Sendable () -> Void)? = nil,
        minimumLongPressDuration: TimeInterval = 0.45
    ) {
        self.id = id
        self.cornerRadius = cornerRadius
        self.accessibilityLabel = accessibilityLabel
        self.highlightGroupID = highlightGroupID
        self.highlightColor = highlightColor
        self.highlightOutsets = highlightOutsets
        self.highlightTargetViewID = highlightTargetViewID
        self.highlightToken = highlightToken
        self.action = action
        self.longPressAction = longPressAction
        self.minimumLongPressDuration = max(0.1, minimumLongPressDuration)
    }
}

/// 内部协议：允许挂载视图接收宿主统一 Hit-Test 下发的按压态 token（如 `RichText` 按下变字色）。
@MainActor
protocol _HighlightStateReceiving: AnyObject {
    func setActiveHighlight(token: AnyHashableSendable?)
}

/// 装入 `LayoutResult.payload` 的统一渲染载荷，彻底解耦几何求解与视图挂载。
public struct MountSpec: Sendable {
    public var id: ViewID
    /// 复用池分桶键；`nil` 表示持久视图实例，不进入 `ViewReusePool` 复用。
    public var reuseID: String?
    /// 可选状态等价键：同 `ViewID` 复用且 `stateKey` 未变化时跳过冗余 `update` 调用。
    public var stateKey: AnyHashableSendable?
    /// 主线程创建原生视图（当 `reuseID != nil` 时由 `ViewReusePool` 缓存复用）
    public var make: @MainActor @Sendable () -> AnyObject
    /// 主线程幂等更新视图属性，同时接收几何阶段产出的 `artifact`（如 `TextLayoutArtifact`）
    public var update: @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void
    /// 视图从宿主移除（进入复用池或销毁）前在主线程调用，用于取消异步加载、动画或清理临时状态。
    public var onRecycle: (@MainActor @Sendable (AnyObject) -> Void)?
    /// 几何阶段产出的不可变附带产物（透传给 `update`，避免被外层包装覆盖）
    public var artifact: (any Sendable)?

    public init(
        id: ViewID,
        reuseID: String?,
        stateKey: AnyHashableSendable? = nil,
        make: @escaping @MainActor @Sendable () -> AnyObject,
        update: @escaping @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void,
        onRecycle: (@MainActor @Sendable (AnyObject) -> Void)? = nil,
        artifact: (any Sendable)? = nil
    ) {
        self.id = id
        self.reuseID = reuseID
        self.stateKey = stateKey
        self.make = make
        self.update = update
        self.onRecycle = onRecycle
        self.artifact = artifact
    }
}

// MARK: - 3. 唯一对外视图协议（与 Layout 正交，不继承 Layout）

public protocol View {
    associatedtype Body: View = Never
    @ViewBuilder var body: Body { get }
}

public extension View where Body == Never {
    var body: Never {
        fatalError("\(Self.self) is a primitive View and has no body")
    }
}

extension Never: View {
    public var body: Never {
        fatalError("Never has no body")
    }
}

// MARK: - 4. 内部 View -> Layout 降级桥接（对业务透明，零修改 LayoutCore）

protocol _ViewLowering {
    func _makeLayout(id: ViewID) -> any Layout
}

protocol _ViewChildrenProvider {
    func _collectViewLayouts(id: ViewID, into buffer: inout [any Layout])
}

/// 标记节点已通过 `.viewID(_:)` 提供显式身份，允许外层包装器透明透传显式身份以跳过位置下标混入。
protocol _ExplicitViewID {
    func _resolveExplicitViewID(base: ViewID) -> ViewID?
}

func _resolveExplicitViewID(_ view: any View, base: ViewID) -> ViewID? {
    (view as? any _ExplicitViewID)?._resolveExplicitViewID(base: base)
}

/// 允许元数据/样式包装器透明透传权重，避免修饰器顺序导致 `.weight()` 失效
protocol _TransparentLayoutWrapper {
    var _wrappedLayout: any Layout { get }
}

func _resolveLayoutWeight(_ layout: any Layout) -> CGFloat {
    let resolved = resolveLayoutData(WeightKey.self, on: layout)
    if resolved != WeightKey.defaultValue { return resolved }
    if let weighted = layout as? any _WeightProviding {
        return weighted._layoutWeight
    }
    if let wrapper = layout as? any _TransparentLayoutWrapper {
        return _resolveLayoutWeight(wrapper._wrappedLayout)
    }
    return 0
}

func _lowerView<V: View>(_ view: V, id: ViewID) -> any Layout {
    if let primitive = view as? any _ViewLowering {
        return primitive._makeLayout(id: id)
    }
    return _lowerView(view.body, id: id)
}

func _lowerViewChildren<V: View>(_ content: V, id: ViewID) -> [any Layout] {
    var buffer: [any Layout] = []
    if let provider = content as? any _ViewChildrenProvider {
        provider._collectViewLayouts(id: id, into: &buffer)
    } else {
        buffer.append(_lowerView(content, id: id.child(0)))
    }
    return buffer
}

/// 类型擦除盒：让降级后的 `[any Layout]` 直接复用所有标准/高级 `Layout` 容器算法
struct _AnyLayoutBox: Layout, _TransparentLayoutWrapper {
    let base: any Layout

    var _wrappedLayout: any Layout { base }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        base.layout(in: constraints)
    }
}

struct _AnyLayoutChildren: Layout, _LayoutChildrenProvider {
    let children: [any Layout]

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var items: [LayoutResult] = []
        var maxW: CGFloat = 0
        var maxH: CGFloat = 0
        for child in children {
            let r = child.layout(in: constraints)
            maxW = max(maxW, r.frame.width)
            maxH = max(maxH, r.frame.height)
            items.append(r)
        }
        return LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: maxW, height: maxH))),
            children: items
        )
    }

    func _collectChildren(into buffer: inout [any Layout]) {
        buffer.append(contentsOf: children)
    }
}

// MARK: - 5. View 几何求解入口（同步 & 后台 Sendable 均适用）

public extension View {
    /// 将声明式 `View` 降级为纯几何 `Layout` 并在指定约束下求解。
    /// 当 `Self: Sendable` 时可安全在后台线程（如 `Task.detached`）调用。
    func layout(in constraints: SizeConstraints, rootID: ViewID = .root) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        return _lowerView(self, id: rootID).layout(in: constraints)
    }
}

private struct LoweredViewRoot<V: View & Sendable>: Layout, Sendable {
    let view: V
    let rootID: ViewID
    func layout(in constraints: SizeConstraints) -> LayoutResult {
        view.layout(in: constraints, rootID: rootID)
    }
}

public extension AsyncLayoutScheduler {
    /// 提交最新 `View` 快照到后台 Single-Flight 求解（仅接受 `View & Sendable`）。
    func layout<V: View & Sendable>(
        _ root: V,
        in constraints: SizeConstraints,
        rootID: ViewID = .root,
        priority: TaskPriority = .userInitiated
    ) async -> LayoutResult? {
        await layout(LoweredViewRoot(view: root, rootID: rootID), in: constraints, priority: priority)
    }
}
