import CoreGraphics
import LayoutCore
import os

// MARK: - 线程安全布局结果缓存（用于列表单元格预排等高价值边界）

public final class LayoutResultCache<Key: Hashable & Sendable>: Sendable {
    private struct Storage {
        var entries: [Key: LayoutResult] = [:]
        var order: [Key] = []
    }

    private let capacity: Int
    private let lock: OSAllocatedUnfairLock<Storage>

    public init(capacity: Int = 512) {
        self.capacity = max(1, capacity)
        self.lock = OSAllocatedUnfairLock(initialState: Storage())
    }

    public func get(_ key: Key) -> LayoutResult? {
        lock.withLock { $0.entries[key] }
    }

    public func set(_ result: LayoutResult, for key: Key) {
        lock.withLock { storage in
            if storage.entries[key] == nil {
                storage.order.append(key)
                if storage.order.count > capacity {
                    let overflow = storage.order.count - capacity
                    for stale in storage.order.prefix(overflow) {
                        storage.entries.removeValue(forKey: stale)
                    }
                    storage.order.removeFirst(overflow)
                }
            }
            storage.entries[key] = result
        }
    }

    public func remove(_ key: Key) {
        lock.withLock { storage in
            storage.entries.removeValue(forKey: key)
            storage.order.removeAll { $0 == key }
        }
    }

    public func removeAll() {
        lock.withLock { storage in
            storage.entries.removeAll()
            storage.order.removeAll()
        }
    }

    public var count: Int {
        lock.withLock { $0.entries.count }
    }
}

// MARK: - Single-Flight 异步布局调度器（Swift 6 并发安全）

public actor AsyncLayoutScheduler {
    private var generation: UInt64 = 0
    private var inFlight: Task<LayoutResult?, Never>? = nil

    public init() {}

    /// 提交最新布局快照：自动取消未完成的旧任务，仅返回最新一代（generation）结果。
    public func layout<L: Layout & Sendable>(
        _ root: L,
        in constraints: SizeConstraints,
        priority: TaskPriority = .userInitiated
    ) async -> LayoutResult? {
        generation &+= 1
        let myGeneration = generation
        inFlight?.cancel()

        let task = Task.detached(priority: priority) { () -> LayoutResult? in
            if Task.isCancelled { return nil }
            let result = root.layout(in: constraints)
            return Task.isCancelled ? nil : result
        }
        inFlight = task

        let result = await task.value
        guard myGeneration == generation else { return nil }
        inFlight = nil
        return result
    }

    /// 取消当前正在进行的后台布局任务。
    public func cancel() {
        generation &+= 1
        inFlight?.cancel()
        inFlight = nil
    }
}
