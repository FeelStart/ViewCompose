import CoreGraphics
import Observation
import Testing
import ViewCompose

private struct DemoBox: Layout, Sendable {
    let w: CGFloat
    let h: CGFloat
    let tag: String

    init(_ w: CGFloat, _ h: CGFloat, _ tag: String = "") {
        self.w = w
        self.h = h
        self.tag = tag
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: w, height: h))),
            payload: tag
        )
    }
}

// MARK: - 2. FlowLayout & WaterfallLayout 测试

@Test func flowLayoutWrapsLinesAndAlignsRows() {
    let flow = FlowLayout(horizontalSpacing: 10, verticalSpacing: 8, rowAlignment: .center) {
        DemoBox(60, 20, "1")
        DemoBox(60, 30, "2")
        DemoBox(50, 20, "3") // 60 + 10 + 60 + 10 + 50 = 190 > 150 -> 换行
        DemoBox(70, 24, "4")
    }

    let result = flow.layout(in: .atMost(width: 150))

    #expect(result.children.count == 4)
    // 第一行高度 30，宽度 130；item 1 居中 y = 5，item 2 y = 0
    #expect(result.children[0].frame == CGRect(x: 0, y: 5, width: 60, height: 20))
    #expect(result.children[1].frame == CGRect(x: 70, y: 0, width: 60, height: 30))
    // 第二行起点 y = 38，高度 24，宽度 130；item 3 居中 y = 38 + 2 = 40
    #expect(result.children[2].frame == CGRect(x: 0, y: 40, width: 50, height: 20))
    #expect(result.children[3].frame == CGRect(x: 60, y: 38, width: 70, height: 24))
    #expect(result.frame == CGRect(x: 0, y: 0, width: 130, height: 62))
}

@Test func waterfallLayoutPlacesIntoShortestColumn() async {
    let waterfall = WaterfallLayout(columns: 2, columnSpacing: 10, rowSpacing: 8) {
        DemoBox(100, 120, "a") // col 0: 0..120
        DemoBox(100, 60, "b")  // col 1: 0..60
        DemoBox(100, 50, "c")  // 最短是 col 1 -> 68..118
        DemoBox(100, 40, "d")  // 最短仍是 col 1 (118 < 120) -> 126..166
    }

    let result = await Task.detached {
        waterfall.layout(in: .atMost(width: 210)) // 每列宽 (210 - 10) / 2 = 100
    }.value

    #expect(result.frame == CGRect(x: 0, y: 0, width: 210, height: 166))
    #expect(result.children[0].frame == CGRect(x: 0, y: 0, width: 100, height: 120))
    #expect(result.children[1].frame == CGRect(x: 110, y: 0, width: 100, height: 60))
    #expect(result.children[2].frame == CGRect(x: 110, y: 68, width: 100, height: 50))
    #expect(result.children[3].frame == CGRect(x: 110, y: 126, width: 100, height: 40))
}

// MARK: - 3. Observation 响应式布局测试

@MainActor
@Observable
private final class CardState {
    var titleHeight: CGFloat = 20
    var showSubtitle: Bool = false
}

@Test @MainActor func reactiveLayoutDriverTracksObservableAndCoalescesMutations() async {
    let state = CardState()
    var recordedHeights: [CGFloat] = []

    let driver = ReactiveLayoutDriver(constraints: .atMost(width: 200)) {
        VStack(spacing: 8) {
            DemoBox(100, state.titleHeight, "title")
            if state.showSubtitle {
                DemoBox(100, 30, "sub")
            }
        }
    } onUpdate: { result in
        recordedHeights.append(result.frame.height)
    }

    #expect(recordedHeights == [20])

    // 同一帧内连续修改两个属性，应合并为一次重排
    state.titleHeight = 40
    state.showSubtitle = true

    // 等待合并后的主线程重排任务完成
    for _ in 0..<20 where recordedHeights.count < 2 {
        try? await Task.sleep(for: .milliseconds(5))
    }

    #expect(recordedHeights == [20, 78])
    driver.stop()
}

@Test @MainActor func asyncReactiveLayoutDriverRecomputesInBackgroundOnMutation() async {
    let state = CardState()
    var recordedHeights: [CGFloat] = []

    let driver = AsyncReactiveLayoutDriver(constraints: .atMost(width: 200)) {
        VStack(spacing: 4) {
            DemoBox(100, state.titleHeight, "title")
            if state.showSubtitle {
                DemoBox(100, 26, "sub")
            }
        }
    } onUpdate: { result in
        recordedHeights.append(result.frame.height)
    }

    // 等待首次后台计算完成
    for _ in 0..<20 where recordedHeights.isEmpty {
        try? await Task.sleep(for: .milliseconds(5))
    }
    #expect(recordedHeights == [20])

    state.showSubtitle = true
    for _ in 0..<20 where recordedHeights.count < 2 {
        try? await Task.sleep(for: .milliseconds(5))
    }
    #expect(recordedHeights == [20, 50])
    driver.stop()
}

@Test @MainActor func asyncReactiveLayoutDriverSyncFirstFrameAvoidsBlankInitialPass() async {
    let state = CardState()
    var recordedHeights: [CGFloat] = []

    let driver = AsyncReactiveLayoutDriver(
        constraints: .atMost(width: 200),
        initialLayoutMode: .syncFirstFrame
    ) {
        VStack(spacing: 4) {
            DemoBox(100, state.titleHeight, "title")
            if state.showSubtitle {
                DemoBox(100, 26, "sub")
            }
        }
    } onUpdate: { result in
        recordedHeights.append(result.frame.height)
    }

    // 首帧同步完成，无需等待异步任务
    #expect(recordedHeights == [20])

    state.showSubtitle = true
    for _ in 0..<20 where recordedHeights.count < 2 {
        try? await Task.sleep(for: .milliseconds(5))
    }
    #expect(recordedHeights == [20, 50])
    driver.stop()
}

@Test @MainActor func reactiveLayoutDriverBeforeCommitCoalescesWithinRunLoopTick() async {
    let state = CardState()
    var recordedHeights: [CGFloat] = []

    let driver = ReactiveLayoutDriver(
        constraints: .atMost(width: 200),
        coalescingMode: .beforeCommit
    ) {
        VStack(spacing: 4) {
            DemoBox(100, state.titleHeight, "title")
            if state.showSubtitle {
                DemoBox(100, 26, "sub")
            }
        }
    } onUpdate: { result in
        recordedHeights.append(result.frame.height)
    }

    #expect(recordedHeights == [20])

    // 连续多次变更状态，在 RunLoop .beforeWaiting 提交前应合并为 1 次重算
    state.titleHeight = 32
    state.showSubtitle = true
    for _ in 0..<20 where recordedHeights.count < 2 {
        try? await Task.sleep(for: .milliseconds(5))
    }
    #expect(recordedHeights == [20, 62])
    driver.stop()
}
