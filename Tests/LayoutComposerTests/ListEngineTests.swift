import CoreGraphics
import Testing
import LayoutComposer

// MARK: - 1. HeightIndex B-Tree 单元测试

@Test func heightIndexMatchesNaiveReferenceAcrossMutations() {
    var index = HeightIndex(spacing: 8)
    var reference: [CGFloat] = []

    // 插入 200 条（跨多个 B-Tree 叶子与分支分裂）
    for i in 0..<200 {
        let h = CGFloat(20 + (i * 17) % 80)
        let pos = i == 0 ? 0 : (i * 7) % (reference.count + 1)
        index.insert(h, at: pos)
        reference.insert(h, at: pos)
    }

    #expect(index.count == reference.count)

    // 随机更新 60 条高度
    for i in 0..<60 {
        let pos = (i * 13) % reference.count
        let newH = CGFloat(30 + (i * 19) % 100)
        index.update(at: pos, height: newH)
        reference[pos] = newH
    }

    // 随机删除 80 条（触发借用与合并）
    for i in 0..<80 {
        let pos = (i * 11) % reference.count
        let removed = index.remove(at: pos)
        let expected = reference.remove(at: pos)
        #expect(removed == expected)
    }

    #expect(index.count == reference.count)

    var expectedOffset: CGFloat = 0
    for i in reference.indices {
        #expect(index.height(at: i) == reference[i])
        #expect(abs(index.offset(at: i) - expectedOffset) < 1e-6)
        expectedOffset += reference[i] + 8
    }
    let expectedTotal = reference.reduce(0, +) + 8 * CGFloat(reference.count - 1)
    #expect(abs(index.totalHeight - expectedTotal) < 1e-6)
}

@Test func heightIndexHandlesTenThousandItemsAndVisibleRange() {
    let count = 10_000
    let heights = (0..<count).map { CGFloat(40 + ($0 % 5) * 10) }
    let index = HeightIndex(heights: heights, spacing: 4)

    #expect(index.count == count)
    let targetOffset = index.offset(at: 5_000)
    #expect(index.index(atOffset: targetOffset + 1) == 5_000)

    let range = index.visibleRange(in: targetOffset...(targetOffset + 300))
    #expect(range.lowerBound == 5_000)
    #expect(range.count > 0 && range.count < 15)
}

@Test func scrollAnchorCompensatesForAboveViewportHeightChangeAndInsertion() {
    var ids = (0..<20).map { "item-\($0)" }
    var index = HeightIndex(heights: Array(repeating: 50, count: 20), spacing: 10)

    // 当前滚到 y = 320（item-5 起点 300，锚点相对视口顶部 -20）
    let anchor = ScrollAnchorResolver.captureAnchor(contentOffsetY: 320, index: index) { ids[$0] }
    #expect(anchor?.itemID == "item-5")
    #expect(anchor?.offsetFromViewportTop == -20)

    // 在锚点上方：item-2 高度从 50 涨到 120（+70），再在顶部插入一条高度 80（+80 + spacing 10 = +90）
    index.update(at: 2, height: 120)
    index.insert(80, at: 0)
    ids.insert("new-top", at: 0)

    let compensated = ScrollAnchorResolver.compensatedOffsetY(for: anchor!, newIndex: index) { id in
        ids.firstIndex(of: id)
    }
    // 原本 320 + 70 + 90 = 480，视觉位置零跳动
    #expect(compensated == 480)
}

@Test func lazyListMeasuresOnlyVisibleWindow() async {
    let heights = Array(repeating: CGFloat(100), count: 10_000)
    let index = HeightIndex(heights: heights, spacing: 0)

    let list = LazyList(heightIndex: index, viewport: 500...850, overscan: 50) { i in
        FixedSize(width: 320, height: 100)
    }

    let result = await Task.detached {
        list.layout(in: .atMost(width: 320))
    }.value

    #expect(result.frame.height == 1_000_000)
    // 可视扩展区间 [450, 900] 覆盖索引 4, 5, 6, 7, 8, 9（共 5~6 个），绝不实例化全量 10,000 项
    #expect(result.children.count <= 6)
    #expect(result.children.first?.frame.minY == 400)
}
