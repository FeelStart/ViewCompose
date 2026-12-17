# ViewCompose

面向 Swift 6（严格并发）的极简声明式布局与视图组合引擎。

## 模块结构

- **`LayoutCore`**：极简布局内核（仅 3 个声明：`SizeConstraints`、`LayoutResult`、`protocol Layout`），零 UIKit/AppKit 依赖。
- **`ViewCompose`**：基于 `LayoutCore` 的上层能力与平台适配：
  - `Layout/`：`LayoutBuilder`（`@LayoutBuilder`）、`StandardLayouts`（`HStack`/`VStack`/`ZStack`/`Padding`/`Sized`/`FixedSize`/`Weight`/`Spacer`）、`AdvancedLayouts`（`FlowLayout`/`WaterfallLayout`）、`TextLayout`（CoreText 线程安全文本测量与 `TextLayoutCache`）。
  - `View/`：`ViewCore` / `ViewBuilder` / `ViewPrimitives`（与 `Layout` 正交的声明式 `View` 协议、`@ViewBuilder`、`ViewID`、`MountSpec`、`MountLeaf`、`Text`、`ColorView`、`PlatformView`）与 `MountEngine`（按 `ViewID` Diff、维护 Z-Order、支持跨 Cell 共享 `ViewReusePool` 及 UIKit/AppKit `LayoutMountView`）。
  - `Runtime/`：`ListEngine`（`HeightIndex` Order-Statistic B-Tree $O(\log N)$ 增删改查、`ScrollAnchorResolver` 锚点防抖动、`LazyList` 虚拟化）、`AsyncLayout`（`AsyncLayoutScheduler` Single-Flight 调度与 `LayoutResultCache`）、`ReactiveLayout`（Swift `Observation` 响应式驱动）。
  - `Platform/`：`ComposeHostingController`（UIKit/AppKit 纯声明式 VC 宿主）、`UIKitAdapter`（`ViewLeaf`、`UIView.applyLayout`、`Bound`/`.bind`）与 `AppKitAdapter`（`NSViewLeaf`、`NSView.applyLayout`）。
  - `ViewCompose.swift`：总入口，重新导出 `LayoutCore` 并提供 `visitFrames(origin:scale:_:)` 绝对坐标展开与边缘像素对齐。

## 设计文档

- [极简 Layout 核心设计](docs/layout-design.md)
- [极简 View 核心设计](docs/view-design.md)

## 运行 Demo 与测试

```bash
# 用 Xcode 统一打开核心库 + iOS Demo + macOS Demo（推荐）
open ViewCompose.xcworkspace

# 命令行启动 macOS 交互式可视化 Demo
swift run --package-path Examples/macOSDemo ViewComposeDemoMacOS

# 命令行快速冒烟验证
swift run --package-path Examples/macOSDemo ViewComposeDemoMacOS --smoke

# 单独打开 iOS Demo 工程
open Examples/iOSDemo/ViewComposeDemoIOS.xcodeproj

# 运行单元测试
swift test
```
