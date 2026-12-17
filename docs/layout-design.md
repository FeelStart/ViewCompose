# ViewCompose — 极简 Layout 核心设计

> 面向 Swift 6（严格并发）的极简通用布局内核：**3 个核心声明、1 个协议、1 个方法、~25 行核心代码**。

## 1. 核心思想

布局的本质只有一个纯函数映射：

```text
SizeConstraints（父给区间） ──> Layout.layout(in:) ──> LayoutResult（相对 frame 树）
```

把能外置的全部砍出 Core，只保留不可再约简的数学核：
- **不自造几何类型**：直接使用 `CoreGraphics` 的 `CGFloat / CGSize / CGPoint / CGRect`（纯值、线程安全、与 UIKit/AppKit/CoreText 零转换；若未来跨 Linux/Android 再用 `#if canImport(CoreGraphics)` 兜底）。
- **`LayoutCore` 不引入 `protocol View`**：内核只保留 `protocol Layout`，组合纯布局可直接用 Swift 函数或结构体；上层与 `Layout` 正交的声明式 `View` 设计见 [view-design.md](view-design.md)。
- **结果树自相似**：`LayoutResult` 直接持有相对父节点的 `frame: CGRect` 与 `children: [LayoutResult]`，砍掉多余的嵌套 `Child` 包装类型。
- **不引入 `LayoutContext` / `LayoutCache` / `throws` / 像素对齐**：
  - **取消**：直接读 Swift 原生同步属性 `Task.isCancelled`，零参数污染、零 `try`。
  - **缓存**：在真正值钱的边界外置（列表按 `(itemID, version, width)` 缓存 `LayoutResult`，文本按 `TextSpec` 缓存测量），小容器零哈希开销。
  - **像素对齐**：属于光栅化渲染职责，下沉到平台适配层 `visitFrames(scale:)` 统一做边缘取整，Core 不感知屏幕 `scale`。
- **不强制 `Layout: Sendable`**：容器按子节点**条件遵守 `Sendable`**。
  - 主线程同步入口接受 `some Layout`（可直接混入现有 `UIView`）；
  - 后台异步入口接受 `some Layout & Sendable`（Swift 6 编译期自动拦截任何泄漏进后台的 `UIView`）。

---

## 2. Core 全部代码（~25 行）

```swift
import CoreGraphics

// 1. 输入契约：宽高约束区间（存四个 CGFloat，自动合成 Hashable & Sendable）
public struct SizeConstraints: Hashable, Sendable {
    public var minWidth: CGFloat
    public var maxWidth: CGFloat
    public var minHeight: CGFloat
    public var maxHeight: CGFloat

    public init(
        minWidth: CGFloat = 0,
        maxWidth: CGFloat = .infinity,
        minHeight: CGFloat = 0,
        maxHeight: CGFloat = .infinity
    ) {
        self.minWidth = minWidth
        self.maxWidth = maxWidth
        self.minHeight = minHeight
        self.maxHeight = maxHeight
    }

    public func constrain(_ size: CGSize) -> CGSize {
        CGSize(
            width: min(max(size.width, minWidth), maxWidth),
            height: min(max(size.height, minHeight), maxHeight)
        )
    }
}

// 2. 输出产物：相对父坐标的结果树（不可变、可跨线程传递）
public struct LayoutResult: Sendable {
    public var frame: CGRect
    public var children: [LayoutResult]
    /// 可选载荷：CoreText 预排版产物，或 @MainActor @Sendable 视图回写闭包
    public var payload: (any Sendable)?

    public init(
        frame: CGRect = .zero,
        children: [LayoutResult] = [],
        payload: (any Sendable)? = nil
    ) {
        self.frame = frame
        self.children = children
        self.payload = payload
    }
}

// 3. 唯一核心协议
public protocol Layout {
    func layout(in constraints: SizeConstraints) -> LayoutResult
}
```

> **为什么到这里不能再删？**
> - 删 `minWidth / minHeight`：无法区分精确尺寸（`min == max`）与上限约束（`0...max`），单遍 $O(N)$ 布局前提崩塌。
> - 删 `payload`：结果树退化为匿名矩形，被迫在 Core 引入 `id` 与外部映射表，复杂度反而上升。
> - 删 `protocol Layout`（改闭包）：无法表达条件 `Sendable`（`where Child: Sendable`），被迫在同步 `UIView` 与后台异步间二选一。

---

## 3. 容器与扩展写法（零 Core 侵入）

所有布局容器、修饰器、动态列表都只是普通的 `struct: Layout`；高频便利构造（如 `SizeConstraints.exact`）也按需放在上层 `extension`：

```swift
public struct Padding<Child: Layout>: Layout {
    public var inset: CGFloat
    public var child: Child

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        let h = inset * 2
        let inner = SizeConstraints(
            minWidth: max(0, constraints.minWidth - h),
            maxWidth: constraints.maxWidth.isFinite ? max(0, constraints.maxWidth - h) : .infinity,
            minHeight: max(0, constraints.minHeight - h),
            maxHeight: constraints.maxHeight.isFinite ? max(0, constraints.maxHeight - h) : .infinity
        )
        var r = child.layout(in: inner)
        r.frame.origin = CGPoint(x: inset, y: inset)
        let size = constraints.constrain(CGSize(width: r.frame.width + h, height: r.frame.height + h))
        return LayoutResult(frame: CGRect(origin: .zero, size: size), children: [r])
    }
}

// 关键：子节点可 Sendable 时，容器自动可 Sendable，天然支持后台计算
extension Padding: Sendable where Child: Sendable {}
```

- **值语义零污染**：父容器复用缓存的 `LayoutResult` 并设置 `r.frame.origin` 时，仅修改外层值拷贝，`children` 底层存储仍保持 CoW 共享。
- **权重 / 对齐**：做成轻量包装器（如 `Weight<Child>`），由 `HStack/VStack` 内部识别，不污染 `protocol Layout`。
- **单遍契约**：容器内每个子节点只调用一次 `child.layout(in:)`，保证 $O(N)$ 线性复杂度；弹性节点在无界约束（`.infinity`）下退化为包裹内容。

---

## 4. 平台适配层：展开对齐与融入现有 UIKit

### 4.1 展开绝对坐标 + 边缘像素对齐（Adapter 层）

```swift
public extension LayoutResult {
    func visitFrames(
        origin: CGPoint = .zero,
        scale: CGFloat = 1,
        _ body: (CGRect, (any Sendable)?) -> Void
    ) {
        let absX = origin.x + frame.origin.x
        let absY = origin.y + frame.origin.y
        let minX = (absX * scale).rounded() / scale
        let minY = (absY * scale).rounded() / scale
        let maxX = ((absX + frame.width) * scale).rounded() / scale
        let maxY = ((absY + frame.height) * scale).rounded() / scale

        body(
            CGRect(
                x: minX,
                y: minY,
                width: max(0, maxX - minX),
                height: max(0, maxY - minY)
            ),
            payload
        )

        let childOrigin = CGPoint(x: absX, y: absY)
        for child in children {
            child.visitFrames(origin: childOrigin, scale: scale, body)
        }
    }
}
```

### 4.2 极简融入现有 UIKit（全部依托 `payload`）

无需枚举、无需映射字典、不强接管 `addSubview`：

1. **现有 `UIView`（主线程同步，平替 AutoLayout）**
   - 直接把 `UIView` 放进 `HStack/VStack`（自动包成非 `Sendable` 叶子节点，内部调 `sizeThatFits` 并把回写闭包放进 `payload`），最后 `.apply(in: bounds)` 原位设坐标。
2. **现有 `Cell`（后台异步预排）**
   - 用 `.bind { (cell: FeedCell) in cell.titleLabel }` 把 `@MainActor @Sendable` 绑定闭包放进 `payload`；
   - 后台线程算完 `LayoutResult` 后，`heightForRowAt` 直接读 `result.frame.height`，主线程 `result.apply(to: cell)` 统一回写，并自动隐藏上轮出现但本轮缺席的视图（防复用串显）。
3. **动态复用子 View**
   - 有上限（如 0~9 张图）：直接用 Cell 的 `[UIImageView]` 数组 + 自动隐藏；
   - 无上限（如动态标签流）：使用上层 `LayoutMountView` + `ViewReusePool` 托管 Diff 与跨 Cell 复用，不侵入其余 `UIView`。

---

## 5. 底线约束（4 条铁律）

1. **单遍测量**：禁止容器内无缓存多遍探测子节点，防止 $O(2^D)$ 退化。
2. **坐标回写安全**：对带 `transform` 的 `UIView` 写 `bounds.size + center`，不直接写 `frame`；改 `CALayer` 时关闭隐式动画。
3. **延迟像素对齐**：`layout(in:)` 全程用原始 `CGFloat`，仅在适配层 `visitFrames(scale:)` 做边缘取整，消除 1px 缝隙。
4. **并发边界**：后台入口强制 `some Layout & Sendable`，让 Swift 6 编译器守住主线程安全；不写全局 `extension CGSize: Hashable`，避免与 SDK 或第三方库冲突。
