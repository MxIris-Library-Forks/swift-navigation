#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit
  import SwiftNavigation

  /// Runs an asynchronous action while a view, or the view of a view controller, is on screen.
  ///
  /// - The action starts once the host is on screen, is cancelled once it no longer is, and starts
  ///   from the beginning when it is back.
  /// - A host that leaves the screen and is back within one turn of the run loop, as a view moved to
  ///   another superview does, has not left as far as the action is concerned.
  /// - The host is kept alive while the action runs, which is what makes capturing it `unowned` in
  ///   the action safe. A host that is let go of while it is on screen leaves the screen, which
  ///   cancels the action, and is gone once the action has returned.
  @MainActor
  final class OnScreenTask<Host: NSObject> {
    private weak var host: Host?
    private let isOnScreen: @MainActor (_ host: Host) -> Bool
    private let priority: TaskPriority
    private let action: @MainActor () async -> Void
    private var wasOnScreen = false
    private var runningTask: Task<Void, Never>?
    private var stopChecking: (@MainActor () -> Void)?

    init(
      host: Host,
      isOnScreen: @escaping @MainActor (_ host: Host) -> Bool,
      priority: TaskPriority,
      action: @escaping @MainActor () async -> Void
    ) {
      self.host = host
      self.isOnScreen = isOnScreen
      self.priority = priority
      self.action = action
    }

    /// Starts watching the host, and the action, if the host is on screen already.
    func start() {
      // NB: Asked at every turn, for the reasons 'RunLoopWait' gives. AppKit tells only the view
      //     controller itself that its view has appeared or disappeared.
      stopChecking = RunLoopWait.onEachTurn { [weak self] in self?.check() }
      check()
    }

    /// Cancels the action and stops watching the host for good.
    func stop() {
      stopChecking?()
      stopChecking = nil
      runningTask?.cancel()
      runningTask = nil
    }

    /// Cancels the action and starts it again, unless it is waiting for the host to be on screen.
    func restart() {
      guard stopChecking != nil, wasOnScreen else { return }
      // NB: The host may have left since the last turn, together with the change this is for.
      check()
      if wasOnScreen { run() }
    }

    private func check() {
      guard let host else { return }
      let isOnScreen = isOnScreen(host)
      guard isOnScreen != wasOnScreen else { return }
      wasOnScreen = isOnScreen
      if isOnScreen {
        run()
      } else {
        runningTask?.cancel()
        runningTask = nil
      }
    }

    private func run() {
      runningTask?.cancel()
      runningTask = Task(priority: priority) { [host, action] in
        // NB: Cancelled before it had begun, by a change that came right after the last one.
        guard !Task.isCancelled else { return }
        await action()
        withExtendedLifetime(host) {}
      }
    }
  }

  extension NSObject {
    /// Runs `action` while this object, the `host`, is on screen, and holds on to what does so.
    @MainActor
    func bindTask<Host: NSObject>(
      of host: Host,
      isOnScreen: @escaping @MainActor (_ host: Host) -> Bool,
      priority: TaskPriority,
      action: @escaping @MainActor () async -> Void
    ) -> ObserveToken {
      let task = OnScreenTask(host: host, isOnScreen: isOnScreen, priority: priority, action: action)
      let token = ObserveToken {
        MainActor.runOnMainThread { task.stop() }
      }
      task.start()
      appKitNavigationHold(token)
      return token
    }

    /// Runs `action` while this object, the `host`, is on screen, from the beginning whenever the
    /// value that `identifier` returns has changed.
    @MainActor
    func bindTask<Host: NSObject, Identifier: Equatable>(
      of host: Host,
      identifier: @escaping @MainActor () -> Identifier,
      isOnScreen: @escaping @MainActor (_ host: Host) -> Bool,
      priority: TaskPriority,
      action: @escaping @MainActor () async -> Void
    ) -> ObserveToken {
      let task = OnScreenTask(host: host, isOnScreen: isOnScreen, priority: priority, action: action)
      var lastIdentifier: Identifier?
      let identifierToken = observeRead(identifier) { newIdentifier, _ in
        let hasChanged = lastIdentifier.map { $0 != newIdentifier } ?? false
        lastIdentifier = newIdentifier
        if hasChanged { task.restart() }
      }
      let token = ObserveToken {
        identifierToken.cancel()
        MainActor.runOnMainThread { task.stop() }
      }
      task.start()
      appKitNavigationHold(token)
      return token
    }
  }

#endif
