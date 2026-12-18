import CoreGraphics
import LayoutCore

// MARK: - ViewBuilder 结构节点（全量条件 Sendable + 结构化 ViewID 派生）

public struct EmptyView: View, Sendable, _ViewLowering, _ViewChildrenProvider {
    public init() {}

    func _makeLayout(id: ViewID) -> any Layout {
        EmptyLayout()
    }

    func _collectViewLayouts(id: ViewID, into buffer: inout [any Layout]) {}
}

public struct OptionalView<Wrapped: View>: View, _ViewLowering, _ViewChildrenProvider {
    public var wrapped: Wrapped?

    public init(_ wrapped: Wrapped?) {
        self.wrapped = wrapped
    }

    func _makeLayout(id: ViewID) -> any Layout {
        guard let wrapped else { return EmptyLayout() }
        return _lowerView(wrapped, id: id.branch(1))
    }

    func _collectViewLayouts(id: ViewID, into buffer: inout [any Layout]) {
        guard let wrapped else { return }
        let branchID = id.branch(1)
        if let provider = wrapped as? any _ViewChildrenProvider {
            provider._collectViewLayouts(id: branchID, into: &buffer)
        } else {
            buffer.append(_lowerView(wrapped, id: branchID))
        }
    }
}

extension OptionalView: Sendable where Wrapped: Sendable {}

public enum EitherView<First: View, Second: View>: View, _ViewLowering, _ViewChildrenProvider {
    case first(First)
    case second(Second)

    func _makeLayout(id: ViewID) -> any Layout {
        switch self {
        case .first(let first): _lowerView(first, id: id.branch(1))
        case .second(let second): _lowerView(second, id: id.branch(2))
        }
    }

    func _collectViewLayouts(id: ViewID, into buffer: inout [any Layout]) {
        switch self {
        case .first(let first):
            let branchID = id.branch(1)
            if let provider = first as? any _ViewChildrenProvider {
                provider._collectViewLayouts(id: branchID, into: &buffer)
            } else {
                buffer.append(_lowerView(first, id: branchID))
            }
        case .second(let second):
            let branchID = id.branch(2)
            if let provider = second as? any _ViewChildrenProvider {
                provider._collectViewLayouts(id: branchID, into: &buffer)
            } else {
                buffer.append(_lowerView(second, id: branchID))
            }
        }
    }
}

extension EitherView: Sendable where First: Sendable, Second: Sendable {}

public struct ArrayView<Element: View>: View, _ViewLowering, _ViewChildrenProvider {
    public var elements: [Element]

    public init(_ elements: [Element]) {
        self.elements = elements
    }

    func _makeLayout(id: ViewID) -> any Layout {
        var lowered: [any Layout] = []
        lowered.reserveCapacity(elements.count)
        _collectViewLayouts(id: id, into: &lowered)
        return _AnyLayoutChildren(children: lowered)
    }

    func _collectViewLayouts(id: ViewID, into buffer: inout [any Layout]) {
        buffer.reserveCapacity(buffer.count + elements.count)
        for (index, element) in elements.enumerated() {
            let childID = _resolveExplicitViewID(element, base: id) ?? id.child(index)
            if let provider = element as? any _ViewChildrenProvider {
                provider._collectViewLayouts(id: childID, into: &buffer)
            } else {
                buffer.append(_lowerView(element, id: childID))
            }
        }
    }
}

extension ArrayView: Sendable where Element: Sendable {}

public struct TupleView<each Child: View>: View, _ViewLowering, _ViewChildrenProvider {
    public var children: (repeat each Child)

    public init(_ children: repeat each Child) {
        self.children = (repeat each children)
    }

    func _makeLayout(id: ViewID) -> any Layout {
        var lowered: [any Layout] = []
        _collectViewLayouts(id: id, into: &lowered)
        return _AnyLayoutChildren(children: lowered)
    }

    func _collectViewLayouts(id: ViewID, into buffer: inout [any Layout]) {
        var index = 0
        for child in repeat each children {
            let childID = _resolveExplicitViewID(child, base: id) ?? id.child(index)
            if let provider = child as? any _ViewChildrenProvider {
                provider._collectViewLayouts(id: childID, into: &buffer)
            } else {
                buffer.append(_lowerView(child, id: childID))
            }
            index += 1
        }
    }
}

extension TupleView: Sendable where repeat each Child: Sendable {}

// MARK: - @ViewBuilder

@resultBuilder
public enum ViewBuilder {
    public static func buildExpression<C: View>(_ expression: C) -> C {
        expression
    }

    public static func buildBlock() -> EmptyView {
        EmptyView()
    }

    public static func buildBlock<C: View>(_ child: C) -> C {
        child
    }

    public static func buildBlock<each C: View>(_ children: repeat each C) -> TupleView<repeat each C> {
        TupleView(repeat each children)
    }

    public static func buildOptional<C: View>(_ component: C?) -> OptionalView<C> {
        OptionalView(component)
    }

    public static func buildEither<First: View, Second: View>(first component: First) -> EitherView<First, Second> {
        .first(component)
    }

    public static func buildEither<First: View, Second: View>(second component: Second) -> EitherView<First, Second> {
        .second(component)
    }

    public static func buildArray<C: View>(_ components: [C]) -> ArrayView<C> {
        ArrayView(components)
    }

    public static func buildLimitedAvailability<C: View>(_ component: C) -> C {
        component
    }
}
