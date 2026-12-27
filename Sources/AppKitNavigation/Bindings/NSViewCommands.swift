#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  public import AppKit
  public import SwiftNavigation

  /// What the user wants when pressing a key other than to type it, such as submitting with Return
  /// or deleting with the Delete key.
  ///
  /// Used with ``AppKit/NSView/onCommand(_:isEnabled:perform:)``. The key bindings of the system
  /// and of the user decide which keys stand for a command.
  ///
  /// The commands there are names for are the ones that lists and text fields usually have a use
  /// for. Any other of AppKit's key binding commands works as well:
  ///
  /// ```swift
  /// extension AppKitCommand {
  ///   static let pageDown = Self(#selector(NSResponder.scrollPageDown(_:)))
  /// }
  /// ```
  public struct AppKitCommand: Hashable, Sendable {
    // NB: Names rather than selectors, which are not 'Sendable'.
    private let selectorNames: Set<String>

    /// Creates a command from the methods that AppKit calls for it, any one of which will do.
    ///
    /// - Parameter selectors: Selectors of `NSStandardKeyBindingResponding`.
    public init(_ selectors: Selector...) {
      selectorNames = Set(selectors.map(NSStringFromSelector))
    }

    /// Whether a method that AppKit calls for a key stands for this command.
    func contains(_ selector: Selector) -> Bool {
      selectorNames.contains(NSStringFromSelector(selector))
    }

    /// Submits a text field, or opens what is selected in a list: Return and Enter.
    public static let submit = Self(#selector(NSResponder.insertNewline(_:)))

    /// Deletes what is selected: Delete and Forward Delete.
    ///
    /// Not with Option or Command, which make commands of their own of these keys.
    public static let delete = Self(
      #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteForward(_:))
    )

    /// Leaves without a change: Escape.
    public static let cancel = Self(#selector(NSResponder.cancelOperation(_:)))

    /// Goes to what is above: the Up Arrow key.
    public static let moveUp = Self(#selector(NSResponder.moveUp(_:)))

    /// Goes to what is below: the Down Arrow key.
    public static let moveDown = Self(#selector(NSResponder.moveDown(_:)))

    /// Goes to what is on the left: the Left Arrow key.
    public static let moveLeft = Self(#selector(NSResponder.moveLeft(_:)))

    /// Goes to what is on the right: the Right Arrow key.
    public static let moveRight = Self(#selector(NSResponder.moveRight(_:)))
  }

  extension NSView {
    /// Runs an action when the user presses a key that stands for a command while this view has
    /// focus.
    ///
    /// Like SwiftUI's `onCommand(_:perform:)`, `onDeleteCommand(perform:)` and the like, but for
    /// AppKit. A list opens and removes what is selected without being a subclass that overrides
    /// `keyDown(with:)`:
    ///
    /// ```swift
    /// tableView.onCommand(.submit, isEnabled: { [unowned self] in model.hasSelection }) {
    ///   [unowned self] in model.openSelection()
    /// }
    /// tableView.onCommand(.delete) { [unowned self] in model.removeSelection() }
    /// ```
    ///
    /// And a search field moves the selection of the list below it without a delegate:
    ///
    /// ```swift
    /// searchField.onCommand(.moveDown) { [unowned self] in model.selectNext() }
    /// searchField.onCommand(.moveUp) { [unowned self] in model.selectPrevious() }
    /// ```
    ///
    /// The key goes no further once the action has run: a table does not see the arrow key, a text
    /// field does not end editing on Return, and the window's default button is not clicked. While
    /// `isEnabled` returns `false`, the key does what it does without this.
    ///
    /// The view has focus while it is its window's first responder itself, as for
    /// ``bind(focus:)``. A text field has focus while it is being edited, and so does a text field
    /// in a table's cell, in place of the table: the Delete key deletes a character then, not the
    /// row. Keys an input method needs for the text it is composing are left to it.
    ///
    /// A view has one action for each command: calling this again with the same command replaces the
    /// previous action.
    ///
    /// - Parameters:
    ///   - command: The command to run the action for.
    ///   - isEnabled: A closure that is called when the user presses such a key, and returns whether
    ///     the action should run.
    ///   - action: The action to run.
    /// - Returns: A token that removes the action once cancelled. The view keeps the action.
    @discardableResult
    public func onCommand(
      _ command: AppKitCommand,
      isEnabled: @escaping () -> Bool = { true },
      perform action: @escaping () -> Void
    ) -> ObserveToken {
      CommandMonitor.shared.start()
      let handler = CommandHandler(command: command, isEnabled: isEnabled, action: action)
      let token = ObserveToken { [weak self, weak handler] in
        MainActor.runOnMainThread {
          guard let self, let handler else { return }
          self.commandHandlers?.removeAll { $0 === handler }
        }
      }
      handler.token = token
      commandHandlers = [handler] + (commandHandlers ?? []).filter { $0.command != command }
      return token
    }
  }

#endif
