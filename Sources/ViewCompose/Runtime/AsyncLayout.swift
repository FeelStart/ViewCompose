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

// MARK: - 子树记忆化缓存（Subtree Memoization：同键 + 同约束 + 同环境直接跳过整棵子树求解）

/// 线程安全子树级 `LayoutResult` 缓存（基于 O(1) LRU，带命中/未命中统计，支持自定义容量与内存警告自动清理）。
public final class SubtreeMemoCache: @unchecked Sendable {
    private struct CacheKey: Hashable, Sendable {
        let viewID: ViewID
        let contentKey: AnyHashableSendable
        let constraints: SizeConstraints
        let environment: LayoutEnvironment
    }

    private struct Storage {
        var lru: _LRUStorage<CacheKey, LayoutResult>
        var hits: Int = 0
        var misses: Int = 0
    }

    public static let shared = SubtreeMemoCache(capacity: 512)

    private let lock: OSAllocatedUnfairLock<Storage>
    #if canImport(UIKit)
    private var memoryWarningObserver: NSObjectProtocol?
    #endif

    public init(capacity: Int = 512) {
        self.lock = OSAllocatedUnfairLock(initialState: Storage(lru: _LRUStorage(capacity: capacity)))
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

    func lookup(
        viewID: ViewID,
        contentKey: AnyHashableSendable,
        constraints: SizeConstraints,
        environment: LayoutEnvironment
    ) -> LayoutResult? {
        let key = CacheKey(
            viewID: viewID,
            contentKey: contentKey,
            constraints: constraints,
            environment: environment
        )
        return lock.withLock { state in
            if let hit = state.lru.get(key) {
                state.hits += 1
                return hit
            }
            state.misses += 1
            return nil
        }
    }

    func store(
        _ result: LayoutResult,
        viewID: ViewID,
        contentKey: AnyHashableSendable,
        constraints: SizeConstraints,
        environment: LayoutEnvironment
    ) {
        let key = CacheKey(
            viewID: viewID,
            contentKey: contentKey,
            constraints: constraints,
            environment: environment
        )
        lock.withLock { state in
            state.lru.set(result, for: key)
        }
    }

    public func removeAll() {
        lock.withLock { state in
            state.lru.removeAll()
            state.hits = 0
            state.misses = 0
        }
    }

    public var count: Int {
        lock.withLock { $0.lru.count }
    }

    public var hitCount: Int {
        lock.withLock { $0.hits }
    }

    public var missCount: Int {
        lock.withLock { $0.misses }
    }
}

/// 声明式子树记忆化包装器：命中缓存时连 `content.body` 降级与整棵子树 `layout(in:)` 都一并跳过。
/// 注意：缓存键中不包含闭包的引用身份，若子树含可捕获外部可变状态的交互闭包，请确保状态版本号一并编入 `key`。
public struct MemoizedView<Key: Hashable & Sendable, Content: View>: View, _ViewLowering, _ExplicitViewID {
    public var key: Key
    public var cache: SubtreeMemoCache
    public var content: Content

    public init(
        key: Key,
        cache: SubtreeMemoCache = .shared,
        content: Content
    ) {
        self.key = key
        self.cache = cache
        self.content = content
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(content, base: base)
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let resolvedID = _resolveExplicitViewID(base: id) ?? id
        let contentCopy = content
        let typedKey = AnyHashableSendable(_TypedMemoKey(typeID: ObjectIdentifier(Content.self), key: key))
        return _MemoizedViewLayout(
            id: resolvedID,
            contentKey: typedKey,
            cache: cache,
            buildLayout: { _lowerView(contentCopy, id: id) }
        )
    }
}

extension MemoizedView: Sendable where Content: Sendable {}

private struct _MemoizedViewLayout: Layout, _LayoutDataProviding {
    let id: ViewID
    let contentKey: AnyHashableSendable
    let cache: SubtreeMemoCache
    let buildLayout: () -> any Layout

    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        nil
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let env = LayoutEnvironment.current
        if let cached = cache.lookup(
            viewID: id,
            contentKey: contentKey,
            constraints: constraints,
            environment: env
        ) {
            return cached
        }
        let result = buildLayout().layout(in: constraints)
        if !Task.isCancelled {
            cache.store(
                result,
                viewID: id,
                contentKey: contentKey,
                constraints: constraints,
                environment: env
            )
        }
        return result
    }
}

/// 布局层子树记忆化包装器（用于纯 `Layout` 树）。
public struct MemoizedLayout<Key: Hashable & Sendable, Child: Layout>: Layout, _LayoutDataProviding {
    public var key: Key
    public var cache: SubtreeMemoCache
    public var child: Child

    public init(
        key: Key,
        cache: SubtreeMemoCache = .shared,
        child: Child
    ) {
        self.key = key
        self.cache = cache
        self.child = child
    }

    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        _resolveLayoutDataOptional(key, on: child)
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let env = LayoutEnvironment.current
        let typeKey = AnyHashableSendable(_TypedMemoKey(typeID: ObjectIdentifier(Child.self), key: key))
        if let cached = cache.lookup(
            viewID: .root,
            contentKey: typeKey,
            constraints: constraints,
            environment: env
        ) {
            return cached
        }
        let result = child.layout(in: constraints)
        if !Task.isCancelled {
            cache.store(
                result,
                viewID: .root,
                contentKey: typeKey,
                constraints: constraints,
                environment: env
            )
        }
        return result
    }
}

extension MemoizedLayout: Sendable where Child: Sendable {}

private struct _TypedMemoKey<Key: Hashable & Sendable>: Hashable, Sendable {
    let typeID: ObjectIdentifier
    let key: Key
}

public extension View {
    /// 按显式 `key` 记忆化当前子树：当 `ViewID`、`key`、`SizeConstraints` 与 `LayoutEnvironment` 均未变化时，
    /// 直接复用缓存的 `LayoutResult`，跳过 `body` 求值与整棵子树排版。
    func memoized<K: Hashable & Sendable>(
        by key: K,
        cache: SubtreeMemoCache = .shared
    ) -> MemoizedView<K, Self> {
        MemoizedView(key: key, cache: cache, content: self)
    }
}

public extension View where Self: Hashable & Sendable {
    /// 对自身实现 `Hashable & Sendable` 的纯值组件自动按自身值记忆化整棵子树。
    func memoized(cache: SubtreeMemoCache = .shared) -> MemoizedView<Self, Self> {
        MemoizedView(key: self, cache: cache, content: self)
    }
}

public extension Layout {
    /// 按显式 `key` 记忆化当前 `Layout` 子树。
    func memoized<K: Hashable & Sendable>(
        by key: K,
        cache: SubtreeMemoCache = .shared
    ) -> MemoizedLayout<K, Self> {
        MemoizedLayout(key: key, cache: cache, child: self)
    }
}

public extension Layout where Self: Hashable & Sendable {
    /// 对自身实现 `Hashable & Sendable` 的纯值 `Layout` 自动按自身值记忆化。
    func memoized(cache: SubtreeMemoCache = .shared) -> MemoizedLayout<Self, Self> {
        MemoizedLayout(key: self, cache: cache, child: self)
    }
}
