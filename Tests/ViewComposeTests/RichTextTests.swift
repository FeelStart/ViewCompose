import CoreGraphics
import Testing
import ViewCompose

#if canImport(CoreText)

@Test func richTextLayoutMeasuresMultiSpanWrapsTruncatesAndCaches() {
    let cache = RichTextLayoutCache(capacity: 8)
    let layout = RichTextLayout(defaultFontSize: 15, lineSpacing: 4, maxLines: 2, cache: cache) {
        TextSpan("阅读并同意 ", color: .secondaryLabel)
        TextSpan.link("《ViewCompose 用户服务协议》", target: "terms", underline: true)
        TextSpan(" 与 ", color: .secondaryLabel)
        TextSpan.link("《隐私保护政策》", target: "privacy", weight: .semibold, underline: true)
        TextSpan("，这是一段用于触发两行截断的长说明文字，用于验证省略号截断与多行链接命中区计算。")
    }

    let result = layout.layout(in: .atMost(width: 180))
    let artifact = result.payload as? RichTextLayoutArtifact

    #expect(artifact != nil)
    #expect(artifact?.lineCount == 2)
    #expect(artifact?.isTruncated == true)
    #expect(artifact?.firstBaseline != nil)
    #expect(!(artifact?.linkTargets.isEmpty ?? true))
    #expect(cache.count == 1)

    // 再次同参数测量命中 LRU 缓存
    let cachedResult = layout.layout(in: .atMost(width: 180))
    #expect(cachedResult.frame == result.frame)
    #expect(cache.count == 1)
}

@Test func richTextSupportsFirstBaselineAlignmentInHStack() {
    let row = HStack(spacing: 6, alignment: .firstBaseline) {
        RichText(defaultFontSize: 24) {
            TextSpan("¥", fontSize: 14, weight: .medium)
            TextSpan("199", fontSize: 28, weight: .bold)
        }
        Text("起", fontSize: 13)
    }.layout(in: .atMost(width: 200))

    #expect(row.children.count == 2)
    let b0 = resolveAlignmentLine(.firstBaseline, in: row.children[0]) ?? 0
    let b1 = resolveAlignmentLine(.firstBaseline, in: row.children[1]) ?? 0
    #expect(b0 > 0 && b1 > 0)
    #expect(abs((row.children[0].frame.minY + b0) - (row.children[1].frame.minY + b1)) < 0.01)
}

@Test @MainActor func richTextWrappedLinkHitsAndCoexistsWithOuterCardOnTap() {
    final class EventLog: @unchecked Sendable {
        var events: [String] = []
    }
    let log = EventLog()

    let card = RichText(
        defaultFontSize: 15,
        lineSpacing: 4,
        onLinkTap: { link in log.events.append("link:\(link)") }
    ) {
        TextSpan("点击这里查看 ")
        TextSpan.link("超长可换行链接-ViewComposeRichTextLinkTarget", target: "docs", underline: true)
        TextSpan(" 了解更多详情。")
    }
    .padding(12)
    .background(.systemBackground, cornerRadius: 12)
    .onTap { log.events.append("card") }

    let result = card.layout(in: .atMost(width: 180))
    let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: result.frame.size))
    mountView.render(result)

    // 1 个纯 CALayer 背景 + 1 个 _RichTextDisplayView，零额外链接控件
    #expect(mountView.mountedCount == 2)
    #expect(mountView.mountedViewCount == 1)
    // 外层卡片 1 个 tapRegion + 跨行链接 >= 2 个 tapRegion
    #expect(mountView.tapRegionCount >= 3)

    // 提取富文本产物与链接矩形（位于 padding(12) 内）
    var richArtifact: RichTextLayoutArtifact?
    var richFrame: CGRect = .zero
    result.visitFrames(scale: 1) { rect, payload in
        if let spec = payload as? MountSpec, let art = spec.artifact as? RichTextLayoutArtifact {
            richArtifact = art
            richFrame = rect
        }
    }
    let targets = richArtifact?.resolvedLinkRects(inWidth: richFrame.width) ?? []
    #expect(targets.count >= 2)

    // 点击首段链接中心 -> 仅触发 link:docs，不被外层卡片吞掉
    let firstLinkCenter = CGPoint(
        x: richFrame.minX + targets[0].rect.midX,
        y: richFrame.minY + targets[0].rect.midY
    )
    #expect(mountView.dispatchTap(at: firstLinkCenter) == true)

    // 点击第二行链接中心 -> 同样触发 link:docs
    let secondLinkCenter = CGPoint(
        x: richFrame.minX + targets[1].rect.midX,
        y: richFrame.minY + targets[1].rect.midY
    )
    #expect(mountView.dispatchTap(at: secondLinkCenter) == true)

    // 点击左上角纯文本/边距区域 -> 穿透给外层卡片 .onTap
    #expect(mountView.dispatchTap(at: CGPoint(x: 4, y: 4)) == true)

    #expect(log.events == ["link:docs", "link:docs", "card"])
}

@Test @MainActor func richTextUpdatesLinkClosureWithoutRebuildingUnchangedView() {
    final class EventLog: @unchecked Sendable {
        var events: [String] = []
    }
    let log = EventLog()

    func makeView(tag: String) -> some View {
        RichText(defaultFontSize: 15, onLinkTap: { link in log.events.append("\(tag):\(link)") }) {
            TextSpan.link("点击链接", target: "go")
        }
    }

    let r1 = makeView(tag: "v1").layout(in: .atMost(width: 200))
    let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: r1.frame.size))
    mountView.render(r1)
    #expect(mountView.dispatchTap(at: CGPoint(x: 20, y: 10)) == true)

    // 同文本仅换闭包：视图被复用，且新闭包立即生效
    let r2 = makeView(tag: "v2").layout(in: .atMost(width: 200))
    mountView.render(r2)
    #expect(mountView.dispatchTap(at: CGPoint(x: 20, y: 10)) == true)
    #expect(log.events == ["v1:go", "v2:go"])
}

@Test @MainActor func richTextWrappedLinkAggregatesHighlightRectsPerSpanAndSupportsCustomColor() {
    let customHighlight = ComposeColor.hex(0x059669, alpha: 0.25)
    let view = RichText(
        defaultFontSize: 15,
        lineSpacing: 4,
        onLinkTap: { _ in }
    ) {
        TextSpan("前缀 ")
        TextSpan.link(
            "这是一段一定会跨越多行的超长链接文字用于验证整段联动高亮",
            target: "multi",
            color: 0x059669,
            highlightColor: customHighlight
        )
        TextSpan(" 中间 ")
        TextSpan.link("第二段短链接", target: "multi", color: 0x2563EB)
    }

    let result = view.layout(in: .atMost(width: 170))
    let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: result.frame.size))
    mountView.render(result)

    var artifact: RichTextLayoutArtifact?
    result.visitFrames(scale: 1) { _, payload in
        if let spec = payload as? MountSpec, let art = spec.artifact as? RichTextLayoutArtifact {
            artifact = art
        }
    }
    let resolved = artifact?.resolvedLinkRects(inWidth: result.frame.width) ?? []
    let firstSpanTargets = resolved.filter { $0.target.spanIndex == 1 }
    let secondSpanTargets = resolved.filter { $0.target.spanIndex == 3 }

    // 第 1 个跨行链接拆成了多行，且保留自定义 highlightColor
    #expect(firstSpanTargets.count >= 2)
    #expect(firstSpanTargets.allSatisfy { $0.target.highlightColor == customHighlight })
    #expect(secondSpanTargets.count >= 1)

    // 按下第一段跨行链接的首行时，同组全部行矩形一起高亮，且不串到同 target 的第二段链接
    let hitPoint = CGPoint(x: firstSpanTargets[0].rect.midX, y: firstSpanTargets[0].rect.midY)
    let highlightRects = mountView.highlightRects(at: hitPoint)
    #expect(highlightRects.count == firstSpanTargets.count)

    // 按下第二段链接时，仅高亮第二段自己的矩形
    let secondHitPoint = CGPoint(x: secondSpanTargets[0].rect.midX, y: secondSpanTargets[0].rect.midY)
    let secondHighlightRects = mountView.highlightRects(at: secondHitPoint)
    #expect(secondHighlightRects.count == secondSpanTargets.count)
}

@Test @MainActor func richTextSupportsInlineBadgeImageAttachmentsAndHighlightedTextColor() {
    final class EventLog: @unchecked Sendable {
        var events: [String] = []
    }
    let log = EventLog()

    // 构造一张 16x16 内存 CGImage 作为内联图标附件
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: 16,
        height: 16,
        bitsPerComponent: 8,
        bytesPerRow: 16 * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setFillColor(CGColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
    let cgImg = ctx.makeImage()!

    let rich = RichText(
        defaultFontSize: 15,
        lineSpacing: 4,
        onLinkTap: { target in log.events.append(target) }
    ) {
        TextSpan.badge("置顶", backgroundColor: 0xEF4444, link: "badge:pin")
        TextSpan(" ")
        TextSpan.image(cgImage: cgImg, scale: 1, size: CGSize(width: 16, height: 16), cornerRadius: 4)
        TextSpan(" 支持内联图文混排与 ")
        TextSpan.link(
            "蓝底白字按压链接",
            target: "link:invert",
            color: 0x2563EB,
            highlightColor: 0x2563EB,
            highlightedTextColor: 0xFFFFFF
        )
    }

    let result = rich.layout(in: .atMost(width: 240))
    let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: result.frame.size))
    mountView.render(result)

    var artifact: RichTextLayoutArtifact?
    result.visitFrames(scale: 1) { _, payload in
        if let spec = payload as? MountSpec, let art = spec.artifact as? RichTextLayoutArtifact {
            artifact = art
        }
    }

    #expect(artifact != nil)
    #expect(result.frame.width > 0 && result.frame.height > 0)
    // 内联徽章 + 按压变色链接都在 linkTargets 中
    let resolved = artifact?.resolvedLinkRects(inWidth: result.frame.width) ?? []
    let badgeTarget = resolved.first { $0.target.link == "badge:pin" }
    let invertTarget = resolved.first { $0.target.link == "link:invert" }
    #expect(badgeTarget != nil)
    #expect(invertTarget != nil)
    #expect(invertTarget?.target.highlightedTextColor == 0xFFFFFF)
    if let idx = invertTarget?.target.spanIndex {
        #expect(artifact?.hasHighlightedTextColor(forSpanIndex: idx) == true)
    }
    if let badgeIdx = badgeTarget?.target.spanIndex {
        #expect(artifact?.hasHighlightedTextColor(forSpanIndex: badgeIdx) == false)
    }

    // 实际走一遍 CGContext 绘制验证徽章、图片附件与高亮字色分支无崩溃
    let drawCtx = CGContext(
        data: nil,
        width: Int(max(1, ceil(result.frame.width))),
        height: Int(max(1, ceil(result.frame.height))),
        bitsPerComponent: 8,
        bytesPerRow: Int(max(1, ceil(result.frame.width))) * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    artifact?.draw(
        in: CGRect(origin: .zero, size: result.frame.size),
        context: drawCtx,
        flipped: true,
        highlightedSpanIndex: invertTarget?.target.spanIndex
    ) { _ in
        CGColor(red: 0.15, green: 0.39, blue: 0.92, alpha: 1)
    }

    // 点击内联徽章与链接均应准确命中
    if let badgeRect = badgeTarget?.rect {
        #expect(mountView.dispatchTap(at: CGPoint(x: badgeRect.midX, y: badgeRect.midY)) == true)
    }
    if let invertRect = invertTarget?.rect {
        #expect(mountView.dispatchTap(at: CGPoint(x: invertRect.midX, y: invertRect.midY)) == true)
    }
    #expect(log.events == ["badge:pin", "link:invert"])
}

@Test @MainActor func buttonPrimitiveDispatchesWhenEnabledAndIgnoresWhenDisabled() {
    final class Counter: @unchecked Sendable {
        var count = 0
    }
    let counter = Counter()

    let enabledBtn = Button("提交订单", style: .filled(0x2563EB)) {
        counter.count += 1
    }
    let r1 = enabledBtn.layout(in: .atMost(width: 240))
    let m1 = LayoutMountView(frame: CGRect(origin: .zero, size: r1.frame.size))
    m1.render(r1)
    // 1 个纯 CALayer 背景 + 1 个 Text 视图，零 UIButton
    #expect(m1.mountedCount == 2)
    #expect(m1.mountedViewCount == 1)
    #expect(m1.tapRegionCount == 1)
    #expect(m1.dispatchTap(at: CGPoint(x: r1.frame.midX, y: r1.frame.midY)) == true)
    #expect(counter.count == 1)

    let disabledBtn = Button("已禁用", style: .tinted(0x2563EB), isEnabled: false) {
        counter.count += 1
    }
    let r2 = disabledBtn.layout(in: .atMost(width: 240))
    let m2 = LayoutMountView(frame: CGRect(origin: .zero, size: r2.frame.size))
    m2.render(r2)
    #expect(m2.tapRegionCount == 0)
    #expect(m2.dispatchTap(at: CGPoint(x: r2.frame.midX, y: r2.frame.midY)) == false)
    #expect(counter.count == 1)
}

@Test @MainActor func richTextExpandTokenAndLongPressCoexistCleanly() {
    final class EventLog: @unchecked Sendable {
        var events: [String] = []
    }
    let log = EventLog()

    let card = RichText(
        defaultFontSize: 14,
        lineSpacing: 3,
        maxLines: 2,
        onLinkTap: { target in log.events.append("tap:\(target)") }
    ) {
        TextSpan("这是一段非常长的动态正文，用来触发两行截断并在末行自动拼接可点击的展开尾标，同时测试链接长按与外层卡片长按的独立命中与零额外视图开销。")
    }
    .expandToken("展开", target: "feed:expand")
    .onLinkLongPress { target in log.events.append("lpLink:\(target)") }
    .padding(10)
    .background(.systemBackground, cornerRadius: 10)
    .onTap { log.events.append("tap:card") }
    .onLongPress { log.events.append("lp:card") }

    let result = card.layout(in: .atMost(width: 180))
    let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: result.frame.size))
    mountView.render(result)

    var artifact: RichTextLayoutArtifact?
    var richFrame: CGRect = .zero
    result.visitFrames(scale: 1) { rect, payload in
        if let spec = payload as? MountSpec, let art = spec.artifact as? RichTextLayoutArtifact {
            artifact = art
            richFrame = rect
        }
    }

    #expect(artifact?.isTruncated == true)
    #expect(artifact?.lineCount == 2)
    let expandTarget = artifact?.resolvedLinkRects(inWidth: richFrame.width).first { $0.target.link == "feed:expand" }
    #expect(expandTarget != nil)

    if let rect = expandTarget?.rect {
        let p = CGPoint(x: richFrame.minX + rect.midX, y: richFrame.minY + rect.midY)
        #expect(mountView.dispatchTap(at: p) == true)
        #expect(mountView.dispatchLongPress(at: p) == true)
    }

    // 卡片左上角非链接区域点击与长按分别命中外层卡片
    let corner = CGPoint(x: 4, y: 4)
    #expect(mountView.dispatchTap(at: corner) == true)
    #expect(mountView.dispatchLongPress(at: corner) == true)

    // .onTap().onLongPress() 合并为同一个 tapRegion（外层卡片 1 个 + 展开尾标 1 个 = 2）
    #expect(mountView.tapRegionCount == 2)
    #expect(log.events == ["tap:feed:expand", "lpLink:feed:expand", "tap:card", "lp:card"])

    // 验证 animated render 路径可安全执行
    let expanded = RichText(defaultFontSize: 14, lineSpacing: 3, maxLines: 0) {
        TextSpan("展开后的完整正文内容")
    }
    .padding(10)
    .background(.systemBackground, cornerRadius: 10)
    mountView.render(expanded.layout(in: .atMost(width: 180)), animated: true, animationDuration: 0.2)
    #expect(mountView.mountedCount == 2)
}

#endif
