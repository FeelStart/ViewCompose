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

/// 内联图文附件内容（支持 SF Symbols、资源名、内存 `CGImage` 与圆角徽章标签）。
public enum RichTextAttachmentContent: Hashable, Sendable {
    case systemImage(name: String, pointSize: CGFloat = 14, weight: FontWeight = .medium, tint: ComposeColor? = nil)
    case namedImage(String, tint: ComposeColor? = nil)
    case cgImage(ComposeCGImage, cornerRadius: CGFloat = 0)
    case badge(
        text: String,
        fontSize: CGFloat = 11,
        weight: FontWeight = .semibold,
        textColor: ComposeColor = 0xFFFFFF,
        backgroundColor: ComposeColor = 0x2563EB,
        cornerRadius: CGFloat = 4,
        horizontalPadding: CGFloat = 5,
        verticalPadding: CGFloat = 1.5
    )
}

/// 富文本内联附件规格（通过 `CTRunDelegate` 精确参与折行与基线对齐）。
public struct RichTextAttachment: Hashable, Sendable {
    public var content: RichTextAttachmentContent
    /// 指定附件尺寸；若为 `.badge` 且传 `nil`，后台排版阶段自动按文字与内边距测量精准尺寸。
    public var size: CGSize?
    /// 相对行中线/基线的微调偏移（正值上移，负值下移）。
    public var baselineOffset: CGFloat
    /// 附件左右额外留白（避免紧贴前后字符）。
    public var horizontalInset: CGFloat

    public init(
        content: RichTextAttachmentContent,
        size: CGSize? = nil,
        baselineOffset: CGFloat = 0,
        horizontalInset: CGFloat = 2
    ) {
        self.content = content
        self.size = size
        self.baselineOffset = baselineOffset
        self.horizontalInset = max(0, horizontalInset)
    }
}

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
    /// 可选点击按下时的文字颜色（配合高饱和 `highlightColor` 可实现如“蓝底白字”按压反馈；`nil` 时保持零重绘快路径）。
    public var highlightedTextColor: ComposeColor?
    /// 可选内联附件（非 nil 时该片段作为图文混排占位符参与折行、绘制与点击命中）。
    public var attachment: RichTextAttachment?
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
        highlightedTextColor: ComposeColor? = nil,
        attachment: RichTextAttachment? = nil,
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
        self.highlightedTextColor = highlightedTextColor
        self.attachment = attachment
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
        highlightedTextColor: ComposeColor? = nil,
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
            highlightedTextColor: highlightedTextColor,
            accessibilityLabel: accessibilityLabel
        )
    }

    /// 便捷构造内联圆角徽章片段（如句首「置顶」「精选」「HOT」标签），可选绑定点击 `link`。
    public static func badge(
        _ text: String,
        fontSize: CGFloat = 11,
        weight: FontWeight = .semibold,
        textColor: ComposeColor = 0xFFFFFF,
        backgroundColor: ComposeColor = 0x2563EB,
        cornerRadius: CGFloat = 4,
        horizontalPadding: CGFloat = 5,
        verticalPadding: CGFloat = 1.5,
        baselineOffset: CGFloat = 0,
        horizontalInset: CGFloat = 3,
        link: String? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil
    ) -> TextSpan {
        TextSpan(
            "\u{FFFC}",
            link: link,
            highlightColor: highlightColor,
            attachment: RichTextAttachment(
                content: .badge(
                    text: text,
                    fontSize: fontSize,
                    weight: weight,
                    textColor: textColor,
                    backgroundColor: backgroundColor,
                    cornerRadius: cornerRadius,
                    horizontalPadding: horizontalPadding,
                    verticalPadding: verticalPadding
                ),
                size: nil,
                baselineOffset: baselineOffset,
                horizontalInset: horizontalInset
            ),
            accessibilityLabel: accessibilityLabel ?? text
        )
    }

    /// 便捷构造内联 SF Symbols 图标片段（可随文字自然折行，支持点击）。
    public static func icon(
        systemName: String,
        pointSize: CGFloat = 14,
        weight: FontWeight = .medium,
        tint: ComposeColor? = nil,
        size: CGSize? = nil,
        baselineOffset: CGFloat = 0,
        horizontalInset: CGFloat = 2,
        link: String? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil
    ) -> TextSpan {
        let resolvedSize = size ?? CGSize(width: ceil(pointSize * 1.15), height: ceil(pointSize * 1.15))
        return TextSpan(
            "\u{FFFC}",
            link: link,
            highlightColor: highlightColor,
            attachment: RichTextAttachment(
                content: .systemImage(name: systemName, pointSize: pointSize, weight: weight, tint: tint),
                size: resolvedSize,
                baselineOffset: baselineOffset,
                horizontalInset: horizontalInset
            ),
            accessibilityLabel: accessibilityLabel ?? systemName
        )
    }

    /// 便捷构造内联 `CGImage` 位图片段（如自定义 Emoji、小头像、角标）。
    public static func image(
        cgImage: CGImage,
        scale: CGFloat = 1,
        size: CGSize? = nil,
        cornerRadius: CGFloat = 0,
        baselineOffset: CGFloat = 0,
        horizontalInset: CGFloat = 2,
        link: String? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil
    ) -> TextSpan {
        let boxed = ComposeCGImage(cgImage, scale: scale)
        return TextSpan(
            "\u{FFFC}",
            link: link,
            highlightColor: highlightColor,
            attachment: RichTextAttachment(
                content: .cgImage(boxed, cornerRadius: cornerRadius),
                size: size ?? boxed.pointSize,
                baselineOffset: baselineOffset,
                horizontalInset: horizontalInset
            ),
            accessibilityLabel: accessibilityLabel
        )
    }

    /// 便捷构造通用内联附件片段。
    public static func attachment(
        _ attachment: RichTextAttachment,
        link: String? = nil,
        highlightColor: ComposeColor? = nil,
        accessibilityLabel: String? = nil
    ) -> TextSpan {
        TextSpan(
            "\u{FFFC}",
            link: link,
            highlightColor: highlightColor,
            attachment: attachment,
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
    public var minimumLineHeight: CGFloat?
    public var letterSpacing: CGFloat
    public var maxLines: Int
    public var truncationMode: TextTruncationMode
    public var truncationToken: String
    /// 可选自定义富文本截断尾标片段（非 nil 时在发生截断的末行替换 `truncationToken`，支持独立颜色、加粗与可点击 `link`，如 `"… 展开"`）。
    public var truncationSpans: [TextSpan]?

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
        truncationSpans: [TextSpan]? = nil
    ) {
        self.spans = spans
        self.defaultFontName = defaultFontName
        self.defaultFontSize = defaultFontSize
        self.defaultWeight = defaultWeight
        self.defaultDesign = defaultDesign
        self.defaultColor = defaultColor
        self.alignment = alignment
        self.lineSpacing = lineSpacing
        self.minimumLineHeight = minimumLineHeight.flatMap { $0 > 0 ? $0 : nil }
        self.letterSpacing = letterSpacing
        self.maxLines = max(0, maxLines)
        self.truncationMode = truncationMode
        self.truncationToken = truncationToken
        self.truncationSpans = truncationSpans
    }

    public var plainText: String {
        spans.map { span -> String in
            if let attachment = span.attachment {
                if case .badge(let text, _, _, _, _, _, _, _) = attachment.content {
                    return text
                }
                return span.accessibilityLabel ?? ""
            }
            return span.text
        }.joined()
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
    /// 可选按下文字颜色；非 nil 时宿主按压会驱动 `_RichTextDisplayView` 按需重绘该链接字色。
    public let highlightedTextColor: ComposeColor?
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
    let highlightedTextColor: ComposeColor?

    init(
        spanIndex: Int,
        link: String,
        text: String,
        linkAccessibilityLabel: String?,
        highlightColor: ComposeColor,
        highlightedTextColor: ComposeColor?
    ) {
        self.spanIndex = spanIndex
        self.link = link
        self.text = text
        self.linkAccessibilityLabel = linkAccessibilityLabel
        self.highlightColor = highlightColor
        self.highlightedTextColor = highlightedTextColor
    }
}

/// 不可变内联附件度量与绘制盒（由 `CTRunDelegate` 持有并在 `dealloc` 中释放）。
private final class _AttachmentBox: NSObject, @unchecked Sendable {
    let content: RichTextAttachmentContent
    let contentSize: CGSize
    let horizontalInset: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    let badgeLine: CTLine?
    let badgeLineSize: CGSize
    let badgeAscent: CGFloat
    let badgeDescent: CGFloat

    var runWidth: CGFloat {
        contentSize.width + horizontalInset * 2
    }

    init(
        content: RichTextAttachmentContent,
        contentSize: CGSize,
        horizontalInset: CGFloat,
        ascent: CGFloat,
        descent: CGFloat,
        badgeLine: CTLine? = nil,
        badgeLineSize: CGSize = .zero,
        badgeAscent: CGFloat = 0,
        badgeDescent: CGFloat = 0
    ) {
        self.content = content
        self.contentSize = contentSize
        self.horizontalInset = horizontalInset
        self.ascent = ascent
        self.descent = descent
        self.badgeLine = badgeLine
        self.badgeLineSize = badgeLineSize
        self.badgeAscent = badgeAscent
        self.badgeDescent = badgeDescent
    }
}

private let _richTextStyleAttrKey = NSAttributedString.Key("ViewCompose.RichTextSpanStyle")
private let _richTextLinkAttrKey = NSAttributedString.Key("ViewCompose.RichTextLinkSpan")
private let _richTextAttachmentAttrKey = NSAttributedString.Key("ViewCompose.RichTextAttachment")

private func _makeAttachmentRunDelegate(box: _AttachmentBox) -> CTRunDelegate? {
    var callbacks = CTRunDelegateCallbacks(
        version: kCTRunDelegateCurrentVersion,
        dealloc: { refCon in
            Unmanaged<_AttachmentBox>.fromOpaque(refCon).release()
        },
        getAscent: { refCon in
            Unmanaged<_AttachmentBox>.fromOpaque(refCon).takeUnretainedValue().ascent
        },
        getDescent: { refCon in
            Unmanaged<_AttachmentBox>.fromOpaque(refCon).takeUnretainedValue().descent
        },
        getWidth: { refCon in
            Unmanaged<_AttachmentBox>.fromOpaque(refCon).takeUnretainedValue().runWidth
        }
    )
    let retained = Unmanaged.passRetained(box).toOpaque()
    if let delegate = CTRunDelegateCreate(&callbacks, retained) {
        return delegate
    }
    Unmanaged<_AttachmentBox>.fromOpaque(retained).release()
    return nil
}

private func _resolveAttachmentCGImage(
    _ content: RichTextAttachmentContent,
    resolveColor: (ComposeColor) -> CGColor
) -> CGImage? {
    switch content {
    case .cgImage(let boxed, _):
        return boxed.cgImage
    case .systemImage(let name, let pointSize, let weight, let tint):
        #if canImport(UIKit)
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
        guard var img = UIImage(systemName: name, withConfiguration: config) else { return nil }
        if let tint {
            img = img.withTintColor(UIColor(cgColor: resolveColor(tint)), renderingMode: .alwaysOriginal)
        }
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: img.size, format: format)
        return renderer.image { _ in
            img.draw(in: CGRect(origin: .zero, size: img.size))
        }.cgImage
        #elseif canImport(AppKit) && !targetEnvironment(macCatalyst)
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
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else {
            return nil
        }
        var rect = CGRect(origin: .zero, size: img.size)
        guard let rawCG = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        guard let tint else { return rawCG }
        return _tintCGImage(rawCG, color: resolveColor(tint))
        #else
        return nil
        #endif
    case .namedImage(let name, let tint):
        #if canImport(UIKit)
        guard let img = UIImage(named: name) else { return nil }
        guard let rawCG = img.cgImage else { return nil }
        return tint.map { _tintCGImage(rawCG, color: resolveColor($0)) } ?? rawCG
        #elseif canImport(AppKit) && !targetEnvironment(macCatalyst)
        guard let img = NSImage(named: NSImage.Name(name)) else { return nil }
        var rect = CGRect(origin: .zero, size: img.size)
        guard let rawCG = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        return tint.map { _tintCGImage(rawCG, color: resolveColor($0)) } ?? rawCG
        #else
        return nil
        #endif
    case .badge:
        return nil
    }
}

private func _tintCGImage(_ image: CGImage, color: CGColor) -> CGImage? {
    let w = image.width
    let h = image.height
    guard w > 0, h > 0 else { return image }
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: w,
        height: h,
        bitsPerComponent: 8,
        bytesPerRow: w * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return image
    }
    let rect = CGRect(x: 0, y: 0, width: w, height: h)
    ctx.clip(to: rect, mask: image)
    ctx.setFillColor(color)
    ctx.fill(rect)
    return ctx.makeImage()
}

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
    /// 缓存存在 `highlightedTextColor` 的 spanIndex 集合，用于零重绘快路径判断。
    let textColorHighlightSpanIndices: Set<Int>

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
        self.textColorHighlightSpanIndices = Set(
            linkTargets.compactMap { $0.highlightedTextColor != nil ? $0.spanIndex : nil }
        )
    }

    /// 判断指定 `spanIndex` 是否配置了按下文字色（若未配置，宿主可完全跳过重绘）。
    public func hasHighlightedTextColor(forSpanIndex spanIndex: Int) -> Bool {
        textColorHighlightSpanIndices.contains(spanIndex)
    }

    /// 按实际容器宽度返回每个链接片段的局部命中矩形。
    public func resolvedLinkRects(inWidth containerWidth: CGFloat) -> [(target: RichTextLinkTarget, rect: CGRect)] {
        linkTargets.map { target in
            let lineW = target.lineIndex < lineWidths.count ? lineWidths[target.lineIndex] : 0
            return (target, target.rect(inWidth: containerWidth, lineWidth: lineW, alignment: alignment))
        }
    }

    /// 将预排版富文本产物直接绘制到 CGContext（按 run 实时解析动态 `ComposeColor`，完整支持 Dark Mode、下划线、删除线、内联附件与按下变字色）。
    public func draw(
        in rect: CGRect,
        context ctx: CGContext,
        flipped: Bool = true,
        highlightedSpanIndex: Int? = nil,
        highlightedTextColorOverride: ComposeColor? = nil,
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
                let linkBox = attrs[_richTextLinkAttrKey] as? _LinkSpanBox

                if let attachmentBox = attrs[_richTextAttachmentAttrKey] as? _AttachmentBox {
                    let glyphCount = CTRunGetGlyphCount(run)
                    guard glyphCount > 0 else { continue }
                    var firstPos = CGPoint.zero
                    CTRunGetPositions(run, CFRange(location: 0, length: 1), &firstPos)
                    let boxRect = CGRect(
                        x: drawX + firstPos.x + attachmentBox.horizontalInset,
                        y: -origin.y - attachmentBox.descent,
                        width: attachmentBox.contentSize.width,
                        height: attachmentBox.contentSize.height
                    )
                    drawAttachment(attachmentBox, in: boxRect, context: ctx, resolveColor: resolveColor)
                    continue
                }

                let activeTextColor: ComposeColor? = {
                    guard let activeIndex = highlightedSpanIndex, let linkBox, linkBox.spanIndex == activeIndex else {
                        return nil
                    }
                    return linkBox.highlightedTextColor ?? highlightedTextColorOverride
                }()
                let resolvedTextColor = activeTextColor ?? styleBox?.color
                let cgColor = resolvedTextColor.map(resolveColor) ?? fallbackCGColor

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

    private func drawAttachment(
        _ box: _AttachmentBox,
        in rect: CGRect,
        context ctx: CGContext,
        resolveColor: (ComposeColor) -> CGColor
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        switch box.content {
        case .badge(_, _, _, let textColor, let backgroundColor, let cornerRadius, _, _):
            let r = min(max(0, cornerRadius), min(rect.width, rect.height) / 2)
            let bgPath = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
            ctx.addPath(bgPath)
            ctx.setFillColor(resolveColor(backgroundColor))
            ctx.fillPath()
            if let badgeLine = box.badgeLine {
                let textX = rect.minX + (rect.width - box.badgeLineSize.width) / 2
                let textH = box.badgeAscent + box.badgeDescent
                let textBaselineY = rect.minY + (rect.height - textH) / 2 + box.badgeDescent
                ctx.setFillColor(resolveColor(textColor))
                ctx.textPosition = CGPoint(x: textX, y: textBaselineY)
                CTLineDraw(badgeLine, ctx)
            }
        case .cgImage(_, let cornerRadius):
            guard let cgImage = _resolveAttachmentCGImage(box.content, resolveColor: resolveColor) else { return }
            if cornerRadius > 0 {
                let r = min(cornerRadius, min(rect.width, rect.height) / 2)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
                ctx.clip()
            }
            ctx.draw(cgImage, in: rect)
        case .systemImage, .namedImage:
            guard let cgImage = _resolveAttachmentCGImage(box.content, resolveColor: resolveColor) else { return }
            ctx.draw(cgImage, in: rect)
        }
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
        minimumLineHeight: CGFloat? = nil,
        letterSpacing: CGFloat = 0,
        maxLines: Int = 0,
        truncationMode: TextTruncationMode = .tail,
        truncationToken: String = "\u{2026}",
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
            minimumLineHeight: minimumLineHeight,
            letterSpacing: letterSpacing,
            maxLines: maxLines,
            truncationMode: truncationMode,
            truncationToken: truncationToken
        )
        self.cache = cache
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        let hasContent = spec.spans.contains { $0.attachment != nil || !$0.text.isEmpty }
        let plainText = spec.plainText
        guard hasContent else {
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

    private static func makeAttachmentBox(
        _ attachment: RichTextAttachment,
        referenceFont: CTFont
    ) -> _AttachmentBox {
        let refAscent = CTFontGetAscent(referenceFont)
        let refDescent = CTFontGetDescent(referenceFont)
        let refCapCenter = (refAscent - refDescent) / 2

        var badgeLine: CTLine?
        var badgeLineSize: CGSize = .zero
        var badgeAscent: CGFloat = 0
        var badgeDescent: CGFloat = 0
        let contentSize: CGSize

        switch attachment.content {
        case .badge(let text, let fontSize, let weight, _, _, _, let hPad, let vPad):
            let badgeFont = _resolveCTFont(fontName: nil, fontSize: fontSize, weight: weight, design: .default)
            let attrs: [CFString: Any] = [
                kCTFontAttributeName: badgeFont,
                kCTForegroundColorFromContextAttributeName: kCFBooleanTrue as Any,
            ]
            let cfAttr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attrs as CFDictionary)!
            let line = CTLineCreateWithAttributedString(cfAttr)
            let w = CGFloat(CTLineGetTypographicBounds(line, &badgeAscent, &badgeDescent, nil))
            badgeLine = line
            badgeLineSize = CGSize(width: w, height: badgeAscent + badgeDescent)
            let autoSize = CGSize(
                width: ceil(w + hPad * 2),
                height: ceil(badgeAscent + badgeDescent + vPad * 2)
            )
            contentSize = attachment.size ?? autoSize
        case .cgImage(let boxed, _):
            contentSize = attachment.size ?? boxed.pointSize
        case .systemImage(_, let pointSize, _, _):
            let side = ceil(pointSize * 1.15)
            contentSize = attachment.size ?? CGSize(width: side, height: side)
        case .namedImage:
            contentSize = attachment.size ?? CGSize(width: 16, height: 16)
        }

        // 将附件垂直居中对齐到参考字体字形中线，再叠加自定义 baselineOffset
        let halfH = contentSize.height / 2
        let centerY = refCapCenter + attachment.baselineOffset
        let ascent = max(0, centerY + halfH)
        let descent = max(0, halfH - centerY)

        return _AttachmentBox(
            content: attachment.content,
            contentSize: contentSize,
            horizontalInset: attachment.horizontalInset,
            ascent: ascent,
            descent: descent,
            badgeLine: badgeLine,
            badgeLineSize: badgeLineSize,
            badgeAscent: badgeAscent,
            badgeDescent: badgeDescent
        )
    }

    private static func measureCoreText(
        spec: RichTextSpec,
        plainText: String,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> RichTextLayoutArtifact {
        let paragraphStyle = _makeParagraphStyle(lineSpacing: spec.lineSpacing, minimumLineHeight: spec.minimumLineHeight)

        let attributed = NSMutableAttributedString()
        var hasLinks = false

        for (spanIndex, span) in spec.spans.enumerated() where span.attachment != nil || !span.text.isEmpty {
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
            if spec.letterSpacing != 0 && span.attachment == nil {
                attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: Double(spec.letterSpacing))
            }

            let segmentString: String
            if let attachment = span.attachment {
                let box = makeAttachmentBox(attachment, referenceFont: font)
                attrs[_richTextAttachmentAttrKey] = box
                if let delegate = _makeAttachmentRunDelegate(box: box) {
                    attrs[NSAttributedString.Key(kCTRunDelegateAttributeName as String)] = delegate
                }
                segmentString = "\u{FFFC}"
            } else {
                segmentString = span.text
            }

            if let link = span.link {
                hasLinks = true
                let resolvedHighlight = span.highlightColor ?? resolvedColor.opacity(0.16)
                attrs[_richTextLinkAttrKey] = _LinkSpanBox(
                    spanIndex: spanIndex,
                    link: link,
                    text: span.accessibilityLabel ?? span.text,
                    linkAccessibilityLabel: span.accessibilityLabel,
                    highlightColor: resolvedHighlight,
                    highlightedTextColor: span.highlightedTextColor
                )
            }
            attributed.append(NSAttributedString(string: segmentString, attributes: attrs))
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

        if isTruncated, let ctTruncation = spec.truncationMode.ctTruncationType, lastLineRange.location < totalUTF16Length {
            let tokenAttributed: NSAttributedString
            if let customSpans = spec.truncationSpans, !customSpans.isEmpty {
                let built = NSMutableAttributedString()
                let baseSpanIndex = spec.spans.count
                for (offset, span) in customSpans.enumerated() where span.attachment != nil || !span.text.isEmpty {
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
                        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                        _richTextStyleAttrKey: styleBox,
                    ]
                    if spec.letterSpacing != 0 && span.attachment == nil {
                        attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: Double(spec.letterSpacing))
                    }
                    let segmentString: String
                    if let attachment = span.attachment {
                        let box = makeAttachmentBox(attachment, referenceFont: font)
                        attrs[_richTextAttachmentAttrKey] = box
                        if let delegate = _makeAttachmentRunDelegate(box: box) {
                            attrs[NSAttributedString.Key(kCTRunDelegateAttributeName as String)] = delegate
                        }
                        segmentString = "\u{FFFC}"
                    } else {
                        segmentString = span.text
                    }
                    if let link = span.link {
                        hasLinks = true
                        let resolvedHighlight = span.highlightColor ?? resolvedColor.opacity(0.16)
                        attrs[_richTextLinkAttrKey] = _LinkSpanBox(
                            spanIndex: baseSpanIndex + offset,
                            link: link,
                            text: span.accessibilityLabel ?? span.text,
                            linkAccessibilityLabel: span.accessibilityLabel,
                            highlightColor: resolvedHighlight,
                            highlightedTextColor: span.highlightedTextColor
                        )
                    }
                    built.append(NSAttributedString(string: segmentString, attributes: attrs))
                }
                tokenAttributed = built
            } else {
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
                var tokenAttrs: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): tokenFont,
                    NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                    _richTextStyleAttrKey: tokenStyle,
                ]
                if spec.letterSpacing != 0 {
                    tokenAttrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: Double(spec.letterSpacing))
                }
                let tokenString = spec.truncationToken.isEmpty ? "\u{2026}" : spec.truncationToken
                tokenAttributed = NSAttributedString(string: tokenString, attributes: tokenAttrs)
            }
            let tokenLine = CTLineCreateWithAttributedString(tokenAttributed)

            let remainingLength = totalUTF16Length - lastLineRange.location
            let maxWindow = max(lastLineRange.length * 4, 256)
            let nsFull = attributed.string as NSString
            let tailMutable: NSMutableAttributedString
            if ctTruncation == .end || remainingLength <= maxWindow {
                let boundedLength: Int
                if remainingLength > maxWindow {
                    let probe = lastLineRange.location + maxWindow - 1
                    let composed = nsFull.rangeOfComposedCharacterSequence(at: probe)
                    boundedLength = min(remainingLength, NSMaxRange(composed) - lastLineRange.location)
                } else {
                    boundedLength = remainingLength
                }
                tailMutable = NSMutableAttributedString(attributedString: attributed.attributedSubstring(from: NSRange(location: lastLineRange.location, length: boundedLength)))
            } else if ctTruncation == .start {
                let tailStartRaw = max(lastLineRange.location, totalUTF16Length - maxWindow)
                let composed = nsFull.rangeOfComposedCharacterSequence(at: tailStartRaw)
                let tailStart = max(lastLineRange.location, composed.location)
                tailMutable = NSMutableAttributedString(attributedString: attributed.attributedSubstring(from: NSRange(location: tailStart, length: totalUTF16Length - tailStart)))
            } else {
                let halfWindow = max(64, maxWindow / 2)
                let headProbe = lastLineRange.location + halfWindow - 1
                let headEnd = min(totalUTF16Length, NSMaxRange(nsFull.rangeOfComposedCharacterSequence(at: headProbe)))
                let tailProbe = max(headEnd, totalUTF16Length - halfWindow)
                let tailStart = max(headEnd, nsFull.rangeOfComposedCharacterSequence(at: tailProbe).location)
                tailMutable = NSMutableAttributedString(attributedString: attributed.attributedSubstring(from: NSRange(location: lastLineRange.location, length: headEnd - lastLineRange.location)))
                tailMutable.append(tokenAttributed)
                tailMutable.append(attributed.attributedSubstring(from: NSRange(location: tailStart, length: totalUTF16Length - tailStart)))
            }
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
            if let truncated = CTLineCreateTruncatedLine(tailLine, Double(maxWidth), ctTruncation, tokenLine) {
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
                            highlightedTextColor: box.highlightedTextColor,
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
