#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public import AppKit

extension NSAlert {
    /// Creates an alert with a title, a message and the buttons that a closure adds.
    ///
    /// ```swift
    /// window.sheet(item: $model.deletionRequest) { [unowned self] request in
    ///   NSAlert(title: "Delete “\(request.name)”?", message: "This can't be undone.") { alert in
    ///     alert.addButton("Delete", role: .destructive) { [unowned self] in
    ///       model.delete(request)
    ///     }
    ///     alert.addButton("Cancel", role: .cancel)
    ///   }
    /// }
    /// ```
    ///
    /// An alert without buttons of its own has an OK button.
    ///
    /// Shown as a sheet, the alert does not keep the user from quitting the app: asked to quit,
    /// AppKit ends the alert first. Set `window.preventsApplicationTerminationWhenModal` back to
    /// `true` for an alert that has to be answered before.
    ///
    /// - Parameters:
    ///   - title: What the alert says or asks.
    ///   - message: More about it, shown below the title.
    ///   - style: The style of the alert.
    ///   - configure: A closure that is called once, to add buttons and set anything else, such as
    ///     an accessory view.
    public convenience init(
        title: String,
        message: String = "",
        style: NSAlert.Style = .warning,
        configure: (_ alert: NSAlert) -> Void = { _ in }
    ) {
        self.init()
        messageText = title
        informativeText = message
        alertStyle = style
        appKitNavigationLetsAppQuit()
        configure(self)
    }

    /// Creates and returns a alert for displaying an alert using a data description.
    ///
    /// Shown as a sheet, the alert does not keep the user from quitting the app: asked to quit,
    /// AppKit ends the alert first.
    ///
    /// - Parameters:
    ///   - state: A data description of the alert.
    ///   - handler: A closure that is invoked with an action held in `state`.
    public convenience init<Action>(
        state: AlertState<Action>,
        handler: @escaping (_ action: Action?) -> Void
    ) {
        self.init()
        self.messageText = String(state: state.title)
        state.message.map { self.informativeText = String(state: $0) }
        appKitNavigationLetsAppQuit()

        for button in state.buttons {
            addButton(button, action: handler)
        }
    }
}

extension NSAlert {
    /// Adds a button that runs a closure when the user clicks it.
    ///
    /// The first button is the default one, which Return clicks, unless it is destructive. Any
    /// button ends the alert.
    ///
    /// - Parameters:
    ///   - title: The title of the button.
    ///   - role: What the button is for. Escape clicks the button with the cancel role, and one with
    ///     the destructive role looks like it.
    ///   - action: The closure to run when the user clicks the button.
    /// - Returns: The button.
    @discardableResult
    public func addButton(
        _ title: String,
        role: ButtonStateRole? = nil,
        action: @escaping () -> Void = {}
    ) -> NSButton {
        let button = addButton(withTitle: title)
        button.createActionProxyIfNeeded().addBindingAction { _ in action() }
        button.appKitNavigationSetRole(role)
        return button
    }

    public func addButton<Action>(
        _ buttonState: ButtonState<Action>
    ) {
        addButton(buttonState) { _ in }
    }

    public func addButton<Action>(
        _ buttonState: ButtonState<Action>,
        action handler: @escaping (_ action: Action?) -> Void
    ) {
        let button = addButton(String(state: buttonState.label), role: buttonState.role) {
            buttonState.withAction(handler)
        }
        button.setAccessibilityLabel(buttonState.label.accessibilityLabel.map { String(state: $0) })
    }

    /// Lets the user quit the app while the alert is shown as a sheet, as SwiftUI's alerts do.
    ///
    /// Unless an alert has nothing but its OK button, AppKit does not even ask the app otherwise, and
    /// the Quit command seems not to work. This way it ends the alert, and then asks.
    func appKitNavigationLetsAppQuit() {
        window.preventsApplicationTerminationWhenModal = false
    }
}

extension NSButton {
    fileprivate func appKitNavigationSetRole(_ role: ButtonStateRole?) {
        switch role {
        case .destructive: hasDestructiveAction = true
        case .cancel: keyEquivalent = "\u{1b}"
        case nil: break
        }
    }
}
#endif
