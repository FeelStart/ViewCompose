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

extension Weight: View, _ViewLowering where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        Weight<_AnyLayoutBox>(value, child: _AnyLayoutBox(base: _lowerView(child, id: id)))
    }
}

extension Sized: View, _ViewLowering where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        Sized<_AnyLayoutBox>(width: width, height: height, child: _AnyLayoutBox(base: _lowerView(child, id: id)))
    }
}

extension Padding: View, _ViewLowering where Child: View {
    func _makeLayout(id: ViewID) -> any Layout {
        Padding<_AnyLayoutBox>(insets: insets, child: _AnyLayoutBox(base: _lowerView(child, id: id)))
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

    func _makeLayout(id: ViewID) -> any Layout {
        _lowerView(content, id: id.keyed(key))
    }
}

extension IdentifiedView: Sendable where Key: Sendable, Content: Sendable {}

public struct LayerStyle: Hashable, Sendable {
    public var fillColor: UInt32?
    public var cornerRadius: CGFloat
    public var borderColor: UInt32?
    public var borderWidth: CGFloat
    public var alpha: CGFloat

    public init(
        fillColor: UInt32? = nil,
        cornerRadius: CGFloat = 0,
        borderColor: UInt32? = nil,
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

public struct BackgroundView<Content: View>: View, _ViewLowering {
    public var style: LayerStyle
    public var content: Content

    public init(style: LayerStyle, content: Content) {
        self.style = style
        self.content = content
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

// MARK: - 4. 内置纯值视图：ColorView & Text

public struct ColorView: View, Sendable, _ViewLowering {
    public var style: LayerStyle

    public init(
        _ color: UInt32,
        cornerRadius: CGFloat = 0,
        border: UInt32? = nil,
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
    public var color: UInt32
    public var cache: TextLayoutCache?

    public init(
        _ text: String,
        fontName: String? = nil,
        fontSize: CGFloat = 15,
        lineSpacing: CGFloat = 0,
        maxLines: Int = 0,
        color: UInt32 = 0x0F172A,
        cache: TextLayoutCache? = .shared
    ) {
        self.spec = TextSpec(text, fontName: fontName, fontSize: fontSize, lineSpacing: lineSpacing, maxLines: maxLines)
        self.color = color
        self.cache = cache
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

// MARK: - 4.5 交互修饰器：TappableView（.onTap，保持 Sendable 与 Z-Order 正确）

public struct TappableView<Content: View>: View, _ViewLowering {
    public var content: Content
    public var action: @MainActor @Sendable () -> Void

    public init(content: Content, action: @escaping @MainActor @Sendable () -> Void) {
        self.content = content
        self.action = action
    }

    func _makeLayout(id: ViewID) -> any Layout {
        _TappableLayout(
            id: id,
            child: _lowerView(content, id: id.child(0)),
            action: action
        )
    }
}

extension TappableView: Sendable where Content: Sendable {}

private struct _TappableLayout: Layout, _TransparentLayoutWrapper {
    let id: ViewID
    let child: any Layout
    let action: @MainActor @Sendable () -> Void

    var _wrappedLayout: any Layout { child }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = child.layout(in: constraints)
        r.frame.origin = .zero
        let tapChild = LayoutResult(
            frame: CGRect(origin: .zero, size: r.frame.size),
            payload: _makeTapControlSpec(id: id.branch(2), action: action)
        )
        return LayoutResult(frame: CGRect(origin: .zero, size: r.frame.size), children: [r, tapChild])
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

    func background(
        _ color: UInt32,
        cornerRadius: CGFloat = 0,
        border: UInt32? = nil,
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

    func onTap(_ action: @escaping @MainActor @Sendable () -> Void) -> TappableView<Self> {
        TappableView(content: self, action: action)
    }
}

// MARK: - 6. 平台视图创建与更新（UIKit / AppKit）

#if canImport(UIKit)
import UIKit

@MainActor
private final class _CoreTextDisplayView: UIView {
    var artifact: TextLayoutArtifact? { didSet { setNeedsDisplay() } }
    var textColor: CGColor = UIColor.label.cgColor { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let artifact else { return }
        artifact.draw(in: bounds, context: ctx, flipped: true, color: textColor)
    }
}

private func _uiColor(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
    UIColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

private func _makeStyledBoxSpec(id: ViewID, style: LayerStyle) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.StyledBox",
        make: {
            let v = UIView()
            v.isUserInteractionEnabled = false
            return v
        },
        update: { obj, _ in
            guard let v = obj as? UIView else { return }
            v.backgroundColor = style.fillColor.map { _uiColor($0) } ?? .clear
            v.layer.cornerRadius = style.cornerRadius
            v.layer.borderColor = style.borderColor.map { _uiColor($0).cgColor }
            v.layer.borderWidth = style.borderColor != nil ? style.borderWidth : 0
            v.alpha = style.alpha
        }
    )
}

@MainActor
private final class _TapControl: UIControl {
    var onTap: (@MainActor @Sendable () -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        didSet {
            backgroundColor = isHighlighted ? UIColor.black.withAlphaComponent(0.08) : .clear
        }
    }

    @objc private func handleTap() {
        onTap?()
    }
}

private func _makeTapControlSpec(id: ViewID, action: @escaping @MainActor @Sendable () -> Void) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.TapControl",
        make: { _TapControl() },
        update: { obj, _ in
            guard let control = obj as? _TapControl else { return }
            control.onTap = action
        }
    )
}

@MainActor
private func _makeCoreTextView() -> AnyObject {
    _CoreTextDisplayView()
}

@MainActor
private func _updateCoreTextView(_ obj: AnyObject, artifact: TextLayoutArtifact?, color: UInt32) {
    guard let v = obj as? _CoreTextDisplayView else { return }
    v.artifact = artifact
    v.textColor = _uiColor(color).cgColor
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
    var artifact: TextLayoutArtifact? { didSet { needsDisplay = true } }
    var textColor: CGColor = NSColor.labelColor.cgColor { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let artifact else { return }
        artifact.draw(in: bounds, context: ctx, flipped: true, color: textColor)
    }
}

private func _nsColor(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

private func _makeStyledBoxSpec(id: ViewID, style: LayerStyle) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.StyledBox",
        make: {
            let v = NSView()
            v.wantsLayer = true
            return v
        },
        update: { obj, _ in
            guard let v = obj as? NSView else { return }
            v.wantsLayer = true
            v.layer?.backgroundColor = style.fillColor.map { _nsColor($0).cgColor }
            v.layer?.cornerRadius = style.cornerRadius
            v.layer?.borderColor = style.borderColor.map { _nsColor($0).cgColor }
            v.layer?.borderWidth = style.borderColor != nil ? style.borderWidth : 0
            v.alphaValue = style.alpha
        }
    )
}

@MainActor
private final class _TapControl: NSView {
    var onTap: (@MainActor @Sendable () -> Void)?

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.08).cgColor
    }

    override func mouseUp(with event: NSEvent) {
        layer?.backgroundColor = nil
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onTap?()
        }
    }
}

private func _makeTapControlSpec(id: ViewID, action: @escaping @MainActor @Sendable () -> Void) -> MountSpec {
    MountSpec(
        id: id,
        reuseID: "ViewCompose.TapControl",
        make: { _TapControl() },
        update: { obj, _ in
            guard let control = obj as? _TapControl else { return }
            control.onTap = action
        }
    )
}

@MainActor
private func _makeCoreTextView() -> AnyObject {
    _CoreTextDisplayView()
}

@MainActor
private func _updateCoreTextView(_ obj: AnyObject, artifact: TextLayoutArtifact?, color: UInt32) {
    guard let v = obj as? _CoreTextDisplayView else { return }
    v.artifact = artifact
    v.textColor = _nsColor(color).cgColor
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
