#if canImport(UIKit)
/// 持有令牌即保持订阅，释放或主动取消后停止投递。
@MainActor
public final class LayoutObservation<Value> {
  fileprivate var receive: (@MainActor (Value) -> Void)?

  fileprivate init(receive: @escaping @MainActor (Value) -> Void) {
    self.receive = receive
  }

  public func cancel() {
    receive = nil
  }
}

/// 适合主线程上低成本、单向的局部刷新。
@propertyWrapper @MainActor
public final class LayoutState<Value: Equatable> {
  private var observers: [WeakObserver] = []
  private var revision: UInt64 = 0

  public var projectedValue: LayoutState<Value> { self }

  public var wrappedValue: Value {
    didSet {
      guard oldValue != wrappedValue else { return }

      revision += 1
      let current = revision
      prune()

      for observer in observers {
        // 回调可能同步写入新值，此时丢弃外层过期投递。
        guard revision == current else { break }

        observer.token?.receive?(wrappedValue)
      }
    }
  }

  public init(wrappedValue: Value) {
    self.wrappedValue = wrappedValue
  }

  public func observe(_ receive: @escaping @MainActor (Value) -> Void) -> LayoutObservation<Value> {
    prune()

    let token = LayoutObservation(receive: receive)
    observers.append(WeakObserver(token: token))
    receive(wrappedValue)

    return token
  }

  public func bind<Object: AnyObject>(to object: Object, at path: ReferenceWritableKeyPath<Object, Value>) -> LayoutObservation<Value> {
    observe { [weak object] value in
      object?[keyPath: path] = value
    }
  }

  private func prune() {
    observers.removeAll { $0.token?.receive == nil }
  }
}

extension LayoutState {
  private struct WeakObserver {
    weak var token: LayoutObservation<Value>?
  }
}
#endif
