#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit
  import SwiftNavigation

  /// Runs the actions that views have for editing commands, before the key that stands for such a
  /// command gets to the view.
  ///
  /// AppKit turns a key into a command, such as `insertNewline:` for Return, once the key has
  /// arrived at the first responder, in methods that only a subclass can override. So this looks at
  /// the keys the app receives before any window does, and has the same key bindings say which
  /// command each stands for. Keys that no action is waiting for go on as if this were not there.
  @MainActor
  final class CommandMonitor {
    static let shared = CommandMonitor()

    private let interpreter = CommandInterpreter()
    private var monitor: Any?

    private init() {}

    /// Starts looking at keys, unless that has happened.
    ///
    /// It never stops: all it does for a key, once no view is interested, is to look at the view
    /// that has focus.
    func start() {
      guard monitor == nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        let isHandled = MainActor._assumeIsolated { self?.handles(event) == true }
        return isHandled ? nil : event
      }
    }

    /// Runs the action that the view with focus has for the key, and returns whether there was one.
    func handles(_ event: NSEvent) -> Bool {
      guard
        let window = event.window ?? NSApplication.shared.keyWindow,
        let view = window.appKitNavigationFocusedView,
        let handlers = view.commandHandlers, !handlers.isEmpty
      else { return false }
      // NB: Return and the arrow keys belong to the input method for as long as it has text that is
      //     not final.
      if let inputClient = window.firstResponder as? any NSTextInputClient,
        inputClient.hasMarkedText()
      {
        return false
      }
      for command in interpreter.commands(for: event) {
        for handler in handlers where handler.command.contains(command) && handler.isEnabled() {
          handler.action()
          return true
        }
      }
      return false
    }
  }

  /// Tells which commands a key stands for, according to the key bindings of the system and the
  /// user.
  @MainActor
  private final class CommandInterpreter: NSResponder {
    private var commands: [Selector] = []

    func commands(for event: NSEvent) -> [Selector] {
      defer { commands = [] }
      interpretKeyEvents([event])
      return commands
    }

    override func doCommand(by selector: Selector) {
      commands.append(selector)
    }

    // NB: What a key that is no command comes down to. The view gets the key itself.
    override func insertText(_ insertString: Any) {}
  }

  /// An action that a view has for a command.
  @MainActor
  final class CommandHandler {
    let command: AppKitCommand
    let isEnabled: () -> Bool
    let action: () -> Void
    /// The token that was handed out for the action. It cancels itself when nothing keeps it.
    var token: ObserveToken?

    init(command: AppKitCommand, isEnabled: @escaping () -> Bool, action: @escaping () -> Void) {
      self.command = command
      self.isEnabled = isEnabled
      self.action = action
    }
  }

  extension NSView {
    /// The actions this view has for commands, the latest first, or `nil` if it never had any.
    var commandHandlers: [CommandHandler]? {
      get { objc_getAssociatedObject(self, commandHandlersKey) as? [CommandHandler] }
      set {
        objc_setAssociatedObject(
          self, commandHandlersKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
      }
    }
  }

  @MainActor
  private let commandHandlersKey = malloc(1)!

#endif
