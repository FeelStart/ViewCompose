import CoreGraphics
import Foundation
import LayoutCore
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 跨 Cell 共享视图复用池（按 reuseID 分桶，响应内存警告自动清空）

@MainActor
public final class ViewReusePool {
    private var buckets: [String: [AnyObject]] = [:]
    public let maxPerReuseID: Int
    #if canImport(UIKit)
    private nonisolated(unsafe) var memoryWarningObserver: NSObjectProtocol?
    #endif

    public init(maxPerReuseID: Int = 64) {
        self.maxPerReuseID = max(1, maxPerReuseID)
        #if canImport(UIKit)
        self.memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.drain()
            }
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

    public func dequeue(reuseID: String, make: () -> AnyObject) -> AnyObject {
        if var bucket = buckets[reuseID], let reused = bucket.popLast() {
            buckets[reuseID] = bucket
            return reused
        }
        return make()
    }

    public func enqueue(_ view: AnyObject, reuseID: String) {
        var bucket = buckets[reuseID] ?? []
        guard bucket.count < maxPerReuseID else { return }
        bucket.append(view)
        buckets[reuseID] = bucket
    }

    public func count(for reuseID: String) -> Int {
        buckets[reuseID]?.count ?? 0
    }

    public var totalCount: Int {
        buckets.values.reduce(0) { $0 + $1.count }
    }

    public func drain() {
        buckets.removeAll()
    }
}

// MARK: - 平台无关挂载宿主协议（便于核心 Diff 逻辑跨平台测试）

@MainActor
public protocol MountHost: AnyObject {
    func mountInsert(_ view: AnyObject, at index: Int)
    func mountRemove(_ view: AnyObject)
    func mountMove(_ view: AnyObject, to index: Int)
    func mountApplyFrame(_ frame: CGRect, to view: AnyObject)
}

// MARK: - 挂载与 Diff 引擎（按 ViewID 保持身份，按前序遍历保持 Z-Order）

@MainActor
public final class MountEngine {
    private struct MountedEntry {
        let id: ViewID
        let reuseID: String?
        let view: AnyObject
        var stateKey: AnyHashableSendable?
        var onRecycle: (@MainActor @Sendable (AnyObject) -> Void)?
    }

    private var mountedByID: [ViewID: MountedEntry] = [:]
    private var mountedOrder: [ViewID] = []

    public init() {}

    public var mountedCount: Int { mountedOrder.count }

    /// 将 `LayoutResult` 中的 `MountSpec` 节点按 `ViewID` Diff 挂载到宿主。
    /// 传入 `visibleRect` 时仅挂载与视口相交的子树（Incremental Mount），滚出视口的节点自动回收进 `reusePool`。
    public func mount(
        _ result: LayoutResult,
        in host: any MountHost,
        origin: CGPoint = .zero,
        scale: CGFloat = 1,
        visibleRect: CGRect? = nil,
        reusePool: ViewReusePool? = nil
    ) {
        var desired: [(frame: CGRect, spec: MountSpec)] = []
        var seenIDs = Set<ViewID>()

        result.visitFrames(origin: origin, scale: scale, visibleRect: visibleRect) { rect, payload in
            guard let spec = payload as? MountSpec else { return }
            // 防止同一帧内重复 ViewID 导致悬空引用；仅保留首次出现并做 Debug 断言
            assert(!seenIDs.contains(spec.id), "Duplicate ViewID detected in a single mount pass: \(spec.id)")
            guard seenIDs.insert(spec.id).inserted else { return }
            desired.append((rect, spec))
        }

        // 1. 回收本轮消失、或同 ID 但 reuseID 改变的旧视图
        var nextMountedByID: [ViewID: MountedEntry] = [:]
        nextMountedByID.reserveCapacity(desired.count)

        var desiredReuseByID: [ViewID: String?] = [:]
        desiredReuseByID.reserveCapacity(desired.count)
        for item in desired {
            desiredReuseByID[item.spec.id] = item.spec.reuseID
        }

        for oldID in mountedOrder {
            guard let oldEntry = mountedByID[oldID] else { continue }
            if let desiredReuse = desiredReuseByID[oldID], desiredReuse == oldEntry.reuseID {
                nextMountedByID[oldID] = oldEntry
            } else {
                oldEntry.onRecycle?(oldEntry.view)
                host.mountRemove(oldEntry.view)
                if let reuseID = oldEntry.reuseID {
                    reusePool?.enqueue(oldEntry.view, reuseID: reuseID)
                }
            }
        }

        // 2. 按前序顺序（天然 Z-Order）更新/创建并调整层级顺序
        var nextOrder: [ViewID] = []
        nextOrder.reserveCapacity(desired.count)

        for (zIndex, item) in desired.enumerated() {
            let spec = item.spec
            let view: AnyObject
            let shouldUpdate: Bool
            if var existing = nextMountedByID[spec.id] {
                view = existing.view
                if let newKey = spec.stateKey, let oldKey = existing.stateKey, newKey == oldKey {
                    shouldUpdate = false
                } else {
                    shouldUpdate = true
                }
                existing.stateKey = spec.stateKey
                existing.onRecycle = spec.onRecycle
                nextMountedByID[spec.id] = existing
                host.mountMove(view, to: zIndex)
            } else {
                shouldUpdate = true
                if let reuseID = spec.reuseID, let reusePool {
                    view = reusePool.dequeue(reuseID: reuseID, make: spec.make)
                } else {
                    view = spec.make()
                }
                nextMountedByID[spec.id] = MountedEntry(
                    id: spec.id,
                    reuseID: spec.reuseID,
                    view: view,
                    stateKey: spec.stateKey,
                    onRecycle: spec.onRecycle
                )
                host.mountInsert(view, at: zIndex)
            }
            host.mountApplyFrame(item.frame, to: view)
            if shouldUpdate {
                spec.update(view, spec.artifact)
            }
            nextOrder.append(spec.id)
        }

        mountedByID = nextMountedByID
        mountedOrder = nextOrder
    }

    /// 卸载全部已挂载视图并回收到复用池
    public func unmountAll(from host: any MountHost, reusePool: ViewReusePool? = nil) {
        for id in mountedOrder {
            if let entry = mountedByID[id] {
                entry.onRecycle?(entry.view)
                host.mountRemove(entry.view)
                if let reuseID = entry.reuseID {
                    reusePool?.enqueue(entry.view, reuseID: reuseID)
                }
            }
        }
        mountedByID.removeAll()
        mountedOrder.removeAll()
    }
}

// MARK: - UIKit 通用挂载容器

#if canImport(UIKit)
import UIKit

@MainActor
public final class LayoutMountView: UIView, MountHost {
    private let engine = MountEngine()
    private weak var lastPool: ViewReusePool?

    public var mountedCount: Int { engine.mountedCount }

    /// 挂载预先算好（可来自后台线程）的 `LayoutResult`
    public func render(
        _ result: LayoutResult,
        origin: CGPoint = .zero,
        scale: CGFloat? = nil,
        visibleRect: CGRect? = nil,
        reusePool: ViewReusePool? = nil
    ) {
        lastPool = reusePool
        let resolvedScale = scale ?? max(1, traitCollection.displayScale)
        engine.mount(
            result,
            in: self,
            origin: origin,
            scale: resolvedScale,
            visibleRect: visibleRect,
            reusePool: reusePool
        )
    }

    /// 直接在当前 bounds 下求解并挂载声明式 `View`
    public func render<V: View>(
        _ view: V,
        rootID: ViewID = .root,
        reusePool: ViewReusePool? = nil
    ) {
        let result = view.layout(in: .exact(width: bounds.width, height: bounds.height), rootID: rootID)
        render(result, origin: .zero, reusePool: reusePool)
    }

    public func unmountAll(reusePool: ViewReusePool? = nil) {
        engine.unmountAll(from: self, reusePool: reusePool ?? lastPool)
    }

    // MARK: MountHost

    public func mountInsert(_ view: AnyObject, at index: Int) {
        guard let uiView = view as? UIView else { return }
        uiView.isHidden = false
        insertSubview(uiView, at: min(index, subviews.count))
    }

    public func mountRemove(_ view: AnyObject) {
        guard let uiView = view as? UIView else { return }
        uiView.removeFromSuperview()
    }

    public func mountMove(_ view: AnyObject, to index: Int) {
        guard let uiView = view as? UIView else { return }
        let clamped = min(index, max(0, subviews.count - 1))
        if subviews.indices.contains(clamped), subviews[clamped] === uiView { return }
        insertSubview(uiView, at: clamped)
    }

    public func mountApplyFrame(_ frame: CGRect, to view: AnyObject) {
        guard let uiView = view as? UIView else { return }
        applyLayoutFrame(frame, to: uiView)
    }
}
#endif

// MARK: - AppKit 通用挂载容器

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

@MainActor
public final class LayoutMountView: NSView, MountHost {
    private let engine = MountEngine()
    private weak var lastPool: ViewReusePool?

    public override var isFlipped: Bool { true }
    public var mountedCount: Int { engine.mountedCount }

    public func render(
        _ result: LayoutResult,
        origin: CGPoint = .zero,
        scale: CGFloat? = nil,
        visibleRect: CGRect? = nil,
        reusePool: ViewReusePool? = nil
    ) {
        lastPool = reusePool
        let resolvedScale = scale ?? max(1, window?.backingScaleFactor ?? 2)
        engine.mount(
            result,
            in: self,
            origin: origin,
            scale: resolvedScale,
            visibleRect: visibleRect,
            reusePool: reusePool
        )
    }

    public func render<V: View>(
        _ view: V,
        rootID: ViewID = .root,
        reusePool: ViewReusePool? = nil
    ) {
        let result = view.layout(in: .exact(width: bounds.width, height: bounds.height), rootID: rootID)
        render(result, origin: .zero, reusePool: reusePool)
    }

    public func unmountAll(reusePool: ViewReusePool? = nil) {
        engine.unmountAll(from: self, reusePool: reusePool ?? lastPool)
    }

    // MARK: MountHost

    public func mountInsert(_ view: AnyObject, at index: Int) {
        guard let nsView = view as? NSView else { return }
        nsView.isHidden = false
        if index >= subviews.count {
            addSubview(nsView)
        } else {
            addSubview(nsView, positioned: .below, relativeTo: subviews[index])
        }
    }

    public func mountRemove(_ view: AnyObject) {
        guard let nsView = view as? NSView else { return }
        nsView.removeFromSuperview()
    }

    public func mountMove(_ view: AnyObject, to index: Int) {
        guard let nsView = view as? NSView else { return }
        let clamped = min(index, max(0, subviews.count - 1))
        if subviews.indices.contains(clamped), subviews[clamped] === nsView { return }
        nsView.removeFromSuperview()
        if clamped >= subviews.count {
            addSubview(nsView)
        } else {
            addSubview(nsView, positioned: .below, relativeTo: subviews[clamped])
        }
    }

    public func mountApplyFrame(_ frame: CGRect, to view: AnyObject) {
        guard let nsView = view as? NSView else { return }
        nsView.isHidden = false
        nsView.frame = frame
    }
}
#endif
