#if canImport(UIKit)
import UIKit

/// 页面和普通视图共用一个入口。body 声明一个根节点，控件由业务对象持有。
@MainActor
public protocol LayoutProviding: AnyObject {
  associatedtype Body: ViewLayoutElement

  @LayoutBuilder var body: Body { get }
  var layoutRoot: UIView? { get }
}

public extension LayoutProviding where Self: UIViewController {
  var layoutRoot: UIView? { viewIfLoaded }
}

public extension LayoutProviding where Self: UIView {
  var layoutRoot: UIView? { self }
}

public extension LayoutProviding {
  /// 在 viewDidLoad 或视图初始化时安装一次。只订阅影响布局结构的状态。
  func setupLayout<each Value: Equatable>(
    scrollView: UIScrollView? = nil, observing states: repeat LayoutState<each Value>
  ) {
    guard let root = layoutRoot, viewport == nil else { return }

    let viewport = LayoutViewport(owner: self, frame: root.bounds, scrollView: scrollView)
    root.addSubview(viewport)
    repeat viewport.observe(each states)
  }

  /// 实例与布局参数未变，仅需重新测量内容。
  func invalidateLayout() {
    viewport?.invalidate()
  }

  /// 分支、顺序、固定尺寸或间距有变化，重新读取声明。
  func reloadLayout() {
    viewport?.reload()
  }

  private var viewport: LayoutViewport<Self>? {
    guard let root = layoutRoot else { return nil }

    for case let view as LayoutViewport<Self> in root.subviews where view.owner === self {
      return view
    }

    return nil
  }
}

/// 只监听外框变化。滚动改变的是内层 scrollView.bounds.origin，不触发重新构树。
@MainActor
private final class LayoutViewport<Owner: LayoutProviding>: UIView {
  weak var owner: Owner?

  private var observations: [AnyObject] = []
  private let host = LayoutHost()
  private let scrollView: UIScrollView?
  private var content: Owner.Body?

  init(owner: Owner, frame: CGRect, scrollView: UIScrollView?) {
    self.owner = owner
    self.scrollView = scrollView
    super.init(frame: frame)

    autoresizingMask = [.flexibleWidth, .flexibleHeight]

    if let scrollView {
      precondition(scrollView.superview == nil, "请传入尚未挂载的滚动视图")
      scrollView.contentInsetAdjustmentBehavior = .never
      addSubview(scrollView)
      scrollView.addSubview(host)
    } else {
      addSubview(host)
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func observe<Value>(_ state: LayoutState<Value>) {
    let token = state.observe { [weak self] _ in self?.reload() }
    observations.append(token)
  }

  func invalidate() {
    // 让调用方对外层执行 layoutIfNeeded() 时也能同步刷新。
    superview?.setNeedsLayout()
    setNeedsLayout()
  }

  func reload() {
    content = nil
    invalidate()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()

    if owner is UIViewController { setNeedsLayout() }
  }

  override func layoutSubviews() {
    super.layoutSubviews()

    guard let owner else { return }

    // 页面消费一次安全区。嵌套组件使用父层分配的完整尺寸。
    let safe = owner is UIViewController ? superview?.safeAreaInsets ?? .zero : .zero
    let inset = scrollView?.contentInset ?? .zero
    let width = bounds.width - safe.left - safe.right - inset.left - inset.right
    let height = bounds.height - safe.top - safe.bottom - inset.top - inset.bottom

    guard width > 0, height > 0 else { return }

    let root = content ?? owner.body
    content = root
    let size = host.render(root, proposal: .init(width: width, minimumHeight: height))
    let contentHeight = max(height, size.height)

    guard let scrollView else {
      host.frame = CGRect(x: safe.left, y: safe.top, width: width, height: height)

      return
    }

    // 背景延伸到导航栏和底部，内容在首尾预留安全区。
    let frame = CGRect(x: safe.left, y: 0, width: bounds.width - safe.left - safe.right, height: bounds.height)
    if scrollView.frame != frame { scrollView.frame = frame }
    host.frame = CGRect(x: 0, y: safe.top, width: width, height: contentHeight)
    let extent = CGSize(width: width, height: safe.top + contentHeight + safe.bottom)
    if scrollView.contentSize != extent { scrollView.contentSize = extent }

    let maxY = extent.height + inset.bottom - frame.height
    if !scrollView.isTracking && !scrollView.isDecelerating && scrollView.contentOffset.y > maxY {
      scrollView.contentOffset.y = max(-inset.top, maxY)
    }
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let hit = super.hitTest(point, with: event)

    // 让标签与图片之间的空白也能触发外层 UIControl。
    if hit === host || hit === self { return nil }

    return hit
  }
}
#endif
