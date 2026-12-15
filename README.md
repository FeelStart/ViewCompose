# LayoutComposer

从「设计现代 Swift UIKit 布局框架」的原型提取的独立 Swift Package。使用 Swift 6，UIKit 模块最低支持 iOS 15，无第三方依赖。

| 产品 | 用途 |
| --- | --- |
| `LayoutCore` | 用 `Measurable`、`Layout` 和 `LayoutResult` 组合可跨 actor 传递的几何计算。也可用 `LayoutSpec` 生成有序的栈布局坐标。 |
| `LayoutComposer` | 在 `@MainActor` 使用 `ViewLayout` 声明现有视图，由 `LayoutHost` 按实例身份挂载并更新 frame。`LayoutProviding` 提供页面和普通视图的入口。 |

项目自己的文本测量、列表缓存和渲染逻辑可以通过协议与坐标结果接入。知识星球的 Feed、主题、控件及命名空间适配留在原型仓库。

## 安装

在 Xcode 的 **File → Add Package Dependencies → Add Local** 选择此目录。需要 UIKit 页面布局时添加 `LayoutComposer`。直接实现或调用几何算法的目标可添加 `LayoutCore`，并使用 `import LayoutCore`。

## 声明 UIKit 页面

```swift
import UIKit
import LayoutComposer

@MainActor
final class DetailsViewController: UIViewController, LayoutProviding {
  private let titleLabel = UILabel()
  private let detailsLabel = UILabel()
  @LayoutState private var showsDetails = true

  var body: some ViewLayoutElement {
    ViewLayout.VStack(spacing: 8) {
      titleLabel
      if showsDetails {
        ViewLayout.row(detailsLabel)
      }
    }
    .padding(16)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    ViewLayout.props(titleLabel).text("标题").themeColor(.label)
    _ = ViewLayout.props(detailsLabel).text("详情").numberOfLines(0)
    setupLayout(observing: $showsDetails)
  }

  func toggleDetails() {
    showsDetails.toggle()
  }
}
```

页面可传入尚未挂载的 `UIScrollView`。`setupLayout` 会自动使用控制器的安全区。仅内容尺寸变化时调用 `invalidateLayout()`，树的结构或布局参数变化时调用 `reloadLayout()`。传入 `observing` 的状态变化会触发重建。

Cell 可持有 `LayoutHost` 和现有子视图，在 `layoutSubviews` 设置宿主外框后调用 `host.render(body, proposal: .init(width: host.bounds.width))`。也可使用 `host.apply(_:viewFor:)` 将 `LayoutPlan` 中的槽位映射到真实视图。每个槽位需要一个不同的视图实例，宿主负责其直接子视图的外框。

`HStack`、`VStack` 和 `OverlayStack` 分别负责横排、纵排和叠放。`Spacer` 在横纵栈内平分余量。`row` 需要父布局提供有限的宽度。普通叶子使用视图的固有尺寸，或通过 `.size(width:height:)` 明确给定尺寸。页面栈按物理坐标排布，内容越过可用空间时由调用方决定尺寸与截断。

## 预计算坐标

```swift
import CoreGraphics
import LayoutCore

struct BannerLayout: Layout {
  // 子元素由业务测量器提供。这里用一个 CGSize 作为示例。
  func measure(
    _ proposal: ProposedSize, subviews: CGSize, environment: LayoutEnvironment
  ) -> LayoutMeasurement<CGSize> {
    let width = proposal.width ?? (subviews.width + 24)
    return .init(size: CGSize(width: width, height: subviews.height + 24), cache: subviews)
  }

  func placeSubviews(in bounds: CGRect, cache: CGSize, environment: LayoutEnvironment) -> CGRect {
    environment.frame(in: bounds, leading: 12, top: 12, size: cache)
  }
}

let banner = BannerLayout()(CGSize(width: 180, height: 36))
let measured = banner.measure(.init(width: 320), environment: .init(displayScale: 2))
let height = measured.size.height
let result = measured.place(at: .zero)
```

相同宽度与环境可以复用测量结果，在不同原点放置。需要多个有名字的坐标时，可用自定义的 `Sendable` 结构体作为 `Layout.Frames`。计算 RTL 坐标时将方向放入 `LayoutEnvironment`，并调用 `frame(in:leading:top:size:)`。

## 验证

```sh
swift test -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
xcrun swift build --triple "$(uname -m)-apple-ios15.0-simulator" \
  --sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
```
