import CoreGraphics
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
    public var cache: TextLayoutCache?

    public init(
        _ text: String,
        fontName: String? = nil,
        fontSize: CGFloat = 15,
        weight: FontWeight = .regular,
        design: FontDesign = .default,
        alignment: TextAlignment = .leading,
        lineSpacing: CGFloat = 0,
        maxLines: Int = 0,
        color: ComposeColor = .label,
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
            maxLines: maxLines
        )
        self.color = color
        self.cache = cache
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _TextMountedLayout(id: id, spec: spec, color: color, cache: cache)
    }
}

private struct _TextStateKey: Hashable, Sendable {
    let spec: TextSpec
    let color: ComposeColor
    let width: CGFloat
    let height: CGFloat
}

private struct _TextMountedLayout: Layout, Sendable {
    let id: ViewID
    let spec: TextSpec
    let color: ComposeColor
    let cache: TextLayoutCache?

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = TextLayout(spec, cache: cache).layout(in: constraints)
        let artifact = r.payload
        let color = self.color
        let stateKey = AnyHashableSendable(_TextStateKey(spec: spec, color: color, width: r.frame.width, height: r.frame.height))
        r.payload = MountSpec(
            id: id,
            reuseID: "ViewCompose.Text",
            stateKey: stateKey,
            make: { _makeCoreTextView() },
            update: { view, artifact in
                _updateCoreTextView(view, artifact: artifact as? TextLayoutArtifact, color: color)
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
    /// 链接按下高亮圆角半径（默认 4pt）。
    public var linkHighlightCornerRadius: CGFloat
    /// 链接按下高亮向外扩展边距（默认左右 2pt、上下 1pt，避免贴死文字边缘）。
    public var linkHighlightOutsets: EdgeInsets
    public var onLinkTap: (@MainActor @Sendable (String) -> Void)?

    public init(
        _ spec: RichTextSpec,
        cache: RichTextLayoutCache? = .shared,
        linkHighlightColor: ComposeColor? = nil,
        linkHighlightCornerRadius: CGFloat = 4,
        linkHighlightOutsets: EdgeInsets = EdgeInsets(horizontal: 2, vertical: 1),
        onLinkTap: (@MainActor @Sendable (String) -> Void)? = nil
    ) {
        self.spec = spec
        self.cache = cache
        self.linkHighlightColor = linkHighlightColor
        self.linkHighlightCornerRadius = linkHighlightCornerRadius
        self.linkHighlightOutsets = linkHighlightOutsets
        self.onLinkTap = onLinkTap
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
        maxLines: Int = 0,
        cache: RichTextLayoutCache? = .shared,
        linkHighlightColor: ComposeColor? = nil,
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
            maxLines: maxLines
        )
        self.cache = cache
        self.linkHighlightColor = linkHighlightColor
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
        maxLines: Int = 0,
        cache: RichTextLayoutCache? = .shared,
        linkHighlightColor: ComposeColor? = nil,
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
            maxLines: maxLines,
            cache: cache,
            linkHighlightColor: linkHighlightColor,
            linkHighlightCornerRadius: linkHighlightCornerRadius,
            linkHighlightOutsets: linkHighlightOutsets,
            onLinkTap: onLinkTap
        )
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _RichTextMountedLayout(
            id: id,
            spec: spec,
            cache: cache,
            linkHighlightColor: linkHighlightColor,
            linkHighlightCornerRadius: linkHighlightCornerRadius,
            linkHighlightOutsets: linkHighlightOutsets,
            onLinkTap: onLinkTap
        )
    }
}

private struct _RichTextStateKey: Hashable, Sendable {
    let spec: RichTextSpec
    let width: CGFloat
    let height: CGFloat
}

private struct _RichTextMountedLayout: Layout, Sendable {
    let id: ViewID
    let spec: RichTextSpec
    let cache: RichTextLayoutCache?
    let linkHighlightColor: ComposeColor?
    let linkHighlightCornerRadius: CGFloat
    let linkHighlightOutsets: EdgeInsets
    let onLinkTap: (@MainActor @Sendable (String) -> Void)?

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        let r = RichTextLayout(spec, cache: cache).layout(in: constraints)
        let artifact = r.payload as? RichTextLayoutArtifact
        let stateKey = AnyHashableSendable(_RichTextStateKey(spec: spec, width: r.frame.width, height: r.frame.height))
        let mountSpec = MountSpec(
            id: id,
            reuseID: "ViewCompose.RichText",
            stateKey: stateKey,
            make: { _makeRichTextView() },
            update: { view, artifact in
                _updateRichTextView(view, artifact: artifact as? RichTextLayoutArtifact)
            },
            artifact: artifact
        )

        var linkChildren: [LayoutResult] = []
        if let onLinkTap, let artifact, !artifact.linkTargets.isEmpty {
            let resolved = artifact.resolvedLinkRects(inWidth: r.frame.width)
            linkChildren.reserveCapacity(resolved.count)
            for (index, item) in resolved.enumerated() {
                let targetLink = item.target.link
                // 同一个跨行链接片段共享同一个 highlightGroupID，按下时整段多行联动高亮
                let groupID = "\(id.hashValue)-\(item.target.spanIndex)-\(targetLink)"
                let resolvedHighlightColor = linkHighlightColor ?? item.target.highlightColor
                let tapSpec = _TapRegionSpec(
                    id: id.child(index),
                    cornerRadius: linkHighlightCornerRadius,
                    accessibilityLabel: item.target.accessibilityLabel ?? item.target.text,
                    highlightGroupID: groupID,
                    highlightColor: resolvedHighlightColor,
                    highlightOutsets: linkHighlightOutsets,
                    action: { onLinkTap(targetLink) }
                )
                linkChildren.append(LayoutResult(frame: item.rect, payload: tapSpec))
            }
        }

        return LayoutResult(frame: r.frame, children: linkChildren, payload: mountSpec)
    }
}
#endif

// MARK: - 4.2 内置图像原语：Image（支持 SF Symbols 与资源名，Sendable + 自动复用 + 无障碍）

public enum ImageSource: Hashable, Sendable {
    case system(name: String, pointSize: CGFloat = 17, weight: FontWeight = .regular)
    case named(String)
}

public enum ImageContentMode: Hashable, Sendable {
    case scaleAspectFit
    case scaleAspectFill
    case center
}

public struct Image: View, Sendable, _ViewLowering {
    public var source: ImageSource
    public var tintColor: ComposeColor?
    public var contentMode: ImageContentMode
    public var accessibilityLabel: String?

    public init(
        systemName: String,
        pointSize: CGFloat = 17,
        weight: FontWeight = .regular,
        tint: ComposeColor? = nil,
        contentMode: ImageContentMode = .scaleAspectFit,
        accessibilityLabel: String? = nil
    ) {
        self.source = .system(name: systemName, pointSize: pointSize, weight: weight)
        self.tintColor = tint
        self.contentMode = contentMode
        self.accessibilityLabel = accessibilityLabel
    }

    public init(
        named name: String,
        tint: ComposeColor? = nil,
        contentMode: ImageContentMode = .scaleAspectFit,
        accessibilityLabel: String? = nil
    ) {
        self.source = .named(name)
        self.tintColor = tint
        self.contentMode = contentMode
        self.accessibilityLabel = accessibilityLabel
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let defaultSide: CGFloat = switch source {
        case .system(_, let pointSize, _): ceil(pointSize * 1.35)
        case .named: 24
        }
        let source = self.source
        let tintColor = self.tintColor
        let contentMode = self.contentMode
        let accessibilityLabel = self.accessibilityLabel
        let stateKey = AnyHashableSendable(_ImageStateKey(
            source: source,
            tintColor: tintColor,
            contentMode: contentMode,
            accessibilityLabel: accessibilityLabel
        ))
        let leaf = MountLeaf(
            measure: _ImageMeasure(defaultSize: CGSize(width: defaultSide, height: defaultSide)),
            reuseID: "ViewCompose.Image",
            stateKey: stateKey,
            make: { _makeImageView() },
            update: { view, _ in
                _updateImageView(
                    view,
                    source: source,
                    tintColor: tintColor,
                    contentMode: contentMode,
                    accessibilityLabel: accessibilityLabel
                )
            }
        )
        return leaf._makeLayout(id: id)
    }
}

private struct _ImageStateKey: Hashable, Sendable {
    let source: ImageSource
    let tintColor: ComposeColor?
    let contentMode: ImageContentMode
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

// MARK: - 4.5 交互修饰器：TappableView（.onTap，保持 Sendable、嵌套不遮挡、圆角高亮与无障碍）

public struct TappableView<Content: View>: View, _ViewLowering, _ExplicitViewID {
    public var content: Content
    public var cornerRadius: CGFloat?
    public var highlightColor: ComposeColor?
    public var accessibilityLabel: String?
    public var action: @MainActor @Sendable () -> Void

    public init(
        content: Content,
        cornerRadius: CGFloat? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        self.content = content
        self.cornerRadius = cornerRadius
        self.highlightColor = highlightColor
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    func _resolveExplicitViewID(base: ViewID) -> ViewID? {
        ViewCompose._resolveExplicitViewID(content, base: base)
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let resolvedCornerRadius = cornerRadius ?? (content as? any _CornerRadiusProviding)?._resolvedCornerRadius ?? 0
        return _TappableLayout(
            id: id,
            child: _lowerView(content, id: id.child(0)),
            cornerRadius: resolvedCornerRadius,
            highlightColor: highlightColor,
            accessibilityLabel: accessibilityLabel,
            action: action
        )
    }
}

extension TappableView: Sendable where Content: Sendable {}

private struct _TappableLayout: Layout, _TransparentLayoutWrapper {
    let id: ViewID
    let child: any Layout
    let cornerRadius: CGFloat
    let highlightColor: ComposeColor?
    let accessibilityLabel: String?
    let action: @MainActor @Sendable () -> Void

    var _wrappedLayout: any Layout { child }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = child.layout(in: constraints)
        r.frame.origin = .zero
        // 将命中区域挂在父节点 payload 上：前序遍历时外层在前、内层在后，
        // 宿主逆序命中天然保证内层 .onTap 优先于外层，且零额外 UIView / NSView 开销。
        let tapSpec = _TapRegionSpec(
            id: id.branch(2),
            cornerRadius: cornerRadius,
            accessibilityLabel: accessibilityLabel,
            highlightColor: highlightColor,
            action: action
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

    func padding(_ insets: EdgeInsets) -> Padding<Self> {
        Padding(insets: insets, child: self)
    }

    func size(width: CGFloat? = nil, height: CGFloat? = nil) -> Sized<Self> {
        Sized(width: width, height: height, child: self)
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
}

// MARK: - 6. 平台视图创建与更新（UIKit / AppKit）

#if canImport(UIKit)
import UIKit

@MainActor
private final class _CoreTextDisplayView: UIView {
    var artifact: TextLayoutArtifact? {
        didSet {
            let text = artifact?.text ?? ""
            isAccessibilityElement = !text.isEmpty
            accessibilityLabel = text.isEmpty ? nil : text
            setNeedsDisplay()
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

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let artifact else { return }
        let resolved = textColor.resolvedColor(with: traitCollection).cgColor
        artifact.draw(in: bounds, context: ctx, flipped: true, color: resolved)
    }
}

@MainActor
private final class _RichTextDisplayView: UIView {
    var artifact: RichTextLayoutArtifact? {
        didSet {
            let text = artifact?.text ?? ""
            isAccessibilityElement = !text.isEmpty
            accessibilityLabel = text.isEmpty ? nil : text
            setNeedsDisplay()
        }
    }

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

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let artifact else { return }
        let traits = traitCollection
        artifact.draw(in: bounds, context: ctx, flipped: true) { color in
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
private func _updateCoreTextView(_ obj: AnyObject, artifact: TextLayoutArtifact?, color: ComposeColor) {
    guard let v = obj as? _CoreTextDisplayView else { return }
    v.artifact = artifact
    v.textColor = color.uiColor
}

@MainActor
private func _makeRichTextView() -> AnyObject {
    _RichTextDisplayView()
}

@MainActor
private func _updateRichTextView(_ obj: AnyObject, artifact: RichTextLayoutArtifact?) {
    guard let v = obj as? _RichTextDisplayView else { return }
    v.artifact = artifact
}

@MainActor
private func _makeImageView() -> AnyObject {
    let iv = UIImageView()
    iv.isUserInteractionEnabled = false
    iv.clipsToBounds = true
    return iv
}

@MainActor
private func _updateImageView(
    _ obj: AnyObject,
    source: ImageSource,
    tintColor: ComposeColor?,
    contentMode: ImageContentMode,
    accessibilityLabel: String?
) {
    guard let iv = obj as? UIImageView else { return }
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
    }
    iv.tintColor = tintColor?.uiColor
    iv.contentMode = switch contentMode {
    case .scaleAspectFit: .scaleAspectFit
    case .scaleAspectFill: .scaleAspectFill
    case .center: .center
    }
    iv.isAccessibilityElement = accessibilityLabel != nil
    iv.accessibilityLabel = accessibilityLabel
    iv.accessibilityTraits = .image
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
            setAccessibilityElement(!(artifact?.text.isEmpty ?? true))
            setAccessibilityRole(.staticText)
            setAccessibilityValue(artifact?.text)
            needsDisplay = true
        }
    }
    var textColor: NSColor = .labelColor { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let artifact else { return }
        artifact.draw(in: bounds, context: ctx, flipped: true, color: textColor.cgColor)
    }
}

@MainActor
private final class _RichTextDisplayView: NSView {
    var artifact: RichTextLayoutArtifact? {
        didSet {
            setAccessibilityElement(!(artifact?.text.isEmpty ?? true))
            setAccessibilityRole(.staticText)
            setAccessibilityValue(artifact?.text)
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let artifact else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            artifact.draw(in: bounds, context: ctx, flipped: true) { color in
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
private func _updateCoreTextView(_ obj: AnyObject, artifact: TextLayoutArtifact?, color: ComposeColor) {
    guard let v = obj as? _CoreTextDisplayView else { return }
    v.artifact = artifact
    v.textColor = color.nsColor
}

@MainActor
private func _makeRichTextView() -> AnyObject {
    _RichTextDisplayView()
}

@MainActor
private func _updateRichTextView(_ obj: AnyObject, artifact: RichTextLayoutArtifact?) {
    guard let v = obj as? _RichTextDisplayView else { return }
    v.artifact = artifact
}

@MainActor
private final class _NonInteractiveImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor
private func _makeImageView() -> AnyObject {
    let iv = _NonInteractiveImageView()
    iv.imageAlignment = .alignCenter
    return iv
}

@MainActor
private func _updateImageView(
    _ obj: AnyObject,
    source: ImageSource,
    tintColor: ComposeColor?,
    contentMode: ImageContentMode,
    accessibilityLabel: String?
) {
    guard let iv = obj as? NSImageView else { return }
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
    }
    iv.contentTintColor = tintColor?.nsColor
    iv.imageScaling = switch contentMode {
    case .scaleAspectFit: .scaleProportionallyUpOrDown
    case .scaleAspectFill: .scaleAxesIndependently
    case .center: .scaleNone
    }
    iv.setAccessibilityElement(accessibilityLabel != nil)
    iv.setAccessibilityRole(.image)
    iv.setAccessibilityLabel(accessibilityLabel)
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
