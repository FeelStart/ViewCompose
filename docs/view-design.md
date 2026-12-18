# ViewCompose — 极简 View 核心设计

> 面向 Swift 6（严格并发）的极简声明式视图内核：**与 `LayoutCore` 正交分层，以 `ViewID`、`MountSpec`、`protocol View` 三个核心概念串联几何与渲染**。

## 1. 核心思想

`View` **不是** `Layout`（不采用 `View: Layout` 继承），而是与 `Layout` **正交的组合关系**：

```text
View（身份 + 渲染蓝图 + 组合）
  ├── 几何通道 ──> LayoutCore（SizeConstraints -> LayoutResult，纯数学、可后台无锁算）
  └── 渲染通道 ──> MountEngine（ViewID Diff + ReusePool 跨 Cell 复用 + 属性回写）
```

把能外置的全部砍出 ViewCore，只保留不可再约简的本质：
- **不污染 `LayoutCore`**：`LayoutCore` 的 3 个声明（`SizeConstraints` / `LayoutResult` / `protocol Layout`）保持一行不动。
- **不强绑定 UIKit / AppKit**：ViewCore 不引入平台视图框架，通过 `@MainActor @Sendable` 蓝图闭包与平台层解耦。
- **彻底消除 `payload` 覆盖冲突**：所有渲染叶子统一通过 `MountSpec` 进入 `LayoutResult.payload`，同时透传几何阶段产出的 `artifact`（如 `TextLayoutArtifact`）。
- **样式变更不触发重排**：几何测量（`Layout`）与视觉更新（`update`）解耦；改颜色、透明度或点击回调时可复用缓存几何尺寸，仅执行视图属性更新。
- **条件 `Sendable` 守住并发红线**：纯值 `View` 树自动满足 `Sendable`，可在后台线程完成全树展开与测量；混入存量 `UIView` 的节点刻意非 `Sendable`，由 Swift 6 编译器拦截误入后台。

---

## 2. ViewCore 全部代码（~35 行）

```swift
import LayoutCore

// 1. 稳定身份：按树结构路径确定性派生，或由 .viewID(_:) 显式覆盖，用于 Diff 与状态保持
public struct ViewID: Hashable, Sendable {
    public var rawValue: UInt64

    public static let root = ViewID(0x9E37_79B9_7F4A_7C15)

    public init(_ rawValue: UInt64 = 0) {
        self.rawValue = rawValue
    }

    /// 按子节点下标确定性派生（不依赖进程随机种子，跨运行稳定）
    public func child(_ index: Int) -> ViewID {
        ViewID(Self.mix(rawValue, UInt64(bitPattern: Int64(index)) ^ 0xA076_1D64_78BD_642F))
    }

    /// 按分支标签确定性派生（用于 if / else 条件切换时隔离分支身份）
    public func branch(_ tag: UInt64) -> ViewID {
        ViewID(Self.mix(rawValue, tag ^ 0xE703_7ED1_A0B4_28DB))
    }

    /// 按显式业务键派生稳定身份（用于动态列表 / 重排场景）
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

// 2. 渲染与复用蓝图：装入 LayoutResult.payload 的唯一统一载荷
public struct MountSpec: Sendable {
    public var id: ViewID
    public var reuseID: String
    /// 主线程创建原生视图（由 ViewReusePool 按 reuseID 缓存复用）
    public var make: @MainActor @Sendable () -> AnyObject
    /// 主线程幂等更新视图属性，同时接收几何阶段产出的 artifact（如 CoreText 排版结果）
    public var update: @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void
    /// 几何阶段产出的不可变附带产物（透传给 update，避免被外层包装覆盖）
    public var artifact: (any Sendable)?

    public init(
        id: ViewID,
        reuseID: String,
        make: @escaping @MainActor @Sendable () -> AnyObject,
        update: @escaping @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void,
        artifact: (any Sendable)? = nil
    ) {
        self.id = id
        self.reuseID = reuseID
        self.make = make
        self.update = update
        self.artifact = artifact
    }
}

// 3. 唯一对外核心协议（业务组件只写 body）
public protocol View {
    associatedtype Body: View = Never
    @ViewBuilder var body: Body { get }
}

extension Never: View {
    public var body: Never { fatalError("Never has no body") }
}
```

> **为什么到这里不能再删？**
> - 删 `ViewID`：条件分支（`if/else`）切换或列表增删时无法识别“哪个视图是原来的”，Diff 与焦点/动画状态全部错乱。
> - 删 `MountSpec.reuseID`：只能每次新建销毁 `UIView`，彻底丧失跨 Cell 细粒度复用池性能优势。
> - 删 `update` 中的 `artifact` 参数：后台算好的 `TextLayoutArtifact` 无法无损传给主线程视图，被迫在主线程重复排版。

---

## 3. View 与 Layout 的极简桥接（零重写布局算法）

通过一个内部原语协议（外部业务无感知），把任意 `View` 树展开为 `LayoutCore` 可直接求解的 `Layout`：

```swift
/// 内部原语桥接：Body == Never 的叶子或容器通过它产出纯几何 Layout
protocol _ViewLowering {
    func _makeLayout(id: ViewID) -> any Layout
}

/// 统一叶子原语：把「几何测量 Layout」与「渲染蓝图 MountSpec」正交组合
public struct MountLeaf<Measure: Layout>: View, _ViewLowering {
    public var measure: Measure
    public var reuseID: String
    public var make: @MainActor @Sendable () -> AnyObject
    public var update: @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void

    func _makeLayout(id: ViewID) -> any Layout {
        _MountedLayout(id: id, measure: measure, reuseID: reuseID, make: make, update: update)
    }
}

extension MountLeaf: Sendable where Measure: Sendable {}

private struct _MountedLayout<Measure: Layout>: Layout {
    let id: ViewID
    let measure: Measure
    let reuseID: String
    let make: @MainActor @Sendable () -> AnyObject
    let update: @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = measure.layout(in: constraints)
        let artifact = r.payload // 保留几何阶段产物，不丢失！
        r.payload = MountSpec(
            id: id,
            reuseID: reuseID,
            make: make,
            update: update,
            artifact: artifact
        )
        return r
    }
}
```

- **容器白嫖现有 `Layout` 算法**：`HStack` / `VStack` / `ZStack` / `FlowLayout` / `WaterfallLayout` / `LazyList` / `Padding` 无需重写几何代码，只需在 `_makeLayout(id:)` 中为每个子 `View` 分配 `id.child(i)`（若子节点或其修饰链携带 `.viewID(_:)` 则透传显式身份，跳过位置下标；列表重排场景建议将 `.viewID(_:)` 贴在循环体顶层或其修饰链上）并转成子 `Layout`，直接复用原有单遍算法。
- **内置纯值原语与样式**：内置 `Text`（CoreText 后台排版，支持字重/字族/对齐与省略号截断）、`Image`（SF Symbols 与资源图）、`ColorView`、`ComposeColor`（支持 Hex、RGBA、Dark Mode `.dynamic(light:dark:)` 与系统语义色）及 `LayerStyle` 背景/圆角/边框修饰；`.onTap` 将底层命中控件与顶层非拦截高亮层分离，既避免父级吞掉嵌套子按钮事件，又确保不透明背景上的圆角按下反馈可见。

---

## 4. 平台挂载层：MountEngine + 跨 Cell 复用池

主线程只需一个通用的 **`LayoutMountView`**（UIKit/AppKit 各一个薄壳）和可共享的 **`ViewReusePool`**：

1. **输入**：后台或主线程算出的 `LayoutResult`（通过 `visitFrames(scale:)` 展开为像素对齐的 `[(CGRect, MountSpec)]`）。
2. **按 `ViewID` 做一次 $O(M)$ 集合 Diff**（$M$ 为当前卡片可见节点数，通常 $5\sim 20$）：
   - **保留的 `ViewID`**：原位安全更新 `frame`（带 `transform` 保护）并调用 `spec.update(view, artifact)`；
   - **消失的 `ViewID`**：从宿主移出并按 `spec.reuseID` 放回 `ViewReusePool`；
   - **新增的 `ViewID`**：优先从 `ViewReusePool[spec.reuseID]` 弹出复用，池空时调用 `spec.make()`，挂载并执行 `spec.update`。
3. **跨 Cell 共享池与列表封装**：整个 `UITableView / UICollectionView` 共享同一个 `ViewReusePool`（iOS 下自动响应内存警告清空），Cell A 滑出屏幕回收的视图可直接被 Cell B 复用；UIKit 侧可直接选用开箱即用的 `ComposeTableView`（内置通用 Cell、后台 LRU 预排缓存、`HeightIndex` 与 `ScrollAnchorResolver`）以及 `ComposeHostingController`（默认首帧同步提交消除白屏闪烁，后续变更自动后台 Single-Flight 求解）。
4. **存量逃生舱**：提供可复用的 `PlatformView` 以及用于托管持久实例（如 `UITableView` / `MKMapView`）的非 `Sendable` `HostedView`（空 `reuseID` 跳过复用池），同时保留 `UIView.applyLayout` / `NSView.applyLayout` 直接桥接，允许渐进迁移。

---

## 5. 业务侧写法对比（一次声明，后台算高，自动复用）

```swift
struct FeedCard: View, Sendable {
    let item: FeedItem

    var body: some View {
        HStack(spacing: 12, alignment: .top) {
            Text("#\(item.id % 100)", fontSize: 13, color: 0xFFFFFF)
                .background(item.accent, cornerRadius: 20)
                .size(width: 40, height: 40)

            VStack(spacing: 6) {
                HStack(spacing: 6, alignment: .center) {
                    Text(item.author, fontSize: 15, maxLines: 1)
                    if item.isVIP {
                        Text("PRO", fontSize: 10, color: 0xFFFFFF)
                            .padding(EdgeInsets(horizontal: 6, vertical: 2))
                            .background(0xF59E0B, cornerRadius: 4)
                    }
                }
                Text(item.body, fontSize: 14, color: 0x334155)
            }
            .weight(1)
        }
        .padding(16)
        .background(0xFFFFFF, cornerRadius: 12, border: 0xE2E8F0)
    }
}

// 后台线程预排（零 UIView 创建）：
let result = FeedCard(item: item).layout(in: .fixed(width: 375))

// 主线程通用 Cell 挂载（一行完成 Diff + 跨 Cell 复用）：
cell.mountView.render(result, reusePool: sharedPool)
```

---

## 6. 公共契约、边界约束与演进路线

### 4 条底线铁律
1. **正交不混血**：`View` 绝不继承 `Layout`；`LayoutCore` 保持纯几何零感知。
2. **`update` 必须幂等、`onRecycle` 清理副作用**：从 `ViewReusePool` 弹出的视图带有上一条数据的旧状态，`update` 必须覆盖所有可变属性与回调闭包；涉及异步加载、动画或计时器的组件通过 `onRecycle` 在视图移除/入池前及时取消。
3. **纯布局容器零视图开销、装饰层走纯 `CALayer`、点击走宿主统一 Hit-Test**：`HStack / VStack / ZStack / FlowLayout / WaterfallLayout / Padding` 不生成任何原生视图；`ColorView` 与 `.background` 直接挂载纯 `CALayer` 并响应深浅色切换；`.onTap` 通过宿主 `LayoutMountView` 逆序命中测试与临时高亮层处理，零常驻点击/高亮视图（一个可点击圆角文本卡片仅挂载 1 个 `UIView` + 1 个 `CALayer`）。
4. **克制状态范围**：不内置复杂的局部 `@State` 依赖图，统一配合 Swift `@Observable` 与单向数据流驱动卡片级重算 + `MountEngine` 细粒度 Diff。

### 公共契约与并发边界
- **复用语义显式化**：`MountSpec.reuseID: String?` 中 `nil` 表示持久实例（如 `HostedView`），绝不进入 `ViewReusePool`；非 `nil` 字符串表示按桶复用。
- **身份稳定性**：`ViewID.child(_:)` / `branch(_:)` 跨运行确定性稳定；`ViewID.keyed(_:)` 基于 Swift `Hasher`，在同一进程生命周期内稳定。同一帧出现重复 `ViewID` 时 Debug 断言报错、Release 保留首次出现节点。
- **并发安全**：纯值 `View` 条件满足 `Sendable`，可安全在后台线程求解；`ViewLeaf` / `NSViewLeaf` / `HostedView` 刻意非 `Sendable` 且仅允许在 `@MainActor` 同步求解；`TextLayoutArtifact` 为只读不可变排版产物，后台生成后可安全跨线程传递至主线程绘制。
- **平台定位**：以 **iOS 17+（UIKit）为主平台**，提供 `ComposeTableView`（内部代理隔离，通过 `scrollViewDelegate` 暴露滚动监听）、Dark Mode 与 VoiceOver 支持；**macOS 14+（AppKit）** 作为跨平台验证与基础宿主。
- **v1.0 非目标（后续演进）**：RTL 自动镜像布局、Dynamic Type 自动缩放、复杂手势/动画系统以及样式修饰器视图合并优化。
