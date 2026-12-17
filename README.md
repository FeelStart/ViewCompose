# ViewCompose

面向 Swift 6（严格并发）的极简通用布局库。

## 模块结构

- **`LayoutCore`**：极简布局内核（仅 3 个声明：`SizeConstraints`、`LayoutResult`、`protocol Layout`），零 UIKit/AppKit 依赖。
- **`ViewCompose`**：基于 `LayoutCore` 的上层能力与平台适配：
  - `ViewCore` / `ViewBuilder` / `ViewPrimitives`：与 `Layout` 正交的声明式 `View` 协议、`@ViewBuilder`、`ViewID`、`MountSpec`、`MountLeaf`、`Text`、`ColorView`、`PlatformView` 与零重写容器桥接。
  - `MountEngine`：按 `ViewID` Diff、保持 Z-Order 的挂载引擎，支持跨 Cell 共享 `ViewReusePool` 与 UIKit/AppKit `LayoutMountView`。
  - `LayoutBuilder`：`@LayoutBuilder` 声明式语法（支持 `if / else / for` 与条件 `Sendable`）。
  - `StandardLayouts`：`HStack`、`VStack`、`ZStack`、`Padding`、`Sized`、`FixedSize`、`Weight`、`Spacer`。
  - `AdvancedLayouts`：`FlowLayout`（流式换行）与 `WaterfallLayout`（多列瀑布流）。
  - `ListEngine`：`HeightIndex`（Order-Statistic B-Tree，$O(\\log N)$ 增删改查）、`ScrollAnchorResolver`（锚点防抖动）与 `LazyList`（可视窗口虚拟化布局）。
  - `TextLayout`：基于 CoreText 的线程安全文本测量叶子节点与 `TextLayoutCache`。
  - `AsyncLayout`：`AsyncLayoutScheduler`（Single-Flight 异步调度与取消）与 `LayoutResultCache`。
  - `ReactiveLayout`：基于 Swift `Observation` 的 `ReactiveLayoutDriver`、`AsyncReactiveLayoutDriver` 与 `ReactiveLayoutHostView`。
  - `UIKitAdapter`：`ViewLeaf`（主线程直连存量 `UIView`）、`Bound` / `.bind`（后台预排绑定 `Cell` 并自动处理复用显隐）。
  - `visitFrames(origin:scale:_:)`：绝对坐标展开与边缘像素对齐。

## 设计文档

- [极简 Layout 核心设计](docs/layout-design.md)

## 运行 Demo 与测试

```bash
# 启动 macOS 交互式可视化 Demo（也可直接用 Xcode 打开根目录 Package.swift 选择 ViewComposeDemoMacOS 运行）
swift run ViewComposeDemoMacOS

# 命令行快速冒烟验证
swift run ViewComposeDemoMacOS --smoke

# 打开 iOS Demo（UIKit + 异步 UITableView + Flow/Waterfall + Observation）
open Examples/iOSDemo/ViewComposeDemoIOS.xcodeproj

# 运行单元测试
swift test
```
