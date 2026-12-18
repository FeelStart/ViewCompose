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

// MARK: - 纯值文本规格（Sendable / Hashable，可跨线程与缓存）

public struct TextSpec: Hashable, Sendable {
    public var text: String
    public var fontName: String?
    public var fontSize: CGFloat
    public var weight: FontWeight
    public var design: FontDesign
    public var alignment: TextAlignment
    public var lineSpacing: CGFloat
    public var maxLines: Int

    public init(
        _ text: String,
        fontName: String? = nil,
        fontSize: CGFloat = 15,
        weight: FontWeight = .regular,
        design: FontDesign = .default,
        alignment: TextAlignment = .leading,
        lineSpacing: CGFloat = 0,
        maxLines: Int = 0
    ) {
        self.text = text
        self.fontName = fontName
        self.fontSize = fontSize
        self.weight = weight
        self.design = design
        self.alignment = alignment
        self.lineSpacing = lineSpacing
        self.maxLines = max(0, maxLines)
    }
}

// MARK: - CoreText 不可变排版产物（后台生成，主线程直接绘制）

public final class TextLayoutArtifact: @unchecked Sendable {
    public let text: String
    public let size: CGSize
    public let lineCount: Int
    public let isTruncated: Bool
    public let alignment: TextAlignment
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
        maxLines: Int = 0,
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
        self.cache = cache
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        guard !spec.text.isEmpty else {
            let size = constraints.constrain(.zero)
            let artifact = TextLayoutArtifact(text: "", size: size, firstBaseline: nil, lines: [], lineOrigins: [])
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
        if let name = spec.fontName {
            return CTFontCreateWithName(name as CFString, spec.fontSize, nil)
        }
        #if canImport(UIKit)
        let uiWeight: UIFont.Weight = switch spec.weight {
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
        let base = UIFont.systemFont(ofSize: spec.fontSize, weight: uiWeight)
        let uiDesign: UIFontDescriptor.SystemDesign = switch spec.design {
        case .default: .default
        case .monospaced: .monospaced
        case .rounded: .rounded
        case .serif: .serif
        }
        if let designed = base.fontDescriptor.withDesign(uiDesign) {
            return UIFont(descriptor: designed, size: spec.fontSize) as CTFont
        }
        return base as CTFont
        #elseif canImport(AppKit) && !targetEnvironment(macCatalyst)
        let nsWeight: NSFont.Weight = switch spec.weight {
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
        let base = NSFont.systemFont(ofSize: spec.fontSize, weight: nsWeight)
        let nsDesign: NSFontDescriptor.SystemDesign = switch spec.design {
        case .default: .default
        case .monospaced: .monospaced
        case .rounded: .rounded
        case .serif: .serif
        }
        if let designed = base.fontDescriptor.withDesign(nsDesign),
           let font = NSFont(descriptor: designed, size: spec.fontSize)
        {
            return font as CTFont
        }
        return base as CTFont
        #else
        let base = CTFontCreateUIFontForLanguage(.system, spec.fontSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue" as CFString, spec.fontSize, nil)
        if spec.weight == .regular { return base }
        let traits: [CFString: Any] = [kCTFontWeightTrait: spec.weight.ctWeight]
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(
            CTFontCopyFontDescriptor(base),
            [kCTFontTraitsAttribute: traits] as CFDictionary
        )
        return CTFontCreateWithFontDescriptor(descriptor, spec.fontSize, nil)
        #endif
    }

    private static func measureCoreText(spec: TextSpec, maxWidth: CGFloat, maxHeight: CGFloat) -> TextLayoutArtifact {
        let font = resolveCTFont(spec: spec)

        var lineSpacing = spec.lineSpacing
        let paragraphStyle = withUnsafePointer(to: &lineSpacing) { ptr -> CTParagraphStyle in
            var setting = CTParagraphStyleSetting(
                spec: .lineSpacingAdjustment,
                valueSize: MemoryLayout<CGFloat>.size,
                value: ptr
            )
            return CTParagraphStyleCreate(&setting, 1)
        }

        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTParagraphStyleAttributeName: paragraphStyle,
            kCTForegroundColorFromContextAttributeName: kCFBooleanTrue as Any,
        ]
        let attributed = CFAttributedStringCreate(kCFAllocatorDefault, spec.text as CFString, attributes as CFDictionary)!
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)

        let pathRect = CGRect(x: 0, y: 0, width: maxWidth, height: maxHeight)
        let path = CGPath(rect: pathRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)

        let rawLines = (CTFrameGetLines(frame) as? [CTLine]) ?? []
        let lineCount = spec.maxLines > 0 ? min(rawLines.count, spec.maxLines) : rawLines.count
        guard lineCount > 0 else {
            return TextLayoutArtifact(text: spec.text, size: .zero, firstBaseline: nil, lines: [], lineOrigins: [])
        }

        var lines = Array(rawLines.prefix(lineCount))
        var rawOrigins = Array<CGPoint>(repeating: .zero, count: lineCount)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: lineCount), &rawOrigins)

        let totalUTF16Length = CFAttributedStringGetLength(attributed)
        let lastLineRange = CTLineGetStringRange(lines[lineCount - 1])
        let lastLineEnd = lastLineRange.location + lastLineRange.length
        let isTruncated = (spec.maxLines > 0 && rawLines.count > spec.maxLines) || lastLineEnd < totalUTF16Length

        if isTruncated, lastLineRange.location < totalUTF16Length {
            let nsText = spec.text as NSString
            let tokenAttr = CFAttributedStringCreate(kCFAllocatorDefault, "\u{2026}" as CFString, attributes as CFDictionary)!
            let tokenLine = CTLineCreateWithAttributedString(tokenAttr)
            let lastLineText = nsText.substring(with: NSRange(location: lastLineRange.location, length: lastLineRange.length))
            let endedWithNewline = lastLineText.hasSuffix("\n") || lastLineText.hasSuffix("\r")

            if endedWithNewline {
                let candidate = lastLineText.trimmingCharacters(in: .newlines) + "\u{2026}"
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
                let boundedLength: Int
                if remainingLength > maxWindow {
                    let probe = lastLineRange.location + maxWindow - 1
                    let composed = nsText.rangeOfComposedCharacterSequence(at: probe)
                    boundedLength = min(remainingLength, NSMaxRange(composed) - lastLineRange.location)
                } else {
                    boundedLength = remainingLength
                }
                let rawTail = nsText.substring(with: NSRange(location: lastLineRange.location, length: boundedLength))
                let flattenedTail = rawTail
                    .replacingOccurrences(of: "\r\n", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
                let tailAttr = CFAttributedStringCreate(kCFAllocatorDefault, flattenedTail as CFString, attributes as CFDictionary)!
                let tailLine = CTLineCreateWithAttributedString(tailAttr)
                lines[lineCount - 1] = CTLineCreateTruncatedLine(tailLine, Double(maxWidth), .end, tokenLine) ?? tokenLine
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
            firstBaseline: firstBaseline,
            lines: lines,
            lineWidths: lineWidths,
            lineOrigins: normalizedOrigins
        )
    }
}
#endif
