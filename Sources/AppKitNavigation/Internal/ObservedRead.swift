#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit
  import Observation
  @_spi(Internals) import SwiftNavigation

  /// Calls `apply` with what `read` returns, now and each time observable state that `read`
  /// accessed has changed. What `apply` accesses is not observed.
  ///
  /// `observe` follows everything its closure accesses. That is too much for a closure that updates
  /// a list: the cells it configures read the model as well, and each of them would have the whole
  /// list looked at again whenever something it shows changes.
  ///
  /// Everything else is as with `observe`: `read` runs again on the main queue, with the
  /// transaction of the change, and animations of that transaction surround `apply`.
  ///
  /// - Parameter willChange: Called as soon as what `read` accessed is about to change, on the thread
  ///   that changes it, for something that must not wait for `apply`.
  /// - Returns: A token that the caller has to hold. Nothing else keeps the two closures: once the
  ///   token is gone, or cancelled, neither runs again.
  @MainActor
  func observeRead<Value>(
    _ read: @escaping @MainActor () -> Value,
    willChange: @escaping @Sendable () -> Void = {},
    apply: @escaping @MainActor (_ value: Value, _ transaction: UITransaction) -> Void
  ) -> ObserveToken {
    let observedRead = ObservedRead(read: read, willChange: willChange, apply: apply)
    // NB: The token is what keeps the closures. The model being observed only refers to them weakly,
    //     and so does not hold on to them until its next change, as it does to those of 'observe'.
    let token = ObserveToken { observedRead.isCancelled.withLock { $0 = true } }
    observedRead.run()
    return token
  }

  @MainActor
  private final class ObservedRead<Value> {
    nonisolated let isCancelled = LockIsolated(false)
    private let read: @MainActor () -> Value
    private let willChange: @Sendable () -> Void
    private let apply: @MainActor (_ value: Value, _ transaction: UITransaction) -> Void

    init(
      read: @escaping @MainActor () -> Value,
      willChange: @escaping @Sendable () -> Void,
      apply: @escaping @MainActor (_ value: Value, _ transaction: UITransaction) -> Void
    ) {
      self.read = read
      self.willChange = willChange
      self.apply = apply
    }

    func run() {
      guard !isCancelled.withLock({ $0 }) else { return }
      let value = readTracked { [weak self, willChange] in
        willChange()
        let transaction = UITransaction.current
        DispatchQueue.main.async {
          MainActor._assumeIsolated {
            withUITransaction(transaction) {
              self?.run()
            }
          }
        }
      }
      let transaction = UITransaction.current
      transaction.performAppKitAnimations {
        self.apply(value, transaction)
      }
    }

    private func readTracked(onChange: @escaping @Sendable () -> Void) -> Value {
      withObservationTracking {
        read()
      } onChange: {
        onChange()
      }
    }
  }

#endif
