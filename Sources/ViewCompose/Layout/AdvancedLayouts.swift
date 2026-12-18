import CoreGraphics
import LayoutCore

// MARK: - FlowLayout（流式换行布局，类 CSS flex-wrap）

private struct FlowRow {
    var items: [LayoutResult] = []
    var width: CGFloat = 0
    var height: CGFloat = 0
}

public struct FlowLayout<Content> {
    public var horizontalSpacing: CGFloat
    public var verticalSpacing: CGFloat
    public var rowAlignment: VerticalAlignment
    public var content: Content

    init(
        horizontalSpacing: CGFloat,
        verticalSpacing: CGFloat,
        rowAlignment: VerticalAlignment,
        rawContent: Content
    ) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
        self.rowAlignment = rowAlignment
        self.content = rawContent
    }
}

public extension FlowLayout where Content: Layout {
    init(
        horizontalSpacing: CGFloat = 0,
        verticalSpacing: CGFloat = 0,
        rowAlignment: VerticalAlignment = .top,
        @LayoutBuilder content: () -> Content
    ) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
        self.rowAlignment = rowAlignment
        self.content = content()
    }

    init<each Child: Layout>(
        horizontalSpacing: CGFloat = 0,
        verticalSpacing: CGFloat = 0,
        rowAlignment: VerticalAlignment = .top,
        _ children: repeat each Child
    ) where Content == TupleLayout<repeat each Child> {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
        self.rowAlignment = rowAlignment
        self.content = TupleLayout(repeat each children)
    }
}

extension FlowLayout: Layout where Content: Layout {

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let items = _collectLayoutChildren(content)
        guard !items.isEmpty else {
            return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(.zero)))
        }

        let childConstraints = SizeConstraints(
            minWidth: 0,
            maxWidth: constraints.maxWidth,
            minHeight: 0,
            maxHeight: constraints.maxHeight
        )

        let maxWidth = constraints.maxWidth
        let epsilon: CGFloat = 1e-6

        var rows: [FlowRow] = []
        var current = FlowRow()

        for child in items {
            if Task.isCancelled { return LayoutResult() }
            let r = child.layout(in: childConstraints)
            let needed = current.items.isEmpty ? r.frame.width : (current.width + horizontalSpacing + r.frame.width)

            if !current.items.isEmpty, maxWidth.isFinite, needed > maxWidth + epsilon {
                rows.append(current)
                current = FlowRow(items: [r], width: r.frame.width, height: r.frame.height)
            } else {
                current.width = needed
                current.height = max(current.height, r.frame.height)
                current.items.append(r)
            }
        }
        if !current.items.isEmpty {
            rows.append(current)
        }

        var placed: [LayoutResult] = []
        placed.reserveCapacity(items.count)
        var y: CGFloat = 0
        var contentWidth: CGFloat = 0

        for (rowIdx, row) in rows.enumerated() {
            if rowIdx > 0 { y += verticalSpacing }
            var x: CGFloat = 0
            if rowAlignment == .firstBaseline {
                let baselines = row.items.map { _resolveFirstBaseline(of: $0) ?? $0.frame.height }
                let maxBaseline = baselines.max() ?? 0
                var rowHeight = row.height
                for (colIdx, var item) in row.items.enumerated() {
                    if colIdx > 0 { x += horizontalSpacing }
                    let offsetY = maxBaseline - baselines[colIdx]
                    item.frame.origin = CGPoint(x: x, y: y + offsetY)
                    x += item.frame.width
                    rowHeight = max(rowHeight, offsetY + item.frame.height)
                    placed.append(item)
                }
                contentWidth = max(contentWidth, row.width)
                y += rowHeight
            } else {
                for (colIdx, var item) in row.items.enumerated() {
                    if colIdx > 0 { x += horizontalSpacing }
                    let offsetY = rowAlignment.offset(childHeight: item.frame.height, containerHeight: row.height)
                    item.frame.origin = CGPoint(x: x, y: y + offsetY)
                    x += item.frame.width
                    placed.append(item)
                }
                contentWidth = max(contentWidth, row.width)
                y += row.height
            }
        }

        let finalSize = constraints.constrain(CGSize(width: contentWidth, height: y))
        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: placed)
    }
}

extension FlowLayout: Sendable where Content: Sendable {}

// MARK: - WaterfallLayout（多列瀑布流布局）

public struct WaterfallLayout<Content> {
    public var columns: Int
    public var columnSpacing: CGFloat
    public var rowSpacing: CGFloat
    public var content: Content

    init(
        columns: Int,
        columnSpacing: CGFloat,
        rowSpacing: CGFloat,
        rawContent: Content
    ) {
        self.columns = max(1, columns)
        self.columnSpacing = columnSpacing
        self.rowSpacing = rowSpacing
        self.content = rawContent
    }
}

public extension WaterfallLayout where Content: Layout {
    init(
        columns: Int = 2,
        columnSpacing: CGFloat = 0,
        rowSpacing: CGFloat = 0,
        @LayoutBuilder content: () -> Content
    ) {
        self.columns = max(1, columns)
        self.columnSpacing = columnSpacing
        self.rowSpacing = rowSpacing
        self.content = content()
    }

    init<each Child: Layout>(
        columns: Int = 2,
        columnSpacing: CGFloat = 0,
        rowSpacing: CGFloat = 0,
        _ children: repeat each Child
    ) where Content == TupleLayout<repeat each Child> {
        self.columns = max(1, columns)
        self.columnSpacing = columnSpacing
        self.rowSpacing = rowSpacing
        self.content = TupleLayout(repeat each children)
    }
}

extension WaterfallLayout: Layout where Content: Layout {

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let items = _collectLayoutChildren(content)
        guard !items.isEmpty else {
            return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(.zero)))
        }

        let colCount = max(1, columns)
        let totalColSpacing = columnSpacing * CGFloat(colCount - 1)
        let fixedColWidth: CGFloat? = constraints.maxWidth.isFinite
            ? max(0, (constraints.maxWidth - totalColSpacing) / CGFloat(colCount))
            : nil

        let childConstraints: SizeConstraints = if let fixedColWidth {
            SizeConstraints(minWidth: fixedColWidth, maxWidth: fixedColWidth, minHeight: 0, maxHeight: .infinity)
        } else {
            SizeConstraints(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }

        var colHeights = Array<CGFloat>(repeating: 0, count: colCount)
        var colItemCounts = Array<Int>(repeating: 0, count: colCount)
        var colMaxWidths = Array<CGFloat>(repeating: fixedColWidth ?? 0, count: colCount)
        var placed: [(col: Int, result: LayoutResult)] = []
        placed.reserveCapacity(items.count)

        // 单遍贪心放入当前最短列
        for child in items {
            if Task.isCancelled { return LayoutResult() }
            var targetCol = 0
            var minHeight = colHeights[0]
            for c in 1..<colCount {
                if colHeights[c] < minHeight {
                    minHeight = colHeights[c]
                    targetCol = c
                }
            }

            var r = child.layout(in: childConstraints)
            let y = colItemCounts[targetCol] == 0 ? 0 : (colHeights[targetCol] + rowSpacing)
            r.frame.origin = CGPoint(x: 0, y: y)
            colHeights[targetCol] = y + r.frame.height
            colItemCounts[targetCol] += 1
            if fixedColWidth == nil {
                colMaxWidths[targetCol] = max(colMaxWidths[targetCol], r.frame.width)
            }
            placed.append((col: targetCol, result: r))
        }

        // 计算每列起始 X 坐标
        var colOriginsX = Array<CGFloat>(repeating: 0, count: colCount)
        var cursorX: CGFloat = 0
        for c in 0..<colCount {
            colOriginsX[c] = cursorX
            cursorX += colMaxWidths[c] + columnSpacing
        }
        let totalWidth = fixedColWidth != nil ? constraints.maxWidth : max(0, cursorX - columnSpacing)
        let totalHeight = colHeights.max() ?? 0

        var results: [LayoutResult] = []
        results.reserveCapacity(placed.count)
        for entry in placed {
            var r = entry.result
            r.frame.origin.x = colOriginsX[entry.col]
            results.append(r)
        }

        let finalSize = constraints.constrain(CGSize(width: totalWidth, height: totalHeight))
        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: results)
    }
}

extension WaterfallLayout: Sendable where Content: Sendable {}
