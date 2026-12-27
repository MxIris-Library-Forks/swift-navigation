#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  public import AppKit

  extension NSWindow {
    /// Attaches an alert to this window as a sheet while a binding to optional alert state holds a
    /// value.
    ///
    /// Like `alert(_:action:)` in SwiftUINavigation, but for AppKit. The model holds what the alert
    /// says and which actions it offers, and is told which action the user chose:
    ///
    /// ```swift
    /// window.alert($model.alert) { [unowned self] action in
    ///   model.alertButtonClicked(action)
    /// }
    /// ```
    ///
    /// The alert behaves as other content of ``sheet(isPresented:onDismiss:content:)`` does, and does
    /// not keep the user from quitting the app: asked to quit, AppKit ends the alert first, and the
    /// binding is set to `nil`.
    ///
    /// For a model with a type of its own for what it asks, use `sheet(item:onDismiss:content:)` with
    /// ``AppKit/NSAlert/init(title:message:style:configure:)`` instead.
    ///
    /// - Parameters:
    ///   - state: A binding to optional alert state. When the user clicks one of the buttons, its
    ///     action is passed to `handler`, and the binding is set to `nil`.
    ///   - onDismiss: The closure to execute once the alert has left the screen.
    ///   - handler: A closure that is called with the action of the button the user clicked, or
    ///     `nil` for a button without one.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func alert<Action>(
      _ state: UIBinding<AlertState<Action>?>,
      onDismiss: (() -> Void)? = nil,
      action handler: @escaping (_ action: Action?) -> Void
    ) -> ObserveToken {
      sheet(item: state, onDismiss: onDismiss) { NSAlert(state: $0, handler: handler) }
    }

    /// Attaches an alert to this window as a sheet while a binding to optional alert state holds a
    /// value, for an alert whose buttons only dismiss it.
    ///
    /// Behaves as ``alert(_:onDismiss:action:)`` does.
    ///
    /// - Parameters:
    ///   - state: A binding to optional alert state. When the user dismisses the alert, the binding
    ///     is set to `nil`.
    ///   - onDismiss: The closure to execute once the alert has left the screen.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func alert(
      _ state: UIBinding<AlertState<Never>?>,
      onDismiss: (() -> Void)? = nil
    ) -> ObserveToken {
      alert(state, onDismiss: onDismiss) { _ in }
    }

    /// Attaches an alert that describes an error to this window as a sheet while a binding to an
    /// optional error holds a value.
    ///
    /// ```swift
    /// window.alert(error: $model.error)
    /// ```
    ///
    /// The alert is the one that `NSAlert(error:)` makes. For an error with recovery options, such
    /// as a `RecoverableError`, it has a button for each, and the option the user chooses is
    /// attempted once the alert has left the screen. The alert does not keep the user from quitting
    /// the app.
    ///
    /// While the alert is shown, another error with another description replaces it.
    ///
    /// - Parameters:
    ///   - error: A binding to an optional error. When the user dismisses the alert, the binding is
    ///     set to `nil`.
    ///   - onDismiss: The closure to execute once the alert has left the screen.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func alert<Failure: Error>(
      error: UIBinding<Failure?>,
      onDismiss: (() -> Void)? = nil
    ) -> ObserveToken {
      bindAlert(SheetStyle(parentWindow: self), error: error, onDismiss: onDismiss)
    }
  }

  extension NSViewController {
    /// Attaches an alert as a sheet to the window that shows this view controller while a binding
    /// to optional alert state holds a value.
    ///
    /// Behaves as ``AppKit/NSWindow/alert(_:onDismiss:action:)`` does, and waits until the view is
    /// on screen, so that `viewDidLoad` is a good place to call it.
    ///
    /// - Parameters:
    ///   - state: A binding to optional alert state. When the user clicks one of the buttons, its
    ///     action is passed to `handler`, and the binding is set to `nil`.
    ///   - onDismiss: The closure to execute once the alert has left the screen.
    ///   - handler: A closure that is called with the action of the button the user clicked, or
    ///     `nil` for a button without one.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func alert<Action>(
      _ state: UIBinding<AlertState<Action>?>,
      onDismiss: (() -> Void)? = nil,
      action handler: @escaping (_ action: Action?) -> Void
    ) -> ObserveToken {
      sheet(item: state, onDismiss: onDismiss) { NSAlert(state: $0, handler: handler) }
    }

    /// Attaches an alert as a sheet to the window that shows this view controller while a binding
    /// to optional alert state holds a value, for an alert whose buttons only dismiss it.
    ///
    /// Behaves as ``alert(_:onDismiss:action:)`` does.
    ///
    /// - Parameters:
    ///   - state: A binding to optional alert state. When the user dismisses the alert, the binding
    ///     is set to `nil`.
    ///   - onDismiss: The closure to execute once the alert has left the screen.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func alert(
      _ state: UIBinding<AlertState<Never>?>,
      onDismiss: (() -> Void)? = nil
    ) -> ObserveToken {
      alert(state, onDismiss: onDismiss) { _ in }
    }

    /// Attaches an alert that describes an error as a sheet to the window that shows this view
    /// controller while a binding to an optional error holds a value.
    ///
    /// Behaves as ``AppKit/NSWindow/alert(error:onDismiss:)`` does, and waits until the view is on
    /// screen.
    ///
    /// - Parameters:
    ///   - error: A binding to an optional error. When the user dismisses the alert, the binding is
    ///     set to `nil`.
    ///   - onDismiss: The closure to execute once the alert has left the screen.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func alert<Failure: Error>(
      error: UIBinding<Failure?>,
      onDismiss: (() -> Void)? = nil
    ) -> ObserveToken {
      bindAlert(SheetStyle(presenter: self), error: error, onDismiss: onDismiss)
    }
  }

  extension NSObject {
    @MainActor
    fileprivate func bindAlert<Failure: Error>(
      _ style: SheetStyle<NSAlert>,
      error: UIBinding<Failure?>,
      onDismiss: (() -> Void)?
    ) -> ObserveToken {
      let recovery = ErrorRecovery()
      return bindPresentation(style, item: error, id: { ErrorIdentity($0) }) {
        // NB: Only now has the binding been cleared, so that a recovery that fails can set it to
        //     the same error again.
        let attempt = recovery.attempt
        recovery.attempt = nil
        onDismiss?()
        attempt?()
      } content: { shownError in
        // NB: Cleared with the click, rather than once the alert has gone: an error may not be
        //     recognized any more by then, if it describes itself in other words each time.
        NSAlert(error: shownError.wrappedValue) { attempt in
          recovery.attempt = attempt
          error.wrappedValue = nil
        }
      }
    }
  }

  /// The recovery that the user chose in an alert, until the alert has left the screen.
  @MainActor
  private final class ErrorRecovery {
    var attempt: (@MainActor () -> Void)?
  }

  /// Tells errors apart by their domain and code, and by what an alert says about them.
  ///
  /// Not by comparing `NSError`s: errors of one type without a `userInfo` are equal then, whatever
  /// values they carry, and one that makes its `userInfo` anew each time is not equal to itself.
  private struct ErrorIdentity: Hashable {
    let domain: String
    let code: Int
    let description: String

    init(_ error: any Error) {
      let error = error as NSError
      domain = error.domain
      code = error.code
      description = error.localizedDescription
    }
  }

  extension NSAlert {
    /// Creates an alert that describes an error, and calls `didAnswer` when the user clicks one of
    /// its buttons, with the recovery the button stands for, if any.
    fileprivate convenience init(
      error: any Error,
      didAnswer: @escaping (_ attemptRecovery: (@MainActor () -> Void)?) -> Void
    ) {
      self.init(error: error)
      appKitNavigationLetsAppQuit()
      let error = error as NSError
      // NB: Any object that has the method will do. The one Swift makes for a 'RecoverableError' is
      //     not an 'NSObject'.
      let recoveryAttempter = error.recoveryAttempter as AnyObject?
      let recoveryOptionCount = error.localizedRecoveryOptions?.count ?? 0
      for (index, button) in buttons.enumerated() {
        button.createActionProxyIfNeeded().addBindingAction { _ in
          guard let recoveryAttempter, index < recoveryOptionCount else { return didAnswer(nil) }
          didAnswer {
            _ = recoveryAttempter.attemptRecovery?(fromError: error, optionIndex: index)
          }
        }
      }
    }
  }

#endif
