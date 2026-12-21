import CoreGraphics
import Testing
import ViewCompose

private struct TaggedBox: Layout, Sendable {
    let size: CGSize
    let id: String

    init(_ width: CGFloat, _ height: CGFloat, id: String) {
        self.size = CGSize(width: width, height: height)
        self.id = id
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(size)), payload: id)
    }
}

@Test func paddingInsetsAndConstrainsChild() {
    let node = TaggedBox(80, 30, id: "box").padding(EdgeInsets(top: 10, leading: 12, bottom: 14, trailing: 16))
    let result = node.layout(in: .atMost(width: 200))

    #expect(result.frame == CGRect(x: 0, y: 0, width: 108, height: 54))
    #expect(result.children.count == 1)
    #expect(result.children[0].frame == CGRect(x: 12, y: 10, width: 80, height: 30))
}

@Test func hStackAlignsAndDistributesWeightsInSinglePass() {
    let row = HStack(
        spacing: 10,
        alignment: .center,
        TaggedBox(40, 40, id: "avatar"),
        TaggedBox(20, 20, id: "title").weight(1),
        TaggedBox(20, 10, id: "badge").weight(2),
        TaggedBox(50, 30, id: "button")
    )

    // 总宽 300，固定 40 + 50 = 90，间距 30，剩余 180 按 1:2 分配 -> 60 和 120
    let result = row.layout(in: .exact(width: 300, height: 40))

    #expect(result.frame == CGRect(x: 0, y: 0, width: 300, height: 40))
    #expect(result.children.count == 4)
    #expect(result.children[0].frame == CGRect(x: 0, y: 0, width: 40, height: 40))
    #expect(result.children[1].frame == CGRect(x: 50, y: 10, width: 60, height: 20))
    #expect(result.children[2].frame == CGRect(x: 120, y: 15, width: 120, height: 10))
    #expect(result.children[3].frame == CGRect(x: 250, y: 5, width: 50, height: 30))
}

@Test func hStackUnboundedDegradesWeightedChildToWrapContent() {
    let row = HStack(
        spacing: 8,
        TaggedBox(30, 20, id: "a"),
        TaggedBox(50, 20, id: "b").weight(1)
    )
    let result = row.layout(in: SizeConstraints())

    #expect(result.frame == CGRect(x: 0, y: 0, width: 88, height: 20))
    #expect(result.children[1].frame == CGRect(x: 38, y: 0, width: 50, height: 20))
}

@Test func vStackAlignsAndDistributesWeights() {
    let col = VStack(
        spacing: 8,
        alignment: .trailing,
        TaggedBox(100, 20, id: "header"),
        TaggedBox(60, 10, id: "body").weight(1)
    )

    let result = col.layout(in: .exact(width: 120, height: 100))

    #expect(result.frame == CGRect(x: 0, y: 0, width: 120, height: 100))
    #expect(result.children[0].frame == CGRect(x: 20, y: 0, width: 100, height: 20))
    #expect(result.children[1].frame == CGRect(x: 60, y: 28, width: 60, height: 72))
}

@Test func zStackOverlaysWithAlignment() {
    let overlay = ZStack(
        alignment: .bottomTrailing,
        TaggedBox(100, 80, id: "bg"),
        TaggedBox(20, 16, id: "dot")
    )
    let result = overlay.layout(in: .atMost(width: 200, height: 200))

    #expect(result.frame == CGRect(x: 0, y: 0, width: 100, height: 80))
    #expect(result.children[0].frame == CGRect(x: 0, y: 0, width: 100, height: 80))
    #expect(result.children[1].frame == CGRect(x: 80, y: 64, width: 20, height: 16))
}

@Test func composedCardIsSendableAcrossTaskBoundary() async {
    let card = HStack(
        spacing: 12,
        FixedSize(width: 44, height: 44),
        VStack(
            spacing: 4,
            TaggedBox(120, 20, id: "name"),
            TaggedBox(180, 36, id: "bio")
        )
        .weight(1)
    )
    .padding(16)

    let result = await Task.detached {
        card.layout(in: .atMost(width: 300))
    }.value

    #expect(result.frame == CGRect(x: 0, y: 0, width: 300, height: 92))
    var frames: [String: CGRect] = [:]
    result.visitFrames(scale: 2) { rect, payload in
        if let id = payload as? String {
            frames[id] = rect
        }
    }
    #expect(frames["name"] == CGRect(x: 72, y: 16, width: 120, height: 20))
    #expect(frames["bio"] == CGRect(x: 72, y: 40, width: 180, height: 36))
}

@Test func spacerMinLengthDoesNotInflateCrossAxis() {
    let hBounded = HStack(spacing: 4) {
        TaggedBox(30, 12, id: "left")
        Spacer(minLength: 40)
        TaggedBox(30, 12, id: "right")
    }.layout(in: .atMost(width: 200, height: 100))
    #expect(hBounded.frame.height == 12)
    #expect(hBounded.children[1].frame.height == 0)

    let hUnbounded = HStack(spacing: 4) {
        TaggedBox(30, 12, id: "left")
        Spacer(minLength: 40)
        TaggedBox(30, 12, id: "right")
    }.layout(in: SizeConstraints())
    #expect(hUnbounded.frame == CGRect(x: 0, y: 0, width: 108, height: 12))
    #expect(hUnbounded.children[1].frame.width == 40)
    #expect(hUnbounded.children[1].frame.height == 0)

    let vUnbounded = VStack(spacing: 4) {
        TaggedBox(16, 20, id: "top")
        Spacer(minLength: 36)
        TaggedBox(16, 20, id: "bottom")
    }.layout(in: SizeConstraints())
    #expect(vUnbounded.frame == CGRect(x: 0, y: 0, width: 16, height: 84))
    #expect(vUnbounded.children[1].frame.width == 0)
    #expect(vUnbounded.children[1].frame.height == 36)
}

@Test func stackFillAlignmentStretchesCrossAxis() {
    struct FlexibleBox: Layout, Sendable {
        let intrinsic: CGSize
        func layout(in constraints: SizeConstraints) -> LayoutResult {
            let w = constraints.minWidth > 0 ? constraints.minWidth : intrinsic.width
            let h = constraints.minHeight > 0 ? constraints.minHeight : intrinsic.height
            return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: w, height: h))))
        }
    }

    let vResult = VStack(spacing: 6, alignment: .fill) {
        FlexibleBox(intrinsic: CGSize(width: 40, height: 20))
        FlexibleBox(intrinsic: CGSize(width: 80, height: 30))
    }.layout(in: .fixed(width: 240))

    #expect(vResult.frame == CGRect(x: 0, y: 0, width: 240, height: 56))
    #expect(vResult.children[0].frame == CGRect(x: 0, y: 0, width: 240, height: 20))
    #expect(vResult.children[1].frame == CGRect(x: 0, y: 26, width: 240, height: 30))

    let hResult = HStack(spacing: 8, alignment: .fill) {
        FlexibleBox(intrinsic: CGSize(width: 50, height: 18))
        FlexibleBox(intrinsic: CGSize(width: 60, height: 24))
    }.layout(in: .exact(width: 200, height: 48))

    #expect(hResult.children[0].frame == CGRect(x: 0, y: 0, width: 50, height: 48))
    #expect(hResult.children[1].frame == CGRect(x: 58, y: 0, width: 60, height: 48))

    // 非紧约束（如位于 VStack 中的剩余屏幕高度上限）下，.fill 不应把子项误拉伸到整屏高度
    let looseH = HStack(spacing: 8, alignment: .fill) {
        FlexibleBox(intrinsic: CGSize(width: 50, height: 18))
        FlexibleBox(intrinsic: CGSize(width: 60, height: 24))
    }.layout(in: .atMost(width: 200, height: 780))
    #expect(looseH.frame.height == 24)
    #expect(looseH.children[0].frame.height == 18)
    #expect(looseH.children[1].frame.height == 24)
}

@Test func layoutPriorityPreservesHighPriorityChildBeforeLowPriorityShrinks() {
    // 无优先级时，前面的 180pt 盒子先吃掉 180pt，后面的 60pt 徽章会被挤到只剩 12pt；
    // 给徽章设置更高 layoutPriority(1) 后，徽章优先拿到完整 60pt，前面的盒子自动收缩到 132pt。
    let row = HStack(spacing: 8) {
        TaggedBox(180, 20, id: "longTitle")
        TaggedBox(60, 20, id: "badge").layoutPriority(1)
    }.layout(in: .exact(width: 200, height: 20))

    #expect(row.children.count == 2)
    #expect(row.children[0].frame == CGRect(x: 0, y: 0, width: 132, height: 20))
    #expect(row.children[1].frame == CGRect(x: 140, y: 0, width: 60, height: 20))
}

@Test func hStackFirstBaselineAlignsDifferentFontSizes() {
    let priceRow = HStack(spacing: 4, alignment: .firstBaseline) {
        TextLayout("¥99", fontSize: 28, weight: .bold)
        TextLayout(".00", fontSize: 13, weight: .regular)
    }.layout(in: .atMost(width: 200))

    #expect(priceRow.children.count == 2)
    let bigArt = priceRow.children[0].payload as? TextLayoutArtifact
    let smallArt = priceRow.children[1].payload as? TextLayoutArtifact
    let bigBaseline = priceRow.children[0].frame.minY + (bigArt?.firstBaseline ?? 0)
    let smallBaseline = priceRow.children[1].frame.minY + (smallArt?.firstBaseline ?? 0)
    #expect(abs(bigBaseline - smallBaseline) < 0.01)
    #expect(priceRow.children[1].frame.minY > priceRow.children[0].frame.minY)
}

@Test func customLayoutDataKeyPenetratesWrappers() {
    enum ColumnSpanKey: LayoutDataKey {
        static let defaultValue: Int = 1
    }

    let wrapped = TaggedBox(40, 20, id: "cell")
        .layoutData(ColumnSpanKey.self, 3)
        .padding(8)
        .weight(2)
        .layoutPriority(5)

    #expect(resolveLayoutData(ColumnSpanKey.self, on: wrapped) == 3)
    #expect(resolveLayoutData(WeightKey.self, on: wrapped) == 2)
    #expect(resolveLayoutData(LayoutPriorityKey.self, on: wrapped) == 5)

    let plain = TaggedBox(40, 20, id: "plain")
    #expect(resolveLayoutData(ColumnSpanKey.self, on: plain) == 1)
}

@Test func customAlignmentLineAndEnvironmentPropagateCleanly() {
    struct BaselineLeaf: Layout, Sendable {
        let width: CGFloat
        let height: CGFloat
        let baseline: CGFloat

        func layout(in constraints: SizeConstraints) -> LayoutResult {
            let scale = LayoutEnvironment.current.displayScale
            let result = LayoutResult(
                frame: CGRect(origin: .zero, size: CGSize(width: width, height: height)),
                payload: scale
            )
            return result.addingAlignmentLine(.firstBaseline, value: baseline)
        }
    }

    let env = LayoutEnvironment(displayScale: 3, layoutDirection: .rightToLeft)
    let row = HStack(spacing: 10, alignment: .firstBaseline) {
        BaselineLeaf(width: 40, height: 30, baseline: 22)
        BaselineLeaf(width: 40, height: 16, baseline: 10)
    }.layout(in: .atMost(width: 200), environment: env)

    #expect(row.children.count == 2)
    #expect(row.children[0].frame.minY == 0)
    #expect(row.children[1].frame.minY == 12)
    #expect(resolveAlignmentLine(.firstBaseline, in: row.children[0]) == 22)
    #expect(resolveAlignmentLine(.firstBaseline, in: row.children[1]) == 10)
    #expect(LayoutEnvironment.current.displayScale == 1)
}

@Test func intrinsicSizeProvidingSupportsCustomAndDefaultFallback() {
    struct CustomIntrinsicBox: Layout, IntrinsicSizeProviding, Sendable {
        func minIntrinsicWidth(for height: CGFloat) -> CGFloat { 24 }
        func maxIntrinsicWidth(for height: CGFloat) -> CGFloat { 120 }
        func minIntrinsicHeight(for width: CGFloat) -> CGFloat { 16 }
        func maxIntrinsicHeight(for width: CGFloat) -> CGFloat { width < 60 ? 48 : 24 }

        func layout(in constraints: SizeConstraints) -> LayoutResult {
            LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: 80, height: 24))))
        }
    }

    let custom = CustomIntrinsicBox()
    #expect(custom.minIntrinsicWidth() == 24)
    #expect(custom.maxIntrinsicWidth() == 120)
    #expect(custom.minIntrinsicHeight() == 16)
    #expect(custom.maxIntrinsicHeight(for: 40) == 48)
    #expect(custom.maxIntrinsicHeight(for: 100) == 24)

    let fixed = FixedSize(width: 72, height: 28)
    #expect(fixed.maxIntrinsicWidth() == 72)
    #expect(fixed.maxIntrinsicHeight() == 28)
}

@Test func frameModifierClampsBoundsAlignsChildAndExpandsMaxInfinity() {
    let centered = TaggedBox(40, 20, id: "badge")
        .frame(minWidth: 100, minHeight: 44, alignment: .center)
        .layout(in: .atMost(width: 240))
    #expect(centered.frame == CGRect(x: 0, y: 0, width: 100, height: 44))
    #expect(centered.children[0].frame == CGRect(x: 30, y: 12, width: 40, height: 20))

    let fullWidth = TaggedBox(50, 24, id: "title")
        .frame(maxWidth: .infinity, alignment: .trailing)
        .layout(in: .atMost(width: 300))
    #expect(fullWidth.frame == CGRect(x: 0, y: 0, width: 300, height: 24))
    #expect(fullWidth.children[0].frame == CGRect(x: 250, y: 0, width: 50, height: 24))

    let clamped = TaggedBox(180, 24, id: "wide")
        .frame(maxWidth: 120)
        .layout(in: .atMost(width: 300))
    #expect(clamped.frame == CGRect(x: 0, y: 0, width: 120, height: 24))
}

@Test func aspectRatioComputesProportionalSizeUnderWidthHeightAndBoundedConstraints() {
    let banner = FlexibleSize()
        .aspectRatio(16 / 9)
        .layout(in: .fixed(width: 320))
    #expect(banner.frame.width == 320)
    #expect(abs(banner.frame.height - 180) < 0.01)

    let portrait = FlexibleSize()
        .aspectRatio(0.5)
        .layout(in: .fixed(height: 200))
    #expect(abs(portrait.frame.width - 100) < 0.01)
    #expect(portrait.frame.height == 200)

    let fitBox = FlexibleSize()
        .aspectRatio(2.0, contentMode: .fit)
        .layout(in: .atMost(width: 200, height: 150))
    #expect(fitBox.frame == CGRect(x: 0, y: 0, width: 200, height: 100))
}

@Test func gridLayoutPlacesCellsWithSpanAndRowStretch() {
    // 3 列，总宽 320，列间距 10 -> 单列宽 (320 - 20) / 3 = 100
    let grid = GridLayout(columns: 3, columnSpacing: 10, rowSpacing: 8, cellAlignment: .fill) {
        TaggedBox(50, 30, id: "a")
        TaggedBox(50, 40, id: "b").gridSpan(2) // 跨 2 列 -> 宽 210，整行高 40
        TaggedBox(50, 20, id: "c")
        TaggedBox(50, 20, id: "d")
        TaggedBox(50, 20, id: "e")
    }
    let result = grid.layout(in: .fixed(width: 320))
    #expect(result.frame == CGRect(x: 0, y: 0, width: 320, height: 68))
    #expect(result.children.count == 5)
    // 第一行：a(0..100, h=40), b(110..320, h=40)
    #expect(result.children[0].frame == CGRect(x: 0, y: 0, width: 100, height: 40))
    #expect(result.children[1].frame == CGRect(x: 110, y: 0, width: 210, height: 40))
    // 第二行：y = 48
    #expect(result.children[2].frame == CGRect(x: 0, y: 48, width: 100, height: 20))
    #expect(result.children[3].frame == CGRect(x: 110, y: 48, width: 100, height: 20))
    #expect(result.children[4].frame == CGRect(x: 220, y: 48, width: 100, height: 20))
}

@Test func overlayPreservesBaseSizeAndAlignsForegroundOnTop() {
    let layout = TaggedBox(80, 60, id: "avatar")
        .overlay(alignment: .topTrailing) {
            TaggedBox(14, 14, id: "dot")
        }
    let r = layout.layout(in: .atMost(width: 200))
    #expect(r.frame == CGRect(x: 0, y: 0, width: 80, height: 60))
    #expect(r.children.count == 2)
    #expect(r.children[0].frame == CGRect(x: 0, y: 0, width: 80, height: 60))
    #expect(r.children[1].frame == CGRect(x: 66, y: 0, width: 14, height: 14))
}
