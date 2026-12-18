import CoreGraphics
import LayoutCore

// MARK: - 1. 通用叶子原语：MountLeaf（正交组合几何 Measure 与渲染蓝图 MountSpec）

public struct MountLeaf<Measure: Layout>: View, _ViewLowering {
    public var measure: Measure
    public var reuseID: String
    public var make: @MainActor @Sendable () -> AnyObject
    public var update: @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void

    public init(
        measure: Measure,
        reuseID: String,
        make: @escaping @MainActor @Sendable () -> AnyObject,
        update: @escaping @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void
    ) {
        self.measure = measure
        self.reuseID = reuseID
        self.make = make
        self.update = update
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _MountedLeafLayout(id: id, measure: measure, reuseID: reuseID, make: make, update: update)
    }
}

extension MountLeaf: Sendable where Measure: Sendable {}

private struct _MountedLeafLayout<Measure: Layout>: Layout {
    let id: ViewID
    let measure: Measure
    let reuseID: String
    let make: @MainActor @Sendable () -> AnyObject
    let update: @MainActor @Sendable (AnyObject, (any Sendable)?) -> Void

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = measure.layout(in: constraints)
        let artifact = r.payload // 保留几何阶段产物（如 TextLayoutArtifact），绝不丢失
        r.payload = MountSpec(id: id, reuseID: reuseID, make: make, update: update, artifact: artifact)
        return r
    }
}

// MARK: - 2. 现有布局容器零重写桥接为 View（复用同一套 Layout 单遍算法）

extension Spacer: View, _ViewLowering {
    func _makeLayout(id: ViewID) -> any Layout { self }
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

    @_disfavoredOverload
    public init(
        fillColor: UInt32? = nil,
        cornerRadius: CGFloat = 0,
        borderColor: UInt32? = nil,
        borderWidth: CGFloat = 1,
        alpha: CGFloat = 1
    ) {
        self.init(
            fillColor: fillColor.map { .hex($0) },
            cornerRadius: cornerRadius,
            borderColor: borderColor.map { .hex($0) },
            borderWidth: borderWidth,
            alpha: alpha
        )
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

    @_disfavoredOverload
    public init(
        _ color: UInt32,
        cornerRadius: CGFloat = 0,
        border: UInt32? = nil,
        borderWidth: CGFloat = 1,
        alpha: CGFloat = 1
    ) {
        self.init(
            .hex(color),
            cornerRadius: cornerRadius,
            border: border.map { .hex($0) },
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

    @_disfavoredOverload
    public init(
        _ text: String,
        fontName: String? = nil,
        fontSize: CGFloat = 15,
        weight: FontWeight = .regular,
        design: FontDesign = .default,
        alignment: TextAlignment = .leading,
        lineSpacing: CGFloat = 0,
        maxLines: Int = 0,
        color: UInt32,
        cache: TextLayoutCache? = .shared
    ) {
        self.init(
            text,
            fontName: fontName,
            fontSize: fontSize,
            weight: weight,
            design: design,
            alignment: alignment,
            lineSpacing: lineSpacing,
            maxLines: maxLines,
            color: .hex(color),
            cache: cache
        )
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let color = self.color
        let leaf = MountLeaf(
            measure: TextLayout(spec, cache: cache),
            reuseID: "ViewCompose.Text",
            make: { _makeCoreTextView() },
            update: { view, artifact in
                _updateCoreTextView(view, artifact: artifact as? TextLayoutArtifact, color: color)
            }
        )
        return leaf._makeLayout(id: id)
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
        let leaf = MountLeaf(
            measure: _ImageMeasure(defaultSize: CGSize(width: defaultSide, height: defaultSide)),
            reuseID: "ViewCompose.Image",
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
    public var accessibilityLabel: String?
    public var action: @MainActor @Sendable () -> Void

    public init(
        content: Content,
        cornerRadius: CGFloat? = nil,
        accessibilityLabel: String? = nil,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        self.content = content
        self.cornerRadius = cornerRadius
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
    let accessibilityLabel: String?
    let action: @MainActor @Sendable () -> Void

    var _wrappedLayout: any Layout { child }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = child.layout(in: constraints)
        r.frame.origin = .zero
        let highlightLink = _TapHighlightLink()
        // 点击命中层置于子节点之下：装饰性子视图不拦截事件，内层嵌套 .onTap 或原生按钮天然优先命中；
        // 高亮反馈层置于子节点之上且不拦截事件，确保不透明背景之上仍可见圆角按下态。
        let tapChild = LayoutResult(
            frame: CGRect(origin: .zero, size: r.frame.size),
            payload: _makeTapControlSpec(
                id: id.branch(2),
                cornerRadius: cornerRadius,
                accessibilityLabel: accessibilityLabel,
                highlightLink: highlightLink,
                action: action
            )
        )
        let highlightChild = LayoutResult(
            frame: CGRect(origin: .zero, size: r.frame.size),
            payload: _makeTapHighlightSpec(
                id: id.branch(3),
                cornerRadius: cornerRadius,
                highlightLink: highlightLink
            )
        )
        return LayoutResult(frame: CGRect(origin: .zero, size: r.frame.size), children: [tapChild, r, highlightChild])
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

    @_disfavoredOverload
    func background(
        _ color: UInt32,
        cornerRadius: CGFloat = 0,
        border: UInt32? = nil,
        borderWidth: CGFloat = 1,
        alpha: CGFloat = 1
    ) -> BackgroundView<Self> {
        background(
            .hex(color),
            cornerRadius: cornerRadius,
            border: border.map { .hex($0) },
            borderWidth: borderWidth,
            alpha: alpha
        )
    }

    func onTap(
        cornerRadius: CGFloat? = nil,
        accessibilityLabel: String? = nil,
        _ action: @escaping @MainActor @Sendable () -> Void
    ) -> TappableView<Self> {
        TappableView(content: self, cornerRadius: cornerRadius, accessibilityLabel: accessibilityLabel, action: action)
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
private final class _StyledBoxView: UIView {
    var borderColorValue: UIColor? {
        didSet { updateBorderColor() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.updateBorderColor()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func updateBorderColor() {
        layer.borderColor = borderColorValue?.resolvedColor(with: traitCollection).cgColor
    }
}

private func _makeStyledBoxSpec(id: ViewID, style: LayerStyle) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.StyledBox",
        make: { _StyledBoxView() },
        update: { obj, _ in
            guard let v = obj as? _StyledBoxView else { return }
            v.backgroundColor = style.fillColor?.uiColor ?? .clear
            v.layer.cornerRadius = style.cornerRadius
            v.borderColorValue = style.borderColor?.uiColor
            v.layer.borderWidth = style.borderColor != nil ? style.borderWidth : 0
            v.alpha = style.alpha
        }
    )
}

private final class _TapHighlightLink: @unchecked Sendable {
    @MainActor weak var overlay: _TapHighlightOverlay?
}

@MainActor
private final class _TapHighlightOverlay: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setHighlighted(_ highlighted: Bool) {
        backgroundColor = highlighted ? UIColor.black.withAlphaComponent(0.08) : .clear
    }
}

private func _makeTapHighlightSpec(
    id: ViewID,
    cornerRadius: CGFloat,
    highlightLink: _TapHighlightLink
) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.TapHighlight",
        make: { _TapHighlightOverlay() },
        update: { obj, _ in
            guard let overlay = obj as? _TapHighlightOverlay else { return }
            overlay.layer.cornerRadius = cornerRadius
            overlay.clipsToBounds = cornerRadius > 0
            overlay.setHighlighted(false)
            highlightLink.overlay = overlay
        }
    )
}

@MainActor
private final class _TapControl: UIControl {
    var onTap: (@MainActor @Sendable () -> Void)?
    var highlightLink: _TapHighlightLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        accessibilityTraits = .button
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        didSet {
            highlightLink?.overlay?.setHighlighted(isHighlighted)
        }
    }

    @objc private func handleTap() {
        onTap?()
    }
}

private func _makeTapControlSpec(
    id: ViewID,
    cornerRadius: CGFloat,
    accessibilityLabel: String?,
    highlightLink: _TapHighlightLink,
    action: @escaping @MainActor @Sendable () -> Void
) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.TapControl",
        make: { _TapControl() },
        update: { obj, _ in
            guard let control = obj as? _TapControl else { return }
            control.layer.cornerRadius = cornerRadius
            control.clipsToBounds = cornerRadius > 0
            control.isAccessibilityElement = accessibilityLabel != nil
            control.accessibilityLabel = accessibilityLabel
            control.highlightLink = highlightLink
            control.isHighlighted = false
            control.onTap = action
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

/// 泛型 UIKit 视图叶子：接入任意存量/自定义 `UIView`，享受 `ViewReusePool` 自动复用。
public struct PlatformView<V: UIView, Measure: Layout>: View, _ViewLowering {
    public var reuseID: String
    public var measure: Measure
    public var make: @MainActor @Sendable () -> V
    public var update: @MainActor @Sendable (V, (any Sendable)?) -> Void

    public init(
        reuseID: String = String(describing: V.self),
        measure: Measure,
        make: @escaping @MainActor @Sendable () -> V,
        update: @escaping @MainActor @Sendable (V, (any Sendable)?) -> Void
    ) {
        self.reuseID = reuseID
        self.measure = measure
        self.make = make
        self.update = update
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let makeTyped = make
        let updateTyped = update
        return MountLeaf(
            measure: measure,
            reuseID: reuseID,
            make: { makeTyped() },
            update: { obj, artifact in
                if let typed = obj as? V {
                    updateTyped(typed, artifact)
                }
            }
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
            reuseID: "",
            make: { hosted },
            update: { obj, _ in
                if let typed = obj as? V {
                    onUpdate?(typed)
                }
            }
        )._makeLayout(id: id)
    }
}

public struct _HostedFlexibleMeasure: Layout, Sendable {
    public init() {}
    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        let w = constraints.minWidth > 0 ? constraints.minWidth : (constraints.maxWidth.isFinite ? constraints.maxWidth : 0)
        let h = constraints.minHeight > 0 ? constraints.minHeight : (constraints.maxHeight.isFinite ? constraints.maxHeight : 0)
        return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: w, height: h))))
    }
}

public extension HostedView where Measure == _HostedFlexibleMeasure {
    init(_ view: V, update: (@MainActor @Sendable (V) -> Void)? = nil) {
        self.init(view, measure: _HostedFlexibleMeasure(), update: update)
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
private final class _NonInteractiveBoxView: NSView {
    var fillNSColor: NSColor? { didSet { needsDisplay = true } }
    var borderNSColor: NSColor? { didSet { needsDisplay = true } }
    var borderWidthValue: CGFloat = 0 { didSet { needsDisplay = true } }
    var cornerRadiusValue: CGFloat = 0 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fillNSColor?.cgColor
            layer?.cornerRadius = cornerRadiusValue
            layer?.borderColor = borderNSColor?.cgColor
            layer?.borderWidth = borderNSColor != nil ? borderWidthValue : 0
        }
    }
}

private func _makeStyledBoxSpec(id: ViewID, style: LayerStyle) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.StyledBox",
        make: {
            let v = _NonInteractiveBoxView()
            v.wantsLayer = true
            return v
        },
        update: { obj, _ in
            guard let v = obj as? _NonInteractiveBoxView else { return }
            v.wantsLayer = true
            v.fillNSColor = style.fillColor?.nsColor
            v.cornerRadiusValue = style.cornerRadius
            v.borderNSColor = style.borderColor?.nsColor
            v.borderWidthValue = style.borderWidth
            v.alphaValue = style.alpha
            v.updateLayer()
        }
    )
}

private final class _TapHighlightLink: @unchecked Sendable {
    @MainActor weak var overlay: _TapHighlightOverlay?
}

@MainActor
private final class _TapHighlightOverlay: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func setHighlighted(_ highlighted: Bool) {
        wantsLayer = true
        layer?.backgroundColor = highlighted ? NSColor.black.withAlphaComponent(0.08).cgColor : nil
    }
}

private func _makeTapHighlightSpec(
    id: ViewID,
    cornerRadius: CGFloat,
    highlightLink: _TapHighlightLink
) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.TapHighlight",
        make: { _TapHighlightOverlay() },
        update: { obj, _ in
            guard let overlay = obj as? _TapHighlightOverlay else { return }
            overlay.wantsLayer = true
            overlay.layer?.cornerRadius = cornerRadius
            overlay.layer?.masksToBounds = cornerRadius > 0
            overlay.setHighlighted(false)
            highlightLink.overlay = overlay
        }
    )
}

@MainActor
private final class _TapControl: NSView {
    var onTap: (@MainActor @Sendable () -> Void)?
    var highlightLink: _TapHighlightLink?

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        highlightLink?.overlay?.setHighlighted(true)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        highlightLink?.overlay?.setHighlighted(bounds.contains(point))
    }

    override func mouseUp(with event: NSEvent) {
        highlightLink?.overlay?.setHighlighted(false)
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onTap?()
        }
    }
}

private func _makeTapControlSpec(
    id: ViewID,
    cornerRadius: CGFloat,
    accessibilityLabel: String?,
    highlightLink: _TapHighlightLink,
    action: @escaping @MainActor @Sendable () -> Void
) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.TapControl",
        make: { _TapControl() },
        update: { obj, _ in
            guard let control = obj as? _TapControl else { return }
            control.wantsLayer = true
            control.layer?.cornerRadius = cornerRadius
            control.layer?.masksToBounds = cornerRadius > 0
            control.setAccessibilityElement(accessibilityLabel != nil)
            control.setAccessibilityRole(.button)
            control.setAccessibilityLabel(accessibilityLabel)
            control.highlightLink = highlightLink
            highlightLink.overlay?.setHighlighted(false)
            control.onTap = action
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

/// 泛型 AppKit 视图叶子：接入任意存量/自定义 `NSView`，享受 `ViewReusePool` 自动复用。
public struct PlatformView<V: NSView, Measure: Layout>: View, _ViewLowering {
    public var reuseID: String
    public var measure: Measure
    public var make: @MainActor @Sendable () -> V
    public var update: @MainActor @Sendable (V, (any Sendable)?) -> Void

    public init(
        reuseID: String = String(describing: V.self),
        measure: Measure,
        make: @escaping @MainActor @Sendable () -> V,
        update: @escaping @MainActor @Sendable (V, (any Sendable)?) -> Void
    ) {
        self.reuseID = reuseID
        self.measure = measure
        self.make = make
        self.update = update
    }

    func _makeLayout(id: ViewID) -> any Layout {
        let makeTyped = make
        let updateTyped = update
        return MountLeaf(
            measure: measure,
            reuseID: reuseID,
            make: { makeTyped() },
            update: { obj, artifact in
                if let typed = obj as? V {
                    updateTyped(typed, artifact)
                }
            }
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
            reuseID: "",
            make: { hosted },
            update: { obj, _ in
                if let typed = obj as? V {
                    onUpdate?(typed)
                }
            }
        )._makeLayout(id: id)
    }
}

public struct _HostedFlexibleMeasure: Layout, Sendable {
    public init() {}
    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        let w = constraints.minWidth > 0 ? constraints.minWidth : (constraints.maxWidth.isFinite ? constraints.maxWidth : 0)
        let h = constraints.minHeight > 0 ? constraints.minHeight : (constraints.maxHeight.isFinite ? constraints.maxHeight : 0)
        return LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: w, height: h))))
    }
}

public extension HostedView where Measure == _HostedFlexibleMeasure {
    init(_ view: V, update: (@MainActor @Sendable (V) -> Void)? = nil) {
        self.init(view, measure: _HostedFlexibleMeasure(), update: update)
    }
}

@available(*, unavailable)
extension HostedView: Sendable {}
#endif
