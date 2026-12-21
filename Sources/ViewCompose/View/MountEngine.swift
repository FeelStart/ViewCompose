import CoreGraphics
import Foundation
import LayoutCore
#if canImport(QuartzCore)
import QuartzCore
#endif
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
    private(set) var tapRegions: [(frame: CGRect, spec: _TapRegionSpec)] = []

    public init() {}

    public var mountedCount: Int { mountedOrder.count }
    public var tapRegionCount: Int { tapRegions.count }

    /// 按 `ViewID` 查询当前已挂载的原生视图或图层实例（供宿主级高亮联动等内部能力使用）。
    func mountedObject(for id: ViewID) -> AnyObject? {
        mountedByID[id]?.view
    }

    /// 按宿主坐标系逆序命中测试（内层优先于外层），命中时执行对应 `.onTap` 回调并返回 `true`。
    @discardableResult
    public func dispatchTap(at point: CGPoint) -> Bool {
        guard let hit = hitTestTapRegion(at: point), let action = hit.spec.action else { return false }
        action()
        return true
    }

    /// 按宿主坐标系逆序命中测试并执行对应 `.onLongPress` 回调（便于单元测试或自定义手势桥接）。
    @discardableResult
    public func dispatchLongPress(at point: CGPoint) -> Bool {
        for region in tapRegions.reversed() {
            if region.frame.contains(point), let longPress = region.spec.longPressAction {
                longPress()
                return true
            }
        }
        return false
    }

    func hitTestTapRegion(at point: CGPoint) -> (frame: CGRect, spec: _TapRegionSpec)? {
        for region in tapRegions.reversed() {
            if region.frame.contains(point) {
                return region
            }
        }
        return nil
    }

    func hitTestLongPressRegion(at point: CGPoint) -> (frame: CGRect, spec: _TapRegionSpec)? {
        for region in tapRegions.reversed() {
            if region.frame.contains(point), region.spec.longPressAction != nil {
                return region
            }
        }
        return nil
    }

    /// 返回与给定点击区域属于同一高亮分组的全部矩形（若无分组则仅返回其自身矩形）。
    func highlightRegions(for region: (frame: CGRect, spec: _TapRegionSpec)) -> [(frame: CGRect, spec: _TapRegionSpec)] {
        guard let groupID = region.spec.highlightGroupID else {
            return [region]
        }
        let matched = tapRegions.filter { $0.spec.highlightGroupID == groupID }
        return matched.isEmpty ? [region] : matched
    }

    /// 按外扩边距与宿主边界计算最终用于高亮绘制的矩形集合。
    /// 返回给定点命中的高亮区域集合（跨行链接自动聚合为多行矩形，支持单元测试与自定义交互扩展）。
    public func highlightRects(at point: CGPoint, clampedTo bounds: CGRect? = nil) -> [CGRect] {
        guard let hit = hitTestTapRegion(at: point) else { return [] }
        return highlightRects(for: hit, clampedTo: bounds)
    }

    func highlightRects(
        for region: (frame: CGRect, spec: _TapRegionSpec),
        clampedTo bounds: CGRect? = nil
    ) -> [CGRect] {
        highlightRegions(for: region).map { item in
            let outsets = item.spec.highlightOutsets
            var rect = CGRect(
                x: item.frame.minX - outsets.leading,
                y: item.frame.minY - outsets.top,
                width: item.frame.width + outsets.leading + outsets.trailing,
                height: item.frame.height + outsets.top + outsets.bottom
            )
            if let bounds {
                rect = rect.intersection(bounds)
            }
            return rect
        }.filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
    }

    /// 将 `LayoutResult` 中的 `MountSpec` 节点按 `ViewID` Diff 挂载到宿主，并同步收集 `.onTap` 命中区域。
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
        var desiredTaps: [(frame: CGRect, spec: _TapRegionSpec)] = []
        var seenIDs = Set<ViewID>()

        result.visitFrames(origin: origin, scale: scale, visibleRect: visibleRect) { rect, payload in
            if let tap = _extractPayload(of: _TapRegionSpec.self, from: payload) {
                desiredTaps.append((rect, tap))
            }
            guard let spec = _extractPayload(of: MountSpec.self, from: payload) else { return }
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
        tapRegions = desiredTaps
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
        tapRegions.removeAll()
    }
}

// MARK: - UIKit 通用挂载容器

#if canImport(UIKit)
import UIKit

@MainActor
public final class LayoutMountView: UIView, MountHost {
    private let engine = MountEngine()
    private weak var lastPool: ViewReusePool?
    private var activeTapRegion: (frame: CGRect, spec: _TapRegionSpec)?
    private var activeLongPressRegion: (frame: CGRect, spec: _TapRegionSpec)?
    private var activeLongPressTask: Task<Void, Never>?
    private var didTriggerLongPress = false
    private var activeHighlightFrames: [CGRect] = []
    private weak var activeHighlightReceiver: (any _HighlightStateReceiving)?
    private var highlightLayer: CAShapeLayer?
    private var highlightFadeGeneration: UInt64 = 0
    private var isAnimatingLayoutTransition = false
    private var transitionDuration: TimeInterval = 0.25

    private static let defaultHighlightColor = ComposeColor.dynamic(
        light: .rgba(0, 0, 0, 0.08),
        dark: .rgba(1, 1, 1, 0.14)
    )

    public var mountedCount: Int { engine.mountedCount }
    /// 实际挂载的原生 `UIView` 数量（不含纯 `CALayer` 装饰节点）
    public var mountedViewCount: Int { subviews.count }
    /// 当前挂载的宿主级 `.onTap` 命中区域数量
    public var tapRegionCount: Int { engine.tapRegionCount }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.refreshDynamicLayerColors()
        }
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.refreshDynamicLayerColors()
        }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            refreshDynamicLayerColors()
        }
    }

    /// 挂载预先算好（可来自后台线程）的 `LayoutResult`（可选 `animated` 启用平滑布局位移动画）。
    public func render(
        _ result: LayoutResult,
        origin: CGPoint = .zero,
        scale: CGFloat? = nil,
        visibleRect: CGRect? = nil,
        reusePool: ViewReusePool? = nil,
        animated: Bool = false,
        animationDuration: TimeInterval = 0.25
    ) {
        lastPool = reusePool
        clearHighlight()
        let resolvedScale = scale ?? max(1, traitCollection.displayScale)
        let shouldAnimate = animated && window != nil && animationDuration > 0 && mountedCount > 0
        if shouldAnimate {
            isAnimatingLayoutTransition = true
            transitionDuration = animationDuration
            UIView.animate(
                withDuration: animationDuration,
                delay: 0,
                options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]
            ) {
                self.engine.mount(
                    result,
                    in: self,
                    origin: origin,
                    scale: resolvedScale,
                    visibleRect: visibleRect,
                    reusePool: reusePool
                )
            }
            isAnimatingLayoutTransition = false
        } else {
            engine.mount(
                result,
                in: self,
                origin: origin,
                scale: resolvedScale,
                visibleRect: visibleRect,
                reusePool: reusePool
            )
        }
        refreshDynamicLayerColors()
        rebuildAccessibilityElementsIfNeeded()
    }

    /// 直接在当前 bounds 下求解并挂载声明式 `View`
    public func render<V: View>(
        _ view: V,
        rootID: ViewID = .root,
        reusePool: ViewReusePool? = nil,
        animated: Bool = false,
        animationDuration: TimeInterval = 0.25
    ) {
        let result = view.layout(in: .exact(width: bounds.width, height: bounds.height), rootID: rootID)
        render(
            result,
            origin: .zero,
            reusePool: reusePool,
            animated: animated,
            animationDuration: animationDuration
        )
    }

    public func unmountAll(reusePool: ViewReusePool? = nil) {
        clearHighlight()
        engine.unmountAll(from: self, reusePool: reusePool ?? lastPool)
        accessibilityElements = nil
    }

    /// 手动按宿主坐标触发一次 `.onTap` 命中测试（便于单测或自定义手势集成）
    @discardableResult
    public func dispatchTap(at point: CGPoint) -> Bool {
        engine.dispatchTap(at: point)
    }

    /// 手动按宿主坐标触发一次 `.onLongPress` 命中测试（便于单测或自定义手势集成）
    @discardableResult
    public func dispatchLongPress(at point: CGPoint) -> Bool {
        engine.dispatchLongPress(at: point)
    }

    /// 返回给定点按下时将会高亮的矩形集合（跨行富文本链接自动合并同组全部行矩形）。
    public func highlightRects(at point: CGPoint) -> [CGRect] {
        engine.highlightRects(at: point, clampedTo: bounds)
    }

    // MARK: 宿主级统一 Hit-Test 与临时高亮层（零常驻点击/高亮 UIView）

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled, bounds.contains(point) else {
            return nil
        }
        // 优先命中原生交互子视图（如 UIButton / UITableView / PlatformView）
        for subview in subviews.reversed() {
            let local = subview.convert(point, from: self)
            if let hit = subview.hitTest(local, with: event) {
                return hit
            }
        }
        // 否则仅当命中 `.onTap` / `.onLongPress` 区域时由宿主接管；空白区域透传给父级（如 UITableViewCell / UIScrollView）
        return engine.hitTestTapRegion(at: point) != nil ? self : nil
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else {
            super.touchesBegan(touches, with: event)
            return
        }
        let point = touch.location(in: self)
        if let region = engine.hitTestTapRegion(at: point) {
            activeTapRegion = region
            activeLongPressRegion = engine.hitTestLongPressRegion(at: point)
            didTriggerLongPress = false
            activeHighlightFrames = engine.highlightRegions(for: region).map(\.frame)
            showHighlight(for: region)
            scheduleLongPressIfNeeded()
        } else {
            super.touchesBegan(touches, with: event)
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let region = activeTapRegion, let touch = touches.first else {
            super.touchesMoved(touches, with: event)
            return
        }
        let point = touch.location(in: self)
        let inside = activeHighlightFrames.contains { $0.contains(point) } || region.frame.contains(point)
        if !inside {
            cancelPendingLongPress()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlightLayer?.isHidden = !inside
        CATransaction.commit()
        activeHighlightReceiver?.setActiveHighlight(token: inside ? region.spec.highlightToken : nil)
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let region = activeTapRegion else {
            super.touchesEnded(touches, with: event)
            return
        }
        let wasLongPress = didTriggerLongPress
        let inside = touches.first.map { touch in
            let point = touch.location(in: self)
            return activeHighlightFrames.contains { $0.contains(point) } || region.frame.contains(point)
        } ?? false
        clearHighlight(animated: inside && !wasLongPress)
        if inside && !wasLongPress {
            region.spec.action?()
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        clearHighlight(animated: false)
        super.touchesCancelled(touches, with: event)
    }

    private func scheduleLongPressIfNeeded() {
        cancelPendingLongPress()
        guard let lpRegion = activeLongPressRegion, let lpAction = lpRegion.spec.longPressAction else { return }
        let durationNs = UInt64(lpRegion.spec.minimumLongPressDuration * 1_000_000_000)
        activeLongPressTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled, let self, self.activeLongPressRegion?.spec.id == lpRegion.spec.id else { return }
            self.didTriggerLongPress = true
            self.activeLongPressTask = nil
            self.clearHighlight(animated: true)
            lpAction()
        }
    }

    private func cancelPendingLongPress() {
        activeLongPressTask?.cancel()
        activeLongPressTask = nil
    }

    private func showHighlight(for region: (frame: CGRect, spec: _TapRegionSpec)) {
        let rects = engine.highlightRects(for: region, clampedTo: bounds)
        guard !rects.isEmpty else { return }

        highlightFadeGeneration &+= 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let overlay = highlightLayer ?? CAShapeLayer()
        overlay.removeAllAnimations()
        overlay.frame = bounds
        let path = CGMutablePath()
        let cornerRadius = max(0, region.spec.cornerRadius)
        for rect in rects {
            let r = min(cornerRadius, min(rect.width, rect.height) / 2)
            path.addRoundedRect(in: rect, cornerWidth: r, cornerHeight: r)
        }
        overlay.path = path
        let color = region.spec.highlightColor ?? Self.defaultHighlightColor
        overlay.fillColor = color.uiColor.resolvedColor(with: traitCollection).cgColor
        overlay.opacity = 1
        overlay.isHidden = false

        // 若关联到目标文本视图，将背景高亮放在文字图层正下方（不糊字，支持高饱和底色 + 白色按下字色）；
        // 否则（如普通卡片 .onTap）浮在顶层。
        let targetObj = region.spec.highlightTargetViewID.flatMap { engine.mountedObject(for: $0) }
        if let targetView = targetObj as? UIView, targetView.layer.superlayer === layer {
            overlay.zPosition = targetView.layer.zPosition
            overlay.removeFromSuperlayer()
            layer.insertSublayer(overlay, below: targetView.layer)
        } else {
            overlay.zPosition = 10_000
            if overlay.superlayer !== layer {
                layer.addSublayer(overlay)
            }
        }
        highlightLayer = overlay

        if let receiver = targetObj as? any _HighlightStateReceiving {
            activeHighlightReceiver = receiver
            receiver.setActiveHighlight(token: region.spec.highlightToken)
        } else {
            activeHighlightReceiver?.setActiveHighlight(token: nil)
            activeHighlightReceiver = nil
        }
    }

    private func clearHighlight(animated: Bool = false) {
        cancelPendingLongPress()
        activeTapRegion = nil
        activeLongPressRegion = nil
        didTriggerLongPress = false
        activeHighlightFrames.removeAll(keepingCapacity: true)
        activeHighlightReceiver?.setActiveHighlight(token: nil)
        activeHighlightReceiver = nil
        guard let overlay = highlightLayer else { return }
        highlightFadeGeneration &+= 1

        if animated, !overlay.isHidden, overlay.superlayer === layer {
            let generation = highlightFadeGeneration
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = overlay.opacity
            fade.toValue = 0
            fade.duration = 0.16
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self, weak overlay] in
                MainActor.assumeIsolated {
                    guard let self, self.highlightFadeGeneration == generation else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    overlay?.removeFromSuperlayer()
                    overlay?.opacity = 1
                    CATransaction.commit()
                }
            }
            overlay.opacity = 0
            overlay.add(fade, forKey: "ViewCompose.HighlightFade")
            CATransaction.commit()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            overlay.removeAllAnimations()
            overlay.opacity = 1
            overlay.removeFromSuperlayer()
            CATransaction.commit()
        }
    }

    private func refreshDynamicLayerColors() {
        guard let sublayers = layer.sublayers else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for sublayer in sublayers {
            if let dynamic = sublayer as? any _DynamicColorLayer {
                dynamic.applyDynamicColors(for: traitCollection)
            }
        }
        if let active = activeTapRegion, let overlay = highlightLayer {
            let color = active.spec.highlightColor ?? Self.defaultHighlightColor
            overlay.fillColor = color.uiColor.resolvedColor(with: traitCollection).cgColor
        }
    }

    private func rebuildAccessibilityElementsIfNeeded() {
        let labeledRegions = engine.tapRegions.filter { $0.spec.accessibilityLabel != nil }
        guard !labeledRegions.isEmpty else {
            accessibilityElements = nil
            return
        }
        var elements: [Any] = subviews.filter { $0.isAccessibilityElement }
        for region in labeledRegions {
            let el = UIAccessibilityElement(accessibilityContainer: self)
            el.accessibilityFrameInContainerSpace = region.frame
            el.accessibilityLabel = region.spec.accessibilityLabel
            el.accessibilityTraits = .button
            elements.append(el)
        }
        accessibilityElements = elements
    }

    // MARK: MountHost（统一支持 UIView 与纯 CALayer 混排 Z-Order）

    public func mountInsert(_ view: AnyObject, at index: Int) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if let uiView = view as? UIView {
            uiView.isHidden = false
            addSubview(uiView)
            let clamped = min(index, max(0, (layer.sublayers?.count ?? 1) - 1))
            layer.insertSublayer(uiView.layer, at: UInt32(clamped))
        } else if let caLayer = view as? CALayer {
            caLayer.isHidden = false
            let clamped = min(index, layer.sublayers?.count ?? 0)
            layer.insertSublayer(caLayer, at: UInt32(clamped))
        }
    }

    public func mountRemove(_ view: AnyObject) {
        if let uiView = view as? UIView {
            uiView.removeFromSuperview()
        } else if let caLayer = view as? CALayer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            caLayer.removeFromSuperlayer()
            CATransaction.commit()
        }
    }

    public func mountMove(_ view: AnyObject, to index: Int) {
        let targetLayer: CALayer
        if let uiView = view as? UIView {
            targetLayer = uiView.layer
        } else if let caLayer = view as? CALayer {
            targetLayer = caLayer
        } else {
            return
        }
        let count = layer.sublayers?.count ?? 0
        let clamped = min(index, max(0, count - 1))
        if let sublayers = layer.sublayers, sublayers.indices.contains(clamped), sublayers[clamped] === targetLayer {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.insertSublayer(targetLayer, at: UInt32(clamped))
        CATransaction.commit()
    }

    public func mountApplyFrame(_ frame: CGRect, to view: AnyObject) {
        if let uiView = view as? UIView {
            applyLayoutFrame(frame, to: uiView)
        } else if let caLayer = view as? CALayer {
            if isAnimatingLayoutTransition, caLayer.frame != .zero, caLayer.frame != frame {
                let oldBounds = caLayer.bounds
                let oldPosition = caLayer.position
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                caLayer.isHidden = false
                caLayer.frame = frame
                CATransaction.commit()

                let timing = CAMediaTimingFunction(name: .easeInEaseOut)
                if oldPosition != caLayer.position {
                    let posAnim = CABasicAnimation(keyPath: "position")
                    posAnim.fromValue = oldPosition
                    posAnim.toValue = caLayer.position
                    posAnim.duration = transitionDuration
                    posAnim.timingFunction = timing
                    caLayer.add(posAnim, forKey: "ViewCompose.PositionTransition")
                }
                if oldBounds.size != caLayer.bounds.size {
                    let boundsAnim = CABasicAnimation(keyPath: "bounds")
                    boundsAnim.fromValue = oldBounds
                    boundsAnim.toValue = caLayer.bounds
                    boundsAnim.duration = transitionDuration
                    boundsAnim.timingFunction = timing
                    caLayer.add(boundsAnim, forKey: "ViewCompose.BoundsTransition")
                }
            } else {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                caLayer.isHidden = false
                caLayer.frame = frame
                CATransaction.commit()
            }
        }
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
    private var activeTapRegion: (frame: CGRect, spec: _TapRegionSpec)?
    private var activeLongPressRegion: (frame: CGRect, spec: _TapRegionSpec)?
    private var activeLongPressTask: Task<Void, Never>?
    private var didTriggerLongPress = false
    private var activeHighlightFrames: [CGRect] = []
    private weak var activeHighlightReceiver: (any _HighlightStateReceiving)?
    private var highlightLayer: CAShapeLayer?
    private var highlightFadeGeneration: UInt64 = 0
    private var isAnimatingLayoutTransition = false
    private var transitionDuration: TimeInterval = 0.25

    private static let defaultHighlightColor = ComposeColor.dynamic(
        light: .rgba(0, 0, 0, 0.08),
        dark: .rgba(1, 1, 1, 0.14)
    )

    public override var isFlipped: Bool { true }
    public var mountedCount: Int { engine.mountedCount }
    /// 实际挂载的原生 `NSView` 数量（不含纯 `CALayer` 装饰节点）
    public var mountedViewCount: Int { subviews.count }
    /// 当前挂载的宿主级 `.onTap` 命中区域数量
    public var tapRegionCount: Int { engine.tapRegionCount }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshDynamicLayerColors()
    }

    public func render(
        _ result: LayoutResult,
        origin: CGPoint = .zero,
        scale: CGFloat? = nil,
        visibleRect: CGRect? = nil,
        reusePool: ViewReusePool? = nil,
        animated: Bool = false,
        animationDuration: TimeInterval = 0.25
    ) {
        wantsLayer = true
        lastPool = reusePool
        clearHighlight()
        let resolvedScale = scale ?? max(1, window?.backingScaleFactor ?? 2)
        let shouldAnimate = animated && window != nil && animationDuration > 0 && mountedCount > 0
        if shouldAnimate {
            isAnimatingLayoutTransition = true
            transitionDuration = animationDuration
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = animationDuration
                ctx.allowsImplicitAnimation = true
                self.engine.mount(
                    result,
                    in: self,
                    origin: origin,
                    scale: resolvedScale,
                    visibleRect: visibleRect,
                    reusePool: reusePool
                )
            }
            isAnimatingLayoutTransition = false
        } else {
            engine.mount(
                result,
                in: self,
                origin: origin,
                scale: resolvedScale,
                visibleRect: visibleRect,
                reusePool: reusePool
            )
        }
        refreshDynamicLayerColors()
    }

    public func render<V: View>(
        _ view: V,
        rootID: ViewID = .root,
        reusePool: ViewReusePool? = nil,
        animated: Bool = false,
        animationDuration: TimeInterval = 0.25
    ) {
        let result = view.layout(in: .exact(width: bounds.width, height: bounds.height), rootID: rootID)
        render(
            result,
            origin: .zero,
            reusePool: reusePool,
            animated: animated,
            animationDuration: animationDuration
        )
    }

    public func unmountAll(reusePool: ViewReusePool? = nil) {
        clearHighlight()
        engine.unmountAll(from: self, reusePool: reusePool ?? lastPool)
    }

    /// 手动按宿主坐标触发一次 `.onTap` 命中测试（便于单测或自定义交互集成）
    @discardableResult
    public func dispatchTap(at point: CGPoint) -> Bool {
        engine.dispatchTap(at: point)
    }

    /// 手动按宿主坐标触发一次 `.onLongPress` 命中测试（便于单测或自定义交互集成）
    @discardableResult
    public func dispatchLongPress(at point: CGPoint) -> Bool {
        engine.dispatchLongPress(at: point)
    }

    /// 返回给定点按下时将会高亮的矩形集合（跨行富文本链接自动合并同组全部行矩形）。
    public func highlightRects(at point: CGPoint) -> [CGRect] {
        engine.highlightRects(at: point, clampedTo: bounds)
    }

    // MARK: 宿主级统一点击分发与临时高亮层

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let region = engine.hitTestTapRegion(at: point) {
            activeTapRegion = region
            activeLongPressRegion = engine.hitTestLongPressRegion(at: point)
            didTriggerLongPress = false
            activeHighlightFrames = engine.highlightRegions(for: region).map(\.frame)
            showHighlight(for: region)
            scheduleLongPressIfNeeded()
        } else {
            super.mouseDown(with: event)
        }
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let region = activeTapRegion else {
            super.mouseDragged(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        let inside = activeHighlightFrames.contains { $0.contains(point) } || region.frame.contains(point)
        if !inside {
            cancelPendingLongPress()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlightLayer?.isHidden = !inside
        CATransaction.commit()
        activeHighlightReceiver?.setActiveHighlight(token: inside ? region.spec.highlightToken : nil)
    }

    public override func mouseUp(with event: NSEvent) {
        guard let region = activeTapRegion else {
            super.mouseUp(with: event)
            return
        }
        let wasLongPress = didTriggerLongPress
        let point = convert(event.locationInWindow, from: nil)
        let inside = activeHighlightFrames.contains { $0.contains(point) } || region.frame.contains(point)
        clearHighlight(animated: inside && !wasLongPress)
        if inside && !wasLongPress {
            region.spec.action?()
        }
    }

    private func scheduleLongPressIfNeeded() {
        cancelPendingLongPress()
        guard let lpRegion = activeLongPressRegion, let lpAction = lpRegion.spec.longPressAction else { return }
        let durationNs = UInt64(lpRegion.spec.minimumLongPressDuration * 1_000_000_000)
        activeLongPressTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled, let self, self.activeLongPressRegion?.spec.id == lpRegion.spec.id else { return }
            self.didTriggerLongPress = true
            self.activeLongPressTask = nil
            self.clearHighlight(animated: true)
            lpAction()
        }
    }

    private func cancelPendingLongPress() {
        activeLongPressTask?.cancel()
        activeLongPressTask = nil
    }

    private func resolveHighlightCGColor(for spec: _TapRegionSpec) -> CGColor {
        let color = spec.highlightColor ?? Self.defaultHighlightColor
        var resolved: CGColor = NSColor.black.withAlphaComponent(0.08).cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = color.nsColor.cgColor
        }
        return resolved
    }

    private func showHighlight(for region: (frame: CGRect, spec: _TapRegionSpec)) {
        wantsLayer = true
        guard let hostLayer = layer else { return }
        let rects = engine.highlightRects(for: region, clampedTo: bounds)
        guard !rects.isEmpty else { return }

        highlightFadeGeneration &+= 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let overlay = highlightLayer ?? CAShapeLayer()
        overlay.removeAllAnimations()
        overlay.frame = bounds
        let path = CGMutablePath()
        let cornerRadius = max(0, region.spec.cornerRadius)
        for rect in rects {
            let r = min(cornerRadius, min(rect.width, rect.height) / 2)
            path.addRoundedRect(in: rect, cornerWidth: r, cornerHeight: r)
        }
        overlay.path = path
        overlay.fillColor = resolveHighlightCGColor(for: region.spec)
        overlay.opacity = 1
        overlay.isHidden = false

        let targetObj = region.spec.highlightTargetViewID.flatMap { engine.mountedObject(for: $0) }
        if let targetView = targetObj as? NSView, let targetLayer = targetView.layer, targetLayer.superlayer === hostLayer {
            overlay.zPosition = targetLayer.zPosition
            overlay.removeFromSuperlayer()
            hostLayer.insertSublayer(overlay, below: targetLayer)
        } else {
            overlay.zPosition = 10_000
            if overlay.superlayer !== hostLayer {
                hostLayer.addSublayer(overlay)
            }
        }
        highlightLayer = overlay

        if let receiver = targetObj as? any _HighlightStateReceiving {
            activeHighlightReceiver = receiver
            receiver.setActiveHighlight(token: region.spec.highlightToken)
        } else {
            activeHighlightReceiver?.setActiveHighlight(token: nil)
            activeHighlightReceiver = nil
        }
    }

    private func clearHighlight(animated: Bool = false) {
        cancelPendingLongPress()
        activeTapRegion = nil
        activeLongPressRegion = nil
        didTriggerLongPress = false
        activeHighlightFrames.removeAll(keepingCapacity: true)
        activeHighlightReceiver?.setActiveHighlight(token: nil)
        activeHighlightReceiver = nil
        guard let overlay = highlightLayer else { return }
        highlightFadeGeneration &+= 1

        if animated, !overlay.isHidden, overlay.superlayer === layer {
            let generation = highlightFadeGeneration
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = overlay.opacity
            fade.toValue = 0
            fade.duration = 0.16
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self, weak overlay] in
                MainActor.assumeIsolated {
                    guard let self, self.highlightFadeGeneration == generation else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    overlay?.removeFromSuperlayer()
                    overlay?.opacity = 1
                    CATransaction.commit()
                }
            }
            overlay.opacity = 0
            overlay.add(fade, forKey: "ViewCompose.HighlightFade")
            CATransaction.commit()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            overlay.removeAllAnimations()
            overlay.opacity = 1
            overlay.removeFromSuperlayer()
            CATransaction.commit()
        }
    }

    private func refreshDynamicLayerColors() {
        guard let sublayers = layer?.sublayers else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for sublayer in sublayers {
            if let dynamic = sublayer as? any _DynamicColorLayer {
                dynamic.applyDynamicColors(for: effectiveAppearance)
            }
        }
        if let active = activeTapRegion, let overlay = highlightLayer {
            overlay.fillColor = resolveHighlightCGColor(for: active.spec)
        }
    }

    // MARK: MountHost（统一支持 NSView 与纯 CALayer 混排 Z-Order）

    public func mountInsert(_ view: AnyObject, at index: Int) {
        wantsLayer = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if let nsView = view as? NSView {
            nsView.wantsLayer = true
            nsView.isHidden = false
            addSubview(nsView)
            if let hostLayer = layer, let viewLayer = nsView.layer {
                let clamped = min(index, max(0, (hostLayer.sublayers?.count ?? 1) - 1))
                hostLayer.insertSublayer(viewLayer, at: UInt32(clamped))
            }
        } else if let caLayer = view as? CALayer, let hostLayer = layer {
            caLayer.isHidden = false
            let clamped = min(index, hostLayer.sublayers?.count ?? 0)
            hostLayer.insertSublayer(caLayer, at: UInt32(clamped))
        }
    }

    public func mountRemove(_ view: AnyObject) {
        if let nsView = view as? NSView {
            nsView.removeFromSuperview()
        } else if let caLayer = view as? CALayer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            caLayer.removeFromSuperlayer()
            CATransaction.commit()
        }
    }

    public func mountMove(_ view: AnyObject, to index: Int) {
        guard let hostLayer = layer else { return }
        let targetLayer: CALayer
        if let nsView = view as? NSView {
            nsView.wantsLayer = true
            guard let vl = nsView.layer else { return }
            targetLayer = vl
        } else if let caLayer = view as? CALayer {
            targetLayer = caLayer
        } else {
            return
        }
        let count = hostLayer.sublayers?.count ?? 0
        let clamped = min(index, max(0, count - 1))
        if let sublayers = hostLayer.sublayers, sublayers.indices.contains(clamped), sublayers[clamped] === targetLayer {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hostLayer.insertSublayer(targetLayer, at: UInt32(clamped))
        CATransaction.commit()
    }

    public func mountApplyFrame(_ frame: CGRect, to view: AnyObject) {
        if let nsView = view as? NSView {
            nsView.isHidden = false
            if isAnimatingLayoutTransition {
                nsView.animator().frame = frame
            } else {
                nsView.frame = frame
            }
        } else if let caLayer = view as? CALayer {
            if isAnimatingLayoutTransition, caLayer.frame != .zero, caLayer.frame != frame {
                let oldBounds = caLayer.bounds
                let oldPosition = caLayer.position
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                caLayer.isHidden = false
                caLayer.frame = frame
                CATransaction.commit()

                let timing = CAMediaTimingFunction(name: .easeInEaseOut)
                if oldPosition != caLayer.position {
                    let posAnim = CABasicAnimation(keyPath: "position")
                    posAnim.fromValue = oldPosition
                    posAnim.toValue = caLayer.position
                    posAnim.duration = transitionDuration
                    posAnim.timingFunction = timing
                    caLayer.add(posAnim, forKey: "ViewCompose.PositionTransition")
                }
                if oldBounds.size != caLayer.bounds.size {
                    let boundsAnim = CABasicAnimation(keyPath: "bounds")
                    boundsAnim.fromValue = oldBounds
                    boundsAnim.toValue = caLayer.bounds
                    boundsAnim.duration = transitionDuration
                    boundsAnim.timingFunction = timing
                    caLayer.add(boundsAnim, forKey: "ViewCompose.BoundsTransition")
                }
            } else {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                caLayer.isHidden = false
                caLayer.frame = frame
                CATransaction.commit()
            }
        }
    }
}
#endif
