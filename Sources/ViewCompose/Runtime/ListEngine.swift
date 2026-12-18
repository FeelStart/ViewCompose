import CoreGraphics
import LayoutCore

// MARK: - Order-Statistic B-Tree 高度索引（O(log N) 插入 / 删除 / 回填 / 偏移反查）

public struct HeightIndex: Sendable {
    private static let maxLeafSize = 32
    private static let minLeafSize = 16
    private static let maxBranchSize = 32
    private static let minBranchSize = 16

    private enum Node: Sendable {
        case leaf(heights: [CGFloat], itemHeightSum: CGFloat)
        case branch(children: [Node], count: Int, itemHeightSum: CGFloat)

        var count: Int {
            switch self {
            case .leaf(let heights, _): heights.count
            case .branch(_, let count, _): count
            }
        }

        var itemHeightSum: CGFloat {
            switch self {
            case .leaf(_, let sum): sum
            case .branch(_, _, let sum): sum
            }
        }

        var entryCount: Int {
            switch self {
            case .leaf(let heights, _): heights.count
            case .branch(let children, _, _): children.count
            }
        }

        static func makeLeaf(_ heights: [CGFloat]) -> Node {
            let sum = heights.reduce(0, +)
            return .leaf(heights: heights, itemHeightSum: sum)
        }

        static func makeBranch(_ children: [Node]) -> Node {
            var totalCount = 0
            var totalSum: CGFloat = 0
            for child in children {
                totalCount += child.count
                totalSum += child.itemHeightSum
            }
            return .branch(children: children, count: totalCount, itemHeightSum: totalSum)
        }
    }

    private var root: Node
    public let spacing: CGFloat

    public init(heights: [CGFloat] = [], spacing: CGFloat = 0) {
        self.spacing = max(0, spacing)
        if heights.isEmpty {
            self.root = .leaf(heights: [], itemHeightSum: 0)
        } else {
            self.root = Self.buildBalanced(from: heights)
        }
    }

    public var count: Int { root.count }
    public var isEmpty: Bool { root.count == 0 }

    public var totalHeight: CGFloat {
        guard count > 0 else { return 0 }
        return root.itemHeightSum + spacing * CGFloat(count - 1)
    }

    /// O(log N) 获取指定索引的高度
    public func height(at index: Int) -> CGFloat {
        precondition(index >= 0 && index < count, "Index out of bounds")
        return Self.height(in: root, at: index)
    }

    /// O(log N) 获取指定索引顶部相对列表起点的偏移量
    public func offset(at index: Int) -> CGFloat {
        precondition(index >= 0 && index <= count, "Index out of bounds")
        if index == 0 { return 0 }
        if index == count { return totalHeight }
        let itemSum = Self.prefixHeightSum(in: root, before: index)
        return itemSum + spacing * CGFloat(index)
    }

    /// O(log N) 根据纵向偏移量反查命中的条目索引（返回第一个底部 >= y 的条目，超界返回末尾索引）
    public func index(atOffset y: CGFloat) -> Int? {
        guard count > 0 else { return nil }
        if y <= 0 { return 0 }
        if y >= totalHeight { return count - 1 }
        return min(count - 1, Self.firstIndexWhereBottomReaches(y, in: root, spacing: spacing, prefixCount: 0, prefixHeight: 0))
    }

    /// O(log N) 计算与可视区间 [lowerBound, upperBound] 相交的条目范围
    public func visibleRange(in viewport: ClosedRange<CGFloat>) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let lower = viewport.lowerBound
        let upper = viewport.upperBound
        guard upper >= 0, lower <= totalHeight else { return 0..<0 }

        let start = lower <= 0
            ? 0
            : Self.firstIndexWhereBottomReaches(lower, in: root, spacing: spacing, prefixCount: 0, prefixHeight: 0)
        guard start < count else { return 0..<0 }

        let end = upper >= totalHeight
            ? count
            : Self.firstIndexWhereTopExceeds(upper, in: root, spacing: spacing, prefixCount: 0, prefixHeight: 0)
        return start < end ? start..<end : 0..<0
    }

    /// O(log N) 更新单条高度（用于精确测量回填）
    public mutating func update(at index: Int, height: CGFloat) {
        precondition(index >= 0 && index < count, "Index out of bounds")
        let clamped = max(0, height)
        Self.update(in: &root, at: index, height: clamped)
    }

    /// O(log N) 在任意位置插入条目
    public mutating func insert(_ height: CGFloat, at index: Int) {
        precondition(index >= 0 && index <= count, "Index out of bounds")
        let clamped = max(0, height)
        if let split = Self.insert(clamped, at: index, in: &root) {
            root = .makeBranch([root, split])
        }
    }

    /// O(log N) 删除任意位置条目并返回其原高度
    @discardableResult
    public mutating func remove(at index: Int) -> CGFloat {
        precondition(index >= 0 && index < count, "Index out of bounds")
        let removed = Self.remove(at: index, in: &root)
        if case .branch(let children, _, _) = root, children.count == 1 {
            root = children[0]
        }
        return removed
    }

    // MARK: - 内部 B-Tree 算法

    private static func buildBalanced(from heights: [CGFloat]) -> Node {
        var level: [Node] = []
        level.reserveCapacity((heights.count + maxLeafSize - 1) / maxLeafSize)
        var i = 0
        while i < heights.count {
            let end = min(i + maxLeafSize, heights.count)
            let slice = heights[i..<end].map { max(0, $0) }
            level.append(.makeLeaf(slice))
            i = end
        }
        while level.count > 1 {
            var next: [Node] = []
            next.reserveCapacity((level.count + maxBranchSize - 1) / maxBranchSize)
            var j = 0
            while j < level.count {
                let end = min(j + maxBranchSize, level.count)
                next.append(.makeBranch(Array(level[j..<end])))
                j = end
            }
            level = next
        }
        return level[0]
    }

    private static func height(in node: Node, at index: Int) -> CGFloat {
        switch node {
        case .leaf(let heights, _):
            return heights[index]
        case .branch(let children, _, _):
            var remaining = index
            for child in children {
                let c = child.count
                if remaining < c {
                    return height(in: child, at: remaining)
                }
                remaining -= c
            }
            fatalError("Unreachable")
        }
    }

    private static func prefixHeightSum(in node: Node, before index: Int) -> CGFloat {
        if index == 0 { return 0 }
        switch node {
        case .leaf(let heights, _):
            var sum: CGFloat = 0
            for i in 0..<index { sum += heights[i] }
            return sum
        case .branch(let children, _, _):
            var remaining = index
            var sum: CGFloat = 0
            for child in children {
                let c = child.count
                if remaining <= c {
                    if remaining == c {
                        return sum + child.itemHeightSum
                    }
                    return sum + prefixHeightSum(in: child, before: remaining)
                }
                sum += child.itemHeightSum
                remaining -= c
            }
            return sum
        }
    }

    /// 第一个满足 (offset(i) + height(i)) > y 的索引
    private static func firstIndexWhereBottomReaches(
        _ y: CGFloat,
        in node: Node,
        spacing: CGFloat,
        prefixCount: Int,
        prefixHeight: CGFloat
    ) -> Int {
        switch node {
        case .leaf(let heights, _):
            var acc = prefixHeight
            for (offset, h) in heights.enumerated() {
                let idx = prefixCount + offset
                let bottom = acc + spacing * CGFloat(idx) + h
                if bottom > y {
                    return idx
                }
                acc += h
            }
            return prefixCount + heights.count
        case .branch(let children, _, _):
            var pCount = prefixCount
            var pHeight = prefixHeight
            for child in children {
                let childCount = child.count
                if childCount > 0 {
                    // 子树最后一个条目的底部位置
                    let lastBottom = pHeight + child.itemHeightSum + spacing * CGFloat(pCount + childCount - 1)
                    if lastBottom > y {
                        return firstIndexWhereBottomReaches(y, in: child, spacing: spacing, prefixCount: pCount, prefixHeight: pHeight)
                    }
                }
                pCount += childCount
                pHeight += child.itemHeightSum
            }
            return pCount
        }
    }

    /// 第一个满足 offset(i) > y 的索引
    private static func firstIndexWhereTopExceeds(
        _ y: CGFloat,
        in node: Node,
        spacing: CGFloat,
        prefixCount: Int,
        prefixHeight: CGFloat
    ) -> Int {
        switch node {
        case .leaf(let heights, _):
            var acc = prefixHeight
            for (offset, h) in heights.enumerated() {
                let idx = prefixCount + offset
                let top = acc + spacing * CGFloat(idx)
                if top > y {
                    return idx
                }
                acc += h
            }
            return prefixCount + heights.count
        case .branch(let children, _, _):
            var pCount = prefixCount
            var pHeight = prefixHeight
            for child in children {
                let childCount = child.count
                if childCount > 0 {
                    // 若该子树之后紧邻的下一个起点已超过 y，说明目标落在此子树内或紧接其后
                    let nextTop = pHeight + child.itemHeightSum + spacing * CGFloat(pCount + childCount)
                    if nextTop > y {
                        return firstIndexWhereTopExceeds(y, in: child, spacing: spacing, prefixCount: pCount, prefixHeight: pHeight)
                    }
                }
                pCount += childCount
                pHeight += child.itemHeightSum
            }
            return pCount
        }
    }

    @discardableResult
    private static func update(in node: inout Node, at index: Int, height: CGFloat) -> CGFloat {
        switch node {
        case .leaf(var heights, let sum):
            let delta = height - heights[index]
            heights[index] = height
            node = .leaf(heights: heights, itemHeightSum: sum + delta)
            return delta
        case .branch(var children, let count, let sum):
            var remaining = index
            for i in children.indices {
                let c = children[i].count
                if remaining < c {
                    let delta = update(in: &children[i], at: remaining, height: height)
                    node = .branch(children: children, count: count, itemHeightSum: sum + delta)
                    return delta
                }
                remaining -= c
            }
            fatalError("Unreachable")
        }
    }

    private static func insert(_ height: CGFloat, at index: Int, in node: inout Node) -> Node? {
        switch node {
        case .leaf(var heights, let sum):
            heights.insert(height, at: index)
            if heights.count <= maxLeafSize {
                node = .leaf(heights: heights, itemHeightSum: sum + height)
                return nil
            }
            let mid = heights.count / 2
            let left = Array(heights[..<mid])
            let right = Array(heights[mid...])
            node = .makeLeaf(left)
            return .makeLeaf(right)

        case .branch(var children, _, _):
            var remaining = index
            var targetIdx = children.count - 1
            for i in children.indices {
                let c = children[i].count
                if remaining <= c {
                    targetIdx = i
                    break
                }
                remaining -= c
            }
            if let split = insert(height, at: remaining, in: &children[targetIdx]) {
                children.insert(split, at: targetIdx + 1)
            }
            if children.count <= maxBranchSize {
                node = .makeBranch(children)
                return nil
            }
            let mid = children.count / 2
            let left = Array(children[..<mid])
            let right = Array(children[mid...])
            node = .makeBranch(left)
            return .makeBranch(right)
        }
    }

    private static func remove(at index: Int, in node: inout Node) -> CGFloat {
        switch node {
        case .leaf(var heights, let sum):
            let removed = heights.remove(at: index)
            node = .leaf(heights: heights, itemHeightSum: sum - removed)
            return removed

        case .branch(var children, _, _):
            var remaining = index
            var targetIdx = 0
            for i in children.indices {
                let c = children[i].count
                if remaining < c {
                    targetIdx = i
                    break
                }
                remaining -= c
            }
            let removed = remove(at: remaining, in: &children[targetIdx])
            rebalanceChild(at: targetIdx, in: &children)
            node = .makeBranch(children)
            return removed
        }
    }

    private static func rebalanceChild(at index: Int, in children: inout [Node]) {
        guard children.count > 1 else { return }
        switch children[index] {
        case .leaf(var curHeights, _):
            guard curHeights.count < minLeafSize else { return }
            if index > 0, case .leaf(var leftHeights, _) = children[index - 1] {
                if leftHeights.count > minLeafSize {
                    let moved = leftHeights.removeLast()
                    curHeights.insert(moved, at: 0)
                    children[index - 1] = .makeLeaf(leftHeights)
                    children[index] = .makeLeaf(curHeights)
                    return
                } else {
                    leftHeights.append(contentsOf: curHeights)
                    children[index - 1] = .makeLeaf(leftHeights)
                    children.remove(at: index)
                    return
                }
            }
            if index + 1 < children.count, case .leaf(var rightHeights, _) = children[index + 1] {
                if rightHeights.count > minLeafSize {
                    let moved = rightHeights.removeFirst()
                    curHeights.append(moved)
                    children[index] = .makeLeaf(curHeights)
                    children[index + 1] = .makeLeaf(rightHeights)
                    return
                } else {
                    curHeights.append(contentsOf: rightHeights)
                    children[index] = .makeLeaf(curHeights)
                    children.remove(at: index + 1)
                    return
                }
            }

        case .branch(var curChildren, _, _):
            guard curChildren.count < minBranchSize else { return }
            if index > 0, case .branch(var leftChildren, _, _) = children[index - 1] {
                if leftChildren.count > minBranchSize {
                    let moved = leftChildren.removeLast()
                    curChildren.insert(moved, at: 0)
                    children[index - 1] = .makeBranch(leftChildren)
                    children[index] = .makeBranch(curChildren)
                    return
                } else {
                    leftChildren.append(contentsOf: curChildren)
                    children[index - 1] = .makeBranch(leftChildren)
                    children.remove(at: index)
                    return
                }
            }
            if index + 1 < children.count, case .branch(var rightChildren, _, _) = children[index + 1] {
                if rightChildren.count > minBranchSize {
                    let moved = rightChildren.removeFirst()
                    curChildren.append(moved)
                    children[index] = .makeBranch(curChildren)
                    children[index + 1] = .makeBranch(rightChildren)
                    return
                } else {
                    curChildren.append(contentsOf: rightChildren)
                    children[index] = .makeBranch(curChildren)
                    children.remove(at: index + 1)
                    return
                }
            }
        }
    }
}

// MARK: - 滚动锚点与防抖动控制器

public struct ScrollAnchor<ID: Hashable & Sendable>: Hashable, Sendable {
    public var itemID: ID
    /// 锚点条目顶部相对于当前视口顶部的距离（itemOffset - contentOffsetY）
    public var offsetFromViewportTop: CGFloat

    public init(itemID: ID, offsetFromViewportTop: CGFloat) {
        self.itemID = itemID
        self.offsetFromViewportTop = offsetFromViewportTop
    }
}

public enum ScrollAnchorResolver {
    /// 捕获当前视口首个可见条目作为逻辑锚点
    public static func captureAnchor<ID: Hashable & Sendable>(
        contentOffsetY: CGFloat,
        index: HeightIndex,
        idForIndex: (Int) -> ID
    ) -> ScrollAnchor<ID>? {
        guard let anchorIdx = index.index(atOffset: max(0, contentOffsetY)) else { return nil }
        let itemTop = index.offset(at: anchorIdx)
        return ScrollAnchor(
            itemID: idForIndex(anchorIdx),
            offsetFromViewportTop: itemTop - contentOffsetY
        )
    }

    /// 在高度回填或顶部增删后，计算消除视觉跳动所需的新 contentOffsetY
    public static func compensatedOffsetY<ID: Hashable & Sendable>(
        for anchor: ScrollAnchor<ID>,
        newIndex: HeightIndex,
        indexForID: (ID) -> Int?,
        clampToZero: Bool = true
    ) -> CGFloat? {
        guard let idx = indexForID(anchor.itemID), idx >= 0, idx < newIndex.count else {
            return nil
        }
        let newTop = newIndex.offset(at: idx)
        let target = newTop - anchor.offsetFromViewportTop
        return clampToZero ? max(0, target) : target
    }
}

// MARK: - LazyList（按需虚拟化布局容器，同时支持 Layout 与声明式 View，零 Core 侵入）

public struct LazyList<Item> {
    public var heightIndex: HeightIndex
    public var viewport: ClosedRange<CGFloat>
    public var overscan: CGFloat
    public var makeItem: @Sendable (Int) -> Item

    public init(
        heightIndex: HeightIndex,
        viewport: ClosedRange<CGFloat>,
        overscan: CGFloat = 0,
        makeItem: @escaping @Sendable (Int) -> Item
    ) {
        self.heightIndex = heightIndex
        self.viewport = viewport
        self.overscan = max(0, overscan)
        self.makeItem = makeItem
    }
}

extension LazyList: Layout where Item: Layout {
    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let totalHeight = heightIndex.totalHeight
        let containerWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : constraints.minWidth
        let finalSize = constraints.constrain(CGSize(width: containerWidth, height: totalHeight))

        let expanded = (viewport.lowerBound - overscan)...(viewport.upperBound + overscan)
        let range = heightIndex.visibleRange(in: expanded)
        guard !range.isEmpty else {
            return LayoutResult(frame: CGRect(origin: .zero, size: finalSize))
        }

        var placed: [LayoutResult] = []
        placed.reserveCapacity(range.count)

        let itemConstraints = SizeConstraints(
            minWidth: finalSize.width,
            maxWidth: finalSize.width,
            minHeight: 0,
            maxHeight: .infinity
        )

        for idx in range {
            if Task.isCancelled { return LayoutResult() }
            var childResult = makeItem(idx).layout(in: itemConstraints)
            childResult.frame.origin = CGPoint(x: 0, y: heightIndex.offset(at: idx))
            placed.append(childResult)
        }

        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: placed)
    }
}

private struct _LazyListViewLayout<Item: View>: Layout {
    let id: ViewID
    let heightIndex: HeightIndex
    let viewport: ClosedRange<CGFloat>
    let overscan: CGFloat
    let makeItem: (Int) -> Item

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let totalHeight = heightIndex.totalHeight
        let containerWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : constraints.minWidth
        let finalSize = constraints.constrain(CGSize(width: containerWidth, height: totalHeight))

        let expanded = (viewport.lowerBound - overscan)...(viewport.upperBound + overscan)
        let range = heightIndex.visibleRange(in: expanded)
        guard !range.isEmpty else {
            return LayoutResult(frame: CGRect(origin: .zero, size: finalSize))
        }

        var placed: [LayoutResult] = []
        placed.reserveCapacity(range.count)

        let itemConstraints = SizeConstraints(
            minWidth: finalSize.width,
            maxWidth: finalSize.width,
            minHeight: 0,
            maxHeight: .infinity
        )

        for idx in range {
            if Task.isCancelled { return LayoutResult() }
            let view = makeItem(idx)
            let childID = _resolveExplicitViewID(view, base: id) ?? id.child(idx)
            var childResult = _lowerView(view, id: childID).layout(in: itemConstraints)
            childResult.frame.origin = CGPoint(x: 0, y: heightIndex.offset(at: idx))
            placed.append(childResult)
        }

        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: placed)
    }
}

extension LazyList: View, _ViewLowering where Item: View {
    func _makeLayout(id: ViewID) -> any Layout {
        _LazyListViewLayout(
            id: id,
            heightIndex: heightIndex,
            viewport: viewport,
            overscan: overscan,
            makeItem: makeItem
        )
    }
}

extension LazyList: Sendable where Item: Sendable {}
