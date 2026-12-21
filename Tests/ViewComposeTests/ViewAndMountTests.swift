import CoreGraphics
import Testing
import ViewCompose
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - 测试用 Mock 宿主与视图（验证 MountEngine 核心 Diff / Z-Order / ReusePool 正确性）

@MainActor
private final class MockView {
    let instanceID: Int
    var frame: CGRect = .zero
    var lastValue: String = ""
    var lastArtifact: (any Sendable)?
    var updateCount: Int = 0

    init(instanceID: Int) {
        self.instanceID = instanceID
    }
}

@MainActor
private final class MockHost: MountHost {
    var allSubviews: [AnyObject] = []
    var subviews: [MockView] { allSubviews.compactMap { $0 as? MockView } }

    func mountInsert(_ view: AnyObject, at index: Int) {
        allSubviews.insert(view, at: min(index, allSubviews.count))
    }

    func mountRemove(_ view: AnyObject) {
        allSubviews.removeAll { $0 === view }
    }

    func mountMove(_ view: AnyObject, to index: Int) {
        allSubviews.removeAll { $0 === view }
        allSubviews.insert(view, at: min(index, allSubviews.count))
    }

    func mountApplyFrame(_ frame: CGRect, to view: AnyObject) {
        if let v = view as? MockView {
            v.frame = frame
        }
    }
}

@MainActor
private final class MakeCounter {
    var count = 0
    func next() -> MockView {
        count += 1
        return MockView(instanceID: count)
    }
}

private struct MockBoxView: View, Sendable {
    let width: CGFloat
    let height: CGFloat
    let reuseID: String
    let value: String
    let make: @MainActor @Sendable () -> AnyObject

    var body: some View {
        let value = self.value
        MountLeaf(
            measure: FixedSize(width: width, height: height),
            reuseID: reuseID,
            make: make,
            update: { obj, artifact in
                let v = obj as! MockView
                v.lastValue = value
                v.lastArtifact = artifact
                v.updateCount += 1
            }
        )
    }
}

// MARK: - 1. 正交性：Background 不覆盖 Text 的 TextLayoutArtifact

@Test func backgroundPreservesChildTextArtifactAndZOrder() {
    struct Badge: View, Sendable {
        var body: some View {
            Text("PRO", fontSize: 12, color: 0xFFFFFF)
                .padding(EdgeInsets(horizontal: 8, vertical: 4))
                .background(0xF59E0B, cornerRadius: 6)
        }
    }

    let result = Badge().layout(in: .atMost(width: 200))
    var specs: [(CGRect, MountSpec)] = []
    result.visitFrames(scale: 2) { rect, payload in
        if let spec = payload as? MountSpec {
            specs.append((rect, spec))
        }
    }

    #expect(specs.count == 2)
    // 背景在前（底层 Z-Order），文本在后（顶层 Z-Order）
    #expect(specs[0].1.reuseID == "ViewCompose.StyledBox")
    #expect(specs[1].1.reuseID == "ViewCompose.Text")
    #expect(specs[1].1.artifact is TextLayoutArtifact)
    #expect(specs[0].0.width > specs[1].0.width)
    #expect(specs[0].0.height > specs[1].0.height)
}

// MARK: - 2. 透明包装穿透：.weight().background() 与 .background().weight() 等价

@Test func weightPenetratesBackgroundWrapper() {
    struct OrderA: View, Sendable {
        var body: some View {
            HStack(spacing: 10) {
                ColorView(0x111111).size(width: 40, height: 20)
                ColorView(0x222222).size(height: 20).weight(1).background(0xEEEEEE)
            }
        }
    }

    struct OrderB: View, Sendable {
        var body: some View {
            HStack(spacing: 10) {
                ColorView(0x111111).size(width: 40, height: 20)
                ColorView(0x222222).size(height: 20).background(0xEEEEEE).weight(1)
            }
        }
    }

    let rA = OrderA().layout(in: .exact(width: 200, height: 20))
    let rB = OrderB().layout(in: .exact(width: 200, height: 20))

    #expect(rA.children.count == 2)
    #expect(rB.children.count == 2)
    #expect(rA.children[1].frame == CGRect(x: 50, y: 0, width: 150, height: 20))
    #expect(rB.children[1].frame == CGRect(x: 50, y: 0, width: 150, height: 20))
}

// MARK: - 3. 结构化身份：if/else 分支隔离 & .viewID 跨重排保持实例

@Test @MainActor func eitherBranchIsolatesViewIDAndRecyclesThroughPool() {
    let counter = MakeCounter()
    let pool = ViewReusePool()
    let host = MockHost()
    let engine = MountEngine()
    let make: @MainActor @Sendable () -> AnyObject = { counter.next() }

    func makeView(flag: Bool) -> some View {
        VStack {
            if flag {
                MockBoxView(width: 60, height: 20, reuseID: "box", value: "A", make: make)
            } else {
                MockBoxView(width: 80, height: 20, reuseID: "box", value: "B", make: make)
            }
        }
    }

    let r1 = makeView(flag: true).layout(in: .atMost(width: 200))
    engine.mount(r1, in: host, reusePool: pool)
    #expect(host.subviews.count == 1)
    #expect(counter.count == 1)
    #expect(host.subviews[0].lastValue == "A")

    // 切换分支：ViewID 不同，旧分支先入池、新分支立即从复用池弹出（零新建）
    let r2 = makeView(flag: false).layout(in: .atMost(width: 200))
    engine.mount(r2, in: host, reusePool: pool)
    #expect(host.subviews.count == 1)
    #expect(counter.count == 1)
    #expect(host.subviews[0].lastValue == "B")
    #expect(host.subviews[0].frame.width == 80)
    #expect(pool.totalCount == 0)
}

@Test @MainActor func explicitViewIDPreservesMountedInstanceAcrossReordering() {
    let counter = MakeCounter()
    let host = MockHost()
    let engine = MountEngine()
    let make: @MainActor @Sendable () -> AnyObject = { counter.next() }

    func makeList(_ items: [String]) -> some View {
        VStack(spacing: 4) {
            for item in items {
                MockBoxView(width: 100, height: 20, reuseID: "row", value: item, make: make)
                    .viewID(item)
            }
        }
    }

    engine.mount(makeList(["first", "second"]).layout(in: .atMost(width: 200)), in: host)
    #expect(host.subviews.count == 2)
    let firstInstance = host.subviews[0]
    let secondInstance = host.subviews[1]
    #expect(firstInstance.lastValue == "first")
    #expect(secondInstance.lastValue == "second")

    // 反转顺序后，两个实例保持各自身份并交换 Z-Order 与 frame
    engine.mount(makeList(["second", "first"]).layout(in: .atMost(width: 200)), in: host)
    #expect(counter.count == 2)
    #expect(host.subviews[0] === secondInstance)
    #expect(host.subviews[1] === firstInstance)
    #expect(secondInstance.frame.minY == 0)
    #expect(firstInstance.frame.minY == 24)
}

// MARK: - 4. 跨 Cell 共享 ViewReusePool 复用验证

@Test @MainActor func sharedReusePoolReusesViewsAcrossDifferentHosts() {
    let counter = MakeCounter()
    let sharedPool = ViewReusePool()
    let hostA = MockHost()
    let hostB = MockHost()
    let engineA = MountEngine()
    let engineB = MountEngine()
    let make: @MainActor @Sendable () -> AnyObject = { counter.next() }

    let card = HStack(spacing: 8) {
        MockBoxView(width: 40, height: 40, reuseID: "cell-box", value: "1", make: make)
        MockBoxView(width: 60, height: 40, reuseID: "cell-box", value: "2", make: make)
    }
    let result = card.layout(in: .atMost(width: 200))

    engineA.mount(result, in: hostA, reusePool: sharedPool)
    #expect(counter.count == 2)
    #expect(hostA.subviews.count == 2)

    // Cell A 滚出屏幕卸载回共享池
    engineA.unmountAll(from: hostA, reusePool: sharedPool)
    #expect(hostA.subviews.isEmpty)
    #expect(sharedPool.count(for: "cell-box") == 2)

    // Cell B 滚入屏幕直接从共享池复用，零新建
    engineB.mount(result, in: hostB, reusePool: sharedPool)
    #expect(counter.count == 2)
    #expect(hostB.subviews.count == 2)
    #expect(sharedPool.totalCount == 0)
}

// MARK: - 5. 后台并发求解 Sendable View 并挂载到真实 LayoutMountView

@Test @MainActor func sendableViewComputesInBackgroundAndMountsOnMainActor() async {
    struct FeedCard: View, Sendable {
        let title: String
        let showVIP: Bool

        var body: some View {
            HStack(spacing: 12, alignment: .center) {
                ColorView(0x2563EB, cornerRadius: 20)
                    .size(width: 40, height: 40)
                VStack(spacing: 4) {
                    HStack(spacing: 6, alignment: .center) {
                        Text(title, fontSize: 15, maxLines: 1)
                        if showVIP {
                            Text("PRO", fontSize: 10, color: 0xFFFFFF)
                                .padding(EdgeInsets(horizontal: 6, vertical: 2))
                                .background(0xF59E0B, cornerRadius: 4)
                        }
                    }
                }
                .weight(1)
            }
            .padding(12)
            .background(0xFFFFFF, cornerRadius: 12, border: 0xE2E8F0)
        }
    }

    let scheduler = AsyncLayoutScheduler()
    let card = FeedCard(title: "Swift 6 View", showVIP: true)
    let result = await scheduler.layout(card, in: .fixed(width: 320))

    #expect(result != nil)
    guard let result else { return }

    let mountView = LayoutMountView(frame: CGRect(x: 0, y: 0, width: 320, height: result.frame.height))
    let pool = ViewReusePool()
    mountView.render(result, reusePool: pool)

    // 外层卡片背景 + 头像 ColorView + 标题 Text + VIP 背景 + VIP Text = 5 个真实挂载视图
    #expect(mountView.mountedCount == 5)

    // 隐藏 VIP 后重新求解并挂载：VIP 的 2 个子视图自动回收进复用池
    let resultNoVIP = await scheduler.layout(FeedCard(title: "Swift 6 View", showVIP: false), in: .fixed(width: 320))
    #expect(resultNoVIP != nil)
    mountView.render(resultNoVIP!, reusePool: pool)
    #expect(mountView.mountedCount == 3)
    #expect(pool.totalCount == 2)
}

// MARK: - 6. 回归测试：包装器透传 .viewID / 嵌套 .onTap Z-Order / 空 reuseID 跳过复用池

@Test @MainActor func wrappedExplicitViewIDPreservesIdentityAcrossReordering() {
    let counter = MakeCounter()
    let host = MockHost()
    let engine = MountEngine()
    let make: @MainActor @Sendable () -> AnyObject = { counter.next() }

    func makeWrappedList(_ items: [String]) -> some View {
        VStack(spacing: 4) {
            for item in items {
                MockBoxView(width: 100, height: 20, reuseID: "wrapped-row", value: item, make: make)
                    .viewID(item)
                    .padding(4)
                    .background(0xFFFFFF, cornerRadius: 6)
            }
        }
    }

    engine.mount(makeWrappedList(["alpha", "beta"]).layout(in: .atMost(width: 200)), in: host)
    #expect(counter.count == 2)
    #expect(host.allSubviews.count == 4)
    let alphaBg = host.allSubviews[0]
    let alphaView = host.subviews.first { $0.lastValue == "alpha" }
    let betaBg = host.allSubviews[2]
    let betaView = host.subviews.first { $0.lastValue == "beta" }
    #expect(alphaView != nil)
    #expect(betaView != nil)

    engine.mount(makeWrappedList(["beta", "alpha"]).layout(in: .atMost(width: 200)), in: host)
    #expect(counter.count == 2)
    #expect(host.allSubviews.count == 4)
    #expect(host.allSubviews[0] === betaBg)
    #expect(host.allSubviews[2] === alphaBg)
    let alphaAfter = host.subviews.first { $0.lastValue == "alpha" }
    let betaAfter = host.subviews.first { $0.lastValue == "beta" }
    #expect(alphaAfter === alphaView)
    #expect(betaAfter === betaView)
    #expect((betaAfter?.frame.minY ?? 999) < (alphaAfter?.frame.minY ?? 0))
}

@Test @MainActor func nestedOnTapDispatchesInnerFirstWithZeroExtraViews() {
    final class HitRecorder: @unchecked Sendable {
        var hits: [String] = []
    }
    let recorder = HitRecorder()

    let tree = VStack(spacing: 8) {
        Text("Outer", fontSize: 14)
        Text("Inner Button", fontSize: 13)
            .padding(6)
            .background(0x2563EB, cornerRadius: 8)
            .onTap(accessibilityLabel: "Inner") { recorder.hits.append("inner") }
    }
    .padding(12)
    .background(0xFFFFFF, cornerRadius: 12)
    .onTap(accessibilityLabel: "Outer") { recorder.hits.append("outer") }

    let result = tree.layout(in: .atMost(width: 200))
    let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: result.frame.size))
    mountView.render(result)

    // 2 个背景走纯 CALayer，2 个 .onTap 走宿主命中区（零额外原生控件）：
    // 总挂载 4 个图元（2 CALayer + 2 Text），但真实原生视图仅 2 个！
    #expect(mountView.mountedCount == 4)
    #expect(mountView.mountedViewCount == 2)
    #expect(mountView.tapRegionCount == 2)

    // 命中顶部 Outer 文本区域 -> 触发 outer
    #expect(mountView.dispatchTap(at: CGPoint(x: 20, y: 16)) == true)
    // 命中下方 Inner Button 区域 -> 内层优先于外层触发 inner
    #expect(mountView.dispatchTap(at: CGPoint(x: 30, y: result.frame.height - 20)) == true)
    // 命中界外 -> 返回 false
    #expect(mountView.dispatchTap(at: CGPoint(x: 999, y: 999)) == false)
    #expect(recorder.hits == ["outer", "inner"])
}

@Test @MainActor func nilReuseIDSkipsPoolAndInvokesOnRecycleHook() {
    let counter = MakeCounter()
    let pool = ViewReusePool()
    let host = MockHost()
    let engine = MountEngine()
    let persistent = counter.next()

    final class Box<T>: @unchecked Sendable {
        var value: T
        init(_ value: T) { self.value = value }
    }
    let recycledIDs = Box<[Int]>([])

    let persistentView = MountLeaf(
        measure: FlexibleSize(),
        reuseID: nil,
        make: { persistent },
        update: { _, _ in },
        onRecycle: { obj in
            if let v = obj as? MockView {
                recycledIDs.value.append(v.instanceID)
            }
        }
    )

    engine.mount(persistentView.layout(in: .exact(width: 120, height: 80)), in: host, reusePool: pool)
    #expect(host.subviews.count == 1)
    #expect(host.subviews[0] === persistent)
    #expect(host.subviews[0].frame == CGRect(x: 0, y: 0, width: 120, height: 80))
    #expect(pool.totalCount == 0)
    #expect(recycledIDs.value.isEmpty)

    // 卸载时触发 onRecycle，但不进入复用池
    engine.unmountAll(from: host, reusePool: pool)
    #expect(host.subviews.isEmpty)
    #expect(pool.totalCount == 0)
    #expect(recycledIDs.value == [persistent.instanceID])
}

@Test @MainActor func imagePrimitiveAndDynamicComposeColorMountCleanly() {
    let dynamicBg = ComposeColor.dynamic(light: 0xFFFFFF, dark: 0x0F172A).opacity(0.95)
    let card = HStack(spacing: 8, alignment: .center) {
        Image(systemName: "sparkles", pointSize: 18, weight: .semibold, tint: .hex(0x2563EB), accessibilityLabel: "Sparkles")
            .size(width: 24, height: 24)
        Text("Dark Mode Ready", fontSize: 15, weight: .semibold, color: .label)
    }
    .padding(12)
    .background(dynamicBg, cornerRadius: 12, border: .separator)

    let result = card.layout(in: .atMost(width: 260))
    var reuseIDs: [String] = []
    result.visitFrames(scale: 2) { _, payload in
        if let spec = payload as? MountSpec, let reuseID = spec.reuseID {
            reuseIDs.append(reuseID)
        }
    }
    #expect(reuseIDs == ["ViewCompose.StyledBox", "ViewCompose.Image", "ViewCompose.Text"])

    let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: result.frame.size))
    mountView.render(result)
    #expect(mountView.mountedCount == 3)
    // 背景使用纯 CALayer，真实原生子视图仅 Image + Text = 2
    #expect(mountView.mountedViewCount == 2)
}

@Test @MainActor func lazyListBridgesToDeclarativeViewAndReusesMountedRows() {
    let heights = Array(repeating: CGFloat(60), count: 500)
    let index = HeightIndex(heights: heights, spacing: 0)
    let pool = ViewReusePool()
    let mountView = LayoutMountView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))

    let listPage1 = LazyList(heightIndex: index, viewport: 0...179) { i in
        Text("Row #\(i)", fontSize: 14, color: .label)
            .padding(10)
            .background(.systemBackground, cornerRadius: 8)
            .viewID("row-\(i)")
    }
    mountView.render(listPage1.layout(in: .fixed(width: 300)), reusePool: pool)
    // 视口 [0, 179] 仅挂载 3 行（每行背景 + 文本 = 6 个视图）
    #expect(mountView.mountedCount == 6)

    let listPage2 = LazyList(heightIndex: index, viewport: 600...779) { i in
        Text("Row #\(i)", fontSize: 14, color: .label)
            .padding(10)
            .background(.systemBackground, cornerRadius: 8)
            .viewID("row-\(i)")
    }
    mountView.render(listPage2.layout(in: .fixed(width: 300)), reusePool: pool)
    #expect(mountView.mountedCount == 6)
    #expect(pool.totalCount == 0)
}

@Test @MainActor func mountEngineSkipsUpdateWhenStateKeyUnchanged() {
    let counter = MakeCounter()
    let host = MockHost()
    let engine = MountEngine()
    let make: @MainActor @Sendable () -> AnyObject = { counter.next() }

    func makeLeaf(_ value: String) -> some View {
        MountLeaf(
            measure: FixedSize(width: 100, height: 30),
            reuseID: "state-leaf",
            stateKey: AnyHashableSendable(value),
            make: make,
            update: { obj, _ in
                guard let v = obj as? MockView else { return }
                v.lastValue = value
                v.updateCount += 1
            }
        )
    }

    engine.mount(makeLeaf("hello").layout(in: .atMost(width: 200)), in: host)
    #expect(host.subviews.count == 1)
    #expect(host.subviews[0].updateCount == 1)

    // 同 ViewID 且 stateKey 相同：跳过冗余 update
    engine.mount(makeLeaf("hello").layout(in: .atMost(width: 200)), in: host)
    #expect(host.subviews[0].updateCount == 1)

    // stateKey 变更：正常触发 update
    engine.mount(makeLeaf("world").layout(in: .atMost(width: 200)), in: host)
    #expect(host.subviews[0].updateCount == 2)
    #expect(host.subviews[0].lastValue == "world")
}

@Test @MainActor func mountEngineIncrementalMountPrunesOffscreenSubtrees() {
    let counter = MakeCounter()
    let pool = ViewReusePool()
    let host = MockHost()
    let engine = MountEngine()
    let make: @MainActor @Sendable () -> AnyObject = { counter.next() }

    let tallColumn = VStack(spacing: 0) {
        for i in 0..<20 {
            MockBoxView(width: 200, height: 50, reuseID: "inc-row", value: "row-\(i)", make: make)
                .viewID(i)
        }
    }
    let result = tallColumn.layout(in: .fixed(width: 200))
    #expect(result.frame.height == 1000)

    // 仅挂载 [0, 149] 视口内的 3 行（y = 0, 50, 100）
    engine.mount(result, in: host, visibleRect: CGRect(x: 0, y: 0, width: 200, height: 149), reusePool: pool)
    #expect(host.subviews.count == 3)
    #expect(counter.count == 3)

    // 滚动到 [500, 649]：离开视口的 3 行进入复用池并立即被新进入的 3 行复用，零新建视图
    engine.mount(result, in: host, visibleRect: CGRect(x: 0, y: 500, width: 200, height: 149), reusePool: pool)
    #expect(host.subviews.count == 3)
    #expect(counter.count == 3)
    #expect(pool.totalCount == 0)
    #expect(host.subviews.map(\.lastValue) == ["row-10", "row-11", "row-12"])
}

@Test @MainActor func mountSpecAndAlignmentLineCoexistInPayloadGroup() {
    let counter = MakeCounter()
    let host = MockHost()
    let engine = MountEngine()
    let make: @MainActor @Sendable () -> AnyObject = { counter.next() }

    struct BaselineMountMeasure: Layout, Sendable {
        func layout(in constraints: SizeConstraints) -> LayoutResult {
            LayoutResult(frame: CGRect(x: 0, y: 0, width: 80, height: 24))
                .addingAlignmentLine(.firstBaseline, value: 18)
        }
    }

    let leaf = MountLeaf(
        measure: BaselineMountMeasure(),
        reuseID: "baseline-leaf",
        stateKey: AnyHashableSendable("v1"),
        make: make,
        update: { obj, _ in
            guard let v = obj as? MockView else { return }
            v.lastValue = "mounted"
            v.updateCount += 1
        }
    )
    let result = leaf.layout(in: .atMost(width: 200))
    let decorated = result.addingAlignmentLine(.firstBaseline, value: 18)
    #expect(resolveAlignmentLine(.firstBaseline, in: decorated) == 18)

    engine.mount(decorated, in: host)
    #expect(host.subviews.count == 1)
    #expect(host.subviews[0].lastValue == "mounted")
    #expect(host.subviews[0].updateCount == 1)
}

@Test func viewLayoutDataKeyPenetratesViewModifiers() {
    enum StickyHeaderKey: LayoutDataKey {
        static let defaultValue: Bool = false
    }

    let view = Text("Section", fontSize: 14)
        .layoutData(StickyHeaderKey.self, true)
        .padding(8)
        .background(.systemBackground, cornerRadius: 8)
        .onTap {}

    let layout = HStack {
        view
    }
    let result = layout.layout(in: .atMost(width: 200))
    #expect(result.frame.width > 0 && result.frame.height > 0)
}

@Test @MainActor func dividerAndImageCGImageCornerRadiusMountCleanly() {
    // 1. Divider 自动按 LayoutEnvironment.displayScale 对齐 1px，且走纯 CALayer（零 UIView/NSView）
    let scale2 = LayoutEnvironment(displayScale: 2)
    let scale3 = LayoutEnvironment(displayScale: 3)
    let hDiv = Divider().layout(in: .fixed(width: 200), environment: scale2)
    #expect(hDiv.frame == CGRect(x: 0, y: 0, width: 200, height: 0.5))

    let vDiv = Divider(axis: .vertical).layout(in: .fixed(height: 80), environment: scale3)
    #expect(abs(vDiv.frame.width - (1.0 / 3.0)) < 0.001)
    #expect(vDiv.frame.height == 80)

    let divMount = LayoutMountView(frame: CGRect(x: 0, y: 0, width: 200, height: 2))
    divMount.render(hDiv)
    #expect(divMount.mountedCount == 1)
    #expect(divMount.mountedViewCount == 0)

    // 2. Image(.cgImage) 自动读取像素点尺寸、支持圆角/边框链式设置与 .aspectRatio
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: 80,
        height: 40,
        bitsPerComponent: 8,
        bytesPerRow: 80 * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setFillColor(CGColor(red: 0.15, green: 0.39, blue: 0.92, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 80, height: 40))
    let cgImg = ctx.makeImage()!

    let imgView = Image(cgImage: cgImg, scale: 2, accessibilityLabel: "Banner")
        .contentMode(.scaleAspectFill)
        .cornerRadius(12, border: .separator, borderWidth: 1)

    let natural = imgView.layout(in: .atMost(width: 200))
    #expect(natural.frame == CGRect(x: 0, y: 0, width: 40, height: 20))

    let banner = imgView
        .aspectRatio(16 / 9)
        .layout(in: .fixed(width: 160))
    #expect(banner.frame.width == 160)
    #expect(abs(banner.frame.height - 90) < 0.01)

    let imgMount = LayoutMountView(frame: CGRect(origin: .zero, size: banner.frame.size))
    imgMount.render(banner)
    #expect(imgMount.mountedCount == 1)
    #expect(imgMount.mountedViewCount == 1)
}

@Test @MainActor func gridViewOverlayAndComposeLayoutViewAutoManageSubviews() {
    // 1. 声明式 GridLayout + View .overlay 挂载顺序（前景在后 -> Z-Order 在上）
    let card = GridLayout(columns: 2, columnSpacing: 8, rowSpacing: 8) {
        ColorView(0x2563EB, cornerRadius: 8)
            .size(height: 40)
            .overlay(alignment: .topTrailing) {
                ColorView(0xEF4444, cornerRadius: 4).size(width: 8, height: 8)
            }
        ColorView(0x059669, cornerRadius: 8).size(height: 40)
        ColorView(0x7C3AED, cornerRadius: 8).size(height: 30).gridSpan(2)
    }
    let result = card.layout(in: .fixed(width: 208))
    #expect(result.frame == CGRect(x: 0, y: 0, width: 208, height: 78))

    let mount = LayoutMountView(frame: CGRect(origin: .zero, size: result.frame.size))
    mount.render(result)
    // 4 个纯 CALayer（3 格 + 1 红点前景），0 原生视图
    #expect(mount.mountedCount == 4)
    #expect(mount.mountedViewCount == 0)

    // 2. ComposeLayoutView 零样板自动 addSubview / sizeThatFits / 条件隐藏
    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    final class SampleCardHost: ComposeLayoutView {
        let titleView = NSView()
        let badgeView = NSView()
        var showBadge = true

        override var layoutBody: any Layout {
            HStack(spacing: 8, alignment: .center) {
                titleView.size(width: 80, height: 24)
                if showBadge {
                    badgeView.size(width: 24, height: 16)
                }
            }
            .padding(10)
        }
    }

    let host = SampleCardHost(frame: CGRect(x: 0, y: 0, width: 200, height: 60))
    let fit = host.sizeThatFits(CGSize(width: 200, height: 200))
    #expect(fit == CGSize(width: 132, height: 44))

    host.layout()
    #expect(host.titleView.superview === host)
    #expect(host.badgeView.superview === host)
    #expect(host.badgeView.isHidden == false)
    #expect(host.titleView.frame == CGRect(x: 10, y: 18, width: 80, height: 24))
    #expect(host.badgeView.frame == CGRect(x: 98, y: 22, width: 24, height: 16))

    host.showBadge = false
    host.layout()
    #expect(host.badgeView.isHidden == true)
    #endif
}
