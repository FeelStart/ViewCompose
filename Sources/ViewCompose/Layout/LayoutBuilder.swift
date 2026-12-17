import CoreGraphics
import LayoutCore

// MARK: - 内部子节点扁平展开协议（不污染 protocol Layout）

protocol _LayoutChildrenProvider {
    func _collectChildren(into buffer: inout [any Layout])
}

func _collectLayoutChildren(_ layout: any Layout) -> [any Layout] {
    var result: [any Layout] = []
    if let provider = layout as? any _LayoutChildrenProvider {
        provider._collectChildren(into: &result)
    } else {
        result.append(layout)
    }
    return result
}

// MARK: - Builder 结构节点（全量条件 Sendable）

public struct EmptyLayout: Layout, Sendable, _LayoutChildrenProvider {
    public init() {}

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(.zero)))
    }

    func _collectChildren(into buffer: inout [any Layout]) {}
}

public struct OptionalLayout<Wrapped: Layout>: Layout, _LayoutChildrenProvider {
    public var wrapped: Wrapped?

    public init(_ wrapped: Wrapped?) {
        self.wrapped = wrapped
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        wrapped?.layout(in: constraints)
            ?? LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(.zero)))
    }

    func _collectChildren(into buffer: inout [any Layout]) {
        guard let wrapped else { return }
        if let provider = wrapped as? any _LayoutChildrenProvider {
            provider._collectChildren(into: &buffer)
        } else {
            buffer.append(wrapped)
        }
    }
}

extension OptionalLayout: Sendable where Wrapped: Sendable {}

public enum EitherLayout<First: Layout, Second: Layout>: Layout, _LayoutChildrenProvider {
    case first(First)
    case second(Second)

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        switch self {
        case .first(let first): first.layout(in: constraints)
        case .second(let second): second.layout(in: constraints)
        }
    }

    func _collectChildren(into buffer: inout [any Layout]) {
        switch self {
        case .first(let first):
            if let provider = first as? any _LayoutChildrenProvider {
                provider._collectChildren(into: &buffer)
            } else {
                buffer.append(first)
            }
        case .second(let second):
            if let provider = second as? any _LayoutChildrenProvider {
                provider._collectChildren(into: &buffer)
            } else {
                buffer.append(second)
            }
        }
    }
}

extension EitherLayout: Sendable where First: Sendable, Second: Sendable {}

public struct ArrayLayout<Element: Layout>: Layout, _LayoutChildrenProvider {
    public var elements: [Element]

    public init(_ elements: [Element]) {
        self.elements = elements
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        var items: [LayoutResult] = []
        var maxW: CGFloat = 0
        var maxH: CGFloat = 0
        for element in elements {
            let r = element.layout(in: constraints)
            maxW = max(maxW, r.frame.width)
            maxH = max(maxH, r.frame.height)
            items.append(r)
        }
        return LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: maxW, height: maxH))),
            children: items
        )
    }

    func _collectChildren(into buffer: inout [any Layout]) {
        for element in elements {
            if let provider = element as? any _LayoutChildrenProvider {
                provider._collectChildren(into: &buffer)
            } else {
                buffer.append(element)
            }
        }
    }
}

extension ArrayLayout: Sendable where Element: Sendable {}

public struct TupleLayout<each Child: Layout>: Layout, _LayoutChildrenProvider {
    public var children: (repeat each Child)

    public init(_ children: repeat each Child) {
        self.children = (repeat each children)
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        var items: [LayoutResult] = []
        var maxW: CGFloat = 0
        var maxH: CGFloat = 0
        for child in repeat each children {
            let r = child.layout(in: constraints)
            maxW = max(maxW, r.frame.width)
            maxH = max(maxH, r.frame.height)
            items.append(r)
        }
        return LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(CGSize(width: maxW, height: maxH))),
            children: items
        )
    }

    func _collectChildren(into buffer: inout [any Layout]) {
        for child in repeat each children {
            if let provider = child as? any _LayoutChildrenProvider {
                provider._collectChildren(into: &buffer)
            } else {
                buffer.append(child)
            }
        }
    }
}

extension TupleLayout: Sendable where repeat each Child: Sendable {}

// MARK: - @LayoutBuilder

@resultBuilder
public enum LayoutBuilder {
    public static func buildExpression<C: Layout>(_ expression: C) -> C {
        expression
    }

    public static func buildBlock() -> EmptyLayout {
        EmptyLayout()
    }

    public static func buildBlock<C: Layout>(_ child: C) -> C {
        child
    }

    public static func buildBlock<each C: Layout>(_ children: repeat each C) -> TupleLayout<repeat each C> {
        TupleLayout(repeat each children)
    }

    public static func buildOptional<C: Layout>(_ component: C?) -> OptionalLayout<C> {
        OptionalLayout(component)
    }

    public static func buildEither<First: Layout, Second: Layout>(first component: First) -> EitherLayout<First, Second> {
        .first(component)
    }

    public static func buildEither<First: Layout, Second: Layout>(second component: Second) -> EitherLayout<First, Second> {
        .second(component)
    }

    public static func buildArray<C: Layout>(_ components: [C]) -> ArrayLayout<C> {
        ArrayLayout(components)
    }

    public static func buildLimitedAvailability<C: Layout>(_ component: C) -> C {
        component
    }
}
