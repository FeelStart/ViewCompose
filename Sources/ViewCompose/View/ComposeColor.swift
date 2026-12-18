import CoreGraphics

/// 线程安全的跨平台颜色原语（Sendable / Hashable），原生支持 Hex、RGBA、Dark Mode 动态色与系统语义色。
/// 内部存储表示对外隐藏，保证后续扩展色域或系统色板时不产生源码破坏性变更。
public struct ComposeColor: Hashable, Sendable, ExpressibleByIntegerLiteral {
    enum Semantic: Hashable, Sendable {
        case clear
        case label
        case secondaryLabel
        case tertiaryLabel
        case systemBackground
        case secondarySystemBackground
        case groupedBackground
        case separator
    }

    indirect enum Storage: Hashable, Sendable {
        case rgba(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)
        case dynamic(light: ComposeColor, dark: ComposeColor)
        case semantic(Semantic)
        case withAlpha(base: ComposeColor, alpha: CGFloat)
    }

    let storage: Storage

    init(_ storage: Storage) {
        self.storage = storage
    }

    public init(integerLiteral value: UInt32) {
        self = .hex(value)
    }

    public static func hex(_ value: UInt32, alpha: CGFloat = 1) -> ComposeColor {
        ComposeColor(.rgba(
            r: CGFloat((value >> 16) & 0xFF) / 255,
            g: CGFloat((value >> 8) & 0xFF) / 255,
            b: CGFloat(value & 0xFF) / 255,
            a: alpha
        ))
    }

    public static func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> ComposeColor {
        ComposeColor(.rgba(r: r, g: g, b: b, a: a))
    }

    public static func dynamic(light: ComposeColor, dark: ComposeColor) -> ComposeColor {
        ComposeColor(.dynamic(light: light, dark: dark))
    }

    public static func dynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> ComposeColor {
        ComposeColor(.dynamic(light: .hex(light, alpha: alpha), dark: .hex(dark, alpha: alpha)))
    }

    public func opacity(_ alpha: CGFloat) -> ComposeColor {
        let clamped = min(max(alpha, 0), 1)
        if case .rgba(let r, let g, let b, let a) = storage {
            return ComposeColor(.rgba(r: r, g: g, b: b, a: a * clamped))
        }
        return ComposeColor(.withAlpha(base: self, alpha: clamped))
    }

    public static let clear = ComposeColor(.semantic(.clear))
    public static let label = ComposeColor(.semantic(.label))
    public static let secondaryLabel = ComposeColor(.semantic(.secondaryLabel))
    public static let tertiaryLabel = ComposeColor(.semantic(.tertiaryLabel))
    public static let systemBackground = ComposeColor(.semantic(.systemBackground))
    public static let secondarySystemBackground = ComposeColor(.semantic(.secondarySystemBackground))
    public static let groupedBackground = ComposeColor(.semantic(.groupedBackground))
    public static let separator = ComposeColor(.semantic(.separator))
}

#if canImport(UIKit)
import UIKit

public extension ComposeColor {
    var uiColor: UIColor {
        switch storage {
        case .rgba(let r, let g, let b, let a):
            return UIColor(red: r, green: g, blue: b, alpha: a)
        case .dynamic(let light, let dark):
            return UIColor { traits in
                traits.userInterfaceStyle == .dark ? dark.uiColor : light.uiColor
            }
        case .withAlpha(let base, let alpha):
            return base.uiColor.withAlphaComponent(alpha)
        case .semantic(let semantic):
            switch semantic {
            case .clear: return .clear
            case .label: return .label
            case .secondaryLabel: return .secondaryLabel
            case .tertiaryLabel: return .tertiaryLabel
            case .systemBackground: return .systemBackground
            case .secondarySystemBackground: return .secondarySystemBackground
            case .groupedBackground: return .systemGroupedBackground
            case .separator: return .separator
            }
        }
    }
}
#elseif canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

public extension ComposeColor {
    var nsColor: NSColor {
        switch storage {
        case .rgba(let r, let g, let b, let a):
            return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        case .dynamic(let light, let dark):
            return NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark ? dark.nsColor : light.nsColor
            }
        case .withAlpha(let base, let alpha):
            return base.nsColor.withAlphaComponent(alpha)
        case .semantic(let semantic):
            switch semantic {
            case .clear: return .clear
            case .label: return .labelColor
            case .secondaryLabel: return .secondaryLabelColor
            case .tertiaryLabel: return .tertiaryLabelColor
            case .systemBackground: return .windowBackgroundColor
            case .secondarySystemBackground: return .controlBackgroundColor
            case .groupedBackground: return .underPageBackgroundColor
            case .separator: return .separatorColor
            }
        }
    }
}
#endif
