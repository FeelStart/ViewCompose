# ViewCompose

面向 Swift 6（严格并发）的极简声明式布局与视图组合引擎。

## 模块结构

- **`LayoutCore`**：极简布局内核（仅 3 个声明：`SizeConstraints`、`LayoutResult`、`protocol Layout`），零 UIKit/AppKit 依赖。
- **`ViewCompose`**：基于 `LayoutCore` 的上层能力与平台适配：
  - `Layout/`：`LayoutBuilder`（`@LayoutBuilder`）、`LayoutData`（开放的 `LayoutDataKey` 子项元数据通道、`AlignmentLine` 对齐线、`LayoutEnvironment` `@TaskLocal` 布局环境、`IntrinsicSizeProviding` 固有尺寸探测与多载荷聚合）、`StandardLayouts`（`HStack`/`VStack`/`ZStack` 支持 `.fill` 紧约束拉伸与 `.firstBaseline` 对齐、`Padding`/`Sized`/`FixedSize`/`FlexibleSize`/`Weight`/`LayoutPriority`/`Spacer`）、`AdvancedLayouts`（`FlowLayout`/`WaterfallLayout`）、`TextLayout`（CoreText 线程安全文本测量，支持 `FontWeight`/`FontDesign`/`TextAlignment`、省略号截断与 $O(1)$ LRU `TextLayoutCache`）、`RichTextLayout`（多样式片段 `TextSpan`、`@TextSpanBuilder`、后台预计算跨行链接命中区与 $O(1)$ LRU `RichTextLayoutCache`）。
  - `View/`：`ViewCore` / `ViewBuilder` / `ComposeColor`（封装内部表示，支持 Hex/RGBA、`.opacity(_:)`、Dark Mode 动态色与系统语义色）/ `ViewPrimitives`（与 `Layout` 正交的声明式 `View` 协议、`@ViewBuilder`、`ViewID` 修饰器穿透、`MountSpec` 含可选 `reuseID`、`stateKey` 与 `onRecycle` 钩子、`MountLeaf`、`Text`、`RichText`、`ColorView`、`Image`、`.onTap`、`PlatformView`、`HostedView`）与 `MountEngine`（按 `ViewID` Diff、维护 `UIView`/`NSView` 与纯 `CALayer` 混排 Z-Order、宿主级统一 Hit-Test、支持 `visibleRect` 增量挂载与跨 Cell 共享 `ViewReusePool`）。
  - `Runtime/`：`ListEngine`（`HeightIndex` Order-Statistic B-Tree $O(\log N)$ 增删改查、`ScrollAnchorResolver` 锚点防抖动、`LazyList` 同时支持 `Layout` 与声明式 `View` 虚拟化）、`AsyncLayout`（`AsyncLayoutScheduler` Single-Flight 调度与 $O(1)$ LRU `LayoutResultCache`）、`ReactiveLayout`（Swift `Observation` 响应式驱动，支持 `InitialLayoutMode.syncFirstFrame` 与 RunLoop `.beforeCommit` 帧合批）。
  - `Platform/`：`ComposeHostingController`（UIKit/AppKit 纯声明式 VC 宿主，默认首帧同步防闪烁、帧合批，iOS 支持 `incrementalMount`）、`ComposeTableView`（iOS 开箱即用声明式列表，内部代理隔离并支持 `scrollViewDelegate` 转发，内置时间片预算后台预排、复用池、锚点防抖与 `applyItems` 增量差分）、`UIKitAdapter`（`ViewLeaf`、`UIView.applyLayout`、`Bound`/`.bind`）与 `AppKitAdapter`（`NSViewLeaf`、`NSView.applyLayout`）。
  - `ViewCompose.swift`：总入口，重新导出 `LayoutCore` 并提供 `visitFrames(origin:scale:visibleRect:_:)` 绝对坐标展开、视口剪枝与边缘像素对齐。

## 安装（Swift Package Manager）

```swift
dependencies: [
    .package(url: "https://github.com/FeelStart/ViewCompose.git", branch: "main")
]
```

## 平台支持分级

- **iOS 17+（主平台，一级支持）**：提供完整声明式渲染、`ComposeHostingController`、`ComposeTableView`、Dark Mode 实时响应、VoiceOver 无障碍与存量 `UIView` 互操作。
- **macOS 14+（辅助平台，跨平台验证与基础宿主）**：提供完整跨平台 `LayoutCore` / `View` / `Runtime` 内核、`LayoutMountView`、`ComposeHostingController` 与 `NSView.applyLayout` 基础桥接（不包含 UIKit 专属的 `ComposeTableView` / `Bound`）。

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

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
