import CoreGraphics
import LayoutCore

// MARK: - SizeConstraints 便捷扩展

public extension SizeConstraints {
    static func exact(width: CGFloat, height: CGFloat) -> Self {
        Self(minWidth: width, maxWidth: width, minHeight: height, maxHeight: height)
    }

    static func fixed(width: CGFloat, maxHeight: CGFloat = .infinity) -> Self {
        Self(minWidth: width, maxWidth: width, minHeight: 0, maxHeight: maxHeight)
    }

    static func fixed(height: CGFloat, maxWidth: CGFloat = .infinity) -> Self {
        Self(minWidth: 0, maxWidth: maxWidth, minHeight: height, maxHeight: height)
    }

    static func atMost(width: CGFloat = .infinity, height: CGFloat = .infinity) -> Self {
        Self(minWidth: 0, maxWidth: width, minHeight: 0, maxHeight: height)
    }
}

// MARK: - 对齐原语

public enum HorizontalAlignment: Hashable, Sendable {
    case leading
    case center
    case trailing
    /// 沿水平方向拉伸子节点以填满容器可用宽度（当容器 maxWidth 有限时生效）
    case fill

    func offset(childWidth: CGFloat, containerWidth: CGFloat) -> CGFloat {
        switch self {
        case .leading, .fill: 0
        case .center: (containerWidth - childWidth) / 2
        case .trailing: containerWidth - childWidth
        }
    }
}

public enum VerticalAlignment: Hashable, Sendable {
    case top
    case center
    case bottom
    /// 沿垂直方向拉伸子节点以填满容器可用高度（当容器为紧约束时生效）
    case fill
    /// 按文本首行基线对齐（自动提取 `TextLayoutArtifact.firstBaseline`，非文本节点按底边对齐）
    case firstBaseline

    func offset(childHeight: CGFloat, containerHeight: CGFloat) -> CGFloat {
        switch self {
        case .top, .fill, .firstBaseline: 0
        case .center: (containerHeight - childHeight) / 2
        case .bottom: containerHeight - childHeight
        }
    }
}

/// 提取布局结果的首行基线偏移（相对于自身顶部）；递归穿透修饰容器，便于 `Text(...).padding(...)` 参与基线对齐。
func _resolveFirstBaseline(of result: LayoutResult) -> CGFloat? {
    resolveAlignmentLine(.firstBaseline, in: result)
}

public struct Alignment: Hashable, Sendable {
    public var horizontal: HorizontalAlignment
    public var vertical: VerticalAlignment

    public init(horizontal: HorizontalAlignment = .center, vertical: VerticalAlignment = .center) {
        self.horizontal = horizontal
        self.vertical = vertical
    }

    public static let topLeading = Alignment(horizontal: .leading, vertical: .top)
    public static let top = Alignment(horizontal: .center, vertical: .top)
    public static let topTrailing = Alignment(horizontal: .trailing, vertical: .top)
    public static let leading = Alignment(horizontal: .leading, vertical: .center)
    public static let center = Alignment(horizontal: .center, vertical: .center)
    public static let trailing = Alignment(horizontal: .trailing, vertical: .center)
    public static let bottomLeading = Alignment(horizontal: .leading, vertical: .bottom)
    public static let bottom = Alignment(horizontal: .center, vertical: .bottom)
    public static let bottomTrailing = Alignment(horizontal: .trailing, vertical: .bottom)
    public static let fill = Alignment(horizontal: .fill, vertical: .fill)
}

// MARK: - 权重（隐式包装器，不污染 protocol Layout）

protocol _WeightProviding {
    var _layoutWeight: CGFloat { get }
}

public struct Weight<Child> {
    public var value: CGFloat
    public var child: Child

    public init(_ value: CGFloat, child: Child) {
        self.value = value
        self.child = child
    }
}

extension Weight: Layout, _WeightProviding, _LayoutDataProviding, _TransparentLayoutWrapper where Child: Layout {
    var _layoutWeight: CGFloat { max(0, value) }
    var _wrappedLayout: any Layout { child }

    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        if K.self == WeightKey.self {
            return max(0, value) as? K.Value
        }
        return nil
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        child.layout(in: constraints)
    }
}

extension Weight: Sendable where Child: Sendable {}

// MARK: - 布局优先级（主轴空间紧张时高优先级子节点优先测量保留空间）

protocol _LayoutPriorityProviding {
    var _layoutPriority: Double { get }
}

func _resolveLayoutPriority(_ layout: any Layout) -> Double {
    let resolved = resolveLayoutData(LayoutPriorityKey.self, on: layout)
    if resolved != LayoutPriorityKey.defaultValue { return resolved }
    if let prioritized = layout as? any _LayoutPriorityProviding {
        return prioritized._layoutPriority
    }
    if let wrapper = layout as? any _TransparentLayoutWrapper {
        return _resolveLayoutPriority(wrapper._wrappedLayout)
    }
    return 0
}

public struct LayoutPriority<Child> {
    public var value: Double
    public var child: Child

    public init(_ value: Double, child: Child) {
        self.value = value
        self.child = child
    }
}

extension LayoutPriority: Layout, _LayoutPriorityProviding, _LayoutDataProviding, _TransparentLayoutWrapper where Child: Layout {
    var _layoutPriority: Double { value }
    var _wrappedLayout: any Layout { child }

    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        if K.self == LayoutPriorityKey.self {
            return value as? K.Value
        }
        return nil
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        child.layout(in: constraints)
    }
}

extension LayoutPriority: Sendable where Child: Sendable {}

// MARK: - 弹性占位（Spacer）

protocol _SpacerProviding {
    var _spacerMinLength: CGFloat { get }
}

func _resolveSpacerMinLength(_ layout: any Layout) -> CGFloat? {
    if let resolved = resolveLayoutData(SpacerMinLengthKey.self, on: layout) {
        return resolved
    }
    if let spacer = layout as? any _SpacerProviding {
        return spacer._spacerMinLength
    }
    if let wrapper = layout as? any _TransparentLayoutWrapper {
        return _resolveSpacerMinLength(wrapper._wrappedLayout)
    }
    return nil
}

public struct Spacer: Layout, Sendable, _WeightProviding, _SpacerProviding, _LayoutDataProviding {
    public var minLength: CGFloat
    var _layoutWeight: CGFloat { 1 }
    var _spacerMinLength: CGFloat { minLength }

    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        if K.self == WeightKey.self {
            return CGFloat(1) as? K.Value
        }
        if K.self == SpacerMinLengthKey.self {
            return Optional(minLength) as? K.Value
        }
        return nil
    }

    public init(minLength: CGFloat = 0) {
        self.minLength = max(0, minLength)
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        let w = constraints.minWidth > 0 ? constraints.minWidth : minLength
        let h = constraints.minHeight > 0 ? constraints.minHeight : minLength
        return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: w, height: h))))
    }
}

// MARK: - 固定尺寸叶子与修饰器

public struct FixedSize: Layout, Sendable {
    public var size: CGSize

    public init(width: CGFloat, height: CGFloat) {
        self.size = CGSize(width: width, height: height)
    }

    public init(_ size: CGSize) {
        self.size = size
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(size)))
    }
}

/// 弹性填充占位：优先满足最小约束，否则填充父容器提供的有限最大边界。
public struct FlexibleSize: Layout, Sendable {
    public init() {}

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        let w = constraints.minWidth > 0 ? constraints.minWidth : (constraints.maxWidth.isFinite ? constraints.maxWidth : 0)
        let h = constraints.minHeight > 0 ? constraints.minHeight : (constraints.maxHeight.isFinite ? constraints.maxHeight : 0)
        return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: w, height: h))))
    }
}

public struct Sized<Child> {
    public var width: CGFloat?
    public var height: CGFloat?
    public var child: Child

    public init(width: CGFloat? = nil, height: CGFloat? = nil, child: Child) {
        self.width = width
        self.height = height
        self.child = child
    }
}

extension Sized: Layout, _LayoutDataProviding where Child: Layout {
    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        _resolveLayoutDataOptional(key, on: child)
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let clampedW = width.map { min(max($0, constraints.minWidth), constraints.maxWidth) }
        let clampedH = height.map { min(max($0, constraints.minHeight), constraints.maxHeight) }
        let inner = SizeConstraints(
            minWidth: clampedW ?? constraints.minWidth,
            maxWidth: clampedW ?? constraints.maxWidth,
            minHeight: clampedH ?? constraints.minHeight,
            maxHeight: clampedH ?? constraints.maxHeight
        )
        var r = child.layout(in: inner)
        r.frame.origin = .zero
        let finalSize = constraints.constrain(
            CGSize(width: clampedW ?? r.frame.width, height: clampedH ?? r.frame.height)
        )
        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: [r])
    }
}

extension Sized: Sendable where Child: Sendable {}

/// 灵活约束盒（支持最小/最大/理想尺寸与容器内对齐），类似 SwiftUI `.frame(minWidth:maxWidth:minHeight:maxHeight:alignment:)`。
public struct Frame<Child> {
    public var minWidth: CGFloat?
    public var maxWidth: CGFloat?
    public var minHeight: CGFloat?
    public var maxHeight: CGFloat?
    public var alignment: Alignment
    public var child: Child

    public init(
        minWidth: CGFloat? = nil,
        maxWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil,
        maxHeight: CGFloat? = nil,
        alignment: Alignment = .center,
        child: Child
    ) {
        self.minWidth = minWidth
        self.maxWidth = maxWidth
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.alignment = alignment
        self.child = child
    }
}

extension Frame: Layout, _LayoutDataProviding where Child: Layout {
    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        _resolveLayoutDataOptional(key, on: child)
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        // 1. 解析自身被父约束裁剪后的目标边界
        let targetMaxW: CGFloat = {
            if let mw = maxWidth {
                return mw.isFinite ? min(max(0, mw), constraints.maxWidth) : constraints.maxWidth
            }
            return constraints.maxWidth
        }()
        let targetMaxH: CGFloat = {
            if let mh = maxHeight {
                return mh.isFinite ? min(max(0, mh), constraints.maxHeight) : constraints.maxHeight
            }
            return constraints.maxHeight
        }()
        let targetMinW: CGFloat = {
            let base = max(constraints.minWidth, minWidth ?? 0)
            return min(base, targetMaxW)
        }()
        let targetMinH: CGFloat = {
            let base = max(constraints.minHeight, minHeight ?? 0)
            return min(base, targetMaxH)
        }()

        // 2. 子节点默认可自由收缩（仅在 alignment 为 .fill 时向下传递紧约束）
        let childConstraints = SizeConstraints(
            minWidth: (alignment.horizontal == .fill && targetMaxW.isFinite && targetMinW == targetMaxW) ? targetMaxW : 0,
            maxWidth: targetMaxW,
            minHeight: (alignment.vertical == .fill && targetMaxH.isFinite && targetMinH == targetMaxH) ? targetMaxH : 0,
            maxHeight: targetMaxH
        )
        var r = child.layout(in: childConstraints)

        // 3. 若显式传入 maxWidth == .infinity 且父容器有有限上界，则撑满可用宽度（同 SwiftUI 习惯）
        let proposedW: CGFloat = if maxWidth == .infinity && constraints.maxWidth.isFinite {
            constraints.maxWidth
        } else {
            min(max(r.frame.width, targetMinW), targetMaxW)
        }
        let proposedH: CGFloat = if maxHeight == .infinity && constraints.maxHeight.isFinite {
            constraints.maxHeight
        } else {
            min(max(r.frame.height, targetMinH), targetMaxH)
        }

        let finalSize = constraints.constrain(CGSize(width: proposedW, height: proposedH))
        let x = alignment.horizontal.offset(childWidth: r.frame.width, containerWidth: finalSize.width)
        let y = alignment.vertical.offset(childHeight: r.frame.height, containerHeight: finalSize.height)
        r.frame.origin = CGPoint(x: x, y: y)
        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: [r])
    }
}

extension Frame: Sendable where Child: Sendable {}

/// 宽高比适配模式（`.fit` 在约束内取最大不溢出尺寸，`.fill` 优先占满已知边）。
public enum AspectRatioContentMode: Hashable, Sendable {
    case fit
    case fill
}

/// 宽高比约束修饰器（`ratio = width / height`，如 `16 / 9`）。
public struct AspectRatio<Child> {
    public var ratio: CGFloat
    public var contentMode: AspectRatioContentMode
    public var child: Child

    public init(_ ratio: CGFloat, contentMode: AspectRatioContentMode = .fit, child: Child) {
        self.ratio = ratio
        self.contentMode = contentMode
        self.child = child
    }
}

extension AspectRatio: Layout, _LayoutDataProviding where Child: Layout {
    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        _resolveLayoutDataOptional(key, on: child)
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        guard ratio.isFinite, ratio > 0 else {
            return child.layout(in: constraints)
        }

        let hasTightW = constraints.minWidth == constraints.maxWidth && constraints.maxWidth.isFinite
        let hasTightH = constraints.minHeight == constraints.maxHeight && constraints.maxHeight.isFinite
        let hasFiniteW = constraints.maxWidth.isFinite
        let hasFiniteH = constraints.maxHeight.isFinite

        let targetSize: CGSize?
        if hasTightW && !hasTightH {
            let w = constraints.maxWidth
            targetSize = constraints.constrain(CGSize(width: w, height: w / ratio))
        } else if hasTightH && !hasTightW {
            let h = constraints.maxHeight
            targetSize = constraints.constrain(CGSize(width: h * ratio, height: h))
        } else if hasFiniteW && hasFiniteH {
            let wFromH = constraints.maxHeight * ratio
            let hFromW = constraints.maxWidth / ratio
            switch contentMode {
            case .fit:
                if hFromW <= constraints.maxHeight {
                    targetSize = constraints.constrain(CGSize(width: constraints.maxWidth, height: hFromW))
                } else {
                    targetSize = constraints.constrain(CGSize(width: wFromH, height: constraints.maxHeight))
                }
            case .fill:
                if hFromW >= constraints.maxHeight {
                    targetSize = constraints.constrain(CGSize(width: constraints.maxWidth, height: hFromW))
                } else {
                    targetSize = constraints.constrain(CGSize(width: wFromH, height: constraints.maxHeight))
                }
            }
        } else if hasFiniteW {
            let w = constraints.maxWidth
            targetSize = constraints.constrain(CGSize(width: w, height: w / ratio))
        } else if hasFiniteH {
            let h = constraints.maxHeight
            targetSize = constraints.constrain(CGSize(width: h * ratio, height: h))
        } else {
            targetSize = nil
        }

        if let size = targetSize {
            var r = child.layout(in: .exact(width: size.width, height: size.height))
            r.frame.origin = .zero
            return LayoutResult(frame: CGRect(origin: .zero, size: size), children: [r])
        }

        // 双轴无界时先测子节点再按比例补齐
        var r = child.layout(in: constraints)
        r.frame.origin = .zero
        let w = r.frame.width > 0 ? r.frame.width : r.frame.height * ratio
        let h = w > 0 ? w / ratio : 0
        let finalSize = constraints.constrain(CGSize(width: w, height: h))
        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: [r])
    }
}

extension AspectRatio: Sendable where Child: Sendable {}

// MARK: - Padding

public struct EdgeInsets: Hashable, Sendable {
    public var top: CGFloat
    public var leading: CGFloat
    public var bottom: CGFloat
    public var trailing: CGFloat

    public init(top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public init(all value: CGFloat) {
        self.init(top: value, leading: value, bottom: value, trailing: value)
    }

    public init(horizontal: CGFloat = 0, vertical: CGFloat = 0) {
        self.init(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
    }
}

public struct Padding<Child> {
    public var insets: EdgeInsets
    public var child: Child

    public init(insets: EdgeInsets, child: Child) {
        self.insets = insets
        self.child = child
    }

    public init(_ inset: CGFloat, child: Child) {
        self.insets = EdgeInsets(all: inset)
        self.child = child
    }
}

extension Padding: Layout, _LayoutDataProviding where Child: Layout {
    func _layoutDataValue<K: LayoutDataKey>(for key: K.Type) -> K.Value? {
        _resolveLayoutDataOptional(key, on: child)
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let h = insets.leading + insets.trailing
        let v = insets.top + insets.bottom
        let inner = SizeConstraints(
            minWidth: max(0, constraints.minWidth - h),
            maxWidth: constraints.maxWidth.isFinite ? max(0, constraints.maxWidth - h) : .infinity,
            minHeight: max(0, constraints.minHeight - v),
            maxHeight: constraints.maxHeight.isFinite ? max(0, constraints.maxHeight - v) : .infinity
        )
        var r = child.layout(in: inner)
        r.frame.origin = CGPoint(x: insets.leading, y: insets.top)
        let size = constraints.constrain(CGSize(width: r.frame.width + h, height: r.frame.height + v))
        return LayoutResult(frame: CGRect(origin: .zero, size: size), children: [r])
    }
}

extension Padding: Sendable where Child: Sendable {}

// MARK: - HStack（单遍测量 + Weight + @LayoutBuilder / @ViewBuilder）

public struct HStack<Content> {
    public var spacing: CGFloat
    public var alignment: VerticalAlignment
    public var content: Content

    init(spacing: CGFloat, alignment: VerticalAlignment, rawContent: Content) {
        self.spacing = spacing
        self.alignment = alignment
        self.content = rawContent
    }
}

public extension HStack where Content: Layout {
    init(
        spacing: CGFloat = 0,
        alignment: VerticalAlignment = .center,
        @LayoutBuilder content: () -> Content
    ) {
        self.spacing = spacing
        self.alignment = alignment
        self.content = content()
    }

    init<each Child: Layout>(
        spacing: CGFloat = 0,
        alignment: VerticalAlignment = .center,
        _ children: repeat each Child
    ) where Content == TupleLayout<repeat each Child> {
        self.spacing = spacing
        self.alignment = alignment
        self.content = TupleLayout(repeat each children)
    }
}

extension HStack: Layout where Content: Layout {
    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let items = _collectLayoutChildren(content)
        let count = items.count
        guard count > 0 else {
            return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(.zero)))
        }

        var totalWeight: CGFloat = 0
        for child in items {
            totalWeight += _resolveLayoutWeight(child)
        }

        let totalSpacing = spacing * CGFloat(count - 1)
        var results = Array<LayoutResult?>(repeating: nil, count: count)
        var fixedWidth: CGFloat = 0
        var maxH: CGFloat = 0
        let crossMinH: CGFloat = (alignment == .fill && constraints.maxHeight.isFinite && constraints.minHeight == constraints.maxHeight) ? constraints.maxHeight : 0

        // 1. 先按 layoutPriority 降序测量非权重子节点（高优先级徽章/按钮优先保留空间，仍严格单遍）
        var fixedIndices: [Int] = []
        fixedIndices.reserveCapacity(count)
        var hasCustomPriority = false
        for index in items.indices where _resolveLayoutWeight(items[index]) == 0 {
            if _resolveLayoutPriority(items[index]) != 0 {
                hasCustomPriority = true
            }
            fixedIndices.append(index)
        }
        if hasCustomPriority {
            fixedIndices.sort { a, b in
                let pa = _resolveLayoutPriority(items[a])
                let pb = _resolveLayoutPriority(items[b])
                return pa != pb ? pa > pb : a < b
            }
        }
        for index in fixedIndices {
            if Task.isCancelled { return LayoutResult() }
            let remainW = constraints.maxWidth.isFinite
                ? max(0, constraints.maxWidth - totalSpacing - fixedWidth)
                : .infinity
            let r = items[index].layout(in: SizeConstraints(minWidth: 0, maxWidth: remainW, minHeight: crossMinH, maxHeight: constraints.maxHeight))
            results[index] = r
            fixedWidth += r.frame.width
            maxH = max(maxH, r.frame.height)
        }

        // 2. 按权重分配剩余宽度（无界时退化为包裹内容）
        var totalWidth = fixedWidth + totalSpacing
        if totalWeight > 0 {
            let distributable = constraints.maxWidth.isFinite
                ? max(0, constraints.maxWidth - totalSpacing - fixedWidth)
                : nil
            for index in items.indices {
                if Task.isCancelled { return LayoutResult() }
                let weight = _resolveLayoutWeight(items[index])
                if weight > 0 {
                    let isSpacer = _resolveSpacerMinLength(items[index]) != nil
                    let childMinH: CGFloat = isSpacer ? 0 : crossMinH
                    let crossMaxH: CGFloat = isSpacer ? 0 : constraints.maxHeight
                    let childConstraints: SizeConstraints
                    if let distributable {
                        let w = distributable * (weight / totalWeight)
                        childConstraints = SizeConstraints(minWidth: w, maxWidth: w, minHeight: childMinH, maxHeight: crossMaxH)
                    } else {
                        childConstraints = SizeConstraints(minWidth: 0, maxWidth: .infinity, minHeight: childMinH, maxHeight: crossMaxH)
                    }
                    let r = items[index].layout(in: childConstraints)
                    results[index] = r
                    totalWidth += r.frame.width
                    maxH = max(maxH, r.frame.height)
                }
            }
        }

        let finalSize: CGSize
        var placed: [LayoutResult] = []
        placed.reserveCapacity(count)

        if alignment == .firstBaseline {
            var baselines: [CGFloat] = []
            baselines.reserveCapacity(count)
            var maxBaseline: CGFloat = 0
            for item in results {
                guard let r = item else { continue }
                let b = _resolveFirstBaseline(of: r) ?? r.frame.height
                baselines.append(b)
                maxBaseline = max(maxBaseline, b)
            }
            var baselineTotalH = maxH
            var bIdx = 0
            for item in results {
                guard let r = item else { continue }
                let y = maxBaseline - baselines[bIdx]
                baselineTotalH = max(baselineTotalH, y + r.frame.height)
                bIdx += 1
            }
            finalSize = constraints.constrain(CGSize(width: totalWidth, height: baselineTotalH))
            var x: CGFloat = 0
            bIdx = 0
            for item in results {
                guard var r = item else { continue }
                if !placed.isEmpty { x += spacing }
                let y = maxBaseline - baselines[bIdx]
                r.frame.origin = CGPoint(x: x, y: y)
                x += r.frame.width
                placed.append(r)
                bIdx += 1
            }
        } else {
            finalSize = constraints.constrain(CGSize(width: totalWidth, height: maxH))
            var x: CGFloat = 0
            for item in results {
                guard var r = item else { continue }
                if !placed.isEmpty { x += spacing }
                let y = alignment.offset(childHeight: r.frame.height, containerHeight: finalSize.height)
                r.frame.origin = CGPoint(x: x, y: y)
                x += r.frame.width
                placed.append(r)
            }
        }

        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: placed)
    }
}

extension HStack: Sendable where Content: Sendable {}

// MARK: - VStack（单遍测量 + Weight + @LayoutBuilder / @ViewBuilder）

public struct VStack<Content> {
    public var spacing: CGFloat
    public var alignment: HorizontalAlignment
    public var content: Content

    init(spacing: CGFloat, alignment: HorizontalAlignment, rawContent: Content) {
        self.spacing = spacing
        self.alignment = alignment
        self.content = rawContent
    }
}

public extension VStack where Content: Layout {
    init(
        spacing: CGFloat = 0,
        alignment: HorizontalAlignment = .leading,
        @LayoutBuilder content: () -> Content
    ) {
        self.spacing = spacing
        self.alignment = alignment
        self.content = content()
    }

    init<each Child: Layout>(
        spacing: CGFloat = 0,
        alignment: HorizontalAlignment = .leading,
        _ children: repeat each Child
    ) where Content == TupleLayout<repeat each Child> {
        self.spacing = spacing
        self.alignment = alignment
        self.content = TupleLayout(repeat each children)
    }
}

extension VStack: Layout where Content: Layout {
    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let items = _collectLayoutChildren(content)
        let count = items.count
        guard count > 0 else {
            return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(.zero)))
        }

        var totalWeight: CGFloat = 0
        for child in items {
            totalWeight += _resolveLayoutWeight(child)
        }

        let totalSpacing = spacing * CGFloat(count - 1)
        var results = Array<LayoutResult?>(repeating: nil, count: count)
        var fixedHeight: CGFloat = 0
        var maxW: CGFloat = 0
        let crossMinW: CGFloat = (alignment == .fill && constraints.maxWidth.isFinite && constraints.minWidth == constraints.maxWidth) ? constraints.maxWidth : 0

        var fixedIndices: [Int] = []
        fixedIndices.reserveCapacity(count)
        var hasCustomPriority = false
        for index in items.indices where _resolveLayoutWeight(items[index]) == 0 {
            if _resolveLayoutPriority(items[index]) != 0 {
                hasCustomPriority = true
            }
            fixedIndices.append(index)
        }
        if hasCustomPriority {
            fixedIndices.sort { a, b in
                let pa = _resolveLayoutPriority(items[a])
                let pb = _resolveLayoutPriority(items[b])
                return pa != pb ? pa > pb : a < b
            }
        }
        for index in fixedIndices {
            if Task.isCancelled { return LayoutResult() }
            let remainH = constraints.maxHeight.isFinite
                ? max(0, constraints.maxHeight - totalSpacing - fixedHeight)
                : .infinity
            let r = items[index].layout(in: SizeConstraints(minWidth: crossMinW, maxWidth: constraints.maxWidth, minHeight: 0, maxHeight: remainH))
            results[index] = r
            fixedHeight += r.frame.height
            maxW = max(maxW, r.frame.width)
        }

        var totalHeight = fixedHeight + totalSpacing
        if totalWeight > 0 {
            let distributable = constraints.maxHeight.isFinite
                ? max(0, constraints.maxHeight - totalSpacing - fixedHeight)
                : nil
            for index in items.indices {
                if Task.isCancelled { return LayoutResult() }
                let weight = _resolveLayoutWeight(items[index])
                if weight > 0 {
                    let isSpacer = _resolveSpacerMinLength(items[index]) != nil
                    let childMinW: CGFloat = isSpacer ? 0 : crossMinW
                    let crossMaxW: CGFloat = isSpacer ? 0 : constraints.maxWidth
                    let childConstraints: SizeConstraints
                    if let distributable {
                        let h = distributable * (weight / totalWeight)
                        childConstraints = SizeConstraints(minWidth: childMinW, maxWidth: crossMaxW, minHeight: h, maxHeight: h)
                    } else {
                        childConstraints = SizeConstraints(minWidth: childMinW, maxWidth: crossMaxW, minHeight: 0, maxHeight: .infinity)
                    }
                    let r = items[index].layout(in: childConstraints)
                    results[index] = r
                    totalHeight += r.frame.height
                    maxW = max(maxW, r.frame.width)
                }
            }
        }

        let finalSize = constraints.constrain(CGSize(width: maxW, height: totalHeight))
        var placed: [LayoutResult] = []
        placed.reserveCapacity(count)
        var y: CGFloat = 0
        for item in results {
            guard var r = item else { continue }
            if !placed.isEmpty { y += spacing }
            let x = alignment.offset(childWidth: r.frame.width, containerWidth: finalSize.width)
            r.frame.origin = CGPoint(x: x, y: y)
            y += r.frame.height
            placed.append(r)
        }

        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: placed)
    }
}

extension VStack: Sendable where Content: Sendable {}

// MARK: - ZStack（@LayoutBuilder / @ViewBuilder）

public struct ZStack<Content> {
    public var alignment: Alignment
    public var content: Content

    init(alignment: Alignment, rawContent: Content) {
        self.alignment = alignment
        self.content = rawContent
    }
}

public extension ZStack where Content: Layout {
    init(alignment: Alignment = .center, @LayoutBuilder content: () -> Content) {
        self.alignment = alignment
        self.content = content()
    }

    init<each Child: Layout>(alignment: Alignment = .center, _ children: repeat each Child)
        where Content == TupleLayout<repeat each Child>
    {
        self.alignment = alignment
        self.content = TupleLayout(repeat each children)
    }
}

extension ZStack: Layout where Content: Layout {
    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let childConstraints = SizeConstraints(
            minWidth: (alignment.horizontal == .fill && constraints.maxWidth.isFinite && constraints.minWidth == constraints.maxWidth) ? constraints.maxWidth : 0,
            maxWidth: constraints.maxWidth,
            minHeight: (alignment.vertical == .fill && constraints.maxHeight.isFinite && constraints.minHeight == constraints.maxHeight) ? constraints.maxHeight : 0,
            maxHeight: constraints.maxHeight
        )
        var items: [LayoutResult] = []
        var maxW: CGFloat = 0
        var maxH: CGFloat = 0

        for child in _collectLayoutChildren(content) {
            if Task.isCancelled { return LayoutResult() }
            let r = child.layout(in: childConstraints)
            maxW = max(maxW, r.frame.width)
            maxH = max(maxH, r.frame.height)
            items.append(r)
        }

        let finalSize = constraints.constrain(CGSize(width: maxW, height: maxH))
        for i in items.indices {
            let x = alignment.horizontal.offset(childWidth: items[i].frame.width, containerWidth: finalSize.width)
            let y = alignment.vertical.offset(childHeight: items[i].frame.height, containerHeight: finalSize.height)
            items[i].frame.origin = CGPoint(x: x, y: y)
        }

        return LayoutResult(frame: CGRect(origin: .zero, size: finalSize), children: items)
    }
}

extension ZStack: Sendable where Content: Sendable {}

// MARK: - 链式修饰语法糖

public extension Layout {
    func padding(_ inset: CGFloat) -> Padding<Self> {
        Padding(inset, child: self)
    }

    func padding(horizontal: CGFloat = 0, vertical: CGFloat = 0) -> Padding<Self> {
        Padding(insets: EdgeInsets(horizontal: horizontal, vertical: vertical), child: self)
    }

    func padding(top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0) -> Padding<Self> {
        Padding(insets: EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing), child: self)
    }

    func padding(_ insets: EdgeInsets) -> Padding<Self> {
        Padding(insets: insets, child: self)
    }

    func size(width: CGFloat? = nil, height: CGFloat? = nil) -> Sized<Self> {
        Sized(width: width, height: height, child: self)
    }

    func frame(
        minWidth: CGFloat? = nil,
        maxWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil,
        maxHeight: CGFloat? = nil,
        alignment: Alignment = .center
    ) -> Frame<Self> {
        Frame(
            minWidth: minWidth,
            maxWidth: maxWidth,
            minHeight: minHeight,
            maxHeight: maxHeight,
            alignment: alignment,
            child: self
        )
    }

    func aspectRatio(_ ratio: CGFloat, contentMode: AspectRatioContentMode = .fit) -> AspectRatio<Self> {
        AspectRatio(ratio, contentMode: contentMode, child: self)
    }

    func weight(_ value: CGFloat) -> Weight<Self> {
        Weight(value, child: self)
    }

    func layoutPriority(_ value: Double) -> LayoutPriority<Self> {
        LayoutPriority(value, child: self)
    }

    /// 在当前布局上方叠加前景布局（不改变当前节点测量尺寸）。
    func overlay<O: Layout>(
        alignment: Alignment = .center,
        @LayoutBuilder _ content: () -> O
    ) -> OverlayLayout<Self, O> {
        OverlayLayout(alignment: alignment, content: self, overlay: content())
    }
}
