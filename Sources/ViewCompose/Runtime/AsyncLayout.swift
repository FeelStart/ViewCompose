import CoreGraphics
import Foundation
import LayoutCore
import os
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 内部 O(1) 双向链表 LRU 存储（供 LayoutResultCache 与 TextLayoutCache 复用）

final class _LRUStorage<Key: Hashable, Value>: @unchecked Sendable {
    private final class Node {
        let key: Key
        var value: Value
        var prev: Node?
        var next: Node?

        init(key: Key, value: Value) {
            self.key = key
            self.value = value
        }
    }

    private let capacity: Int
    private var map: [Key: Node] = [:]
    private var head: Node? // MRU
    private var tail: Node? // LRU

    init(capacity: Int) {
        self.capacity = max(1, capacity)
        self.map.reserveCapacity(self.capacity)
    }

    var count: Int { map.count }

    func get(_ key: Key) -> Value? {
        guard let node = map[key] else { return nil }
        moveToHead(node)
        return node.value
    }

    func set(_ value: Value, for key: Key) {
        if let existing = map[key] {
            existing.value = value
            moveToHead(existing)
            return
        }
        let node = Node(key: key, value: value)
        map[key] = node
        insertAtHead(node)
        if map.count > capacity, let evicted = tail {
            removeNode(evicted)
            map.removeValue(forKey: evicted.key)
        }
    }

    func remove(_ key: Key) {
        guard let node = map.removeValue(forKey: key) else { return }
        removeNode(node)
    }

    func removeAll() {
        map.removeAll(keepingCapacity: false)
        head = nil
        tail = nil
    }

    private func insertAtHead(_ node: Node) {
        node.prev = nil
        node.next = head
        head?.prev = node
        head = node
        if tail == nil {
            tail = node
        }
    }

    private func moveToHead(_ node: Node) {
        guard head !== node else { return }
        removeNode(node)
        insertAtHead(node)
    }

    private func removeNode(_ node: Node) {
        let prev = node.prev
        let next = node.next
        if let prev {
            prev.next = next
        } else {
            head = next
        }
        if let next {
            next.prev = prev
        } else {
            tail = prev
        }
        node.prev = nil
        node.next = nil
    }
}

// MARK: - 线程安全 O(1) LRU 布局结果缓存（响应内存警告自动清理）

public final class LayoutResultCache<Key: Hashable & Sendable>: @unchecked Sendable {
    private let lock: OSAllocatedUnfairLock<_LRUStorage<Key, LayoutResult>>
    #if canImport(UIKit)
    private var memoryWarningObserver: NSObjectProtocol?
    #endif

    public init(capacity: Int = 512) {
        self.lock = OSAllocatedUnfairLock(initialState: _LRUStorage(capacity: capacity))
        #if canImport(UIKit)
        self.memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.removeAll()
        }
        #endif
    }

    deinit {
        #if canImport(UIKit)
        if let observer = memoryWarningObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        #endif
    }

    public func get(_ key: Key) -> LayoutResult? {
        lock.withLock { $0.get(key) }
    }

    public func set(_ result: LayoutResult, for key: Key) {
        lock.withLock { $0.set(result, for: key) }
    }

    public func remove(_ key: Key) {
        lock.withLock { $0.remove(key) }
    }

    public func removeAll() {
        lock.withLock { $0.removeAll() }
    }

    public var count: Int {
        lock.withLock { $0.count }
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

        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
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
