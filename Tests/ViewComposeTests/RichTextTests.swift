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

#endif
