import CoreGraphics
import LayoutCore

// MARK: - 宿主提交指标（可用于性能监控与调试展示）

public struct ComposeCommitMetrics: Sendable {
    public let size: CGSize
    public let mountedCount: Int
    public let poolCount: Int
    public let commitCount: Int
}

#if canImport(UIKit)
import UIKit

/// 纯声明式 UIKit 视图控制器宿主：
/// 零 `addSubview`、零 `viewDidLayoutSubviews`、自动追踪 `@Observable` 状态，默认后台 Single-Flight 求解并 Diff 挂载。
@MainActor
open class ComposeHostingController: UIViewController {
    private enum Driver {
        case async(AsyncReactiveLayoutDriver)
        case sync(ReactiveLayoutDriver)
    }

    public let scrollable: Bool
    public let reusePool: ViewReusePool
    public let mountView = LayoutMountView()
    public let scrollView = UIScrollView()

    private let makeDriver: @MainActor (SizeConstraints, @escaping @MainActor (LayoutResult) -> Void) -> Driver
    private let onCommit: (@MainActor (ComposeCommitMetrics) -> Void)?
    private var driver: Driver?
    private var lastConstraints: SizeConstraints?
    private var commitCount = 0

    /// 异步模式（推荐）：主线程仅追踪 `@Observable` 生成 `Sendable` 快照，后台无锁求解，主线程 Diff 挂载。
    public init<V: View & Sendable>(
        scrollable: Bool = true,
        rootID: ViewID = .root,
        reusePool: ViewReusePool = ViewReusePool(),
        scheduler: AsyncLayoutScheduler = AsyncLayoutScheduler(),
        priority: TaskPriority = .userInitiated,
        onCommit: (@MainActor (ComposeCommitMetrics) -> Void)? = nil,
        @ViewBuilder content: @escaping @MainActor () -> V
    ) {
        self.scrollable = scrollable
        self.reusePool = reusePool
        self.onCommit = onCommit
        self.makeDriver = { constraints, onUpdate in
            .async(AsyncReactiveLayoutDriver(
                constraints: constraints,
                rootID: rootID,
                scheduler: scheduler,
                priority: priority,
                view: content,
                onUpdate: onUpdate
            ))
        }
        super.init(nibName: nil, bundle: nil)
    }

    /// 同步模式：适合包含非 `Sendable` 视图或需要同步首帧立即完成的页面。
    public init<V: View>(
        scrollable: Bool = true,
        rootID: ViewID = .root,
        reusePool: ViewReusePool = ViewReusePool(),
        onCommit: (@MainActor (ComposeCommitMetrics) -> Void)? = nil,
        @ViewBuilder synchronousContent: @escaping @MainActor () -> V
    ) {
        self.scrollable = scrollable
        self.reusePool = reusePool
        self.onCommit = onCommit
        self.makeDriver = { constraints, onUpdate in
            .sync(ReactiveLayoutDriver(
                constraints: constraints,
                rootID: rootID,
                view: synchronousContent,
                onUpdate: onUpdate
            ))
        }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    open override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        if scrollable {
            scrollView.alwaysBounceVertical = true
            scrollView.addSubview(mountView)
            view.addSubview(scrollView)
        } else {
            view.addSubview(mountView)
        }
    }

    open override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let constraints: SizeConstraints
        if scrollable {
            scrollView.frame = view.bounds
            let width = scrollView.bounds.width
            guard width > 0 else { return }
            constraints = .fixed(width: width)
        } else {
            let safeFrame = view.bounds.inset(by: view.safeAreaInsets)
            guard safeFrame.width > 0, safeFrame.height > 0 else { return }
            mountView.frame = safeFrame
            constraints = .exact(width: safeFrame.width, height: safeFrame.height)
        }

        if driver == nil {
            lastConstraints = constraints
            driver = makeDriver(constraints) { [weak self] result in
                self?.commit(result)
            }
        } else if lastConstraints != constraints {
            lastConstraints = constraints
            switch driver {
            case .async(let d): d.update(constraints: constraints)
            case .sync(let d): d.update(constraints: constraints)
            case nil: break
            }
        }
    }

    private func commit(_ result: LayoutResult) {
        commitCount += 1
        if scrollable {
            mountView.frame = CGRect(origin: .zero, size: result.frame.size)
            scrollView.contentSize = result.frame.size
        }
        mountView.render(result, reusePool: reusePool)
        onCommit?(ComposeCommitMetrics(
            size: result.frame.size,
            mountedCount: mountView.mountedCount,
            poolCount: reusePool.totalCount,
            commitCount: commitCount
        ))
    }

    deinit {
        let currentDriver = driver
        Task { @MainActor in
            switch currentDriver {
            case .async(let d): d.stop()
            case .sync(let d): d.stop()
            case nil: break
            }
        }
    }
}

#elseif canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

@MainActor
private final class _FlippedHostingRootView: NSView {
    override var isFlipped: Bool { true }
}

/// 纯声明式 AppKit 视图控制器宿主：
/// 零 `addSubview`、零手动约束、自动追踪 `@Observable` 状态，默认后台 Single-Flight 求解并 Diff 挂载。
@MainActor
open class ComposeHostingController: NSViewController {
    private enum Driver {
        case async(AsyncReactiveLayoutDriver)
        case sync(ReactiveLayoutDriver)
    }

    public let scrollable: Bool
    public let reusePool: ViewReusePool
    public let mountView = LayoutMountView()
    public let scrollView = NSScrollView()

    private let makeDriver: @MainActor (SizeConstraints, @escaping @MainActor (LayoutResult) -> Void) -> Driver
    private let onCommit: (@MainActor (ComposeCommitMetrics) -> Void)?
    private var driver: Driver?
    private var lastConstraints: SizeConstraints?
    private var commitCount = 0

    public init<V: View & Sendable>(
        scrollable: Bool = true,
        rootID: ViewID = .root,
        reusePool: ViewReusePool = ViewReusePool(),
        scheduler: AsyncLayoutScheduler = AsyncLayoutScheduler(),
        priority: TaskPriority = .userInitiated,
        onCommit: (@MainActor (ComposeCommitMetrics) -> Void)? = nil,
        @ViewBuilder content: @escaping @MainActor () -> V
    ) {
        self.scrollable = scrollable
        self.reusePool = reusePool
        self.onCommit = onCommit
        self.makeDriver = { constraints, onUpdate in
            .async(AsyncReactiveLayoutDriver(
                constraints: constraints,
                rootID: rootID,
                scheduler: scheduler,
                priority: priority,
                view: content,
                onUpdate: onUpdate
            ))
        }
        super.init(nibName: nil, bundle: nil)
    }

    public init<V: View>(
        scrollable: Bool = true,
        rootID: ViewID = .root,
        reusePool: ViewReusePool = ViewReusePool(),
        onCommit: (@MainActor (ComposeCommitMetrics) -> Void)? = nil,
        @ViewBuilder synchronousContent: @escaping @MainActor () -> V
    ) {
        self.scrollable = scrollable
        self.reusePool = reusePool
        self.onCommit = onCommit
        self.makeDriver = { constraints, onUpdate in
            .sync(ReactiveLayoutDriver(
                constraints: constraints,
                rootID: rootID,
                view: synchronousContent,
                onUpdate: onUpdate
            ))
        }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    open override func loadView() {
        let root = _FlippedHostingRootView()
        self.view = root
        if scrollable {
            scrollView.hasVerticalScroller = true
            scrollView.drawsBackground = false
            scrollView.documentView = mountView
            root.addSubview(scrollView)
        } else {
            root.addSubview(mountView)
        }
    }

    open override func viewDidLayout() {
        super.viewDidLayout()
        let constraints: SizeConstraints
        if scrollable {
            scrollView.frame = view.bounds
            let width = scrollView.contentSize.width
            guard width > 0 else { return }
            constraints = .fixed(width: width)
        } else {
            guard view.bounds.width > 0, view.bounds.height > 0 else { return }
            mountView.frame = view.bounds
            constraints = .exact(width: view.bounds.width, height: view.bounds.height)
        }

        if driver == nil {
            lastConstraints = constraints
            driver = makeDriver(constraints) { [weak self] result in
                self?.commit(result)
            }
        } else if lastConstraints != constraints {
            lastConstraints = constraints
            switch driver {
            case .async(let d): d.update(constraints: constraints)
            case .sync(let d): d.update(constraints: constraints)
            case nil: break
            }
        }
    }

    private func commit(_ result: LayoutResult) {
        commitCount += 1
        if scrollable {
            mountView.frame = CGRect(origin: .zero, size: result.frame.size)
        }
        mountView.render(result, reusePool: reusePool)
        onCommit?(ComposeCommitMetrics(
            size: result.frame.size,
            mountedCount: mountView.mountedCount,
            poolCount: reusePool.totalCount,
            commitCount: commitCount
        ))
    }

    deinit {
        let currentDriver = driver
        Task { @MainActor in
            switch currentDriver {
            case .async(let d): d.stop()
            case .sync(let d): d.stop()
            case nil: break
            }
        }
    }
}
#endif
