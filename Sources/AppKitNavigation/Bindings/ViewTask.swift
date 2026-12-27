#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  public import AppKit
  public import SwiftNavigation

  extension NSViewController {
    /// Runs an asynchronous action while the view controller's view is on screen.
    ///
    /// Like SwiftUI's `task(priority:_:)`, but for AppKit. The action starts once the view has
    /// appeared, is cancelled once it has disappeared, and starts from the beginning when it appears
    /// again. That takes the place of a task that `viewDidAppear` starts and `viewDidDisappear`
    /// cancels:
    ///
    /// ```swift
    /// override func viewDidLoad() {
    ///   super.viewDidLoad()
    ///   task { [unowned self] in
    ///     while !Task.isCancelled {
    ///       await model.refresh()
    ///       try? await Task.sleep(for: .seconds(5))
    ///     }
    ///   }
    /// }
    /// ```
    ///
    /// The view has disappeared, as for `viewDidDisappear`, when it is no longer in a window that is
    /// on screen, when it or a view it is in is hidden, and also when its window is minimized or the
    /// app is hidden. Being covered by another window makes no difference.
    ///
    /// The view controller is kept alive while the action runs, so the action can capture it as
    /// `unowned`. Cancellation is cooperative, as with any task: an action that goes on after it has
    /// been cancelled keeps the view controller until it returns, and overlaps the next one. Check
    /// `Task.isCancelled` after waiting for something that does not throw then.
    ///
    /// - Parameters:
    ///   - priority: The priority of the task.
    ///   - action: The action to run.
    /// - Returns: A token that cancels the action for good once cancelled. The view controller keeps
    ///   it.
    @discardableResult
    public func task(
      priority: TaskPriority = .userInitiated,
      _ action: @escaping @MainActor () async -> Void
    ) -> ObserveToken {
      bindTask(
        of: self,
        isOnScreen: { $0.appKitNavigationHasViewAppeared },
        priority: priority,
        action: action
      )
    }

    /// Runs an asynchronous action while the view controller's view is on screen, from the beginning
    /// each time a value has changed.
    ///
    /// Behaves as ``task(priority:_:)`` does. In addition, when observable state that `id` reads
    /// changes, and the value it returns is another one, the action is cancelled and started again.
    /// That suits work whose input changes while it is being done, such as looking up what the user
    /// types:
    ///
    /// ```swift
    /// task(id: { [unowned self] in model.query }) { [unowned self] in
    ///   try? await Task.sleep(for: .milliseconds(300))
    ///   guard !Task.isCancelled else { return }
    ///   await model.search()
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - identifier: A closure that reads observable state and returns the value to compare.
    ///   - priority: The priority of the task.
    ///   - action: The action to run.
    /// - Returns: A token that cancels the action for good once cancelled. The view controller keeps
    ///   it.
    @discardableResult
    public func task<Identifier: Equatable>(
      id identifier: @escaping () -> Identifier,
      priority: TaskPriority = .userInitiated,
      _ action: @escaping @MainActor () async -> Void
    ) -> ObserveToken {
      bindTask(
        of: self,
        identifier: { identifier() },
        isOnScreen: { $0.appKitNavigationHasViewAppeared },
        priority: priority,
        action: action
      )
    }
  }

  extension NSView {
    /// Runs an asynchronous action while the view is on screen.
    ///
    /// Behaves as ``AppKit/NSViewController/task(priority:_:)`` does, for a view that has work of its
    /// own, such as loading the image it shows.
    ///
    /// - Parameters:
    ///   - priority: The priority of the task.
    ///   - action: The action to run.
    /// - Returns: A token that cancels the action for good once cancelled. The view keeps it.
    @discardableResult
    public func task(
      priority: TaskPriority = .userInitiated,
      _ action: @escaping @MainActor () async -> Void
    ) -> ObserveToken {
      bindTask(
        of: self,
        isOnScreen: { $0.appKitNavigationHasAppeared },
        priority: priority,
        action: action
      )
    }

    /// Runs an asynchronous action while the view is on screen, from the beginning each time a value
    /// has changed.
    ///
    /// Behaves as ``AppKit/NSViewController/task(id:priority:_:)`` does.
    ///
    /// - Parameters:
    ///   - identifier: A closure that reads observable state and returns the value to compare.
    ///   - priority: The priority of the task.
    ///   - action: The action to run.
    /// - Returns: A token that cancels the action for good once cancelled. The view keeps it.
    @discardableResult
    public func task<Identifier: Equatable>(
      id identifier: @escaping () -> Identifier,
      priority: TaskPriority = .userInitiated,
      _ action: @escaping @MainActor () async -> Void
    ) -> ObserveToken {
      bindTask(
        of: self,
        identifier: { identifier() },
        isOnScreen: { $0.appKitNavigationHasAppeared },
        priority: priority,
        action: action
      )
    }
  }

#endif
