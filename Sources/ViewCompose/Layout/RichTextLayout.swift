#if canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation
import LayoutCore
import os
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#endif

// MARK: - 1. 富文本片段（TextSpan）与声明式构造器

/// 纯值富文本片段（`Sendable` / `Hashable`，可在后台线程安全构建与排版）。
public struct TextSpan: Hashable, Sendable {
    public var text: String
    public var fontName: String?
    public var fontSize: CGFloat?
    public var weight: FontWeight?
    public var design: FontDesign?
    public var color: ComposeColor?
    public var underline: Bool
    public var strikethrough: Bool
    /// 可选点击目标标识（如 URL、用户 ID、话题 key）；非 nil 时该片段自动具备命中区域与高亮反馈。
    public var link: String?
    /// 可选点击按下背景高亮色；`nil` 时默认按链接自身文字色自动派生低透明高亮（支持 Dark Mode）。
    public var highlightColor: ComposeColor?
    /// 可选无障碍播报标签（默认回退为片段文本）。
    public var accessibilityLabel: String?

    public init(
        _ text: String,
        fontName: String? = nil,
        fontSize: CGFloat? = nil,
        weight: FontWeight? = nil,
        design: FontDesign? = nil,
        color: ComposeColor? = nil,
        underline: Bool = false,
        strikethrough: Bool = false,
        link: String? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil
    ) {
        self.text = text
        self.fontName = fontName
        self.fontSize = fontSize
        self.weight = weight
        self.design = design
        self.color = color
        self.underline = underline
        self.strikethrough = strikethrough
        self.link = link
        self.highlightColor = highlightColor
        self.accessibilityLabel = accessibilityLabel
    }

    /// 便捷构造可点击链接片段（默认蓝色）。
    public static func link(
        _ text: String,
        target: String,
        fontName: String? = nil,
        fontSize: CGFloat? = nil,
        weight: FontWeight? = nil,
        design: FontDesign? = nil,
        color: ComposeColor = 0x2563EB,
        highlightColor: ComposeColor? = nil,
        underline: Bool = false,
        accessibilityLabel: String? = nil
    ) -> TextSpan {
        TextSpan(
            text,
            fontName: fontName,
            fontSize: fontSize,
            weight: weight,
            design: design,
            color: color,
            underline: underline,
            link: target,
            highlightColor: highlightColor,
            accessibilityLabel: accessibilityLabel
        )
    }
}

@resultBuilder
public enum TextSpanBuilder {
    public static func buildBlock(_ components: [TextSpan]...) -> [TextSpan] {
        components.flatMap { $0 }
    }

    public static func buildExpression(_ expression: TextSpan) -> [TextSpan] {
        [expression]
    }

    public static func buildExpression(_ expression: String) -> [TextSpan] {
        [TextSpan(expression)]
    }

    public static func buildExpression(_ expression: [TextSpan]) -> [TextSpan] {
        expression
    }

    public static func buildOptional(_ component: [TextSpan]?) -> [TextSpan] {
        component ?? []
    }

    public static func buildEither(first component: [TextSpan]) -> [TextSpan] {
        component
    }

    public static func buildEither(second component: [TextSpan]) -> [TextSpan] {
        component
    }

    public static func buildArray(_ components: [[TextSpan]]) -> [TextSpan] {
        components.flatMap { $0 }
    }

    public static func buildLimitedAvailability(_ component: [TextSpan]) -> [TextSpan] {
        component
    }
}

// MARK: - 2. 纯值富文本规格（RichTextSpec）

public struct RichTextSpec: Hashable, Sendable {
    public var spans: [TextSpan]
    public var defaultFontName: String?
    public var defaultFontSize: CGFloat
    public var defaultWeight: FontWeight
    public var defaultDesign: FontDesign
    public var defaultColor: ComposeColor
    public var alignment: TextAlignment
    public var lineSpacing: CGFloat
    public var maxLines: Int

    public init(
        spans: [TextSpan],
        defaultFontName: String? = nil,
        defaultFontSize: CGFloat = 15,
        defaultWeight: FontWeight = .regular,
        defaultDesign: FontDesign = .default,
        defaultColor: ComposeColor = .label,
        alignment: TextAlignment = .leading,
        lineSpacing: CGFloat = 0,
        maxLines: Int = 0
    ) {
        self.spans = spans
        self.defaultFontName = defaultFontName
        self.defaultFontSize = defaultFontSize
        self.defaultWeight = defaultWeight
        self.defaultDesign = defaultDesign
        self.defaultColor = defaultColor
        self.alignment = alignment
        self.lineSpacing = lineSpacing
        self.maxLines = max(0, maxLines)
    }

    public var plainText: String {
        spans.map(\.text).joined()
    }
}

// MARK: - 3. 富文本不可变排版产物与链接命中区

/// 单个可点击链接在某一行的命中区域（跨行链接会拆分为多个按行精确贴合、共享 `spanIndex` 的命中区）。
public struct RichTextLinkTarget: Hashable, Sendable {
    public let link: String
    public let text: String
    public let accessibilityLabel: String?
    /// 该链接片段在 `RichTextSpec.spans` 中的索引，用于标识同一跨行链接的高亮分组。
    public let spanIndex: Int
    /// 该链接的按下背景高亮色（已解析片段级自定义或由链接文字色自动派生）。
    public let highlightColor: ComposeColor
    /// 按测量宽度对齐后的默认局部命中矩形（左上角原点，y 向下）
    public let rect: CGRect
    let lineIndex: Int
    let xOffsetInLine: CGFloat

    /// 按实际绘制容器宽度计算精确命中矩形（适配 `.center` / `.trailing` 对齐）。
    public func rect(inWidth containerWidth: CGFloat, lineWidth: CGFloat, alignment: TextAlignment) -> CGRect {
        let drawX: CGFloat = switch alignment {
        case .leading: 0
        case .center: max(0, (containerWidth - lineWidth) / 2)
        case .trailing: max(0, containerWidth - lineWidth)
        }
        return CGRect(x: drawX + xOffsetInLine, y: rect.minY, width: rect.width, height: rect.height)
    }
}

private final class _SpanStyleBox: NSObject, @unchecked Sendable {
    let color: ComposeColor
    let underline: Bool
    let strikethrough: Bool
    let fontSize: CGFloat

    init(color: ComposeColor, underline: Bool, strikethrough: Bool, fontSize: CGFloat) {
        self.color = color
        self.underline = underline
        self.strikethrough = strikethrough
        self.fontSize = fontSize
    }
}

private final class _LinkSpanBox: NSObject, @unchecked Sendable {
    let spanIndex: Int
    let link: String
    let text: String
    let linkAccessibilityLabel: String?
    let highlightColor: ComposeColor

    init(
        spanIndex: Int,
        link: String,
        text: String,
        linkAccessibilityLabel: String?,
        highlightColor: ComposeColor
    ) {
        self.spanIndex = spanIndex
        self.link = link
        self.text = text
        self.linkAccessibilityLabel = linkAccessibilityLabel
        self.highlightColor = highlightColor
    }
}

private let _richTextStyleAttrKey = NSAttributedString.Key("ViewCompose.RichTextSpanStyle")
private let _richTextLinkAttrKey = NSAttributedString.Key("ViewCompose.RichTextLinkSpan")

public final class RichTextLayoutArtifact: @unchecked Sendable {
    public let text: String
    public let size: CGSize
    public let lineCount: Int
    public let isTruncated: Bool
    public let alignment: TextAlignment
    public let defaultColor: ComposeColor
    public let firstBaseline: CGFloat?
    public let lines: [CTLine]
    public let lineWidths: [CGFloat]
    /// 归一化后的每行基线原点（以文本框左上角为原点，y 向下为正）
    public let lineOrigins: [CGPoint]
    /// 后台预计算出的全部可点击链接命中区（按行切分，支持跨行链接）
    public let linkTargets: [RichTextLinkTarget]

    init(
        text: String,
        size: CGSize,
        isTruncated: Bool = false,
        alignment: TextAlignment = .leading,
        defaultColor: ComposeColor = .label,
        firstBaseline: CGFloat?,
        lines: [CTLine],
        lineWidths: [CGFloat] = [],
        lineOrigins: [CGPoint],
        linkTargets: [RichTextLinkTarget] = []
    ) {
        self.text = text
        self.size = size
        self.lineCount = lines.count
        self.isTruncated = isTruncated
        self.alignment = alignment
        self.defaultColor = defaultColor
        self.firstBaseline = firstBaseline
        self.lines = lines
        self.lineWidths = lineWidths
        self.lineOrigins = lineOrigins
        self.linkTargets = linkTargets
    }

    /// 按实际容器宽度返回每个链接片段的局部命中矩形。
    public func resolvedLinkRects(inWidth containerWidth: CGFloat) -> [(target: RichTextLinkTarget, rect: CGRect)] {
        linkTargets.map { target in
            let lineW = target.lineIndex < lineWidths.count ? lineWidths[target.lineIndex] : 0
            return (target, target.rect(inWidth: containerWidth, lineWidth: lineW, alignment: alignment))
        }
    }

    /// 将预排版富文本产物直接绘制到 CGContext（按 run 实时解析动态 `ComposeColor`，完整支持 Dark Mode、下划线与删除线）。
    public func draw(
        in rect: CGRect,
        context ctx: CGContext,
        flipped: Bool = true,
        resolveColor: (ComposeColor) -> CGColor
    ) {
        guard !lines.isEmpty else { return }
        ctx.saveGState()
        if flipped {
            ctx.translateBy(x: rect.minX, y: rect.minY)
            ctx.scaleBy(x: 1, y: -1)
        } else {
            ctx.translateBy(x: rect.minX, y: rect.maxY)
        }

        let fallbackCGColor = resolveColor(defaultColor)

        for (i, line) in lines.enumerated() {
            let origin = lineOrigins[i]
            let lineW = i < lineWidths.count ? lineWidths[i] : 0
            let drawX: CGFloat = switch alignment {
            case .leading: 0
            case .center: max(0, (rect.width - lineW) / 2)
            case .trailing: max(0, rect.width - lineW)
            }

            guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], !runs.isEmpty else {
                ctx.setFillColor(fallbackCGColor)
                ctx.textPosition = CGPoint(x: drawX, y: -origin.y)
                CTLineDraw(line, ctx)
                continue
            }

            for run in runs {
                let attrs = CTRunGetAttributes(run) as NSDictionary
                let styleBox = attrs[_richTextStyleAttrKey] as? _SpanStyleBox
                let cgColor = styleBox.map { resolveColor($0.color) } ?? fallbackCGColor

                ctx.setFillColor(cgColor)
                ctx.textPosition = CGPoint(x: drawX, y: -origin.y)
                CTRunDraw(run, ctx, CFRange(location: 0, length: 0))

                if let styleBox, styleBox.underline || styleBox.strikethrough {
                    let glyphCount = CTRunGetGlyphCount(run)
                    if glyphCount > 0 {
                        var firstPos = CGPoint.zero
                        CTRunGetPositions(run, CFRange(location: 0, length: 1), &firstPos)
                        var ascent: CGFloat = 0
                        var descent: CGFloat = 0
                        let runWidth = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), &ascent, &descent, nil))
                        let thickness = max(1, (styleBox.fontSize / 15).rounded(.toNearestOrAwayFromZero))
                        if styleBox.underline {
                            let underlineY = -(origin.y + max(1.5, descent * 0.45))
                            ctx.fill(CGRect(x: drawX + firstPos.x, y: underlineY, width: runWidth, height: thickness))
                        }
                        if styleBox.strikethrough {
                            let strikeY = -(origin.y - ascent * 0.32)
                            ctx.fill(CGRect(x: drawX + firstPos.x, y: strikeY, width: runWidth, height: thickness))
                        }
                    }
                }
            }
        }
        ctx.restoreGState()
    }
}

// MARK: - 4. 线程安全 O(1) LRU 富文本缓存

public final class RichTextLayoutCache: @unchecked Sendable {
    private struct CacheKey: Hashable, Sendable {
        let spec: RichTextSpec
        let maxWidth: CGFloat
        let maxHeight: CGFloat
    }

    public static let shared = RichTextLayoutCache(capacity: 256)

    private let lock: OSAllocatedUnfairLock<_LRUStorage<CacheKey, RichTextLayoutArtifact>>
    #if canImport(UIKit)
    private var memoryWarningObserver: NSObjectProtocol?
    #endif

    public init(capacity: Int = 256) {
        self.lock = OSAllocatedUnfairLock(initialState: _LRUStorage(capacity: capacity))
        #if canImport(UIKit)
        self.memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.removeAll()
        }
        #endif
    }

    deinit {
        #if canImport(UIKit)
        if let observer = memoryWarningObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        #endif
    }

    func lookup(spec: RichTextSpec, maxWidth: CGFloat, maxHeight: CGFloat) -> RichTextLayoutArtifact? {
        let key = CacheKey(spec: spec, maxWidth: maxWidth, maxHeight: maxHeight)
        return lock.withLock { $0.get(key) }
    }

    func store(_ artifact: RichTextLayoutArtifact, spec: RichTextSpec, maxWidth: CGFloat, maxHeight: CGFloat) {
        let key = CacheKey(spec: spec, maxWidth: maxWidth, maxHeight: maxHeight)
        lock.withLock { $0.set(artifact, for: key) }
    }

    public func removeAll() {
        lock.withLock { $0.removeAll() }
    }

    public var count: Int {
        lock.withLock { $0.count }
    }
}

// MARK: - 5. CoreText 线程安全富文本测量叶子（RichTextLayout）

public struct RichTextLayout: Layout, Sendable {
    public var spec: RichTextSpec
    public var cache: RichTextLayoutCache?

    public init(_ spec: RichTextSpec, cache: RichTextLayoutCache? = .shared) {
        self.spec = spec
        self.cache = cache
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
        @TextSpanBuilder spans: () -> [TextSpan]
    ) {
        self.spec = RichTextSpec(
            spans: spans(),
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
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let plainText = spec.plainText
        guard !plainText.isEmpty else {
            let size = constraints.constrain(.zero)
            let artifact = RichTextLayoutArtifact(
                text: "",
                size: size,
                alignment: spec.alignment,
                defaultColor: spec.defaultColor,
                firstBaseline: nil,
                lines: [],
                lineOrigins: []
            )
            return LayoutResult(frame: CGRect(origin: .zero, size: size), payload: artifact)
        }

        let boundW = constraints.maxWidth.isFinite ? max(0, constraints.maxWidth) : 100_000
        let boundH = constraints.maxHeight.isFinite ? max(0, constraints.maxHeight) : 100_000

        if let cached = cache?.lookup(spec: spec, maxWidth: boundW, maxHeight: boundH) {
            return LayoutResult(
                frame: CGRect(origin: .zero, size: constraints.constrain(cached.size)),
                payload: cached
            )
        }

        let artifact = Self.measureCoreText(spec: spec, plainText: plainText, maxWidth: boundW, maxHeight: boundH)
        cache?.store(artifact, spec: spec, maxWidth: boundW, maxHeight: boundH)
        return LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(artifact.size)),
            payload: artifact
        )
    }

    private static func measureCoreText(
        spec: RichTextSpec,
        plainText: String,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> RichTextLayoutArtifact {
        var lineSpacing = spec.lineSpacing
        let paragraphStyle = withUnsafePointer(to: &lineSpacing) { ptr -> CTParagraphStyle in
            var setting = CTParagraphStyleSetting(
                spec: .lineSpacingAdjustment,
                valueSize: MemoryLayout<CGFloat>.size,
                value: ptr
            )
            return CTParagraphStyleCreate(&setting, 1)
        }

        let attributed = NSMutableAttributedString()
        var hasLinks = false

        for (spanIndex, span) in spec.spans.enumerated() where !span.text.isEmpty {
            let fontSize = span.fontSize ?? spec.defaultFontSize
            let font = _resolveCTFont(
                fontName: span.fontName ?? spec.defaultFontName,
                fontSize: fontSize,
                weight: span.weight ?? spec.defaultWeight,
                design: span.design ?? spec.defaultDesign
            )
            let resolvedColor = span.color ?? (span.link != nil ? ComposeColor.hex(0x2563EB) : spec.defaultColor)
            let styleBox = _SpanStyleBox(
                color: resolvedColor,
                underline: span.underline,
                strikethrough: span.strikethrough,
                fontSize: fontSize
            )
            var attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraphStyle,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                _richTextStyleAttrKey: styleBox,
            ]
            if let link = span.link {
                hasLinks = true
                let resolvedHighlight = span.highlightColor ?? resolvedColor.opacity(0.16)
                attrs[_richTextLinkAttrKey] = _LinkSpanBox(
                    spanIndex: spanIndex,
                    link: link,
                    text: span.text,
                    linkAccessibilityLabel: span.accessibilityLabel,
                    highlightColor: resolvedHighlight
                )
            }
            attributed.append(NSAttributedString(string: span.text, attributes: attrs))
        }

        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let pathRect = CGRect(x: 0, y: 0, width: maxWidth, height: maxHeight)
        let path = CGPath(rect: pathRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)

        let rawLines = (CTFrameGetLines(frame) as? [CTLine]) ?? []
        let lineCount = spec.maxLines > 0 ? min(rawLines.count, spec.maxLines) : rawLines.count
        guard lineCount > 0 else {
            return RichTextLayoutArtifact(
                text: plainText,
                size: .zero,
                alignment: spec.alignment,
                defaultColor: spec.defaultColor,
                firstBaseline: nil,
                lines: [],
                lineOrigins: []
            )
        }

        var lines = Array(rawLines.prefix(lineCount))
        var rawOrigins = Array<CGPoint>(repeating: .zero, count: lineCount)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: lineCount), &rawOrigins)

        let totalUTF16Length = attributed.length
        let lastLineRange = CTLineGetStringRange(lines[lineCount - 1])
        let lastLineEnd = lastLineRange.location + lastLineRange.length
        let isTruncated = (spec.maxLines > 0 && rawLines.count > spec.maxLines) || lastLineEnd < totalUTF16Length

        if isTruncated, lastLineRange.location < totalUTF16Length {
            let tokenFont = _resolveCTFont(
                fontName: spec.defaultFontName,
                fontSize: spec.defaultFontSize,
                weight: spec.defaultWeight,
                design: spec.defaultDesign
            )
            let tokenStyle = _SpanStyleBox(
                color: spec.defaultColor,
                underline: false,
                strikethrough: false,
                fontSize: spec.defaultFontSize
            )
            let tokenAttrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): tokenFont,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                _richTextStyleAttrKey: tokenStyle,
            ]
            let tokenLine = CTLineCreateWithAttributedString(NSAttributedString(string: "\u{2026}", attributes: tokenAttrs))

            let remainingLength = totalUTF16Length - lastLineRange.location
            let maxWindow = max(lastLineRange.length * 4, 256)
            let nsFull = attributed.string as NSString
            let boundedLength: Int
            if remainingLength > maxWindow {
                let probe = lastLineRange.location + maxWindow - 1
                let composed = nsFull.rangeOfComposedCharacterSequence(at: probe)
                boundedLength = min(remainingLength, NSMaxRange(composed) - lastLineRange.location)
            } else {
                boundedLength = remainingLength
            }

            let tailMutable = NSMutableAttributedString(attributedString: attributed.attributedSubstring(from: NSRange(location: lastLineRange.location, length: boundedLength)))
            // 将换行替换为单个空格以便在末行自然衔接省略号
            let nsTail = tailMutable.string as NSString
            var idx = nsTail.length
            while idx > 0 {
                idx -= 1
                let ch = nsTail.character(at: idx)
                if ch == 0x0A || ch == 0x0D {
                    tailMutable.replaceCharacters(in: NSRange(location: idx, length: 1), with: " ")
                }
            }
            let tailLine = CTLineCreateWithAttributedString(tailMutable)
            if let truncated = CTLineCreateTruncatedLine(tailLine, Double(maxWidth), .end, tokenLine) {
                lines[lineCount - 1] = truncated
            } else {
                lines[lineCount - 1] = tokenLine
            }
        }

        let normalizedOrigins = rawOrigins.map { CGPoint(x: $0.x, y: max(0, maxHeight - $0.y)) }

        var maxLineWidth: CGFloat = 0
        var lineWidths: [CGFloat] = []
        var lineMetrics: [(ascent: CGFloat, descent: CGFloat)] = []
        lineWidths.reserveCapacity(lineCount)
        lineMetrics.reserveCapacity(lineCount)
        var lastDescent: CGFloat = 0
        var lastLeading: CGFloat = 0

        for (i, line) in lines.enumerated() {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            lineWidths.append(width)
            lineMetrics.append((ascent, descent))
            maxLineWidth = max(maxLineWidth, width)
            if i == lineCount - 1 {
                lastDescent = descent
                lastLeading = leading
            }
        }

        let measuredHeight = max(0, normalizedOrigins[lineCount - 1].y + lastDescent + max(0, lastLeading))
        let measuredWidth = min(maxWidth, ceil(maxLineWidth))
        let firstBaseline = normalizedOrigins[0].y

        // 后台基于 CTRun 实际字形位置预计算所有可点击链接的按行命中矩形（兼容截断末行、跨行链接与中英混排多 run）
        var targets: [RichTextLinkTarget] = []
        if hasLinks {
            for (lineIndex, line) in lines.enumerated() {
                guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], !runs.isEmpty else { continue }
                let lineOriginY = normalizedOrigins[lineIndex].y
                let metrics = lineMetrics[lineIndex]
                let lineTop = max(0, lineOriginY - metrics.ascent)
                let lineHeight = max(1, metrics.ascent + metrics.descent)
                let lineW = lineWidths[lineIndex]
                let defaultDrawX: CGFloat = switch spec.alignment {
                case .leading: 0
                case .center: max(0, (measuredWidth - lineW) / 2)
                case .trailing: max(0, measuredWidth - lineW)
                }

                // 同行内同一 _LinkSpanBox 的多个字形 run 合并为一个连续命中矩形
                var activeBox: _LinkSpanBox?
                var activeMinX: CGFloat = 0
                var activeMaxX: CGFloat = 0

                func flushActive() {
                    guard let box = activeBox else { return }
                    let segWidth = activeMaxX - activeMinX
                    if segWidth > 0.5 {
                        let rect = CGRect(x: defaultDrawX + activeMinX, y: lineTop, width: segWidth, height: lineHeight)
                        targets.append(RichTextLinkTarget(
                            link: box.link,
                            text: box.text,
                            accessibilityLabel: box.linkAccessibilityLabel,
                            spanIndex: box.spanIndex,
                            highlightColor: box.highlightColor,
                            rect: rect,
                            lineIndex: lineIndex,
                            xOffsetInLine: activeMinX
                        ))
                    }
                    activeBox = nil
                }

                for run in runs {
                    let attrs = CTRunGetAttributes(run) as NSDictionary
                    guard let box = attrs[_richTextLinkAttrKey] as? _LinkSpanBox else {
                        flushActive()
                        continue
                    }
                    let glyphCount = CTRunGetGlyphCount(run)
                    guard glyphCount > 0 else { continue }
                    var firstPos = CGPoint.zero
                    CTRunGetPositions(run, CFRange(location: 0, length: 1), &firstPos)
                    let runWidth = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), nil, nil, nil))
                    let runMinX = firstPos.x
                    let runMaxX = firstPos.x + runWidth
                    if let current = activeBox, current === box {
                        activeMinX = min(activeMinX, runMinX)
                        activeMaxX = max(activeMaxX, runMaxX)
                    } else {
                        flushActive()
                        activeBox = box
                        activeMinX = runMinX
                        activeMaxX = runMaxX
                    }
                }
                flushActive()
            }
        }

        return RichTextLayoutArtifact(
            text: plainText,
            size: CGSize(width: measuredWidth, height: ceil(measuredHeight)),
            isTruncated: isTruncated,
            alignment: spec.alignment,
            defaultColor: spec.defaultColor,
            firstBaseline: firstBaseline,
            lines: lines,
            lineWidths: lineWidths,
            lineOrigins: normalizedOrigins,
            linkTargets: targets
        )
    }
}
#endif
