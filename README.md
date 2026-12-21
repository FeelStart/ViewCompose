# ViewCompose

面向 **Swift 6（严格并发）** 的极简声明式布局与视图组合引擎。  
用 3 个声明的纯值布局内核 + 后台无锁 CoreText/RichText 排版 + `CALayer` 扁平挂载与宿主级统一 Hit-Test，为 iOS / macOS 构建高性能声明式界面与长列表。

## 核心特性

- **极简布局内核（`LayoutCore`）**：仅包含 `SizeConstraints`、`LayoutResult`、`protocol Layout` 三个声明，零 UIKit / AppKit 依赖、零 `throws`，纯值单遍求解。
- **Swift 6 严格并发隔离**：所有纯值 `View` / `Layout` / `Text` / `RichText` / `Image` / `Button` 均遵循 `Sendable`，可在后台线程安全排版与预热；直接绑定存量 `UIView` / `NSView` 的 `ViewLeaf` / `HostedView` 在编译期显式标记非 `Sendable`，杜绝跨线程误用。
- **高性能文本与原生 `RichText`**：
  - 后台无锁 CoreText 排版 + $O(1)$ LRU 缓存，主线程零重复排版直接绘制；
  - `Text` 支持链式修饰（`.font` / `.foregroundColor` / `.lineLimit` / `.minimumLineHeight` / `.letterSpacing` / `.truncationMode` / `.underline` / `.strikethrough` / `.accessibilityLabel`）；
  - `RichText` 原生支持 `@TextSpanBuilder`、多样式片段、内联图文附件（`TextSpan.badge` / `.icon` / `.image`）、跨行链接整段 `CAShapeLayer` 联动高亮、按压字色反色（`highlightedTextColor`）以及与外层卡片 `.onTap` 无冲突共存（零额外链接 `UIButton`）。
- **扁平挂载与宿主统一渲染（`MountEngine`）**：
  - `ColorView` / `Divider` / `.background(...)` 直接挂载为纯 `CALayer`（零多余 `UIView` 响应链）；
  - `.onTap` 与 `RichText` 链接复用宿主单层 `CAShapeLayer` Hit-Test、分组高亮与淡出动效；
  - `MountSpec.stateKey` 自动跳过未变更视图更新，`visibleRect` 支持长滚动页增量挂载与跨 Cell 共享 `ViewReusePool`。
- **完整列表与响应式运行时**：
  - `HeightIndex`（Order-Statistic B-Tree $O(\log N)$ 测高索引）+ `ScrollAnchorResolver` 锚点防抖 + `ComposeTableView` 后台时间片预算预热与 `applyItems` 增量差分；
  - 基于 Swift `Observation` 的 `ReactiveLayoutDriver`，支持首帧同步防白屏与 RunLoop `.beforeCommit` 帧合批。

## 快速上手

### 1. 声明式卡片（零 AutoLayout、纯值 `Sendable`）

```swift
import ViewCompose

struct ArticleCardView: View, Sendable {
    let title: String
    let subtitle: String
    let onLinkTap: @MainActor @Sendable (String) -> Void
    let onCardTap: @MainActor @Sendable () -> Void

    var body: some View {
        VStack(spacing: 10, alignment: .fill) {
            RichText(defaultFontSize: 15, lineSpacing: 4, onLinkTap: onLinkTap) {
                TextSpan.badge("置顶", backgroundColor: 0xEF4444, link: "badge:pin")
                TextSpan.icon(systemName: "sparkles", pointSize: 13, tint: 0xF59E0B)
                TextSpan(" \(title) ")
                TextSpan.link(
                    "@ViewCompose",
                    target: "user:vc",
                    weight: .semibold,
                    color: 0x2563EB,
                    highlightColor: 0x2563EB,
                    highlightedTextColor: 0xFFFFFF
                )
            }

            Text(subtitle)
                .font(size: 13)
                .foregroundColor(.secondaryLabel)
                .lineLimit(2)
                .minimumLineHeight(20)

            Divider()

            HStack(spacing: 8, alignment: .firstBaseline) {
                Text("¥99").font(size: 24, weight: .bold, design: .rounded).foregroundColor(0xEF4444)
                Text("¥299").font(size: 13).foregroundColor(.tertiaryLabel).strikethrough()
                Spacer()
                Button("立即查看", style: .filled(0x2563EB), action: onCardTap)
            }
        }
        .padding(14)
        .background(.systemBackground, cornerRadius: 14, border: .separator)
        .onTap(accessibilityLabel: title, onCardTap)
    }
}
```

### 2. 宿主渲染（iOS `ComposeHostingController`）

```swift
final class ArticleViewController: ComposeHostingController {
    init() {
        super.init(scrollable: true, incrementalMount: true) {
            ArticleCardView(
                title: "Swift 6 声明式布局引擎",
                subtitle: "后台无锁 CoreText 排版、CALayer 扁平挂载与宿主统一命中",
                onLinkTap: { target in print("Link:", target) },
                onCardTap: { print("Card tapped") }
            )
            .padding(horizontal: 16, vertical: 12)
        }
    }
}
```

## 模块结构

- **`LayoutCore`**：极简布局内核（仅 3 个声明：`SizeConstraints`、`LayoutResult`、`protocol Layout`），零 UIKit/AppKit 依赖。
- **`ViewCompose`**：基于 `LayoutCore` 的上层能力与平台适配：
  - `Layout/`：
    - `LayoutBuilder`（`@LayoutBuilder`）
    - `LayoutData`（开放 `LayoutDataKey`、`AlignmentLine`、`LayoutEnvironment` `@TaskLocal`、`IntrinsicSizeProviding` 与多载荷聚合）
    - `StandardLayouts`（`HStack` / `VStack` / `ZStack` 支持 `.fill` 与 `.firstBaseline`、`Padding` / `Sized` / `Frame` / `AspectRatio` / `FixedSize` / `FlexibleSize` / `Weight` / `LayoutPriority` / `Spacer`）
    - `AdvancedLayouts`（`FlowLayout` / `WaterfallLayout` / `GridLayout` 含 `.gridSpan(_:)`）
    - `TextLayout`（CoreText 后台排版、`FontWeight` / `FontDesign` / `TextAlignment` / `TextTruncationMode`、最小行高、字距、下划线/删除线与 $O(1)$ LRU `TextLayoutCache`）
    - `RichTextLayout`（`TextSpan`、`@TextSpanBuilder`、内联图文附件 `RichTextAttachment`、截断末行可点击尾标 `truncationSpans` / `.expandToken(...)`、跨行链接命中区、按压变字色与 $O(1)$ LRU `RichTextLayoutCache`）
  - `View/`：
    - `ViewCore` / `ViewBuilder` / `ComposeColor`（支持 Hex/RGBA、`.opacity(_:)`、Dark Mode 动态色与系统语义色）
    - `ViewPrimitives`（`View` 协议、`@ViewBuilder`、`ViewID`、`MountSpec`、`MountLeaf`、`Text`、`RichText`、`ColorView`、`Divider`、`Image` 含 `ComposeCGImage` 与圆角边框、`Button`、`.overlay(...)`、`.onTap` / `.onLongPress`、`PlatformView`、`HostedView`）
    - `MountEngine`（按 `ViewID` Diff、`UIView`/`NSView` 与纯 `CALayer` 混排 Z-Order、宿主级统一点击/长按 Hit-Test 与多矩形分组高亮、`animated` 布局过渡动效、`visibleRect` 增量挂载与 `ViewReusePool`）
  - `Runtime/`：
    - `ListEngine`（`HeightIndex` Order-Statistic B-Tree、`ScrollAnchorResolver`、`LazyList`）
    - `AsyncLayout`（`AsyncLayoutScheduler` Single-Flight 调度、$O(1)$ LRU `LayoutResultCache` 与子树记忆化 `SubtreeMemoCache` / `.memoized()`）
    - `ReactiveLayout`（Swift `Observation` 驱动、`InitialLayoutMode.syncFirstFrame` 与 RunLoop `.beforeCommit` 合批）
  - `Platform/`：
    - `ComposeHostingController`（UIKit / AppKit 声明式 VC 宿主）
    - `ComposeTableView`（iOS 声明式高性能列表，支持 `applyItems` 增量差分、后台时间片预算预热与 `scrollViewDelegate` 转发）
    - `UIKitAdapter`（`ComposeLayoutView` 零样板基类、`ViewLeaf`、`UIView.applyLayout` / `measureLayout`、`Bound` / `.bind`）与 `AppKitAdapter`（`ComposeLayoutView`、`NSViewLeaf`、`NSView.applyLayout` / `measureLayout`）
  - `ViewCompose.swift`：总入口，重新导出 `LayoutCore` 并提供 `visitFrames(origin:scale:visibleRect:_:)` 绝对坐标展开、视口剪枝与边缘像素对齐。

## 性能基准（Benchmark）

在 Apple Silicon（macOS 14+，Release 构建 `swift run -c release ViewComposeBenchmark`）下的实测数据：

| 场景 | 平均耗时 / 视图数 | 对比说明 |
|---|---|---|
| 纯几何 20 行复杂嵌套树（100+ 节点） | **245.9 µs / 帧** | 单遍值类型求解，无约束求解器开销 |
| 复杂富文本卡片冷排（CoreText + 内联徽章 + 链接） | **328.6 µs / 张** | 相比等价 Auto Layout `NSStackView`（1456.4 µs）快 **4.4×** |
| 复杂富文本卡片热排（CoreText LRU 命中） | **72.1 µs / 张** | 相比 Auto Layout 快 **20.2×** |
| 20 张卡片局部刷新（1 张变化）：无记忆化 vs `.memoized()` | **1523.3 µs → 64.7 µs** | 子树记忆化跳过 19 张未变卡片，提速 **23.5×** |
| 单张卡片原生视图数（CALayer 扁平化） | **8 个原生视图** | 相比 Auto Layout `NSStackView`（25 个原生视图）减少 **68%**（含 2 个零视图链接命中区） |
| 万级列表视口裁剪（10,000 items `LazyList`） | **0.45 µs / 次** | Order-Statistic B-Tree $O(\log N)$ 检索 |
| 100 张卡片长页 `Incremental Mount` 滚动刷新 | **192.7 µs / 次** | 仅常驻视口内 37 个原生视图，离屏自动回池 |

## 安装（Swift Package Manager）

```swift
dependencies: [
    .package(url: "https://github.com/FeelStart/ViewCompose.git", from: "0.2.0")
]
```

## 平台支持分级

- **iOS 17+（主平台，一级支持）**：提供完整声明式渲染、`ComposeHostingController`、`ComposeTableView`、Dark Mode 实时响应、VoiceOver 无障碍与存量 `UIView` 互操作。
- **macOS 14+（辅助平台，跨平台验证与基础宿主）**：提供完整跨平台 `LayoutCore` / `View` / `Runtime` 内核、`LayoutMountView`、`ComposeHostingController` 与 `NSView.applyLayout` 基础桥接（不包含 UIKit 专属的 `ComposeTableView` / `Bound`）。

## 设计文档与变更记录

- [极简 Layout 核心设计](docs/layout-design.md)
- [极简 View 核心设计](docs/view-design.md)
- [CHANGELOG](CHANGELOG.md)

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

# 运行单元测试（66 tests）
swift test

# 运行 Release 性能基准测试
swift run -c release ViewComposeBenchmark
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
