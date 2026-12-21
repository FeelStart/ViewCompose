import CoreGraphics
import Foundation
import LayoutCore

// MARK: - 1. 通用叶子原语：MountLeaf（正交组合几何 Measure 与渲染蓝图 MountSpec）

public struct MountLeaf<Measure: Layout>: View, _ViewLowering {
    public var measure: Measure
    public var reuseID: String?
    public var stateKey: AnyHashableSendable?
    public var make: @MainActor @Sendable () -> AnyObject
    public var update: @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void
    public var onRecycle: (@MainActor @Sendable (AnyObject) -> Void)?

    public init(
        measure: Measure,
        reuseID: String?,
        stateKey: AnyHashableSendable? = nil,
        make: @escaping @MainActor @Sendable () -> AnyObject,
        update: @escaping @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void,
        onRecycle: (@MainActor @Sendable (AnyObject) -> Void)? = nil
    ) {
        self.measure = measure
        self.reuseID = reuseID
        self.stateKey = stateKey
        self.make = make
        self.update = update
        self.onRecycle = onRecycle
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _MountedLeafLayout(id: id, measure: measure, reuseID: reuseID, stateKey: stateKey, make: make, update: update, onRecycle: onRecycle)
    }
}

extension MountLeaf: Sendable where Measure: Sendable {}

private struct _MountedLeafLayout<Measure: Layout>: Layout {
    let id: ViewID
    let measure: Measure
    let reuseID: String?
    let stateKey: AnyHashableSendable?
    let make: @MainActor @Sendable () -> AnyObject
    let update: @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void
    let onRecycle: (@MainActor @Sendable (AnyObject) -> Void)?

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = measure.layout(in: constraints)
        let artifact = r.payload // 保留几何阶段产物（如 TextLayoutArtifact），绝不丢失
        r.payload = MountSpec(id: id, reuseID: reuseID, stateKey: stateKey, make: make, update: update, onRecycle: onRecycle, artifact: artifact)
        return r
    }
}

// MARK: - 2. 现有布局容器零重写桥接为 View（复用同一套 Layout 单遍算法）

extension Spacer: View, _ViewLowering {
    func _makeLayout(id: ViewID) -> any Layout { self }
}

extension LayoutData: View, _ViewLowering, _ExplicitViewID where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        LayoutData<Key, _AnyLayoutBox>(Key.self, value: value, child: _AnyLayoutBox(base: _lowerView(child, id: id)))
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(child, base: base)
    }
}

extension Weight: View, _ViewLowering, _ExplicitViewID where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        Weight<_AnyLayoutBox>(value, child: _AnyLayoutBox(base: _lowerView(child, id: id)))
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(child, base: base)
    }
}

extension LayoutPriority: View, _ViewLowering, _ExplicitViewID where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        LayoutPriority<_AnyLayoutBox>(value, child: _AnyLayoutBox(base: _lowerView(child, id: id)))
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(child, base: base)
    }
}

extension Sized: View, _ViewLowering, _ExplicitViewID where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        Sized<_AnyLayoutBox>(width: width, height: height, child: _AnyLayoutBox(base: _lowerView(child, id: id)))
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(child, base: base)
    }
}

extension Frame: View, _ViewLowering, _ExplicitViewID where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        Frame<_AnyLayoutBox>(
            minWidth: minWidth,
            maxWidth: maxWidth,
            minHeight: minHeight,
            maxHeight: maxHeight,
            alignment: alignment,
            child: _AnyLayoutBox(base: _lowerView(child, id: id))
        )
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(child, base: base)
    }
}

extension AspectRatio: View, _ViewLowering, _ExplicitViewID where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        AspectRatio<_AnyLayoutBox>(
            ratio,
            contentMode: contentMode,
            child: _AnyLayoutBox(base: _lowerView(child, id: id))
        )
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(child, base: base)
    }
}

extension Padding: View, _ViewLowering, _ExplicitViewID where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        Padding<_AnyLayoutBox>(insets: insets, child: _AnyLayoutBox(base: _lowerView(child, id: id)))
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(child, base: base)
    }
}

public extension HStack where Content: View {
    init(
        spacing: CGFloat = 0,
        alignment: VerticalAlignment = .center,
        @ViewBuilder content: () -> Content
    ) {
        self.init(spacing: spacing, alignment: alignment, rawContent: content())
    }
}

extension HStack: View, _ViewLowering where Content: View {
    func _makeLayout(id: ViewID) -> any Layout {
        HStack<_AnyLayoutChildren>(
            spacing: spacing,
            alignment: alignment,
            rawContent: _AnyLayoutChildren(children: _lowerViewChildren(content, id: id))
        )
    }
}

public extension VStack where Content: View {
    init(
        spacing: CGFloat = 0,
        alignment: HorizontalAlignment = .leading,
        @ViewBuilder content: () -> Content
    ) {
        self.init(spacing: spacing, alignment: alignment, rawContent: content())
    }
}

extension VStack: View, _ViewLowering where Content: View {
    func _makeLayout(id: ViewID) -> any Layout {
        VStack<_AnyLayoutChildren>(
            spacing: spacing,
            alignment: alignment,
            rawContent: _AnyLayoutChildren(children: _lowerViewChildren(content, id: id))
        )
    }
}

public extension ZStack where Content: View {
    init(
        alignment: Alignment = .center,
        @ViewBuilder content: () -> Content
    ) {
        self.init(alignment: alignment, rawContent: content())
    }
}

extension ZStack: View, _ViewLowering where Content: View {
    func _makeLayout(id: ViewID) -> any Layout {
        ZStack<_AnyLayoutChildren>(
            alignment: alignment,
            rawContent: _AnyLayoutChildren(children: _lowerViewChildren(content, id: id))
        )
    }
}

public extension FlowLayout where Content: View {
    init(
        horizontalSpacing: CGFloat = 0,
        verticalSpacing: CGFloat = 0,
        rowAlignment: VerticalAlignment = .top,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing,
            rowAlignment: rowAlignment,
            rawContent: content()
        )
    }
}

extension FlowLayout: View, _ViewLowering where Content: View {
    func _makeLayout(id: ViewID) -> any Layout {
        FlowLayout<_AnyLayoutChildren>(
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing,
            rowAlignment: rowAlignment,
            rawContent: _AnyLayoutChildren(children: _lowerViewChildren(content, id: id))
        )
    }
}

public extension WaterfallLayout where Content: View {
    init(
        columns: Int = 2,
        columnSpacing: CGFloat = 0,
        rowSpacing: CGFloat = 0,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            columns: columns,
            columnSpacing: columnSpacing,
            rowSpacing: rowSpacing,
            rawContent: content()
        )
    }
}

extension WaterfallLayout: View, _ViewLowering where Content: View {
    func _makeLayout(id: ViewID) -> any Layout {
        WaterfallLayout<_AnyLayoutChildren>(
            columns: columns,
            columnSpacing: columnSpacing,
            rowSpacing: rowSpacing,
            rawContent: _AnyLayoutChildren(children: _lowerViewChildren(content, id: id))
        )
    }
}

public extension GridLayout where Content: View {
    init(
        columns: Int = 2,
        columnSpacing: CGFloat = 0,
        rowSpacing: CGFloat = 0,
        cellAlignment: Alignment = .fill,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            columns: columns,
            columnSpacing: columnSpacing,
            rowSpacing: rowSpacing,
            cellAlignment: cellAlignment,
            rawContent: content()
        )
    }
}

extension GridLayout: View, _ViewLowering where Content: View {
    func _makeLayout(id: ViewID) -> any Layout {
        GridLayout<_AnyLayoutChildren>(
            columns: columns,
            columnSpacing: columnSpacing,
            rowSpacing: rowSpacing,
            cellAlignment: cellAlignment,
            rawContent: _AnyLayoutChildren(children: _lowerViewChildren(content, id: id))
        )
    }
}

/// 前景叠层修饰器（与 `.background` 对偶：先测主内容，再将前景叠层按主内容尺寸约束叠加在上方，不改变主内容尺寸）。
public struct OverlayView<Content: View, Overlay: View>: View, _ViewLowering, _ExplicitViewID, _CornerRadiusProviding {
    public var alignment: Alignment
    public var content: Content
    public var overlay: Overlay

    var _resolvedCornerRadius: CGFloat {
        (content as? any _CornerRadiusProviding)?._resolvedCornerRadius ?? 0
    }

    public init(alignment: Alignment = .center, content: Content, overlay: Overlay) {
        self.alignment = alignment
        self.content = content
        self.overlay = overlay
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(content, base: base)
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _OverlayLayout(
            alignment: alignment,
            content: _lowerView(content, id: id.branch(0xC41D)),
            overlay: _lowerView(overlay, id: id.branch(0x0F1A))
        )
    }
}

extension OverlayView: Sendable where Content: Sendable, Overlay: Sendable {}

/// 纯 `Layout` 层前景叠层包装器（不改变主内容测量尺寸）。
public struct OverlayLayout<Content: Layout, Overlay: Layout>: Layout, _TransparentLayoutWrapper {
    public var alignment: Alignment
    public var content: Content
    public var overlay: Overlay

    var _wrappedLayout: any Layout { content }

    public init(alignment: Alignment = .center, content: Content, overlay: Overlay) {
        self.alignment = alignment
        self.content = content
        self.overlay = overlay
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        _layoutOverlay(alignment: alignment, content: content, overlay: overlay, in: constraints)
    }
}

extension OverlayLayout: Sendable where Content: Sendable, Overlay: Sendable {}

private struct _OverlayLayout: Layout, _TransparentLayoutWrapper {
    let alignment: Alignment
    let content: any Layout
    let overlay: any Layout

    var _wrappedLayout: any Layout { content }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        _layoutOverlay(alignment: alignment, content: content, overlay: overlay, in: constraints)
    }
}

private func _layoutOverlay(
    alignment: Alignment,
    content: any Layout,
    overlay: any Layout,
    in constraints: SizeConstraints
) -> LayoutResult {
    if Task.isCancelled { return LayoutResult() }
    var base = content.layout(in: constraints)
    base.frame.origin = .zero
    let hostSize = base.frame.size
    let overlayConstraints = SizeConstraints(
        minWidth: alignment.horizontal == .fill ? hostSize.width : 0,
        maxWidth: hostSize.width,
        minHeight: alignment.vertical == .fill ? hostSize.height : 0,
        maxHeight: hostSize.height
    )
    var fg = overlay.layout(in: overlayConstraints)
    let x = alignment.horizontal.offset(childWidth: fg.frame.width, containerWidth: hostSize.width)
    let y = alignment.vertical.offset(childHeight: fg.frame.height, containerHeight: hostSize.height)
    fg.frame.origin = CGPoint(x: x, y: y)
    return LayoutResult(frame: CGRect(origin: .zero, size: hostSize), children: [base, fg])
}

// MARK: - 3. 显式身份修饰器（.id(_:)）与背景修饰器（.background(...)）

public struct IdentifiedView<Key: Hashable, Content: View>: View, _ViewLowering, _ExplicitViewID {
    public var key: Key
    public var content: Content

    public init(key: Key, content: Content) {
        self.key = key
        self.content = content
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        base.keyed(key)
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _lowerView(content, id: id.keyed(key))
    }
}

extension IdentifiedView: Sendable where Key: Sendable, Content: Sendable {}

protocol _CornerRadiusProviding {
    var _resolvedCornerRadius: CGFloat { get }
}

public struct LayerStyle: Hashable, Sendable {
    public var fillColor: ComposeColor?
    public var cornerRadius: CGFloat
    public var borderColor: ComposeColor?
    public var borderWidth: CGFloat
    public var alpha: CGFloat

    public init(
        fillColor: ComposeColor? = nil,
        cornerRadius: CGFloat = 0,
        borderColor: ComposeColor? = nil,
        borderWidth: CGFloat = 1,
        alpha: CGFloat = 1
    ) {
        self.fillColor = fillColor
        self.cornerRadius = cornerRadius
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.alpha = alpha
    }
}

public struct BackgroundView<Content: View>: View, _ViewLowering, _ExplicitViewID, _CornerRadiusProviding {
    public var style: LayerStyle
    public var content: Content

    var _resolvedCornerRadius: CGFloat { style.cornerRadius }

    public init(style: LayerStyle, content: Content) {
        self.style = style
        self.content = content
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(content, base: base)
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let childLayout = _lowerView(content, id: id.branch(0xC41D))
        return _BackgroundLayout(id: id.branch(0xB4C4), style: style, child: childLayout)
    }
}

extension BackgroundView: Sendable where Content: Sendable {}

private struct _BackgroundLayout: Layout, _TransparentLayoutWrapper {
    let id: ViewID
    let style: LayerStyle
    let child: any Layout

    var _wrappedLayout: any Layout { child }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = child.layout(in: constraints)
        r.frame.origin = .zero
        let spec = _makeStyledBoxSpec(id: id, style: style)
        return LayoutResult(frame: CGRect(origin: .zero, size: r.frame.size), children: [r], payload: spec)
    }
}

// MARK: - 4. 内置纯值视图：ColorView & Text & Image

public struct ColorView: View, Sendable, _ViewLowering, _CornerRadiusProviding {
    public var style: LayerStyle
    var _resolvedCornerRadius: CGFloat { style.cornerRadius }

    public init(
        _ color: ComposeColor,
        cornerRadius: CGFloat = 0,
        border: ComposeColor? = nil,
        borderWidth: CGFloat = 1,
        alpha: CGFloat = 1
    ) {
        self.style = LayerStyle(
            fillColor: color,
            cornerRadius: cornerRadius,
            borderColor: border,
            borderWidth: borderWidth,
            alpha: alpha
        )
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _ColorBoxLayout(id: id, style: style)
    }
}

private struct _ColorBoxLayout: Layout, Sendable {
    let id: ViewID
    let style: LayerStyle

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        let w = constraints.minWidth > 0 ? constraints.minWidth : (constraints.maxWidth.isFinite ? constraints.maxWidth : 0)
        let h = constraints.minHeight > 0 ? constraints.minHeight : (constraints.maxHeight.isFinite ? constraints.maxHeight : 0)
        let size = constraints.constrain(CGSize(width: w, height: h))
        return LayoutResult(
            frame: CGRect(origin: .zero, size: size),
            payload: _makeStyledBoxSpec(id: id, style: style)
        )
    }
}

#if canImport(CoreText)
/// 基于 CoreText 的纯值声明式文本视图：后台无锁测量，主线程零重复排版直接绘制 `TextLayoutArtifact`。
public struct Text: View, Sendable, _ViewLowering {
    public var spec: TextSpec
    public var color: ComposeColor
    public var accessibilityLabel: String?
    public var cache: TextLayoutCache?

    public init(
        _ spec: TextSpec,
        color: ComposeColor = .label,
        accessibilityLabel: String? = nil,
        cache: TextLayoutCache? = .shared
    ) {
        self.spec = spec
        self.color = color
        self.accessibilityLabel = accessibilityLabel
        self.cache = cache
    }

    public init(
        _ text: String,
        fontName: String? = nil,
        fontSize: CGFloat = 15,
        weight: FontWeight = .regular,
        design: FontDesign = .default,
        alignment: TextAlignment = .leading,
        lineSpacing: CGFloat = 0,
        minimumLineHeight: CGFloat? = nil,
        letterSpacing: CGFloat = 0,
        maxLines: Int = 0,
        truncationMode: TextTruncationMode = .tail,
        truncationToken: String = "\u{2026}",
        underline: Bool = false,
        strikethrough: Bool = false,
        color: ComposeColor = .label,
        accessibilityLabel: String? = nil,
        cache: TextLayoutCache? = .shared
    ) {
        self.spec = TextSpec(
            text,
            fontName: fontName,
            fontSize: fontSize,
            weight: weight,
            design: design,
            alignment: alignment,
            lineSpacing: lineSpacing,
            minimumLineHeight: minimumLineHeight,
            letterSpacing: letterSpacing,
            maxLines: maxLines,
            truncationMode: truncationMode,
            truncationToken: truncationToken,
            underline: underline,
            strikethrough: strikethrough
        )
        self.color = color
        self.accessibilityLabel = accessibilityLabel
        self.cache = cache
    }

    // MARK: 链式样式修饰（零包装节点，直接返回更新后的值类型 Text）

    public func font(
        size: CGFloat? = nil,
        weight: FontWeight? = nil,
        design: FontDesign? = nil,
        name: String? = nil
    ) -> Text {
        var copy = self
        if let size { copy.spec.fontSize = size }
        if let weight { copy.spec.weight = weight }
        if let design { copy.spec.design = design }
        if let name { copy.spec.fontName = name }
        return copy
    }

    public func fontWeight(_ weight: FontWeight) -> Text {
        var copy = self
        copy.spec.weight = weight
        return copy
    }

    public func foregroundColor(_ color: ComposeColor) -> Text {
        var copy = self
        copy.color = color
        return copy
    }

    public func lineLimit(_ maxLines: Int?) -> Text {
        var copy = self
        copy.spec.maxLines = max(0, maxLines ?? 0)
        return copy
    }

    public func lineSpacing(_ spacing: CGFloat) -> Text {
        var copy = self
        copy.spec.lineSpacing = spacing
        return copy
    }

    public func minimumLineHeight(_ height: CGFloat?) -> Text {
        var copy = self
        copy.spec.minimumLineHeight = height.flatMap { $0 > 0 ? $0 : nil }
        return copy
    }

    public func letterSpacing(_ spacing: CGFloat) -> Text {
        var copy = self
        copy.spec.letterSpacing = spacing
        return copy
    }

    public func multilineTextAlignment(_ alignment: TextAlignment) -> Text {
        var copy = self
        copy.spec.alignment = alignment
        return copy
    }

    public func truncationMode(_ mode: TextTruncationMode, token: String? = nil) -> Text {
        var copy = self
        copy.spec.truncationMode = mode
        if let token { copy.spec.truncationToken = token }
        return copy
    }

    public func underline(_ active: Bool = true) -> Text {
        var copy = self
        copy.spec.underline = active
        return copy
    }

    public func strikethrough(_ active: Bool = true) -> Text {
        var copy = self
        copy.spec.strikethrough = active
        return copy
    }

    public func accessibilityLabel(_ label: String?) -> Text {
        var copy = self
        copy.accessibilityLabel = label
        return copy
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _TextMountedLayout(
            id: id,
            spec: spec,
            color: color,
            accessibilityLabel: accessibilityLabel,
            cache: cache
        )
    }
}

private struct _TextStateKey: Hashable, Sendable {
    let spec: TextSpec
    let color: ComposeColor
    let accessibilityLabel: String?
    let width: CGFloat
    let height: CGFloat
}

private struct _TextMountedLayout: Layout, Sendable {
    let id: ViewID
    let spec: TextSpec
    let color: ComposeColor
    let accessibilityLabel: String?
    let cache: TextLayoutCache?

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = TextLayout(spec, cache: cache).layout(in: constraints)
        let artifact = r.payload
        let color = self.color
        let accessibilityLabel = self.accessibilityLabel
        let stateKey = AnyHashableSendable(_TextStateKey(
            spec: spec,
            color: color,
            accessibilityLabel: accessibilityLabel,
            width: r.frame.width,
            height: r.frame.height
        ))
        r.payload = MountSpec(
            id: id,
            reuseID: "ViewCompose.Text",
            stateKey: stateKey,
            make: { _makeCoreTextView() },
            update: { view, artifact in
                _updateCoreTextView(
                    view,
                    artifact: artifact as? TextLayoutArtifact,
                    color: color,
                    accessibilityLabel: accessibilityLabel
                )
            },
            onRecycle: { view in
                _recycleCoreTextView(view)
            },
            artifact: artifact
        )
        return r
    }
}

// MARK: - 4.1.5 内置富文本原语：RichText（多样式片段 + 跨行可点击链接 + 与卡片 .onTap 共存，零额外链接视图）

public struct RichText: View, Sendable, _ViewLowering {
    public var spec: RichTextSpec
    public var cache: RichTextLayoutCache?
    /// 统一覆盖全部链接的按下背景高亮色；`nil` 时使用各 `TextSpan` 自身的 `highlightColor`（或链接色派生高亮）。
    public var linkHighlightColor: ComposeColor?
    /// 统一覆盖全部链接的按下文字颜色；`nil` 时仅对单独设置了 `highlightedTextColor` 的片段触发按需重绘。
    public var linkHighlightedTextColor: ComposeColor?
    /// 链接按下高亮圆角半径（默认 4pt）。
    public var linkHighlightCornerRadius: CGFloat
    /// 链接按下高亮向外扩展边距（默认左右 2pt、上下 1pt，避免贴死文字边缘）。
    public var linkHighlightOutsets: EdgeInsets
    public var onLinkTap: (@MainActor @Sendable (String) -> Void)?
    /// 可选链接长按回调（如长按复制 URL / 提及菜单，复用宿主统一长按计时）。
    public var onLinkLongPress: (@MainActor @Sendable (String) -> Void)?

    public init(
        _ spec: RichTextSpec,
        cache: RichTextLayoutCache? = .shared,
        linkHighlightColor: ComposeColor? = nil,
        linkHighlightedTextColor: ComposeColor? = nil,
        linkHighlightCornerRadius: CGFloat = 4,
        linkHighlightOutsets: EdgeInsets = EdgeInsets(horizontal: 2, vertical: 1),
        onLinkTap: (@MainActor @Sendable (String) -> Void)? = nil,
        onLinkLongPress: (@MainActor @Sendable (String) -> Void)? = nil
    ) {
        self.spec = spec
        self.cache = cache
        self.linkHighlightColor = linkHighlightColor
        self.linkHighlightedTextColor = linkHighlightedTextColor
        self.linkHighlightCornerRadius = linkHighlightCornerRadius
        self.linkHighlightOutsets = linkHighlightOutsets
        self.onLinkTap = onLinkTap
        self.onLinkLongPress = onLinkLongPress
    }

    public init(
        spans: [TextSpan],
        defaultFontName: String? = nil,
        defaultFontSize: CGFloat = 15,
        defaultWeight: FontWeight = .regular,
        defaultDesign: FontDesign = .default,
        defaultColor: ComposeColor = .label,
        alignment: TextAlignment = .leading,
        lineSpacing: CGFloat = 0,
        minimumLineHeight: CGFloat? = nil,
        letterSpacing: CGFloat = 0,
        maxLines: Int = 0,
        truncationMode: TextTruncationMode = .tail,
        truncationToken: String = "\u{2026}",
        cache: RichTextLayoutCache? = .shared,
        linkHighlightColor: ComposeColor? = nil,
        linkHighlightedTextColor: ComposeColor? = nil,
        linkHighlightCornerRadius: CGFloat = 4,
        linkHighlightOutsets: EdgeInsets = EdgeInsets(horizontal: 2, vertical: 1),
        onLinkTap: (@MainActor @Sendable (String) -> Void)? = nil
    ) {
        self.spec = RichTextSpec(
            spans: spans,
            defaultFontName: defaultFontName,
            defaultFontSize: defaultFontSize,
            defaultWeight: defaultWeight,
            defaultDesign: defaultDesign,
            defaultColor: defaultColor,
            alignment: alignment,
            lineSpacing: lineSpacing,
            minimumLineHeight: minimumLineHeight,
            letterSpacing: letterSpacing,
            maxLines: maxLines,
            truncationMode: truncationMode,
            truncationToken: truncationToken
        )
        self.cache = cache
        self.linkHighlightColor = linkHighlightColor
        self.linkHighlightedTextColor = linkHighlightedTextColor
        self.linkHighlightCornerRadius = linkHighlightCornerRadius
        self.linkHighlightOutsets = linkHighlightOutsets
        self.onLinkTap = onLinkTap
    }

    public init(
        defaultFontName: String? = nil,
        defaultFontSize: CGFloat = 15,
        defaultWeight: FontWeight = .regular,
        defaultDesign: FontDesign = .default,
        defaultColor: ComposeColor = .label,
        alignment: TextAlignment = .leading,
        lineSpacing: CGFloat = 0,
        minimumLineHeight: CGFloat? = nil,
        letterSpacing: CGFloat = 0,
        maxLines: Int = 0,
        truncationMode: TextTruncationMode = .tail,
        truncationToken: String = "\u{2026}",
        cache: RichTextLayoutCache? = .shared,
        linkHighlightColor: ComposeColor? = nil,
        linkHighlightedTextColor: ComposeColor? = nil,
        linkHighlightCornerRadius: CGFloat = 4,
        linkHighlightOutsets: EdgeInsets = EdgeInsets(horizontal: 2, vertical: 1),
        onLinkTap: (@MainActor @Sendable (String) -> Void)? = nil,
        @TextSpanBuilder spans: () -> [TextSpan]
    ) {
        self.init(
            spans: spans(),
            defaultFontName: defaultFontName,
            defaultFontSize: defaultFontSize,
            defaultWeight: defaultWeight,
            defaultDesign: defaultDesign,
            defaultColor: defaultColor,
            alignment: alignment,
            lineSpacing: lineSpacing,
            minimumLineHeight: minimumLineHeight,
            letterSpacing: letterSpacing,
            maxLines: maxLines,
            truncationMode: truncationMode,
            truncationToken: truncationToken,
            cache: cache,
            linkHighlightColor: linkHighlightColor,
            linkHighlightedTextColor: linkHighlightedTextColor,
            linkHighlightCornerRadius: linkHighlightCornerRadius,
            linkHighlightOutsets: linkHighlightOutsets,
            onLinkTap: onLinkTap
        )
    }

    // MARK: 链式样式修饰（零包装节点，直接返回更新后的值类型 RichText）

    public func lineLimit(_ maxLines: Int?) -> RichText {
        var copy = self
        copy.spec.maxLines = max(0, maxLines ?? 0)
        return copy
    }

    public func lineSpacing(_ spacing: CGFloat) -> RichText {
        var copy = self
        copy.spec.lineSpacing = spacing
        return copy
    }

    public func minimumLineHeight(_ height: CGFloat?) -> RichText {
        var copy = self
        copy.spec.minimumLineHeight = height.flatMap { $0 > 0 ? $0 : nil }
        return copy
    }

    public func letterSpacing(_ spacing: CGFloat) -> RichText {
        var copy = self
        copy.spec.letterSpacing = spacing
        return copy
    }

    public func multilineTextAlignment(_ alignment: TextAlignment) -> RichText {
        var copy = self
        copy.spec.alignment = alignment
        return copy
    }

    public func truncationMode(_ mode: TextTruncationMode, token: String? = nil) -> RichText {
        var copy = self
        copy.spec.truncationMode = mode
        if let token { copy.spec.truncationToken = token }
        return copy
    }

    /// 配置发生截断时末行追加的自定义富文本尾标（如 `TextSpan("… ")` + `TextSpan.link("展开", target: "expand")`）。
    public func truncationToken(@TextSpanBuilder _ spans: () -> [TextSpan]) -> RichText {
        var copy = self
        copy.spec.truncationSpans = spans()
        return copy
    }

    /// 快捷配置“省略号 + 可点击展开尾标”（点击后通过 `onLinkTap(target)` 回调）。
    public func expandToken(
        _ label: String = "展开",
        prefix: String = "\u{2026} ",
        target: String = "expand",
        color: ComposeColor = 0x2563EB,
        weight: FontWeight = .semibold
    ) -> RichText {
        truncationToken {
            if !prefix.isEmpty {
                TextSpan(prefix, color: spec.defaultColor)
            }
            TextSpan.link(label, target: target, weight: weight, color: color)
        }
    }

    public func linkHighlight(
        color: ComposeColor? = nil,
        textColor: ComposeColor? = nil,
        cornerRadius: CGFloat? = nil,
        outsets: EdgeInsets? = nil
    ) -> RichText {
        var copy = self
        if let color { copy.linkHighlightColor = color }
        if let textColor { copy.linkHighlightedTextColor = textColor }
        if let cornerRadius { copy.linkHighlightCornerRadius = cornerRadius }
        if let outsets { copy.linkHighlightOutsets = outsets }
        return copy
    }

    public func onLinkLongPress(_ action: @escaping @MainActor @Sendable (String) -> Void) -> RichText {
        var copy = self
        copy.onLinkLongPress = action
        return copy
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _RichTextMountedLayout(
            id: id,
            spec: spec,
            cache: cache,
            linkHighlightColor: linkHighlightColor,
            linkHighlightedTextColor: linkHighlightedTextColor,
            linkHighlightCornerRadius: linkHighlightCornerRadius,
            linkHighlightOutsets: linkHighlightOutsets,
            onLinkTap: onLinkTap,
            onLinkLongPress: onLinkLongPress
        )
    }
}

private struct _RichTextStateKey: Hashable, Sendable {
    let spec: RichTextSpec
    let linkHighlightedTextColor: ComposeColor?
    let width: CGFloat
    let height: CGFloat
}

private struct _RichTextMountedLayout: Layout, Sendable {
    let id: ViewID
    let spec: RichTextSpec
    let cache: RichTextLayoutCache?
    let linkHighlightColor: ComposeColor?
    let linkHighlightedTextColor: ComposeColor?
    let linkHighlightCornerRadius: CGFloat
    let linkHighlightOutsets: EdgeInsets
    let onLinkTap: (@MainActor @Sendable (String) -> Void)?
    let onLinkLongPress: (@MainActor @Sendable (String) -> Void)?

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        let r = RichTextLayout(spec, cache: cache).layout(in: constraints)
        let artifact = r.payload as? RichTextLayoutArtifact
        let highlightTextOverride = self.linkHighlightedTextColor
        let stateKey = AnyHashableSendable(_RichTextStateKey(
            spec: spec,
            linkHighlightedTextColor: highlightTextOverride,
            width: r.frame.width,
            height: r.frame.height
        ))
        let mountSpec = MountSpec(
            id: id,
            reuseID: "ViewCompose.RichText",
            stateKey: stateKey,
            make: { _makeRichTextView() },
            update: { view, artifact in
                _updateRichTextView(
                    view,
                    artifact: artifact as? RichTextLayoutArtifact,
                    highlightedTextColorOverride: highlightTextOverride
                )
            },
            onRecycle: { view in
                _recycleRichTextView(view)
            },
            artifact: artifact
        )

        var linkChildren: [LayoutResult] = []
        if (onLinkTap != nil || onLinkLongPress != nil), let artifact, !artifact.linkTargets.isEmpty {
            let resolved = artifact.resolvedLinkRects(inWidth: r.frame.width)
            linkChildren.reserveCapacity(resolved.count)
            for (index, item) in resolved.enumerated() {
                let targetLink = item.target.link
                // 同一个跨行链接片段共享同一个 highlightGroupID，按下时整段多行联动高亮
                let groupID = "\(id.hashValue)-\(item.target.spanIndex)-\(targetLink)"
                let resolvedHighlightColor = linkHighlightColor ?? item.target.highlightColor
                let tapAction: (@MainActor @Sendable () -> Void)? = onLinkTap.map { handler in
                    { @MainActor @Sendable in handler(targetLink) }
                }
                let longPressAction: (@MainActor @Sendable () -> Void)? = onLinkLongPress.map { handler in
                    { @MainActor @Sendable in handler(targetLink) }
                }
                let tapSpec = _TapRegionSpec(
                    id: id.child(index),
                    cornerRadius: linkHighlightCornerRadius,
                    accessibilityLabel: item.target.accessibilityLabel ?? item.target.text,
                    highlightGroupID: groupID,
                    highlightColor: resolvedHighlightColor,
                    highlightOutsets: linkHighlightOutsets,
                    highlightTargetViewID: id,
                    highlightToken: AnyHashableSendable(item.target.spanIndex),
                    action: tapAction,
                    longPressAction: longPressAction
                )
                linkChildren.append(LayoutResult(frame: item.rect, payload: tapSpec))
            }
        }

        return LayoutResult(frame: r.frame, children: linkChildren, payload: mountSpec)
    }
}
#endif

// MARK: - 4.2 内置分割线原语：Divider（纯 CALayer、自动 1px 像素对齐、支持横/纵方向）

public enum DividerAxis: Hashable, Sendable {
    case horizontal
    case vertical
}

/// 轻量级分割线（走纯 `CALayer` 挂载，零 `UIView` 开销；`thickness == nil` 时按当前 `LayoutEnvironment.displayScale` 自动取 1 物理像素）。
public struct Divider: View, Sendable, _ViewLowering {
    public var axis: DividerAxis
    public var color: ComposeColor
    /// 线宽（pt）；`nil` 时按 `1 / LayoutEnvironment.current.displayScale` 自动像素对齐。
    public var thickness: CGFloat?

    public init(
        axis: DividerAxis = .horizontal,
        color: ComposeColor = .separator,
        thickness: CGFloat? = nil
    ) {
        self.axis = axis
        self.color = color
        self.thickness = thickness
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _DividerLayout(id: id, axis: axis, color: color, thickness: thickness)
    }
}

private struct _DividerLayout: Layout, Sendable {
    let id: ViewID
    let axis: DividerAxis
    let color: ComposeColor
    let thickness: CGFloat?

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        let scale = max(1, LayoutEnvironment.current.displayScale)
        let lineThickness = thickness ?? (1 / scale)
        let size: CGSize
        switch axis {
        case .horizontal:
            let w = constraints.minWidth > 0 ? constraints.minWidth : (constraints.maxWidth.isFinite ? constraints.maxWidth : 0)
            size = constraints.constrain(CGSize(width: w, height: lineThickness))
        case .vertical:
            let h = constraints.minHeight > 0 ? constraints.minHeight : (constraints.maxHeight.isFinite ? constraints.maxHeight : 0)
            size = constraints.constrain(CGSize(width: lineThickness, height: h))
        }
        return LayoutResult(
            frame: CGRect(origin: .zero, size: size),
            payload: _makeStyledBoxSpec(id: id, style: LayerStyle(fillColor: color))
        )
    }
}

// MARK: - 4.3 内置图像原语：Image（支持 SF Symbols / 资源名 / CGImage，支持圆角裁剪、Sendable + 自动复用 + 无障碍）

/// 线程安全的内存位图包装（以 `ObjectIdentifier` 与缩放比例作为等价/哈希键，零额外像素拷贝）。
public struct ComposeCGImage: Hashable, @unchecked Sendable {
    public let cgImage: CGImage
    public let scale: CGFloat

    public init(_ cgImage: CGImage, scale: CGFloat = 1) {
        self.cgImage = cgImage
        self.scale = max(1, scale)
    }

    public var pointSize: CGSize {
        CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)
    }

    public static func == (lhs: ComposeCGImage, rhs: ComposeCGImage) -> Bool {
        ObjectIdentifier(lhs.cgImage) == ObjectIdentifier(rhs.cgImage) && lhs.scale == rhs.scale
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(cgImage))
        hasher.combine(scale)
    }
}

public enum ImageSource: Hashable, Sendable {
    case system(name: String, pointSize: CGFloat = 17, weight: FontWeight = .regular)
    case named(String)
    case cgImage(ComposeCGImage)
}

public enum ImageContentMode: Hashable, Sendable {
    case scaleAspectFit
    case scaleAspectFill
    case center
}

public struct Image: View, Sendable, _ViewLowering, _CornerRadiusProviding {
    public var source: ImageSource
    public var tintColor: ComposeColor?
    public var contentMode: ImageContentMode
    public var cornerRadius: CGFloat
    public var borderColor: ComposeColor?
    public var borderWidth: CGFloat
    public var accessibilityLabel: String?

    var _resolvedCornerRadius: CGFloat { cornerRadius }

    public init(
        systemName: String,
        pointSize: CGFloat = 17,
        weight: FontWeight = .regular,
        tint: ComposeColor? = nil,
        contentMode: ImageContentMode = .scaleAspectFit,
        cornerRadius: CGFloat = 0,
        border: ComposeColor? = nil,
        borderWidth: CGFloat = 1,
        accessibilityLabel: String? = nil
    ) {
        self.source = .system(name: systemName, pointSize: pointSize, weight: weight)
        self.tintColor = tint
        self.contentMode = contentMode
        self.cornerRadius = max(0, cornerRadius)
        self.borderColor = border
        self.borderWidth = borderWidth
        self.accessibilityLabel = accessibilityLabel
    }

    public init(
        named name: String,
        tint: ComposeColor? = nil,
        contentMode: ImageContentMode = .scaleAspectFit,
        cornerRadius: CGFloat = 0,
        border: ComposeColor? = nil,
        borderWidth: CGFloat = 1,
        accessibilityLabel: String? = nil
    ) {
        self.source = .named(name)
        self.tintColor = tint
        self.contentMode = contentMode
        self.cornerRadius = max(0, cornerRadius)
        self.borderColor = border
        self.borderWidth = borderWidth
        self.accessibilityLabel = accessibilityLabel
    }

    public init(
        cgImage: CGImage,
        scale: CGFloat = 1,
        tint: ComposeColor? = nil,
        contentMode: ImageContentMode = .scaleAspectFit,
        cornerRadius: CGFloat = 0,
        border: ComposeColor? = nil,
        borderWidth: CGFloat = 1,
        accessibilityLabel: String? = nil
    ) {
        self.source = .cgImage(ComposeCGImage(cgImage, scale: scale))
        self.tintColor = tint
        self.contentMode = contentMode
        self.cornerRadius = max(0, cornerRadius)
        self.borderColor = border
        self.borderWidth = borderWidth
        self.accessibilityLabel = accessibilityLabel
    }

    // MARK: 链式样式修饰（零包装节点）

    public func tint(_ color: ComposeColor?) -> Image {
        var copy = self
        copy.tintColor = color
        return copy
    }

    public func contentMode(_ mode: ImageContentMode) -> Image {
        var copy = self
        copy.contentMode = mode
        return copy
    }

    public func cornerRadius(_ radius: CGFloat, border: ComposeColor? = nil, borderWidth: CGFloat = 1) -> Image {
        var copy = self
        copy.cornerRadius = max(0, radius)
        if let border {
            copy.borderColor = border
            copy.borderWidth = borderWidth
        }
        return copy
    }

    public func accessibilityLabel(_ label: String?) -> Image {
        var copy = self
        copy.accessibilityLabel = label
        return copy
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let defaultSize: CGSize = switch source {
        case .system(_, let pointSize, _):
            CGSize(width: ceil(pointSize * 1.35), height: ceil(pointSize * 1.35))
        case .named:
            CGSize(width: 24, height: 24)
        case .cgImage(let img):
            img.pointSize
        }
        let source = self.source
        let tintColor = self.tintColor
        let contentMode = self.contentMode
        let cornerRadius = self.cornerRadius
        let borderColor = self.borderColor
        let borderWidth = self.borderWidth
        let accessibilityLabel = self.accessibilityLabel
        let stateKey = AnyHashableSendable(_ImageStateKey(
            source: source,
            tintColor: tintColor,
            contentMode: contentMode,
            cornerRadius: cornerRadius,
            borderColor: borderColor,
            borderWidth: borderWidth,
            accessibilityLabel: accessibilityLabel
        ))
        let leaf = MountLeaf(
            measure: _ImageMeasure(defaultSize: defaultSize),
            reuseID: "ViewCompose.Image",
            stateKey: stateKey,
            make: { _makeImageView() },
            update: { view, _ in
                _updateImageView(
                    view,
                    source: source,
                    tintColor: tintColor,
                    contentMode: contentMode,
                    cornerRadius: cornerRadius,
                    borderColor: borderColor,
                    borderWidth: borderWidth,
                    accessibilityLabel: accessibilityLabel
                )
            },
            onRecycle: { view in
                _recycleImageView(view)
            }
        )
        return leaf._makeLayout(id: id)
    }
}

private struct _ImageStateKey: Hashable, Sendable {
    let source: ImageSource
    let tintColor: ComposeColor?
    let contentMode: ImageContentMode
    let cornerRadius: CGFloat
    let borderColor: ComposeColor?
    let borderWidth: CGFloat
    let accessibilityLabel: String?
}

private struct _ImageMeasure: Layout, Sendable {
    let defaultSize: CGSize
    func layout(in constraints: SizeConstraints) -> LayoutResult {
        let w = constraints.minWidth > 0 ? constraints.minWidth : defaultSize.width
        let h = constraints.minHeight > 0 ? constraints.minHeight : defaultSize.height
        return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: w, height: h))))
    }
}

// MARK: - 4.5 交互修饰器：TappableView（.onTap / .onLongPress，保持 Sendable、嵌套不遮挡、圆角高亮与无障碍）

public struct TappableView<Content: View>: View, _ViewLowering, _ExplicitViewID, _CornerRadiusProviding {
    public var content: Content
    public var cornerRadius: CGFloat?
    public var highlightColor: ComposeColor?
    public var accessibilityLabel: String?
    public var action: (@MainActor @Sendable () -> Void)?
    public var longPressAction: (@MainActor @Sendable () -> Void)?
    public var minimumLongPressDuration: TimeInterval

    var _resolvedCornerRadius: CGFloat {
        cornerRadius ?? (content as? any _CornerRadiusProviding)?._resolvedCornerRadius ?? 0
    }

    public init(
        content: Content,
        cornerRadius: CGFloat? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil,
        action: (@MainActor @Sendable () -> Void)? = nil,
        longPressAction: (@MainActor @Sendable () -> Void)? = nil,
        minimumLongPressDuration: TimeInterval = 0.45
    ) {
        self.content = content
        self.cornerRadius = cornerRadius
        self.highlightColor = highlightColor
        self.accessibilityLabel = accessibilityLabel
        self.action = action
        self.longPressAction = longPressAction
        self.minimumLongPressDuration = max(0.1, minimumLongPressDuration)
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(content, base: base)
    }

    func _makeLayout(id: ViewID) -> any Layout {
        return _TappableLayout(
            id: id,
            child: _lowerView(content, id: id.child(0)),
            cornerRadius: _resolvedCornerRadius,
            highlightColor: highlightColor,
            accessibilityLabel: accessibilityLabel,
            action: action,
            longPressAction: longPressAction,
            minimumLongPressDuration: minimumLongPressDuration
        )
    }
}

extension TappableView: Sendable where Content: Sendable {}

// MARK: - 4.6 轻量级声明式按钮：Button（纯 Sendable 组合原语，零额外 UIButton，走宿主统一 Hit-Test 与 CALayer 装饰）

public enum ButtonStyle: Hashable, Sendable {
    case plain
    case tinted(ComposeColor = 0x2563EB)
    case filled(ComposeColor = 0x2563EB, foreground: ComposeColor = 0xFFFFFF)
    case bordered(ComposeColor = .separator, fill: ComposeColor = .systemBackground)
}

/// 声明式按钮原语：底层复用 `BackgroundView`（纯 `CALayer`）与 `.onTap`（宿主统一命中），支持自定义内容与快捷文字构造。
public struct Button<Label: View>: View {
    public var style: ButtonStyle
    public var cornerRadius: CGFloat
    public var padding: EdgeInsets
    public var highlightColor: ComposeColor?
    public var accessibilityLabel: String?
    public var isEnabled: Bool
    public var action: @MainActor @Sendable () -> Void
    public var label: Label

    public init(
        style: ButtonStyle = .plain,
        cornerRadius: CGFloat = 10,
        padding: EdgeInsets = EdgeInsets(horizontal: 12, vertical: 8),
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil,
        isEnabled: Bool = true,
        action: @escaping @MainActor @Sendable () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.style = style
        self.cornerRadius = max(0, cornerRadius)
        self.padding = padding
        self.highlightColor = highlightColor
        self.accessibilityLabel = accessibilityLabel
        self.isEnabled = isEnabled
        self.action = action
        self.label = label()
    }

    public var body: some View {
        let baseContent = label.padding(padding)
        let styled = styledContent(baseContent)
        if isEnabled {
            styled.onTap(
                cornerRadius: cornerRadius,
                highlightColor: resolvedHighlightColor,
                accessibilityLabel: accessibilityLabel,
                action
            )
        } else {
            styled
        }
    }

    private var resolvedHighlightColor: ComposeColor? {
        if let highlightColor { return highlightColor }
        switch style {
        case .plain:
            return nil
        case .tinted(let accent):
            return accent.opacity(0.22)
        case .filled:
            return ComposeColor.rgba(0, 0, 0, 0.18)
        case .bordered:
            return nil
        }
    }

    @ViewBuilder
    private func styledContent<V: View>(_ content: V) -> some View {
        switch style {
        case .plain:
            content
        case .tinted(let accent):
            content.background(accent.opacity(isEnabled ? 0.14 : 0.06), cornerRadius: cornerRadius)
        case .filled(let fill, _):
            content.background(isEnabled ? fill : fill.opacity(0.45), cornerRadius: cornerRadius)
        case .bordered(let border, let fill):
            content.background(
                fill,
                cornerRadius: cornerRadius,
                border: border,
                alpha: isEnabled ? 1 : 0.5
            )
        }
    }
}

extension Button: Sendable where Label: Sendable {}

#if canImport(CoreText)
public extension Button where Label == Text {
    init(
        _ title: String,
        fontSize: CGFloat = 14,
        weight: FontWeight = .semibold,
        foregroundColor: ComposeColor? = nil,
        style: ButtonStyle = .filled(),
        cornerRadius: CGFloat = 10,
        padding: EdgeInsets = EdgeInsets(horizontal: 14, vertical: 8),
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil,
        isEnabled: Bool = true,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        let resolvedForeground: ComposeColor = {
            if let foregroundColor { return foregroundColor }
            switch style {
            case .plain: return 0x2563EB
            case .tinted(let accent): return accent
            case .filled(_, let fg): return fg
            case .bordered: return .label
            }
        }()
        let finalForeground = isEnabled ? resolvedForeground : resolvedForeground.opacity(0.55)
        self.init(
            style: style,
            cornerRadius: cornerRadius,
            padding: padding,
            highlightColor: highlightColor,
            accessibilityLabel: accessibilityLabel ?? title,
            isEnabled: isEnabled,
            action: action
        ) {
            Text(title, fontSize: fontSize, weight: weight, maxLines: 1, color: finalForeground)
        }
    }
}
#endif

private struct _TappableLayout: Layout, _TransparentLayoutWrapper {
    let id: ViewID
    let child: any Layout
    let cornerRadius: CGFloat
    let highlightColor: ComposeColor?
    let accessibilityLabel: String?
    let action: (@MainActor @Sendable () -> Void)?
    let longPressAction: (@MainActor @Sendable () -> Void)?
    let minimumLongPressDuration: TimeInterval

    var _wrappedLayout: any Layout { child }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = child.layout(in: constraints)
        r.frame.origin = .zero
        // 将命中区域挂在父节点 payload 上：前序遍历时外层在前、内层在后，
        // 宿主逆序命中天然保证内层 .onTap / .onLongPress 优先于外层，且零额外 UIView / NSView 开销。
        let tapSpec = _TapRegionSpec(
            id: id.branch(2),
            cornerRadius: cornerRadius,
            accessibilityLabel: accessibilityLabel,
            highlightColor: highlightColor,
            action: action,
            longPressAction: longPressAction,
            minimumLongPressDuration: minimumLongPressDuration
        )
        return LayoutResult(frame: CGRect(origin: .zero, size: r.frame.size), children: [r], payload: tapSpec)
    }
}

// MARK: - 5. View 链式修饰语法糖

public extension View {
    func viewID<K: Hashable>(_ key: K) -> IdentifiedView<K, Self> {
        IdentifiedView(key: key, content: self)
    }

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

    /// 为当前视图附加可穿透修饰器的自定义元数据，供父容器通过 `resolveLayoutData(_:on:)` 读取。
    func layoutData<K: LayoutDataKey>(_ key: K.Type, _ value: K.Value) -> LayoutData<K, Self> {
        LayoutData(key, value: value, child: self)
    }

    func layoutPriority(_ value: Double) -> LayoutPriority<Self> {
        LayoutPriority(value, child: self)
    }

    /// 指定当前视图在 `GridLayout` 中横向跨越的列数（默认 `1`）。
    func gridSpan(_ columns: Int) -> LayoutData<GridSpanKey, Self> {
        layoutData(GridSpanKey.self, max(1, columns))
    }

    /// 在当前视图上方叠加前景内容（如未读红点、角标、遮罩），不改变当前视图自身测量尺寸。
    func overlay<O: View>(
        alignment: Alignment = .center,
        @ViewBuilder _ content: () -> O
    ) -> OverlayView<Self, O> {
        OverlayView(alignment: alignment, content: self, overlay: content())
    }

    func background(
        _ color: ComposeColor,
        cornerRadius: CGFloat = 0,
        border: ComposeColor? = nil,
        borderWidth: CGFloat = 1,
        alpha: CGFloat = 1
    ) -> BackgroundView<Self> {
        BackgroundView(
            style: LayerStyle(
                fillColor: color,
                cornerRadius: cornerRadius,
                borderColor: border,
                borderWidth: borderWidth,
                alpha: alpha
            ),
            content: self
        )
    }

    func onTap(
        cornerRadius: CGFloat? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil,
        _ action: @escaping @MainActor @Sendable () -> Void
    ) -> TappableView<Self> {
        TappableView(
            content: self,
            cornerRadius: cornerRadius,
            highlightColor: highlightColor,
            accessibilityLabel: accessibilityLabel,
            action: action
        )
    }

    /// 宿主级统一长按交互（零额外手势/视图开销；与 `.onTap` 可任意顺序组合，长按触发后松手不会重复触发点击）。
    func onLongPress(
        minimumDuration: TimeInterval = 0.45,
        cornerRadius: CGFloat? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil,
        _ action: @escaping @MainActor @Sendable () -> Void
    ) -> TappableView<Self> {
        TappableView(
            content: self,
            cornerRadius: cornerRadius,
            highlightColor: highlightColor,
            accessibilityLabel: accessibilityLabel,
            action: nil,
            longPressAction: action,
            minimumLongPressDuration: minimumDuration
        )
    }
}

public extension TappableView {
    /// 与已存在的 `.onTap` 合并为同一命中区域，避免重复嵌套产生双份 tapRegion。
    func onLongPress(
        minimumDuration: TimeInterval = 0.45,
        _ action: @escaping @MainActor @Sendable () -> Void
    ) -> TappableView<Content> {
        var copy = self
        copy.longPressAction = action
        copy.minimumLongPressDuration = max(0.1, minimumDuration)
        return copy
    }

    /// 与已存在的 `.onLongPress` 合并为同一命中区域。
    func onTap(
        _ action: @escaping @MainActor @Sendable () -> Void
    ) -> TappableView<Content> {
        var copy = self
        copy.action = action
        return copy
    }
}

// MARK: - 6. 平台视图创建与更新（UIKit / AppKit）

#if canImport(UIKit)
import UIKit

@MainActor
private final class _CoreTextDisplayView: UIView {
    var artifact: TextLayoutArtifact? {
        didSet {
            syncAccessibility()
            setNeedsDisplay()
        }
    }
    var customAccessibilityLabel: String? {
        didSet {
            syncAccessibility()
        }
    }
    var textColor: UIColor = .label { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func syncAccessibility() {
        let resolvedLabel = customAccessibilityLabel ?? artifact?.text
        let hasLabel = !(resolvedLabel?.isEmpty ?? true)
        isAccessibilityElement = hasLabel
        accessibilityLabel = hasLabel ? resolvedLabel : nil
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let artifact else { return }
        let resolved = textColor.resolvedColor(with: traitCollection).cgColor
        artifact.draw(in: bounds, context: ctx, flipped: true, color: resolved)
    }
}

@MainActor
private final class _RichTextDisplayView: UIView, _HighlightStateReceiving {
    var artifact: RichTextLayoutArtifact? {
        didSet {
            highlightedSpanIndex = nil
            let text = artifact?.text ?? ""
            isAccessibilityElement = !text.isEmpty
            accessibilityLabel = text.isEmpty ? nil : text
            setNeedsDisplay()
        }
    }
    var highlightedTextColorOverride: ComposeColor?
    private var highlightedSpanIndex: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setActiveHighlight(token: AnyHashableSendable?) {
        let nextIndex = token?.base as? Int
        if let nextIndex {
            // 仅当该片段存在按下变字色需求时才触发重绘，否则保持零重绘快路径
            let needsColorChange = highlightedTextColorOverride != nil
                || (artifact?.hasHighlightedTextColor(forSpanIndex: nextIndex) ?? false)
            guard needsColorChange else {
                if highlightedSpanIndex != nil {
                    highlightedSpanIndex = nil
                    setNeedsDisplay()
                }
                return
            }
        }
        guard highlightedSpanIndex != nextIndex else { return }
        highlightedSpanIndex = nextIndex
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let artifact else { return }
        let traits = traitCollection
        artifact.draw(
            in: bounds,
            context: ctx,
            flipped: true,
            highlightedSpanIndex: highlightedSpanIndex,
            highlightedTextColorOverride: highlightedTextColorOverride
        ) { color in
            color.uiColor.resolvedColor(with: traits).cgColor
        }
    }
}

@MainActor
protocol _DynamicColorLayer: AnyObject {
    func applyDynamicColors(for traitCollection: UITraitCollection)
}

/// 纯 `CALayer` 样式盒（零 `UIView` 响应链开销，支持深浅色动态解析与 `ViewReusePool` 复用）。
@MainActor
private final class _StyledBoxLayer: CALayer, _DynamicColorLayer {
    var fillUIColor: UIColor?
    var borderUIColor: UIColor?
    var borderWidthValue: CGFloat = 0

    override func action(forKey event: String) -> (any CAAction)? {
        nil
    }

    func applyDynamicColors(for traitCollection: UITraitCollection) {
        backgroundColor = fillUIColor?.resolvedColor(with: traitCollection).cgColor
        borderColor = borderUIColor?.resolvedColor(with: traitCollection).cgColor
        borderWidth = borderUIColor != nil ? borderWidthValue : 0
    }
}

private func _makeStyledBoxSpec(id: ViewID, style: LayerStyle) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.StyledBox",
        stateKey: AnyHashableSendable(style),
        make: { _StyledBoxLayer() },
        update: { obj, _ in
            guard let layer = obj as? _StyledBoxLayer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            layer.fillUIColor = style.fillColor?.uiColor
            layer.borderUIColor = style.borderColor?.uiColor
            layer.borderWidthValue = style.borderWidth
            layer.cornerRadius = style.cornerRadius
            layer.opacity = Float(style.alpha)
            layer.applyDynamicColors(for: UITraitCollection.current)
        }
    )
}

@MainActor
private func _makeCoreTextView() -> AnyObject {
    _CoreTextDisplayView()
}

@MainActor
private func _updateCoreTextView(
    _ obj: AnyObject,
    artifact: TextLayoutArtifact?,
    color: ComposeColor,
    accessibilityLabel: String?
) {
    guard let v = obj as? _CoreTextDisplayView else { return }
    v.customAccessibilityLabel = accessibilityLabel
    v.artifact = artifact
    v.textColor = color.uiColor
}

@MainActor
private func _recycleCoreTextView(_ obj: AnyObject) {
    guard let v = obj as? _CoreTextDisplayView else { return }
    v.customAccessibilityLabel = nil
    v.artifact = nil
}

@MainActor
private func _makeRichTextView() -> AnyObject {
    _RichTextDisplayView()
}

@MainActor
private func _updateRichTextView(
    _ obj: AnyObject,
    artifact: RichTextLayoutArtifact?,
    highlightedTextColorOverride: ComposeColor?
) {
    guard let v = obj as? _RichTextDisplayView else { return }
    v.highlightedTextColorOverride = highlightedTextColorOverride
    v.artifact = artifact
}

@MainActor
private func _recycleRichTextView(_ obj: AnyObject) {
    guard let v = obj as? _RichTextDisplayView else { return }
    v.highlightedTextColorOverride = nil
    v.setActiveHighlight(token: nil)
    v.artifact = nil
}

@MainActor
private final class _ComposeImageView: UIImageView {
    var borderUIColor: UIColor?
    var borderWidthValue: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyDynamicBorderColor()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applyDynamicBorderColor() {
        layer.borderColor = borderUIColor?.resolvedColor(with: traitCollection).cgColor
        layer.borderWidth = borderUIColor != nil ? borderWidthValue : 0
    }
}

@MainActor
private func _makeImageView() -> AnyObject {
    _ComposeImageView(frame: .zero)
}

@MainActor
private func _updateImageView(
    _ obj: AnyObject,
    source: ImageSource,
    tintColor: ComposeColor?,
    contentMode: ImageContentMode,
    cornerRadius: CGFloat,
    borderColor: ComposeColor?,
    borderWidth: CGFloat,
    accessibilityLabel: String?
) {
    guard let iv = obj as? _ComposeImageView else { return }
    switch source {
    case .system(let name, let pointSize, let weight):
        let symWeight: UIImage.SymbolWeight = switch weight {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        }
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: symWeight)
        let img = UIImage(systemName: name, withConfiguration: config)
        iv.image = tintColor != nil ? img?.withRenderingMode(.alwaysTemplate) : img
    case .named(let name):
        let img = UIImage(named: name)
        iv.image = tintColor != nil ? img?.withRenderingMode(.alwaysTemplate) : img
    case .cgImage(let boxed):
        let img = UIImage(cgImage: boxed.cgImage, scale: boxed.scale, orientation: .up)
        iv.image = tintColor != nil ? img.withRenderingMode(.alwaysTemplate) : img
    }
    iv.tintColor = tintColor?.uiColor
    iv.contentMode = switch contentMode {
    case .scaleAspectFit: .scaleAspectFit
    case .scaleAspectFill: .scaleAspectFill
    case .center: .center
    }
    iv.layer.cornerRadius = cornerRadius
    iv.clipsToBounds = true
    iv.borderUIColor = borderColor?.uiColor
    iv.borderWidthValue = borderWidth
    iv.applyDynamicBorderColor()
    iv.isAccessibilityElement = accessibilityLabel != nil
    iv.accessibilityLabel = accessibilityLabel
    iv.accessibilityTraits = .image
}

@MainActor
private func _recycleImageView(_ obj: AnyObject) {
    guard let iv = obj as? _ComposeImageView else { return }
    iv.image = nil
    iv.borderUIColor = nil
    iv.layer.borderWidth = 0
    iv.layer.cornerRadius = 0
}

/// 泛型 UIKit 视图叶子：接入任意存量/自定义 `UIView`，享受 `ViewReusePool` 自动复用、`stateKey` 跳过更新与 `onRecycle` 生命周期清理。
public struct PlatformView<V: UIView, Measure: Layout>: View, _ViewLowering {
    public var reuseID: String?
    public var stateKey: AnyHashableSendable?
    public var measure: Measure
    public var make: @MainActor @Sendable () -> V
    public var update: @MainActor @Sendable (V, (any Sendable)?) -> Void
    public var onRecycle: (@MainActor @Sendable (V) -> Void)?

    public init(
        reuseID: String? = String(describing: V.self),
        stateKey: AnyHashableSendable? = nil,
        measure: Measure,
        make: @escaping @MainActor @Sendable () -> V,
        update: @escaping @MainActor @Sendable (V, (any Sendable)?) -> Void,
        onRecycle: (@MainActor @Sendable (V) -> Void)? = nil
    ) {
        self.reuseID = reuseID
        self.stateKey = stateKey
        self.measure = measure
        self.make = make
        self.update = update
        self.onRecycle = onRecycle
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let makeTyped = make
        let updateTyped = update
        let erasedRecycle: (@MainActor @Sendable (AnyObject) -> Void)? = onRecycle.map { callback in
            { @MainActor @Sendable obj in
                if let typed = obj as? V {
                    callback(typed)
                }
            }
        }
        return MountLeaf(
            measure: measure,
            reuseID: reuseID,
            stateKey: stateKey,
            make: { makeTyped() },
            update: { obj, artifact in
                if let typed = obj as? V {
                    updateTyped(typed, artifact)
                }
            },
            onRecycle: erasedRecycle
        )._makeLayout(id: id)
    }
}

extension PlatformView: Sendable where Measure: Sendable {}

/// 托管持久 UIKit 视图实例（如 `UITableView` / `UICollectionView` / `MKMapView`），不进入复用池，
/// 显式标记非 `Sendable` 以在编译期禁止跨线程传入 `AsyncLayoutScheduler`，需搭配同步求解使用。
public struct HostedView<V: UIView, Measure: Layout>: View, _ViewLowering {
    public let view: V
    public var measure: Measure
    public var update: (@MainActor @Sendable (V) -> Void)?

    public init(
        _ view: V,
        measure: Measure,
        update: (@MainActor @Sendable (V) -> Void)? = nil
    ) {
        self.view = view
        self.measure = measure
        self.update = update
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let hosted = view
        let onUpdate = update
        return MountLeaf(
            measure: measure,
            reuseID: nil,
            make: { hosted },
            update: { obj, _ in
                if let typed = obj as? V {
                    onUpdate?(typed)
                }
            }
        )._makeLayout(id: id)
    }
}

public extension HostedView where Measure == FlexibleSize {
    init(_ view: V, update: (@MainActor @Sendable (V) -> Void)? = nil) {
        self.init(view, measure: FlexibleSize(), update: update)
    }
}

@available(*, unavailable)
extension HostedView: Sendable {}

#elseif canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

@MainActor
private final class _CoreTextDisplayView: NSView {
    var artifact: TextLayoutArtifact? {
        didSet {
            syncAccessibility()
            needsDisplay = true
        }
    }
    var customAccessibilityLabel: String? {
        didSet {
            syncAccessibility()
        }
    }
    var textColor: NSColor = .labelColor { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func syncAccessibility() {
        let resolvedLabel = customAccessibilityLabel ?? artifact?.text
        let hasLabel = !(resolvedLabel?.isEmpty ?? true)
        setAccessibilityElement(hasLabel)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(hasLabel ? resolvedLabel : nil)
        setAccessibilityValue(artifact?.text)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let artifact else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            artifact.draw(in: bounds, context: ctx, flipped: true, color: textColor.cgColor)
        }
    }
}

@MainActor
private final class _RichTextDisplayView: NSView, _HighlightStateReceiving {
    var artifact: RichTextLayoutArtifact? {
        didSet {
            highlightedSpanIndex = nil
            setAccessibilityElement(!(artifact?.text.isEmpty ?? true))
            setAccessibilityRole(.staticText)
            setAccessibilityValue(artifact?.text)
            needsDisplay = true
        }
    }
    var highlightedTextColorOverride: ComposeColor?
    private var highlightedSpanIndex: Int?

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func setActiveHighlight(token: AnyHashableSendable?) {
        let nextIndex = token?.base as? Int
        if let nextIndex {
            let needsColorChange = highlightedTextColorOverride != nil
                || (artifact?.hasHighlightedTextColor(forSpanIndex: nextIndex) ?? false)
            guard needsColorChange else {
                if highlightedSpanIndex != nil {
                    highlightedSpanIndex = nil
                    needsDisplay = true
                }
                return
            }
        }
        guard highlightedSpanIndex != nextIndex else { return }
        highlightedSpanIndex = nextIndex
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let artifact else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            artifact.draw(
                in: bounds,
                context: ctx,
                flipped: true,
                highlightedSpanIndex: highlightedSpanIndex,
                highlightedTextColorOverride: highlightedTextColorOverride
            ) { color in
                color.nsColor.cgColor
            }
        }
    }
}

@MainActor
protocol _DynamicColorLayer: AnyObject {
    func applyDynamicColors(for appearance: NSAppearance)
}

/// 纯 `CALayer` 样式盒（零 `NSView` 响应链开销，支持深浅色动态解析与 `ViewReusePool` 复用）。
@MainActor
private final class _StyledBoxLayer: CALayer, _DynamicColorLayer {
    var fillNSColor: NSColor?
    var borderNSColor: NSColor?
    var borderWidthValue: CGFloat = 0

    override func action(forKey event: String) -> (any CAAction)? {
        nil
    }

    func applyDynamicColors(for appearance: NSAppearance) {
        appearance.performAsCurrentDrawingAppearance {
            backgroundColor = fillNSColor?.cgColor
            borderColor = borderNSColor?.cgColor
            borderWidth = borderNSColor != nil ? borderWidthValue : 0
        }
    }
}

private func _makeStyledBoxSpec(id: ViewID, style: LayerStyle) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.StyledBox",
        stateKey: AnyHashableSendable(style),
        make: { _StyledBoxLayer() },
        update: { obj, _ in
            guard let layer = obj as? _StyledBoxLayer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            layer.fillNSColor = style.fillColor?.nsColor
            layer.borderNSColor = style.borderColor?.nsColor
            layer.borderWidthValue = style.borderWidth
            layer.cornerRadius = style.cornerRadius
            layer.opacity = Float(style.alpha)
            layer.applyDynamicColors(for: NSAppearance.currentDrawing())
        }
    )
}

@MainActor
private func _makeCoreTextView() -> AnyObject {
    _CoreTextDisplayView()
}

@MainActor
private func _updateCoreTextView(
    _ obj: AnyObject,
    artifact: TextLayoutArtifact?,
    color: ComposeColor,
    accessibilityLabel: String?
) {
    guard let v = obj as? _CoreTextDisplayView else { return }
    v.customAccessibilityLabel = accessibilityLabel
    v.artifact = artifact
    v.textColor = color.nsColor
}

@MainActor
private func _recycleCoreTextView(_ obj: AnyObject) {
    guard let v = obj as? _CoreTextDisplayView else { return }
    v.customAccessibilityLabel = nil
    v.artifact = nil
}

@MainActor
private func _makeRichTextView() -> AnyObject {
    _RichTextDisplayView()
}

@MainActor
private func _updateRichTextView(
    _ obj: AnyObject,
    artifact: RichTextLayoutArtifact?,
    highlightedTextColorOverride: ComposeColor?
) {
    guard let v = obj as? _RichTextDisplayView else { return }
    v.highlightedTextColorOverride = highlightedTextColorOverride
    v.artifact = artifact
}

@MainActor
private func _recycleRichTextView(_ obj: AnyObject) {
    guard let v = obj as? _RichTextDisplayView else { return }
    v.highlightedTextColorOverride = nil
    v.setActiveHighlight(token: nil)
    v.artifact = nil
}

@MainActor
private final class _NonInteractiveImageView: NSImageView {
    var borderNSColor: NSColor?
    var borderWidthValue: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyDynamicBorderColor()
    }

    func applyDynamicBorderColor() {
        wantsLayer = true
        guard let layer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.borderColor = borderNSColor?.cgColor
            layer.borderWidth = borderNSColor != nil ? borderWidthValue : 0
        }
    }
}

@MainActor
private func _makeImageView() -> AnyObject {
    let iv = _NonInteractiveImageView(frame: .zero)
    iv.imageAlignment = .alignCenter
    return iv
}

@MainActor
private func _updateImageView(
    _ obj: AnyObject,
    source: ImageSource,
    tintColor: ComposeColor?,
    contentMode: ImageContentMode,
    cornerRadius: CGFloat,
    borderColor: ComposeColor?,
    borderWidth: CGFloat,
    accessibilityLabel: String?
) {
    guard let iv = obj as? _NonInteractiveImageView else { return }
    switch source {
    case .system(let name, let pointSize, let weight):
        let nsWeight: NSFont.Weight = switch weight {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: nsWeight)
        iv.image = NSImage(systemSymbolName: name, accessibilityDescription: accessibilityLabel)?.withSymbolConfiguration(config)
    case .named(let name):
        iv.image = NSImage(named: NSImage.Name(name))
    case .cgImage(let boxed):
        let img = NSImage(cgImage: boxed.cgImage, size: boxed.pointSize)
        img.isTemplate = tintColor != nil
        iv.image = img
    }
    iv.contentTintColor = tintColor?.nsColor
    iv.imageScaling = switch contentMode {
    case .scaleAspectFit: .scaleProportionallyUpOrDown
    case .scaleAspectFill: .scaleAxesIndependently
    case .center: .scaleNone
    }
    iv.wantsLayer = true
    iv.layer?.cornerRadius = cornerRadius
    iv.layer?.masksToBounds = cornerRadius > 0
    iv.borderNSColor = borderColor?.nsColor
    iv.borderWidthValue = borderWidth
    iv.applyDynamicBorderColor()
    iv.setAccessibilityElement(accessibilityLabel != nil)
    iv.setAccessibilityRole(.image)
    iv.setAccessibilityLabel(accessibilityLabel)
}

@MainActor
private func _recycleImageView(_ obj: AnyObject) {
    guard let iv = obj as? _NonInteractiveImageView else { return }
    iv.image = nil
    iv.borderNSColor = nil
    iv.layer?.borderWidth = 0
    iv.layer?.cornerRadius = 0
}

/// 泛型 AppKit 视图叶子：接入任意存量/自定义 `NSView`，享受 `ViewReusePool` 自动复用、`stateKey` 跳过更新与 `onRecycle` 生命周期清理。
public struct PlatformView<V: NSView, Measure: Layout>: View, _ViewLowering {
    public var reuseID: String?
    public var stateKey: AnyHashableSendable?
    public var measure: Measure
    public var make: @MainActor @Sendable () -> V
    public var update: @MainActor @Sendable (V, (any Sendable)?) -> Void
    public var onRecycle: (@MainActor @Sendable (V) -> Void)?

    public init(
        reuseID: String? = String(describing: V.self),
        stateKey: AnyHashableSendable? = nil,
        measure: Measure,
        make: @escaping @MainActor @Sendable () -> V,
        update: @escaping @MainActor @Sendable (V, (any Sendable)?) -> Void,
        onRecycle: (@MainActor @Sendable (V) -> Void)? = nil
    ) {
        self.reuseID = reuseID
        self.stateKey = stateKey
        self.measure = measure
        self.make = make
        self.update = update
        self.onRecycle = onRecycle
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let makeTyped = make
        let updateTyped = update
        let erasedRecycle: (@MainActor @Sendable (AnyObject) -> Void)? = onRecycle.map { callback in
            { @MainActor @Sendable obj in
                if let typed = obj as? V {
                    callback(typed)
                }
            }
        }
        return MountLeaf(
            measure: measure,
            reuseID: reuseID,
            stateKey: stateKey,
            make: { makeTyped() },
            update: { obj, artifact in
                if let typed = obj as? V {
                    updateTyped(typed, artifact)
                }
            },
            onRecycle: erasedRecycle
        )._makeLayout(id: id)
    }
}

extension PlatformView: Sendable where Measure: Sendable {}

/// 托管持久 AppKit 视图实例（如 `NSTableView` / `NSScrollView`），不进入复用池，
/// 显式标记非 `Sendable` 以在编译期禁止跨线程传入 `AsyncLayoutScheduler`，需搭配同步求解使用。
public struct HostedView<V: NSView, Measure: Layout>: View, _ViewLowering {
    public let view: V
    public var measure: Measure
    public var update: (@MainActor @Sendable (V) -> Void)?

    public init(
        _ view: V,
        measure: Measure,
        update: (@MainActor @Sendable (V) -> Void)? = nil
    ) {
        self.view = view
        self.measure = measure
        self.update = update
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let hosted = view
        let onUpdate = update
        return MountLeaf(
            measure: measure,
            reuseID: nil,
            make: { hosted },
            update: { obj, _ in
                if let typed = obj as? V {
                    onUpdate?(typed)
                }
            }
        )._makeLayout(id: id)
    }
}

public extension HostedView where Measure == FlexibleSize {
    init(_ view: V, update: (@MainActor @Sendable (V) -> Void)? = nil) {
        self.init(view, measure: FlexibleSize(), update: update)
    }
}

@available(*, unavailable)
extension HostedView: Sendable {}
#endif
