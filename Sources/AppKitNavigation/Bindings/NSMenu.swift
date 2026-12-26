#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  public import AppKit
  public import SwiftNavigation

  // NB: A menu is not isolated to the main actor, but bindings are.
  @MainActor
  extension NSMenu {
    /// Creates a menu whose items a closure adds, and that follows what the closure reads.
    ///
    /// ```swift
    /// statusItem.menu = NSMenu { [unowned self] menu in
    ///   for download in model.recentDownloads {
    ///     menu.addItem(
    ///       NSMenuItem(title: download.name) { [unowned self] _ in model.open(download) }
    ///     )
    ///   }
    /// }
    /// ```
    ///
    /// See ``bindItems(update:)`` for when the closure is called.
    ///
    /// - Parameters:
    ///   - title: The title of the menu.
    ///   - update: A closure that adds the items to the menu, which is empty when it gets it.
    public convenience init(title: String = "", update: @escaping (_ menu: NSMenu) -> Void) {
      self.init(title: title)
      bindItems(update: update)
    }

    /// Fills the menu with the items a closure adds, and keeps them up to date.
    ///
    /// The closure gets the menu, emptied of the items it had before. It is called right away, so
    /// that the key equivalents of the items work from the start, and then:
    ///
    /// - whenever observable state that it reads changes, also while the menu is open;
    /// - each time the menu is about to open, for whatever cannot be observed, such as how long ago
    ///   something was, or whether a file is still there.
    ///
    /// What the bindings of its items read as they are made counts as read by the closure too.
    ///
    /// Filling an open menu takes the highlight away from the item the user is at. Leave state that
    /// changes all the time, such as a progress, out of the closure, and set the title of such an
    /// item yourself.
    ///
    /// The menu's delegate goes on hearing from the menu, whether you set it before or after this;
    /// reading `delegate` returns an object of the binding that passes the messages on. If the
    /// delegate implements `menuNeedsUpdate(_:)`, that is called before the menu is filled.
    ///
    /// Binding again replaces the closure given before. For the context menu of a table or an
    /// outline, use ``AppKit/NSTableView/contextMenu(itemIdentifier:update:)``, which also knows
    /// the rows the menu is for.
    ///
    /// - Parameter update: A closure that adds the items to the menu.
    /// - Returns: A cancel token.
    @discardableResult
    public func bindItems(update: @escaping (_ menu: NSMenu) -> Void) -> ObserveToken {
      unbindItems()
      // NB: A binding whose token was cancelled off the main thread keeps its presenter in place
      //     until the main thread gets to it. Two presenters would each take the other for the app's
      //     delegate, and pass messages back and forth forever.
      menuItemsPresenter?.stop()
      let presenter = MenuItemsPresenter(menu: self, update: update)
      menuItemsPresenter = presenter
      presenter.start()
      let token = ObserveToken {
        MainActor.runOnMainThread {
          presenter.stop()
        }
      }
      observationTokens[\NSMenu.items] = token
      return token
    }

    /// Stops updating the items added by the closure given to ``bindItems(update:)``. The items the
    /// menu has stay.
    public func unbindItems() {
      removeBinding(to: \NSMenu.items)
    }

    /// The object that fills the menu, while a binding is in place.
    fileprivate var menuItemsPresenter: MenuItemsPresenter? {
      get { objc_getAssociatedObject(self, menuItemsPresenterKey) as? MenuItemsPresenter }
      set {
        objc_setAssociatedObject(
          self, menuItemsPresenterKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
      }
    }
  }

  @MainActor
  private let menuItemsPresenterKey = malloc(1)!

  /// Fills a menu, as its delegate and as the state changes that the items depend on, and passes
  /// everything else the menu tells its delegate on to the one the app set.
  @MainActor
  private final class MenuItemsPresenter: NSObject, NSMenuDelegate {
    private weak var menu: NSMenu?
    private let update: (NSMenu) -> Void
    private var observation: ObserveToken?
    // NB: Read by the Objective-C runtime's forwarding, which is not isolated. The menu only
    //     messages its delegate on the main thread.
    private nonisolated(unsafe) weak var forwardDelegate: (any NSMenuDelegate)?
    private var delegateObservation: NSKeyValueObservation?
    private var isValidating = false

    init(menu: NSMenu, update: @escaping (NSMenu) -> Void) {
      self.menu = menu
      self.update = update
    }

    func start() {
      takeOverDelegate()
      delegateObservation = menu?.observe(\.delegate) { [weak self] _, _ in
        // NB: The delegate is only ever set on the main thread.
        MainActor._assumeIsolated {
          self?.takeOverDelegate()
        }
      }
      fill()
    }

    /// Puts this in front of the delegate that the app set.
    private func takeOverDelegate() {
      guard let menu, (menu.delegate as AnyObject?) !== self else { return }
      forwardDelegate = menu.delegate
      // NB: Set again when the app has set another one, so that the menu asks afresh which messages
      //     its delegate answers.
      menu.delegate = self
    }

    func stop() {
      observation?.cancel()
      observation = nil
      delegateObservation?.invalidate()
      delegateObservation = nil
      guard let menu else { return }
      if (menu.delegate as AnyObject?) === self {
        menu.delegate = forwardDelegate
      }
      if menu.menuItemsPresenter === self {
        menu.menuItemsPresenter = nil
      }
    }

    /// Fills the menu now, and each time what `update` reads changes from now on.
    ///
    /// The changes arrive on the main queue. An item that the user chooses sends its action before
    /// the main queue gets to run, so it is never replaced too early.
    private func fill() {
      observation = observeRead { [weak self] in
        guard let self, let menu else { return }
        menu.removeAllItems()
        update(menu)
      } apply: { [weak self] _, _ in
        self?.validateItemsIfOpen()
      }
    }

    /// Has an open menu enable and disable the items it was just given, which AppKit only does by
    /// itself as the menu opens.
    private func validateItemsIfOpen() {
      // NB: The run loop is in this mode for as long as a menu is open, whether or not that was
      //     before the menu was bound. It may be another menu's doing, or a drag's; validating the
      //     items once more does no harm then.
      guard RunLoop.current.currentMode == .eventTracking, let menu else { return }
      isValidating = true
      defer { isValidating = false }
      menu.update()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
      guard !isValidating else { return }
      forwardDelegate?.menuNeedsUpdate?(menu)
      // NB: Not after the binding is gone: the menu may still be about to open.
      guard observation != nil else { return }
      fill()
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
      super.responds(to: selector) || (forwardDelegate?.responds(to: selector) ?? false)
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
      forwardDelegate
    }
  }
#endif
