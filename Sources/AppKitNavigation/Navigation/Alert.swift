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
    /// The alert behaves as other content of ``sheet(item:onDismiss:content:)`` does, and does not
    /// keep the user from quitting the app: asked to quit, AppKit ends the alert first, and the
    /// binding is set to `nil`.
    ///
    /// A model with a type of its own for what it asks uses ``sheet(item:onDismiss:content:)`` with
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
      } content: { error in
        NSAlert(error: error.wrappedValue) { recovery.attempt = $0 }
      }
    }
  }

  /// The recovery that the user chose in an alert, until the alert has left the screen.
  @MainActor
  private final class ErrorRecovery {
    var attempt: (@MainActor () -> Void)?
  }

  /// Tells errors apart by what an alert says about them as well: errors of one type are equal as
  /// far as `NSError` is concerned, whatever values they carry.
  private struct ErrorIdentity: Hashable {
    let error: NSError
    let description: String

    init(_ error: any Error) {
      self.error = error as NSError
      self.description = error.localizedDescription
    }
  }

  extension NSAlert {
    /// Creates an alert that describes an error, and hands the recovery the user chooses to
    /// `chooseRecovery`.
    fileprivate convenience init(
      error: any Error,
      chooseRecovery: @escaping (_ attempt: @escaping @MainActor () -> Void) -> Void
    ) {
      self.init(error: error)
      appKitNavigationLetsAppQuit()
      let error = error as NSError
      // NB: Any object that has the method will do. The one Swift makes for a 'RecoverableError' is
      //     not an 'NSObject'.
      guard
        let recoveryAttempter = error.recoveryAttempter as AnyObject?,
        let recoveryOptions = error.localizedRecoveryOptions
      else { return }
      for (optionIndex, button) in zip(recoveryOptions.indices, buttons) {
        button.createActionProxyIfNeeded().addBindingAction { _ in
          chooseRecovery {
            _ = recoveryAttempter.attemptRecovery?(fromError: error, optionIndex: optionIndex)
          }
        }
      }
    }
  }

#endif
