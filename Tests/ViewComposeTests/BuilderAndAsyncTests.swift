import CoreGraphics
import Testing
import ViewCompose

private struct Box: Layout, Sendable {
    let w: CGFloat
    let h: CGFloat
    let tag: String

    init(_ w: CGFloat, _ h: CGFloat, _ tag: String) {
        self.w = w
        self.h = h
        self.tag = tag
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: w, height: h))), payload: tag)
    }
}

// MARK: - @LayoutBuilder & Spacer 测试

@Test func layoutBuilderSupportsConditionalsAndLoops() {
    let showBadge = true
    let showFooter = false
    let tags = ["a", "b", "c"]

    let layout = VStack(spacing: 4) {
        HStack(spacing: 8) {
            Box(40, 40, "avatar")
            if showBadge {
                Box(16, 16, "badge")
            }
            Spacer()
            Box(50, 24, "action")
        }
        if showFooter {
            Box(100, 20, "footer")
        }
        HStack(spacing: 6) {
            for tag in tags {
                Box(20, 14, tag)
            }
        }
    }

    let result = layout.layout(in: .atMost(width: 200, height: 200))
    #expect(result.children.count == 2)

    // 第一行 HStack：40 + 8 + 16 + 8 + Spacer + 8 + 50 = 200 -> Spacer 占 70，action 在 x = 150
    let topRow = result.children[0]
    #expect(topRow.frame.width == 200)
    #expect(topRow.children.count == 4)
    #expect(topRow.children[0].frame.minX == 0)
    #expect(topRow.children[1].frame.minX == 48)
    #expect(topRow.children[3].frame.minX == 150)

    // 第二行 HStack：3 个 20 宽标签 + 2 个 6 间距 = 72
    let tagRow = result.children[1]
    #expect(tagRow.frame.width == 72)
    #expect(tagRow.children.count == 3)
}

@Test func layoutBuilderIfElseIsSendable() async {
    func makeCard(compact: Bool) -> some Layout & Sendable {
        VStack(spacing: 4) {
            if compact {
                Box(100, 20, "compact")
            } else {
                Box(100, 60, "expanded")
            }
        }
    }

    let card = makeCard(compact: false)
    let result = await Task.detached {
        card.layout(in: .atMost(width: 200))
    }.value

    #expect(result.frame.height == 60)
    #expect(result.children[0].payload as? String == "expanded")
}

// MARK: - CoreText TextLayout 测试

@Test func textLayoutWrapsAndRespectsMaxLinesAndCaches() async {
    let cache = TextLayoutCache(capacity: 16)
    let longText = "ViewCompose is a minimalist Swift 6 layout engine with CoreText background measurement support."

    let unlimited = TextLayout(longText, fontSize: 15, maxLines: 0, cache: cache)
    let twoLines = TextLayout(longText, fontSize: 15, maxLines: 2, cache: cache)

    let rUnlimited = await Task.detached {
        unlimited.layout(in: .atMost(width: 140))
    }.value
    let rTwoLines = await Task.detached {
        twoLines.layout(in: .atMost(width: 140))
    }.value

    let artUnlimited = rUnlimited.payload as? TextLayoutArtifact
    let artTwoLines = rTwoLines.payload as? TextLayoutArtifact

    #expect(artUnlimited != nil)
    #expect(artTwoLines != nil)
    #expect(artUnlimited?.text == longText)
    #expect(artUnlimited?.isTruncated == false)
    #expect(artTwoLines?.isTruncated == true)
    #expect((artUnlimited?.lineCount ?? 0) > 2)
    #expect(artTwoLines?.lineCount == 2)
    #expect(artTwoLines?.firstBaseline == artTwoLines?.lineOrigins.first?.y)
    #expect((artTwoLines?.lineOrigins[1].y ?? 0) > (artTwoLines?.lineOrigins[0].y ?? 0))
    #expect(rUnlimited.frame.height > rTwoLines.frame.height)
    #expect(cache.count == 2)

    // 二次同参数测量命中缓存，不新增条目
    let rCached = twoLines.layout(in: .atMost(width: 140))
    #expect(rCached.frame == rTwoLines.frame)
    #expect(cache.count == 2)
}

// MARK: - LayoutResultCache & AsyncLayoutScheduler 测试

@Test func layoutResultCacheUsesLRUEvictionOrder() {
    let cache = LayoutResultCache<Int>(capacity: 2)
    cache.set(LayoutResult(frame: CGRect(x: 0, y: 0, width: 10, height: 10)), for: 1)
    cache.set(LayoutResult(frame: CGRect(x: 0, y: 0, width: 20, height: 20)), for: 2)
    // 访问 1 使其成为 MRU，插入 3 时应淘汰最久未使用的 2 而非 1
    #expect(cache.get(1)?.frame.width == 10)
    cache.set(LayoutResult(frame: CGRect(x: 0, y: 0, width: 30, height: 30)), for: 3)

    #expect(cache.count == 2)
    #expect(cache.get(1)?.frame.width == 10)
    #expect(cache.get(2) == nil)
    #expect(cache.get(3)?.frame.width == 30)

    cache.remove(1)
    #expect(cache.count == 1)
    #expect(cache.get(1) == nil)
}

@Test func textLayoutSupportsWeightDesignAndAlignment() {
    let cache = TextLayoutCache(capacity: 8)
    let boldMono = TextLayout(
        "ViewCompose 6",
        fontSize: 16,
        weight: .bold,
        design: .monospaced,
        alignment: .center,
        cache: cache
    )
    let result = boldMono.layout(in: .atMost(width: 240))
    let artifact = result.payload as? TextLayoutArtifact
    #expect(artifact != nil)
    #expect(artifact?.alignment == .center)
    #expect(artifact?.lineWidths.count == artifact?.lineCount)
    #expect(result.frame.width > 0 && result.frame.height > 0)

    // 超长含 Emoji 文本在 maxLines = 1 下应安全窗口截断且不劈开代理对
    let hugeText = String(repeating: "Swift6🚀高性能布局引擎", count: 1_000)
    let truncated = TextLayout(hugeText, fontSize: 14, maxLines: 1, cache: nil).layout(in: .atMost(width: 140))
    let truncatedArtifact = truncated.payload as? TextLayoutArtifact
    #expect(truncatedArtifact?.lineCount == 1)
    #expect(truncatedArtifact?.isTruncated == true)
    #expect(truncated.frame.width <= 140)
}

@Test func textSupportsFluentModifiersLineHeightKernTruncationAndDecorations() {
    let baseText = Text("ViewCompose Typography Engine")
        .font(size: 16, weight: .semibold, design: .rounded)
        .foregroundColor(0x2563EB)
        .lineLimit(2)
        .lineSpacing(4)
        .minimumLineHeight(28)
        .letterSpacing(1.5)
        .multilineTextAlignment(.center)
        .truncationMode(.middle, token: "...")
        .underline()
        .strikethrough()
        .accessibilityLabel("排版引擎标题")

    #expect(baseText.spec.fontSize == 16)
    #expect(baseText.spec.weight == .semibold)
    #expect(baseText.spec.design == .rounded)
    #expect(baseText.color == 0x2563EB)
    #expect(baseText.spec.maxLines == 2)
    #expect(baseText.spec.lineSpacing == 4)
    #expect(baseText.spec.minimumLineHeight == 28)
    #expect(baseText.spec.letterSpacing == 1.5)
    #expect(baseText.spec.alignment == .center)
    #expect(baseText.spec.truncationMode == .middle)
    #expect(baseText.spec.truncationToken == "...")
    #expect(baseText.spec.underline == true)
    #expect(baseText.spec.strikethrough == true)
    #expect(baseText.accessibilityLabel == "排版引擎标题")

    // 字距增大应使同文本测量宽度变宽
    let normalW = TextLayout("ABCDEFGHIJ", fontSize: 15, letterSpacing: 0, cache: nil)
        .layout(in: .atMost(width: 400)).frame.width
    let wideW = TextLayout("ABCDEFGHIJ", fontSize: 15, letterSpacing: 3, cache: nil)
        .layout(in: .atMost(width: 400)).frame.width
    #expect(wideW > normalW + 15)

    // minimumLineHeight 应撑高多行行距
    let multiLine = "第一行文本\n第二行文本"
    let defaultH = TextLayout(multiLine, fontSize: 15, cache: nil)
        .layout(in: .atMost(width: 200)).frame.height
    let tallH = TextLayout(multiLine, fontSize: 15, minimumLineHeight: 34, cache: nil)
        .layout(in: .atMost(width: 200)).frame.height
    #expect(tallH > defaultH + 10)

    // middle / head / clip 截断均应限制在 maxLines 与 maxWidth 内
    let longPath = "/Users/developer/workspace/ViewCompose/Sources/ViewCompose/Layout/TextLayout.swift"
    for mode in [TextTruncationMode.tail, .middle, .head, .clip] {
        let r = TextLayout(longPath, fontSize: 14, maxLines: 1, truncationMode: mode, cache: nil)
            .layout(in: .atMost(width: 140))
        let art = r.payload as? TextLayoutArtifact
        #expect(art?.lineCount == 1)
        #expect(art?.isTruncated == true)
        #expect(r.frame.width <= 140)
    }

    // .padding(horizontal:vertical:) 与分边快捷修饰器
    let padded = Text("Hi")
        .padding(horizontal: 12, vertical: 6)
        .layout(in: .atMost(width: 200))
    let raw = Text("Hi").layout(in: .atMost(width: 200))
    #expect(padded.frame.width == raw.frame.width + 24)
    #expect(padded.frame.height == raw.frame.height + 12)
}

@Test func asyncLayoutSchedulerReturnsLatestResult() async {
    let scheduler = AsyncLayoutScheduler()
    let card = HStack(spacing: 8) {
        Box(44, 44, "avatar")
        TextLayout("Hello Swift 6 Async Layout", fontSize: 16).weight(1)
    }.padding(12)

    let result = await scheduler.layout(card, in: .atMost(width: 320))
    #expect(result != nil)
    #expect(result?.frame.width == 320)
    #expect((result?.frame.height ?? 0) >= 68)
}

@Test func subtreeMemoizationSkipsBodyAndLayoutWhenKeyConstraintsAndEnvironmentMatch() {
    final class Counter: @unchecked Sendable {
        var bodyEvaluations = 0
    }
    let counter = Counter()
    let cache = SubtreeMemoCache(capacity: 16)

    struct CountingCard: View, Sendable {
        let title: String
        let counter: Counter

        var body: some View {
            counter.bodyEvaluations += 1
            return VStack(spacing: 4) {
                Text(title, fontSize: 15, weight: .semibold)
                Divider()
            }
            .padding(10)
        }
    }

    // 1. 首次求值：miss = 1，bodyEvaluations = 1
    let r1 = CountingCard(title: "Alpha", counter: counter)
        .viewID("card-1")
        .memoized(by: "Alpha", cache: cache)
        .layout(in: .fixed(width: 240))
    #expect(counter.bodyEvaluations == 1)
    #expect(cache.missCount == 1)
    #expect(cache.hitCount == 0)

    // 2. 同 ViewID + 同 key + 同约束 + 同环境：完全跳过 body 与 layout
    let r2 = CountingCard(title: "Alpha", counter: counter)
        .viewID("card-1")
        .memoized(by: "Alpha", cache: cache)
        .layout(in: .fixed(width: 240))
    #expect(counter.bodyEvaluations == 1)
    #expect(cache.hitCount == 1)
    #expect(r2.frame == r1.frame)

    // 3. key 变化：触发重新计算
    _ = CountingCard(title: "Beta", counter: counter)
        .viewID("card-1")
        .memoized(by: "Beta", cache: cache)
        .layout(in: .fixed(width: 240))
    #expect(counter.bodyEvaluations == 2)
    #expect(cache.missCount == 2)

    // 4. 约束变化：不误命中旧宽度的缓存
    _ = CountingCard(title: "Alpha", counter: counter)
        .viewID("card-1")
        .memoized(by: "Alpha", cache: cache)
        .layout(in: .fixed(width: 320))
    #expect(counter.bodyEvaluations == 3)

    // 5. LayoutEnvironment.displayScale 变化：不误命中旧 scale 下的 Divider 缓存
    let rScale2 = CountingCard(title: "Alpha", counter: counter)
        .viewID("card-1")
        .memoized(by: "Alpha", cache: cache)
        .layout(in: .fixed(width: 240), environment: LayoutEnvironment(displayScale: 2))
    #expect(counter.bodyEvaluations == 4)
    #expect(rScale2.frame.height != r1.frame.height)

    // 6. 不同 ViewID 下即使 key 相同也不会复用错误 ViewID 的 MountSpec
    let rOtherID = CountingCard(title: "Alpha", counter: counter)
        .viewID("card-2")
        .memoized(by: "Alpha", cache: cache)
        .layout(in: .fixed(width: 240))
    #expect(counter.bodyEvaluations == 5)
    #expect(rOtherID.frame == r1.frame)
}

@Test func hashableViewAutoMemoizedAndLayoutMemoizedWorkCleanly() {
    struct HashableBadge: View, Hashable, Sendable {
        let title: String
        var body: some View {
            Text(title, fontSize: 13, weight: .bold)
                .padding(horizontal: 8, vertical: 4)
        }
    }

    let cache = SubtreeMemoCache(capacity: 8)
    let a = HashableBadge(title: "VIP").memoized(cache: cache).layout(in: .atMost(width: 200))
    let b = HashableBadge(title: "VIP").memoized(cache: cache).layout(in: .atMost(width: 200))
    #expect(a.frame == b.frame)
    #expect(cache.missCount == 1)
    #expect(cache.hitCount == 1)

    let layoutCache = SubtreeMemoCache(capacity: 8)
    let l1 = FixedSize(width: 80, height: 24).memoized(by: "box", cache: layoutCache).layout(in: .atMost(width: 200))
    let l2 = FixedSize(width: 80, height: 24).memoized(by: "box", cache: layoutCache).layout(in: .atMost(width: 200))
    #expect(l1.frame == l2.frame)
    #expect(layoutCache.hitCount == 1)
}
