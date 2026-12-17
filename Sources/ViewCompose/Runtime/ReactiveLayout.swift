import CoreGraphics
import LayoutCore
import Observation

// MARK: - 同步响应式布局驱动器（基于 Swift Observation，支持任意 Layout / UIView）

@MainActor
public final class ReactiveLayoutDriver {
    private var constraints: SizeConstraints
    private let build: @MainActor () -> any Layout
    private let onUpdate: @MainActor (LayoutResult) -> Void

    private var isStopped = false
    private var isRebuildScheduled = false
    private var pendingTask: Task<Void, Never>?
    public private(set) var latestResult: LayoutResult?

    public init<L: Layout>(
        constraints: SizeConstraints,
        @LayoutBuilder build: @escaping @MainActor () -> L,
        onUpdate: @escaping @MainActor (LayoutResult) -> Void
    ) {
        self.constraints = constraints
        self.build = { build() }
        self.onUpdate = onUpdate
        evaluateAndTrack()
    }

    public init<V: View>(
        constraints: SizeConstraints,
        rootID: ViewID = .root,
        @ViewBuilder view: @escaping @MainActor () -> V,
        onUpdate: @escaping @MainActor (LayoutResult) -> Void
    ) {
        self.constraints = constraints
        self.build = { _LoweredSyncView(view: view(), rootID: rootID) }
        self.onUpdate = onUpdate
        evaluateAndTrack()
    }

    /// 更新容器约束并立即重算
    public func update(constraints: SizeConstraints) {
        guard !isStopped, self.constraints != constraints else { return }
        self.constraints = constraints
        evaluateAndTrack()
    }

    /// 手动强制重算一次
    public func invalidate() {
        guard !isStopped else { return }
        evaluateAndTrack()
    }

    /// 停止监听并释放挂起任务
    public func stop() {
        isStopped = true
        isRebuildScheduled = false
        pendingTask?.cancel()
        pendingTask = nil
    }

    private func evaluateAndTrack() {
        guard !isStopped else { return }
        isRebuildScheduled = false
        let activeConstraints = constraints
        let result = withObservationTracking {
            build().layout(in: activeConstraints)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleCoalescedRebuild()
            }
        }
        latestResult = result
        onUpdate(result)
    }

    private func scheduleCoalescedRebuild() {
        guard !isStopped, !isRebuildScheduled else { return }
        isRebuildScheduled = true
        pendingTask = Task { @MainActor [weak self] in
            guard let self, !self.isStopped, self.isRebuildScheduled else { return }
            self.evaluateAndTrack()
        }
    }
}

// MARK: - 异步响应式布局驱动器（主线程追踪快照 + 后台 Single-Flight 求解 + 主线程提交）

@MainActor
public final class AsyncReactiveLayoutDriver {
    private typealias SnapshotRunner = @Sendable (SizeConstraints, AsyncLayoutScheduler, TaskPriority) async -> LayoutResult?

    private var constraints: SizeConstraints
    private let captureSnapshot: @MainActor (@escaping @Sendable () -> Void) -> SnapshotRunner
    private let scheduler: AsyncLayoutScheduler
    private let priority: TaskPriority
    private let onUpdate: @MainActor (LayoutResult) -> Void

    private var isStopped = false
    private var isRebuildScheduled = false
    private var rebuildTask: Task<Void, Never>?
    private var layoutTask: Task<Void, Never>?
    public private(set) var latestResult: LayoutResult?

    public init<L: Layout & Sendable>(
        constraints: SizeConstraints,
        scheduler: AsyncLayoutScheduler = AsyncLayoutScheduler(),
        priority: TaskPriority = .userInitiated,
        @LayoutBuilder build: @escaping @MainActor () -> L,
        onUpdate: @escaping @MainActor (LayoutResult) -> Void
    ) {
        self.constraints = constraints
        self.scheduler = scheduler
        self.priority = priority
        self.onUpdate = onUpdate
        self.captureSnapshot = { onChange in
            let snapshot: L = withObservationTracking {
                build()
            } onChange: {
                onChange()
            }
            return { targetConstraints, scheduler, priority in
                await scheduler.layout(snapshot, in: targetConstraints, priority: priority)
            }
        }
        captureAndDispatch()
    }

    public init<V: View & Sendable>(
        constraints: SizeConstraints,
        rootID: ViewID = .root,
        scheduler: AsyncLayoutScheduler = AsyncLayoutScheduler(),
        priority: TaskPriority = .userInitiated,
        @ViewBuilder view: @escaping @MainActor () -> V,
        onUpdate: @escaping @MainActor (LayoutResult) -> Void
    ) {
        self.constraints = constraints
        self.scheduler = scheduler
        self.priority = priority
        self.onUpdate = onUpdate
        self.captureSnapshot = { onChange in
            let snapshot: V = withObservationTracking {
                view()
            } onChange: {
                onChange()
            }
            return { targetConstraints, scheduler, priority in
                await scheduler.layout(snapshot, in: targetConstraints, rootID: rootID, priority: priority)
            }
        }
        captureAndDispatch()
    }

    public func update(constraints: SizeConstraints) {
        guard !isStopped, self.constraints != constraints else { return }
        self.constraints = constraints
        captureAndDispatch()
    }

    public func stop() {
        isStopped = true
        isRebuildScheduled = false
        rebuildTask?.cancel()
        rebuildTask = nil
        layoutTask?.cancel()
        layoutTask = nil
        let scheduler = self.scheduler
        Task { await scheduler.cancel() }
    }

    private func captureAndDispatch() {
        guard !isStopped else { return }
        isRebuildScheduled = false
        let runner = captureSnapshot { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleCoalescedCapture()
            }
        }

        let targetConstraints = constraints
        let scheduler = self.scheduler
        let priority = self.priority

        layoutTask?.cancel()
        layoutTask = Task { @MainActor [weak self] in
            guard let result = await runner(targetConstraints, scheduler, priority) else {
                return
            }
            guard let self, !self.isStopped, !Task.isCancelled else { return }
            self.latestResult = result
            self.onUpdate(result)
        }
    }

    private func scheduleCoalescedCapture() {
        guard !isStopped, !isRebuildScheduled else { return }
        isRebuildScheduled = true
        rebuildTask = Task { @MainActor [weak self] in
            guard let self, !self.isStopped, self.isRebuildScheduled else { return }
            self.captureAndDispatch()
        }
    }
}

private struct _LoweredSyncView<V: View>: Layout {
    let view: V
    let rootID: ViewID

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        view.layout(in: constraints, rootID: rootID)
    }
}

#if canImport(UIKit)
import UIKit

/// 极简 UIKit 响应式宿主视图：自动追踪 @Observable 状态变化并触发 layoutSubviews
@MainActor
public final class ReactiveLayoutHostView: UIView {
    private var driver: ReactiveLayoutDriver?

    public func setLayout<L: Layout>(@LayoutBuilder _ build: @escaping @MainActor () -> L) {
        driver?.stop()
        let initialConstraints = SizeConstraints.exact(width: bounds.width, height: bounds.height)
        driver = ReactiveLayoutDriver(constraints: initialConstraints, build: build) { [weak self] result in
            guard let self else { return }
            result.visitFrames(origin: self.bounds.origin, scale: max(1, self.traitCollection.displayScale)) { rect, payload in
                _ = (payload as? ApplyViewPayload)?.run(rect)
            }
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        driver?.update(constraints: .exact(width: bounds.width, height: bounds.height))
    }

    deinit {
        let driver = self.driver
        Task { @MainActor in driver?.stop() }
    }
}
#endif
