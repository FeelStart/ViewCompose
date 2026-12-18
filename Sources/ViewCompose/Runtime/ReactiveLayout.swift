import CoreGraphics
import Foundation
import LayoutCore
import Observation
import os

/// 异步响应式驱动器的首帧策略
public enum InitialLayoutMode: Hashable, Sendable {
    /// 首帧在主线程同步求解并提交，消除首次出现空白闪烁；后续变更自动切入后台 Single-Flight 求解
    case syncFirstFrame
    /// 含首帧在内的全部求解均在后台线程执行
    case async
}

/// `@Observable` 变更合批策略
public enum LayoutCoalescingMode: Hashable, Sendable {
    /// 在下一个 MainActor 调度周期立即合批重算（适合单元测试或无 RunLoop 场景）
    case immediate
    /// 对齐主线程 RunLoop `.beforeWaiting`（CoreAnimation 帧提交前，类 Android `Choreographer`），
    /// 同帧内多次状态变更最多触发一次布局提交，且空闲时零唤醒。
    case beforeCommit
}

/// 单次触发的 RunLoop 帧提交前合批器：仅在脏标时注册 `.beforeWaiting` 观察者，空闲零开销。
@MainActor
private final class _FrameCoalescer {
    private var observer: CFRunLoopObserver?
    private var pendingAction: (@MainActor () -> Void)?

    func schedule(_ action: @escaping @MainActor () -> Void) {
        pendingAction = action
        guard observer == nil else { return }
        let created = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue,
            false,
            0
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.flush()
            }
        }
        observer = created
        if let created {
            CFRunLoopAddObserver(CFRunLoopGetMain(), created, .commonModes)
        }
    }

    func cancel() {
        pendingAction = nil
        if let observer {
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
            self.observer = nil
        }
    }

    private func flush() {
        let action = pendingAction
        cancel()
        action?()
    }
}

/// 线程安全停止标志：允许 `deinit` 同步止损，消除异步 `Task { @MainActor in stop() }` 竞态窗口。
final class _AtomicStopFlag: Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: false)

    var isStopped: Bool { lock.withLock { $0 } }

    func markStopped() {
        lock.withLock { $0 = true }
    }
}

// MARK: - 同步响应式布局驱动器（基于 Swift Observation，支持任意 Layout / UIView）

@MainActor
public final class ReactiveLayoutDriver {
    private var constraints: SizeConstraints
    private let build: @MainActor () -> any Layout
    private let coalescingMode: LayoutCoalescingMode
    private let onUpdate: @MainActor (LayoutResult) -> Void

    private let stopFlag = _AtomicStopFlag()
    private let frameCoalescer = _FrameCoalescer()
    private var isRebuildScheduled = false
    private var pendingTask: Task<Void, Never>?
    public private(set) var latestResult: LayoutResult?

    public init<L: Layout>(
        constraints: SizeConstraints,
        coalescingMode: LayoutCoalescingMode = .immediate,
        @LayoutBuilder build: @escaping @MainActor () -> L,
        onUpdate: @escaping @MainActor (LayoutResult) -> Void
    ) {
        self.constraints = constraints
        self.coalescingMode = coalescingMode
        self.build = { build() }
        self.onUpdate = onUpdate
        evaluateAndTrack()
    }

    public init<V: View>(
        constraints: SizeConstraints,
        rootID: ViewID = .root,
        coalescingMode: LayoutCoalescingMode = .immediate,
        @ViewBuilder view: @escaping @MainActor () -> V,
        onUpdate: @escaping @MainActor (LayoutResult) -> Void
    ) {
        self.constraints = constraints
        self.coalescingMode = coalescingMode
        self.build = { _LoweredSyncView(view: view(), rootID: rootID) }
        self.onUpdate = onUpdate
        evaluateAndTrack()
    }

    /// 更新容器约束并立即重算
    public func update(constraints: SizeConstraints) {
        guard !stopFlag.isStopped, self.constraints != constraints else { return }
        self.constraints = constraints
        evaluateAndTrack()
    }

    /// 手动强制重算一次
    public func invalidate() {
        guard !stopFlag.isStopped else { return }
        evaluateAndTrack()
    }

    /// 停止监听并释放挂起任务
    public func stop() {
        stopFlag.markStopped()
        isRebuildScheduled = false
        frameCoalescer.cancel()
        pendingTask?.cancel()
        pendingTask = nil
    }

    nonisolated func markStoppedSynchronously() {
        stopFlag.markStopped()
    }

    private func evaluateAndTrack() {
        guard !stopFlag.isStopped else { return }
        isRebuildScheduled = false
        frameCoalescer.cancel()
        let activeConstraints = constraints
        let result = withObservationTracking {
            build().layout(in: activeConstraints)
        } onChange: { [weak self, stopFlag] in
            guard !stopFlag.isStopped else { return }
            Task { @MainActor [weak self] in
                self?.scheduleCoalescedRebuild()
            }
        }
        guard !stopFlag.isStopped else { return }
        latestResult = result
        onUpdate(result)
    }

    private func scheduleCoalescedRebuild() {
        guard !stopFlag.isStopped, !isRebuildScheduled else { return }
        isRebuildScheduled = true
        switch coalescingMode {
        case .immediate:
            pendingTask = Task { @MainActor [weak self] in
                guard let self, !self.stopFlag.isStopped, self.isRebuildScheduled else { return }
                self.evaluateAndTrack()
            }
        case .beforeCommit:
            frameCoalescer.schedule { [weak self] in
                guard let self, !self.stopFlag.isStopped, self.isRebuildScheduled else { return }
                self.evaluateAndTrack()
            }
        }
    }
}

// MARK: - 异步响应式布局驱动器（主线程追踪快照 + 后台 Single-Flight 求解 + 主线程提交）

@MainActor
public final class AsyncReactiveLayoutDriver {
    private struct Snapshot {
        let runSync: @MainActor (SizeConstraints) -> LayoutResult
        let runAsync: @Sendable (SizeConstraints, AsyncLayoutScheduler, TaskPriority) async -> LayoutResult?
    }

    private var constraints: SizeConstraints
    private let captureSnapshot: @MainActor (@escaping @Sendable () -> Void) -> Snapshot
    private let scheduler: AsyncLayoutScheduler
    private let priority: TaskPriority
    private let coalescingMode: LayoutCoalescingMode
    private let onUpdate: @MainActor (LayoutResult) -> Void

    private let stopFlag = _AtomicStopFlag()
    private let frameCoalescer = _FrameCoalescer()
    private var isRebuildScheduled = false
    private var rebuildTask: Task<Void, Never>?
    private var layoutTask: Task<Void, Never>?
    public private(set) var latestResult: LayoutResult?

    public init<L: Layout & Sendable>(
        constraints: SizeConstraints,
        scheduler: AsyncLayoutScheduler = AsyncLayoutScheduler(),
        priority: TaskPriority = .userInitiated,
        initialLayoutMode: InitialLayoutMode = .async,
        coalescingMode: LayoutCoalescingMode = .immediate,
        @LayoutBuilder build: @escaping @MainActor () -> L,
        onUpdate: @escaping @MainActor (LayoutResult) -> Void
    ) {
        self.constraints = constraints
        self.scheduler = scheduler
        self.priority = priority
        self.coalescingMode = coalescingMode
        self.onUpdate = onUpdate
        self.captureSnapshot = { onChange in
            let snapshot: L = withObservationTracking {
                build()
            } onChange: {
                onChange()
            }
            return Snapshot(
                runSync: { targetConstraints in
                    snapshot.layout(in: targetConstraints)
                },
                runAsync: { targetConstraints, scheduler, priority in
                    await scheduler.layout(snapshot, in: targetConstraints, priority: priority)
                }
            )
        }
        captureAndDispatch(synchronous: initialLayoutMode == .syncFirstFrame)
    }

    public init<V: View & Sendable>(
        constraints: SizeConstraints,
        rootID: ViewID = .root,
        scheduler: AsyncLayoutScheduler = AsyncLayoutScheduler(),
        priority: TaskPriority = .userInitiated,
        initialLayoutMode: InitialLayoutMode = .async,
        coalescingMode: LayoutCoalescingMode = .immediate,
        @ViewBuilder view: @escaping @MainActor () -> V,
        onUpdate: @escaping @MainActor (LayoutResult) -> Void
    ) {
        self.constraints = constraints
        self.scheduler = scheduler
        self.priority = priority
        self.coalescingMode = coalescingMode
        self.onUpdate = onUpdate
        self.captureSnapshot = { onChange in
            let snapshot: V = withObservationTracking {
                view()
            } onChange: {
                onChange()
            }
            return Snapshot(
                runSync: { targetConstraints in
                    snapshot.layout(in: targetConstraints, rootID: rootID)
                },
                runAsync: { targetConstraints, scheduler, priority in
                    await scheduler.layout(snapshot, in: targetConstraints, rootID: rootID, priority: priority)
                }
            )
        }
        captureAndDispatch(synchronous: initialLayoutMode == .syncFirstFrame)
    }

    public func update(constraints: SizeConstraints) {
        guard !stopFlag.isStopped, self.constraints != constraints else { return }
        self.constraints = constraints
        captureAndDispatch(synchronous: false)
    }

    public func stop() {
        stopFlag.markStopped()
        isRebuildScheduled = false
        frameCoalescer.cancel()
        rebuildTask?.cancel()
        rebuildTask = nil
        layoutTask?.cancel()
        layoutTask = nil
        let scheduler = self.scheduler
        Task { await scheduler.cancel() }
    }

    nonisolated func markStoppedSynchronously() {
        stopFlag.markStopped()
    }

    private func captureAndDispatch(synchronous: Bool) {
        guard !stopFlag.isStopped else { return }
        isRebuildScheduled = false
        frameCoalescer.cancel()
        let flag = stopFlag
        let snapshot = captureSnapshot { [weak self] in
            guard !flag.isStopped else { return }
            Task { @MainActor [weak self] in
                self?.scheduleCoalescedCapture()
            }
        }

        let targetConstraints = constraints
        if synchronous {
            layoutTask?.cancel()
            layoutTask = nil
            let result = snapshot.runSync(targetConstraints)
            guard !stopFlag.isStopped else { return }
            latestResult = result
            onUpdate(result)
            return
        }

        let scheduler = self.scheduler
        let priority = self.priority

        layoutTask?.cancel()
        layoutTask = Task { @MainActor [weak self] in
            guard let result = await snapshot.runAsync(targetConstraints, scheduler, priority) else {
                return
            }
            guard let self, !self.stopFlag.isStopped, !Task.isCancelled else { return }
            self.latestResult = result
            self.onUpdate(result)
        }
    }

    private func scheduleCoalescedCapture() {
        guard !stopFlag.isStopped, !isRebuildScheduled else { return }
        isRebuildScheduled = true
        switch coalescingMode {
        case .immediate:
            rebuildTask = Task { @MainActor [weak self] in
                guard let self, !self.stopFlag.isStopped, self.isRebuildScheduled else { return }
                self.captureAndDispatch(synchronous: false)
            }
        case .beforeCommit:
            frameCoalescer.schedule { [weak self] in
                guard let self, !self.stopFlag.isStopped, self.isRebuildScheduled else { return }
                self.captureAndDispatch(synchronous: false)
            }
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
        driver?.markStoppedSynchronously()
        Task { @MainActor in driver?.stop() }
    }
}
#endif
