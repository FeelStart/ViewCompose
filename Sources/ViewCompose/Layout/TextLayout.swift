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

// MARK: - 字体与文本对齐原语（Sendable / Hashable，线程无关）

public enum FontWeight: Hashable, Sendable {
    case ultraLight
    case thin
    case light
    case regular
    case medium
    case semibold
    case bold
    case heavy
    case black

    var ctWeight: CGFloat {
        switch self {
        case .ultraLight: -0.8
        case .thin: -0.6
        case .light: -0.4
        case .regular: 0.0
        case .medium: 0.23
        case .semibold: 0.3
        case .bold: 0.4
        case .heavy: 0.56
        case .black: 0.62
        }
    }
}

public enum FontDesign: Hashable, Sendable {
    case `default`
    case monospaced
    case rounded
    case serif
}

public enum TextAlignment: Hashable, Sendable {
    case leading
    case center
    case trailing
}

/// 文本溢出截断模式（默认 `.tail` 尾部省略号）。
public enum TextTruncationMode: Hashable, Sendable {
    case tail
    case middle
    case head
    case clip

    var ctTruncationType: CTLineTruncationType? {
        switch self {
        case .tail: .end
        case .middle: .middle
        case .head: .start
        case .clip: nil
        }
    }
}

// MARK: - 纯值文本规格（Sendable / Hashable，可跨线程与缓存）

public struct TextSpec: Hashable, Sendable {
    public var text: String
    public var fontName: String?
    public var fontSize: CGFloat
    public var weight: FontWeight
    public var design: FontDesign
    public var alignment: TextAlignment
    public var lineSpacing: CGFloat
    /// 可选最小行高（`nil` 或 `<= 0` 表示使用字体默认行高）。
    public var minimumLineHeight: CGFloat?
    /// 字间距（kerning，单位 pt；`0` 表示默认字距）。
    public var letterSpacing: CGFloat
    public var maxLines: Int
    /// 文本溢出截断方式（默认 `.tail` 尾部省略号）。
    public var truncationMode: TextTruncationMode
    /// 自定义省略符号（默认 `"…"`，仅在 `truncationMode != .clip` 时生效）。
    public var truncationToken: String
    public var underline: Bool
    public var strikethrough: Bool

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
        strikethrough: Bool = false
    ) {
        self.text = text
        self.fontName = fontName
        self.fontSize = fontSize
        self.weight = weight
        self.design = design
        self.alignment = alignment
        self.lineSpacing = lineSpacing
        self.minimumLineHeight = minimumLineHeight.flatMap { $0 > 0 ? $0 : nil }
        self.letterSpacing = letterSpacing
        self.maxLines = max(0, maxLines)
        self.truncationMode = truncationMode
        self.truncationToken = truncationToken
        self.underline = underline
        self.strikethrough = strikethrough
    }
}

// MARK: - CoreText 不可变排版产物（后台生成，主线程直接绘制）

public final class TextLayoutArtifact: @unchecked Sendable {
    public let text: String
    public let size: CGSize
    public let lineCount: Int
    public let isTruncated: Bool
    public let alignment: TextAlignment
    public let fontSize: CGFloat
    public let underline: Bool
    public let strikethrough: Bool
    public let firstBaseline: CGFloat?
    public let lines: [CTLine]
    public let lineWidths: [CGFloat]
    /// 归一化后的每行基线原点（以文本框左上角为原点，y 向下为正）
    public let lineOrigins: [CGPoint]

    init(
        text: String,
        size: CGSize,
        isTruncated: Bool = false,
        alignment: TextAlignment = .leading,
        fontSize: CGFloat = 15,
        underline: Bool = false,
        strikethrough: Bool = false,
        firstBaseline: CGFloat?,
        lines: [CTLine],
        lineWidths: [CGFloat] = [],
        lineOrigins: [CGPoint]
    ) {
        self.text = text
        self.size = size
        self.lineCount = lines.count
        self.isTruncated = isTruncated
        self.alignment = alignment
        self.fontSize = fontSize
        self.underline = underline
        self.strikethrough = strikethrough
        self.firstBaseline = firstBaseline
        self.lines = lines
        self.lineWidths = lineWidths
        self.lineOrigins = lineOrigins
    }

    /// 将预排版产物直接绘制到 CGContext（默认适配 flipped 坐标系，如 UIKit / isFlipped AppKit 视图）
    public func draw(
        in rect: CGRect,
        context ctx: CGContext,
        flipped: Bool = true,
        color: CGColor? = nil
    ) {
        guard !lines.isEmpty else { return }
        ctx.saveGState()
        if flipped {
            ctx.translateBy(x: rect.minX, y: rect.minY)
            ctx.scaleBy(x: 1, y: -1)
        } else {
            ctx.translateBy(x: rect.minX, y: rect.maxY)
        }
        if let color {
            ctx.setFillColor(color)
        }

        let thickness = max(1, (fontSize / 15).rounded(.toNearestOrAwayFromZero))

        for (i, line) in lines.enumerated() {
            let origin = lineOrigins[i]
            let lineW = i < lineWidths.count ? lineWidths[i] : 0
            let drawX: CGFloat = switch alignment {
            case .leading: 0
            case .center: max(0, (rect.width - lineW) / 2)
            case .trailing: max(0, rect.width - lineW)
            }
            ctx.textPosition = CGPoint(x: drawX, y: -origin.y)
            CTLineDraw(line, ctx)

            if (underline || strikethrough) && lineW > 0 {
                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                _ = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
                if underline {
                    let underlineY = -(origin.y + max(1.5, descent * 0.45))
                    ctx.fill(CGRect(x: drawX, y: underlineY, width: lineW, height: thickness))
                }
                if strikethrough {
                    let strikeY = -(origin.y - ascent * 0.32)
                    ctx.fill(CGRect(x: drawX, y: strikeY, width: lineW, height: thickness))
                }
            }
        }
        ctx.restoreGState()
    }
}

// MARK: - 线程安全 O(1) LRU 文本测量缓存（响应内存警告自动清理）

public final class TextLayoutCache: @unchecked Sendable {
    private struct CacheKey: Hashable, Sendable {
        let spec: TextSpec
        let maxWidth: CGFloat
        let maxHeight: CGFloat
    }

    public static let shared = TextLayoutCache(capacity: 512)

    private let lock: OSAllocatedUnfairLock<_LRUStorage<CacheKey, TextLayoutArtifact>>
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

    func lookup(spec: TextSpec, maxWidth: CGFloat, maxHeight: CGFloat) -> TextLayoutArtifact? {
        let key = CacheKey(spec: spec, maxWidth: maxWidth, maxHeight: maxHeight)
        return lock.withLock { $0.get(key) }
    }

    func store(_ artifact: TextLayoutArtifact, spec: TextSpec, maxWidth: CGFloat, maxHeight: CGFloat) {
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

func _resolveCTFont(
    fontName: String?,
    fontSize: CGFloat,
    weight: FontWeight,
    design: FontDesign
) -> CTFont {
    if let name = fontName {
        return CTFontCreateWithName(name as CFString, fontSize, nil)
    }
    #if canImport(UIKit)
    let uiWeight: UIFont.Weight = switch weight {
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
    let base = UIFont.systemFont(ofSize: fontSize, weight: uiWeight)
    let uiDesign: UIFontDescriptor.SystemDesign = switch design {
    case .default: .default
    case .monospaced: .monospaced
    case .rounded: .rounded
    case .serif: .serif
    }
    if let designed = base.fontDescriptor.withDesign(uiDesign) {
        return UIFont(descriptor: designed, size: fontSize) as CTFont
    }
    return base as CTFont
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
    let base = NSFont.systemFont(ofSize: fontSize, weight: nsWeight)
    let nsDesign: NSFontDescriptor.SystemDesign = switch design {
    case .default: .default
    case .monospaced: .monospaced
    case .rounded: .rounded
    case .serif: .serif
    }
    if let designed = base.fontDescriptor.withDesign(nsDesign),
       let font = NSFont(descriptor: designed, size: fontSize)
    {
        return font as CTFont
    }
    return base as CTFont
    #else
    let base = CTFontCreateUIFontForLanguage(.system, fontSize, nil)
        ?? CTFontCreateWithName("HelveticaNeue" as CFString, fontSize, nil)
    if weight == .regular { return base }
    let traits: [CFString: Any] = [kCTFontWeightTrait: weight.ctWeight]
    let descriptor = CTFontDescriptorCreateCopyWithAttributes(
        CTFontCopyFontDescriptor(base),
        [kCTFontTraitsAttribute: traits] as CFDictionary
    )
    return CTFontCreateWithFontDescriptor(descriptor, fontSize, nil)
    #endif
}

func _makeParagraphStyle(lineSpacing: CGFloat, minimumLineHeight: CGFloat?) -> CTParagraphStyle {
    var spacing = lineSpacing
    if var minHeight = minimumLineHeight, minHeight > 0 {
        return withUnsafePointer(to: &spacing) { spacingPtr in
            withUnsafePointer(to: &minHeight) { minPtr in
                var settings = [
                    CTParagraphStyleSetting(
                        spec: .lineSpacingAdjustment,
                        valueSize: MemoryLayout<CGFloat>.size,
                        value: spacingPtr
                    ),
                    CTParagraphStyleSetting(
                        spec: .minimumLineHeight,
                        valueSize: MemoryLayout<CGFloat>.size,
                        value: minPtr
                    ),
                ]
                return CTParagraphStyleCreate(&settings, settings.count)
            }
        }
    }
    return withUnsafePointer(to: &spacing) { spacingPtr in
        var setting = CTParagraphStyleSetting(
            spec: .lineSpacingAdjustment,
            valueSize: MemoryLayout<CGFloat>.size,
            value: spacingPtr
        )
        return CTParagraphStyleCreate(&setting, 1)
    }
}

// MARK: - CoreText 线程安全文本叶子节点

public struct TextLayout: Layout, Sendable {
    public var spec: TextSpec
    public var cache: TextLayoutCache?

    public init(_ spec: TextSpec, cache: TextLayoutCache? = .shared) {
        self.spec = spec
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
        self.cache = cache
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        guard !spec.text.isEmpty else {
            let size = constraints.constrain(.zero)
            let artifact = TextLayoutArtifact(
                text: "",
                size: size,
                alignment: spec.alignment,
                fontSize: spec.fontSize,
                underline: spec.underline,
                strikethrough: spec.strikethrough,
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

        let artifact = Self.measureCoreText(spec: spec, maxWidth: boundW, maxHeight: boundH)
        cache?.store(artifact, spec: spec, maxWidth: boundW, maxHeight: boundH)
        return LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(artifact.size)),
            payload: artifact
        )
    }

    private static func resolveCTFont(spec: TextSpec) -> CTFont {
        _resolveCTFont(fontName: spec.fontName, fontSize: spec.fontSize, weight: spec.weight, design: spec.design)
    }

    private static func measureCoreText(spec: TextSpec, maxWidth: CGFloat, maxHeight: CGFloat) -> TextLayoutArtifact {
        let font = resolveCTFont(spec: spec)
        let paragraphStyle = _makeParagraphStyle(lineSpacing: spec.lineSpacing, minimumLineHeight: spec.minimumLineHeight)

        var attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTParagraphStyleAttributeName: paragraphStyle,
            kCTForegroundColorFromContextAttributeName: kCFBooleanTrue as Any,
        ]
        if spec.letterSpacing != 0 {
            attributes[kCTKernAttributeName] = NSNumber(value: Double(spec.letterSpacing))
        }
        let attributed = CFAttributedStringCreate(kCFAllocatorDefault, spec.text as CFString, attributes as CFDictionary)!
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)

        let pathRect = CGRect(x: 0, y: 0, width: maxWidth, height: maxHeight)
        let path = CGPath(rect: pathRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)

        let rawLines = (CTFrameGetLines(frame) as? [CTLine]) ?? []
        let lineCount = spec.maxLines > 0 ? min(rawLines.count, spec.maxLines) : rawLines.count
        guard lineCount > 0 else {
            return TextLayoutArtifact(
                text: spec.text,
                size: .zero,
                alignment: spec.alignment,
                fontSize: spec.fontSize,
                underline: spec.underline,
                strikethrough: spec.strikethrough,
                firstBaseline: nil,
                lines: [],
                lineOrigins: []
            )
        }

        var lines = Array(rawLines.prefix(lineCount))
        var rawOrigins = Array<CGPoint>(repeating: .zero, count: lineCount)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: lineCount), &rawOrigins)

        let totalUTF16Length = CFAttributedStringGetLength(attributed)
        let lastLineRange = CTLineGetStringRange(lines[lineCount - 1])
        let lastLineEnd = lastLineRange.location + lastLineRange.length
        let isTruncated = (spec.maxLines > 0 && rawLines.count > spec.maxLines) || lastLineEnd < totalUTF16Length

        if isTruncated, let ctTruncation = spec.truncationMode.ctTruncationType, lastLineRange.location < totalUTF16Length {
            let nsText = spec.text as NSString
            let tokenString = spec.truncationToken.isEmpty ? "\u{2026}" : spec.truncationToken
            let tokenAttr = CFAttributedStringCreate(kCFAllocatorDefault, tokenString as CFString, attributes as CFDictionary)!
            let tokenLine = CTLineCreateWithAttributedString(tokenAttr)
            let lastLineText = nsText.substring(with: NSRange(location: lastLineRange.location, length: lastLineRange.length))
            let endedWithNewline = lastLineText.hasSuffix("\n") || lastLineText.hasSuffix("\r")

            if endedWithNewline && ctTruncation == .end {
                let candidate = lastLineText.trimmingCharacters(in: .newlines) + tokenString
                let candidateAttr = CFAttributedStringCreate(kCFAllocatorDefault, candidate as CFString, attributes as CFDictionary)!
                let candidateLine = CTLineCreateWithAttributedString(candidateAttr)
                let candidateWidth = CGFloat(CTLineGetTypographicBounds(candidateLine, nil, nil, nil))
                if candidateWidth > maxWidth {
                    lines[lineCount - 1] = CTLineCreateTruncatedLine(candidateLine, Double(maxWidth), .end, tokenLine) ?? tokenLine
                } else {
                    lines[lineCount - 1] = candidateLine
                }
            } else {
                let remainingLength = totalUTF16Length - lastLineRange.location
                let maxWindow = max(lastLineRange.length * 4, 256)
                let rawTail: String
                if ctTruncation == .end || remainingLength <= maxWindow {
                    let boundedLength: Int
                    if remainingLength > maxWindow {
                        let probe = lastLineRange.location + maxWindow - 1
                        let composed = nsText.rangeOfComposedCharacterSequence(at: probe)
                        boundedLength = min(remainingLength, NSMaxRange(composed) - lastLineRange.location)
                    } else {
                        boundedLength = remainingLength
                    }
                    rawTail = nsText.substring(with: NSRange(location: lastLineRange.location, length: boundedLength))
                } else if ctTruncation == .start {
                    // 头部截断：优先保留文本末尾窗口
                    let tailStartRaw = max(lastLineRange.location, totalUTF16Length - maxWindow)
                    let composed = nsText.rangeOfComposedCharacterSequence(at: tailStartRaw)
                    let tailStart = max(lastLineRange.location, composed.location)
                    rawTail = nsText.substring(with: NSRange(location: tailStart, length: totalUTF16Length - tailStart))
                } else {
                    // 中间截断：拼接首尾窗口，确保超长文本依然 O(1) 截断并保留开头与结尾字符
                    let halfWindow = max(64, maxWindow / 2)
                    let headProbe = lastLineRange.location + halfWindow - 1
                    let headEnd = min(totalUTF16Length, NSMaxRange(nsText.rangeOfComposedCharacterSequence(at: headProbe)))
                    let tailProbe = max(headEnd, totalUTF16Length - halfWindow)
                    let tailStart = max(headEnd, nsText.rangeOfComposedCharacterSequence(at: tailProbe).location)
                    let headPart = nsText.substring(with: NSRange(location: lastLineRange.location, length: headEnd - lastLineRange.location))
                    let tailPart = nsText.substring(with: NSRange(location: tailStart, length: totalUTF16Length - tailStart))
                    rawTail = headPart + tokenString + tailPart
                }
                let flattenedTail = rawTail
                    .replacingOccurrences(of: "\r\n", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
                let tailAttr = CFAttributedStringCreate(kCFAllocatorDefault, flattenedTail as CFString, attributes as CFDictionary)!
                let tailLine = CTLineCreateWithAttributedString(tailAttr)
                lines[lineCount - 1] = CTLineCreateTruncatedLine(tailLine, Double(maxWidth), ctTruncation, tokenLine) ?? tokenLine
            }
        }

        let normalizedOrigins = rawOrigins.map { CGPoint(x: $0.x, y: max(0, maxHeight - $0.y)) }

        var maxLineWidth: CGFloat = 0
        var lineWidths: [CGFloat] = []
        lineWidths.reserveCapacity(lineCount)
        var lastDescent: CGFloat = 0
        var lastLeading: CGFloat = 0

        for (i, line) in lines.enumerated() {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            lineWidths.append(width)
            maxLineWidth = max(maxLineWidth, width)
            if i == lineCount - 1 {
                lastDescent = descent
                lastLeading = leading
            }
        }

        let measuredHeight = max(0, normalizedOrigins[lineCount - 1].y + lastDescent + max(0, lastLeading))
        let measuredWidth = min(maxWidth, ceil(maxLineWidth))
        let firstBaseline = normalizedOrigins[0].y

        return TextLayoutArtifact(
            text: spec.text,
            size: CGSize(width: measuredWidth, height: ceil(measuredHeight)),
            isTruncated: isTruncated,
            alignment: spec.alignment,
            fontSize: spec.fontSize,
            underline: spec.underline,
            strikethrough: spec.strikethrough,
            firstBaseline: firstBaseline,
            lines: lines,
            lineWidths: lineWidths,
            lineOrigins: normalizedOrigins
        )
    }
}
#endif
