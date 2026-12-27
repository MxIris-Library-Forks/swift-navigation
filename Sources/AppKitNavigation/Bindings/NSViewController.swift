#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  public import AppKit
  public import SwiftNavigation

  extension NSViewController {
    /// Shows the view controller that a closure returns, and follows it as it changes.
    ///
    /// Use this for a part of a window that shows one page or another, depending on the state of a
    /// model:
    ///
    /// ```swift
    /// private lazy var tracksViewController = TracksViewController(model: model)
    /// private lazy var albumsViewController = AlbumsViewController(model: model)
    ///
    /// override func viewDidLoad() {
    ///   super.viewDidLoad()
    ///   bind(content: { [unowned self] in
    ///     switch model.section {
    ///     case .tracks: tracksViewController
    ///     case .albums: albumsViewController
    ///     }
    ///   })
    /// }
    /// ```
    ///
    /// The view controller becomes a child of this one, and its view fills the container. When the
    /// closure returns another one, that takes its place; when it returns `nil`, the container is
    /// empty. While it returns the same one, nothing happens, so keep the view controllers in
    /// properties, as above, unless each change should start over with a new one.
    ///
    /// Only what the closure reads is followed, and not what a page reads as it loads its view.
    ///
    /// The page that goes is taken away before the view of the next one is loaded. If the user is
    /// editing text in it, the edit ends first, as it does when the user clicks elsewhere, so the
    /// next page finds the edited text in the model. Focus in the page that goes is not handed on.
    /// To give it to a view of the next page, use ``AppKit/NSView/bind(focus:)``.
    ///
    /// The page is behind all other subviews of the container, so one that is to be seen on top of
    /// it, such as a banner, stays there. When the state changes inside
    /// ``withAppKitAnimation(_:_:completion:)``, one page fades into the next.
    ///
    /// A view controller has one binding at a time for each container. Binding the content of the same
    /// container again replaces the previous binding, and its page. A split view controller and a tab view controller look after their
    /// children themselves, so do not use this method on them, but on one of their children.
    ///
    /// - Parameters:
    ///   - content: A closure that returns the view controller to show, or `nil` for none.
    ///   - container: The view to fill, which is in this view controller's view. `nil` stands for
    ///     that view itself.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind(
      content: @escaping () -> NSViewController?, in container: NSView? = nil
    ) -> ObserveToken {
      let container = container ?? view
      let shownContent = contentBindings.object(forKey: container)?.shownContent
      unbindContent(in: container)
      let binding = ContentBinding(owner: self, container: container, shownContent: shownContent)
      contentBindings.setObject(binding, forKey: container)
      // NB: Kept by this view controller and not by the container, since the closure is likely to
      //     refer to this view controller without keeping it.
      let token = observeRead {
        content()
      } apply: { [weak binding] viewController, transaction in
        binding?.show(viewController, transaction: transaction)
      }
      binding.token = token
      return token
    }

    /// Stops following the content given to ``AppKit/NSViewController/bind(content:in:)``. The page
    /// that is shown stays.
    ///
    /// - Parameter container: The view that was given to the binding.
    public func unbindContent(in container: NSView? = nil) {
      // NB: Kept, although it has ended, since the next binding is to replace the page.
      let binding = contentBindings.object(forKey: container ?? view)
      binding?.token?.cancel()
      binding?.token = nil
    }

    /// The content bindings of this view controller, by their containers.
    private var contentBindings: NSMapTable<NSView, ContentBinding> {
      if let bindings = objc_getAssociatedObject(self, contentBindingsKey)
        as? NSMapTable<NSView, ContentBinding>
      {
        return bindings
      }
      let bindings = NSMapTable<NSView, ContentBinding>.weakToStrongObjects()
      objc_setAssociatedObject(
        self, contentBindingsKey, bindings, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
      )
      return bindings
    }
  }

  @MainActor
  private let contentBindingsKey = malloc(1)!

  /// Shows one child view controller at a time in a container.
  @MainActor
  private final class ContentBinding: NSObject {
    var token: ObserveToken?
    private(set) weak var shownContent: NSViewController?
    private weak var owner: NSViewController?
    private weak var container: NSView?
    private var isFirstUpdate = true

    init(owner: NSViewController, container: NSView, shownContent: NSViewController?) {
      self.owner = owner
      self.container = container
      self.shownContent = shownContent
    }

    func show(_ content: NSViewController?, transaction: UITransaction) {
      guard let owner, let container else { return }
      guard !(owner is NSSplitViewController), !(owner is NSTabViewController) else {
        reportIssue(
          """
          The content of a '\(type(of: owner))' was bound, which looks after its children itself. \
          Bind the content of one of its children instead.
          """
        )
        return
      }
      defer { isFirstUpdate = false }
      // NB: The app may have taken the page away itself since.
      if let shownContent, shownContent.view.superview !== container || shownContent.parent !== owner {
        self.shownContent = nil
      }
      guard content !== shownContent else { return }
      if let shownContent {
        remove(shownContent)
        self.shownContent = nil
      }
      if !isFirstUpdate, transaction.appKit.animation != nil, !transaction.appKit.disablesAnimations {
        fade(container)
      }
      guard let content else { return }
      if content.parent != nil {
        remove(content)
      }
      owner.addChild(content)
      content.view.translatesAutoresizingMaskIntoConstraints = false
      container.addSubview(content.view, positioned: .below, relativeTo: nil)
      NSLayoutConstraint.activate([
        content.view.topAnchor.constraint(equalTo: container.topAnchor),
        content.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        content.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        content.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      ])
      shownContent = content
    }

    private func remove(_ viewController: NSViewController) {
      // NB: The view goes first. AppKit ends an edit in it then, while the view controller still
      //     has the parent it may ask for something as it hears of that.
      viewController.view.removeFromSuperview()
      viewController.removeFromParent()
    }

    /// Has what the container shows now fade into what it shows next.
    ///
    /// Both pages stay in the view hierarchy until the end of an animation by
    /// `transition(from:to:options:)`, and the one that goes keeps the focus. This only affects what
    /// is drawn, so there is nothing to put right if the page changes again meanwhile.
    private func fade(_ container: NSView) {
      let transition = CATransition()
      transition.type = .fade
      transition.duration = NSAnimationContext.current.duration
      transition.timingFunction = NSAnimationContext.current.timingFunction
      container.layer?.add(transition, forKey: "AppKitNavigation.content")
    }
  }
#endif
