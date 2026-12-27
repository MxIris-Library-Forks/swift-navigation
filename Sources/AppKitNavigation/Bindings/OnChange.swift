#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  public import AppKit
  public import SwiftNavigation

  extension NSObject {
    /// Runs an action each time the value that a closure returns has changed.
    ///
    /// Like SwiftUI's `onChange(of:initial:_:)`, but for AppKit. Use it for what is to happen once
    /// for a change, rather than each time something `observe` reads changes: scrolling to the top
    /// when another document is shown, for one.
    ///
    /// ```swift
    /// override func viewDidLoad() {
    ///   super.viewDidLoad()
    ///   onChange(of: { [unowned self] in model.document?.id }) { [unowned self] _, _ in
    ///     scrollView.documentView?.scroll(.zero)
    ///   }
    /// }
    /// ```
    ///
    /// The action runs on the main queue after the change, as `observe` does, once however many
    /// changes were made in one go. State that changed without the value being another one does not
    /// run it, and neither does state that only the action reads.
    ///
    /// The object keeps the observation, as with `observe`, so both closures should capture it as
    /// `unowned` or `weak`.
    ///
    /// - Parameters:
    ///   - value: A closure that reads observable state and returns the value to compare.
    ///   - initial: Whether the action should also run now, with the current value as both the old
    ///     and the new one.
    ///   - action: A closure to run when the value has changed.
    ///   - oldValue: The value before the change.
    ///   - newValue: The value after it.
    /// - Returns: A token that stops the observation once cancelled.
    @MainActor
    @discardableResult
    public func onChange<Value: Equatable>(
      of value: @escaping () -> Value,
      initial: Bool = false,
      _ action: @escaping (_ oldValue: Value, _ newValue: Value) -> Void
    ) -> ObserveToken {
      var lastValue: Value?
      let token = observeRead({ value() }) { newValue, _ in
        let oldValue = lastValue
        lastValue = newValue
        if let oldValue {
          guard oldValue != newValue else { return }
          action(oldValue, newValue)
        } else if initial {
          action(newValue, newValue)
        }
      }
      appKitNavigationHold(token)
      return token
    }

    /// Runs an action each time the value that a closure returns has changed.
    ///
    /// Behaves as the overload whose action is given the old and the new value, for an action that
    /// has no use for them.
    ///
    /// - Parameters:
    ///   - value: A closure that reads observable state and returns the value to compare.
    ///   - initial: Whether the action should also run now.
    ///   - action: A closure to run when the value has changed.
    /// - Returns: A token that stops the observation once cancelled.
    @MainActor
    @discardableResult
    public func onChange<Value: Equatable>(
      of value: @escaping () -> Value,
      initial: Bool = false,
      _ action: @escaping () -> Void
    ) -> ObserveToken {
      onChange(of: value, initial: initial) { _, _ in action() }
    }
  }

#endif
