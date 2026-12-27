#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  public import AppKit
  import IssueReporting
  public import SwiftNavigation

  extension NSView {
    /// Lets the user drop files on this view.
    ///
    /// Like SwiftUI's `dropDestination(for:action:isTargeted:)`, but for files and AppKit. No
    /// subclass is needed:
    ///
    /// ```swift
    /// listView.fileDropDestination(where: { $0.pathExtension == "app" }) { [unowned self] urls in
    ///   model.add(urls)
    /// } isTargeted: { [unowned self] isTargeted in
    ///   listView.borderColor = isTargeted ? .controlAccentColor : .separatorColor
    /// }
    /// ```
    ///
    /// Files that `isIncluded` rejects are left out: the pointer shows how many there are of the
    /// others, and the action gets only those. With none left, the view does not take the drop.
    /// Neither does it while a sheet is attached to its window.
    ///
    /// Views inside this one that take drops themselves, such as text views, still do. For a list,
    /// call this on its scroll view.
    ///
    /// A view has one such destination: calling this again replaces the previous one. A split view
    /// that arranges all of its subviews would make a pane of it, so call this on a view around or
    /// inside such a split view.
    ///
    /// - Parameters:
    ///   - isIncluded: A closure that returns whether to take a file. It is called when files are
    ///     dragged onto the view, and once more when they are dropped.
    ///   - action: A closure that is called with the files that the user has dropped.
    ///   - isTargeted: A closure that is called with `true` when files that the view would take are
    ///     dragged onto it, and with `false` when they have left or been dropped.
    /// - Returns: A token that removes the destination once cancelled. The view keeps it.
    @discardableResult
    public func fileDropDestination(
      where isIncluded: @escaping (_ url: URL) -> Bool = { _ in true },
      action: @escaping (_ urls: [URL]) -> Void,
      isTargeted: @escaping (_ isTargeted: Bool) -> Void = { _ in }
    ) -> ObserveToken {
      if let splitView = self as? NSSplitView, splitView.arrangesAllSubviews {
        reportIssue(
          """
          Files can't be dropped on this split view, which would make a pane of the view that takes \
          them.

          Call 'fileDropDestination' on a view around the split view, or on one of its panes.
          """
        )
        return ObserveToken()
      }
      return bindFileDropView(
        FileDropView(isIncluded: isIncluded, isTargeted: isTargeted, action: action), in: self
      )
    }

    /// Removes the destination made with ``fileDropDestination(where:action:isTargeted:)``.
    public func removeFileDropDestination() {
      removeBinding(to: \NSObject.appKitNavigationFileDropView)
    }
  }

  extension NSWindow {
    /// Lets the user drop files anywhere on this window.
    ///
    /// Behaves as ``AppKit/NSView/fileDropDestination(where:action:isTargeted:)`` does. Views in
    /// the window that take drops themselves come first. The content of the window may be replaced;
    /// call this again after changing the window's `styleMask`, for which AppKit may make a new
    /// frame around the content.
    ///
    /// ```swift
    /// window.fileDropDestination(where: { $0.pathExtension == "trace" }) { [unowned self] urls in
    ///   open(urls)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - isIncluded: A closure that returns whether to take a file. It is called when files are
    ///     dragged onto the window, and once more when they are dropped.
    ///   - action: A closure that is called with the files that the user has dropped.
    ///   - isTargeted: A closure that is called with `true` when files that the window would take are
    ///     dragged onto it, and with `false` when they have left or been dropped.
    /// - Returns: A token that removes the destination once cancelled. The window keeps it.
    @discardableResult
    public func fileDropDestination(
      where isIncluded: @escaping (_ url: URL) -> Bool = { _ in true },
      action: @escaping (_ urls: [URL]) -> Void,
      isTargeted: @escaping (_ isTargeted: Bool) -> Void = { _ in }
    ) -> ObserveToken {
      // NB: Around the content rather than inside it. The content may be replaced, and may be a
      //     view that arranges whatever is added to it.
      bindFileDropView(
        FileDropView(isIncluded: isIncluded, isTargeted: isTargeted, action: action),
        in: contentView?.superview
      )
    }

    /// Removes the destination made with ``fileDropDestination(where:action:isTargeted:)``.
    public func removeFileDropDestination() {
      removeBinding(to: \NSObject.appKitNavigationFileDropView)
    }
  }

  extension NSObject {
    @MainActor
    fileprivate func bindFileDropView(
      _ dropView: FileDropView, in container: NSView?
    ) -> ObserveToken {
      removeBinding(to: \NSObject.appKitNavigationFileDropView)
      if let container { dropView.attach(to: container) }
      let token = ObserveToken { [weak dropView] in
        MainActor.runOnMainThread { dropView?.removeFromSuperview() }
      }
      observationTokens[\NSObject.appKitNavigationFileDropView] = token
      return token
    }

    /// What the token of a file drop destination is kept under.
    fileprivate var appKitNavigationFileDropView: Never? { nil }
  }

#endif
