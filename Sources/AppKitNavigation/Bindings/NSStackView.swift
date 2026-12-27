#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  public import AppKit
  public import SwiftNavigation

  extension NSStackView {
    /// Arranges a view for each item that a closure returns, and follows the items as they change.
    ///
    /// The closure is read in an observation, so the views follow whatever it reads from an
    /// observable model:
    ///
    /// ```swift
    /// stackView.bind(items: { [unowned self] in model.conditions }) { [unowned self] condition in
    ///   ConditionView(model: model, id: condition.id)
    /// } update: { view, condition in
    ///   view.titleLabel.stringValue = condition.title
    /// }
    /// ```
    ///
    /// The identifiers of the items decide which views there are, and in which order. An item keeps
    /// its view for as long as it is there, so the focus and the text that is being edited in the
    /// view stay as well, whatever happens to the views around it. The custom spacing after a view
    /// stays too.
    ///
    /// `update` runs for a view that has just been made, and again whenever its item is not equal
    /// to the one that had its identifier before. So everything that depends on the item belongs
    /// there. Without `update`, an item that has changed is given a new view, which ends an edit in
    /// the previous one.
    ///
    /// Only what `items` reads is followed, and not what `content` and `update` read. A view can
    /// follow the model with an observation of its own.
    ///
    /// ## Other views in the stack
    ///
    /// The views of the items come after those that are in the stack when this method is called.
    /// To have others follow them, such as a button that adds an item, name the view that they come
    /// after:
    ///
    /// ```swift
    /// let stackView = NSStackView(views: [titleLabel, addButton])
    /// stackView.bind(items: { model.conditions }, after: titleLabel) { … }
    /// ```
    ///
    /// Views that are added to the stack or taken from it later stay where they are. A stack has
    /// one binding of its items at a time: binding them again replaces the views of the previous
    /// binding. To show the items of two collections, put a stack for each of them into a third.
    ///
    /// ## Animation
    ///
    /// When the model is changed inside ``withAppKitAnimation(_:_:completion:)``, the views move to
    /// their new places, and new ones fade in.
    ///
    /// - Parameters:
    ///   - items: A closure that returns the items, each with an identifier of its own.
    ///   - precedingView: The view in the stack that the views of the items come after. `nil` stands
    ///     for the last one.
    ///   - stretches: Whether the views are as wide as a vertical stack, or as high as a horizontal
    ///     one, less its edge insets. The stack's alignment can't do that.
    ///   - content: A closure that makes the view of an item.
    ///   - update: A closure that has a view show its item.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<Items: Collection, ItemView: NSView>(
      items: @escaping () -> Items,
      after precedingView: NSView? = nil,
      stretches: Bool = false,
      content: @escaping (_ item: Items.Element) -> ItemView,
      update: ((_ view: ItemView, _ item: Items.Element) -> Void)? = nil
    ) -> ObserveToken where Items.Element: Identifiable & Equatable {
      bind(
        items: items,
        id: \.id,
        after: precedingView,
        stretches: stretches,
        content: content,
        update: update
      )
    }

    /// Arranges a view for each item that a closure returns, and follows the items as they change.
    ///
    /// Works as ``AppKit/NSStackView/bind(items:after:stretches:content:update:)``, with a key path
    /// to the identifiers. For items that are identifiers themselves, that is `\.self`.
    ///
    /// - Parameters:
    ///   - items: A closure that returns the items, each with an identifier of its own.
    ///   - id: The key path to an item's identifier.
    ///   - precedingView: The view in the stack that the views of the items come after. `nil` stands
    ///     for the last one.
    ///   - stretches: Whether the views are as wide as a vertical stack, or as high as a horizontal
    ///     one, less its edge insets.
    ///   - content: A closure that makes the view of an item.
    ///   - update: A closure that has a view show its item.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<Items: Collection, Identifier: Hashable, ItemView: NSView>(
      items: @escaping () -> Items,
      id: KeyPath<Items.Element, Identifier>,
      after precedingView: NSView? = nil,
      stretches: Bool = false,
      content: @escaping (_ item: Items.Element) -> ItemView,
      update: ((_ view: ItemView, _ item: Items.Element) -> Void)? = nil
    ) -> ObserveToken where Items.Element: Equatable {
      let previousBinding = itemsBinding
      unbindItems()
      let run = previousBinding?.run ?? StackRun(stackView: self)
      run.stretches = stretches
      if let precedingView {
        run.precedingView = precedingView
      }
      let binding = StackItemsBinding(run: run, id: id, content: content, update: update)
      itemsBinding = binding
      let token = observeRead {
        // NB: Made into an array here, where it is observed, since a lazy collection only reads the
        //     model as it is gone through.
        Array(items())
      } apply: { [weak binding] elements, transaction in
        binding?.show(elements, transaction: transaction)
      }
      binding.token = token
      return token
    }

    /// Stops following the items given to one of the `bind(items:…)` methods. Their views stay.
    public func unbindItems() {
      // NB: Kept, although it has ended, since the next binding is to replace the views.
      itemsBinding?.token?.cancel()
      itemsBinding?.token = nil
    }

    private var itemsBinding: (any StackBinding)? {
      get { objc_getAssociatedObject(self, stackItemsBindingKey) as? any StackBinding }
      set {
        objc_setAssociatedObject(
          self, stackItemsBindingKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
      }
    }
  }

  @MainActor
  private let stackItemsBindingKey = malloc(1)!

  @MainActor
  private protocol StackBinding: AnyObject {
    var run: StackRun { get }
    var token: ObserveToken? { get set }
  }

  /// Keeps a view for each item, and has them arranged in the order of the items.
  @MainActor
  private final class StackItemsBinding<
    Item: Equatable, Identifier: Hashable, ItemView: NSView
  >: StackBinding {
    let run: StackRun
    var token: ObserveToken?
    private let id: KeyPath<Item, Identifier>
    private let content: (Item) -> ItemView
    private let update: ((ItemView, Item) -> Void)?
    private var shownItems: [Identifier: (item: Item, view: ItemView)] = [:]
    private var isFirstUpdate = true

    init(
      run: StackRun,
      id: KeyPath<Item, Identifier>,
      content: @escaping (Item) -> ItemView,
      update: ((ItemView, Item) -> Void)?
    ) {
      self.run = run
      self.id = id
      self.content = content
      self.update = update
    }

    func show(_ items: [Item], transaction: UITransaction) {
      let animates = !isFirstUpdate && transaction.appKit.animation != nil
        && !transaction.appKit.disablesAnimations
      isFirstUpdate = false
      if animates {
        // NB: Before the views are updated, which may change their size as well.
        run.finishLayout()
      }
      var newItems: [Identifier: (item: Item, view: ItemView)] = [:]
      var views: [NSView] = []
      var duplicateIdentifiers: [Identifier] = []
      for item in items {
        let identifier = item[keyPath: id]
        guard newItems[identifier] == nil else {
          duplicateIdentifiers.append(identifier)
          continue
        }
        let view = view(for: item, shownItem: shownItems[identifier])
        newItems[identifier] = (item, view)
        views.append(view)
      }
      shownItems = newItems
      if !duplicateIdentifiers.isEmpty {
        reportIssue(
          """
          A stack view was given several items with the same identifier. It shows the first of them \
          and leaves out the others: \(duplicateIdentifiers.prefix(5).map { "\($0)" }
            .joined(separator: ", ")).
          """
        )
      }
      run.arrange(views, animated: animates)
    }

    private func view(for item: Item, shownItem: (item: Item, view: ItemView)?) -> ItemView {
      if let shownItem, shownItem.item == item {
        return shownItem.view
      }
      let view: ItemView
      if let shownItem, update != nil {
        view = shownItem.view
      } else {
        view = content(item)
      }
      update?(view, item)
      return view
    }
  }

  private struct WeakView {
    weak var view: NSView?
  }

  /// The views in a stack that a binding looks after, which follow one another.
  @MainActor
  private final class StackRun {
    /// The view that these come after, or `nil` if they come first.
    weak var precedingView: NSView?
    var stretches = false
    private weak var stackView: NSStackView?
    private var views: [NSView] = []
    private var stretchConstraints: [ObjectIdentifier: NSLayoutConstraint] = [:]
    /// The other views that came before these the last time, for when the preceding view has left the
    /// stack.
    private var viewsBefore: [WeakView] = []
    private var gravity = NSStackView.Gravity.leading

    init(stackView: NSStackView) {
      self.stackView = stackView
      precedingView = stackView.arrangedSubviews.last
    }

    /// Lays out what is still to be laid out, which has nothing to do with the change that is about
    /// to come, and is not animated along with it.
    func finishLayout() {
      withoutAnimationDuration {
        stackView?.window?.contentView?.layoutSubtreeIfNeeded()
      }
    }

    func arrange(_ newViews: [NSView], animated: Bool) {
      guard let stackView else { return }
      guard animated, let contentView = stackView.window?.contentView else {
        place(newViews, in: stackView)
        return
      }
      let addedViews = newViews.filter { newView in !views.contains { $0 === newView } }
        .map { (view: $0, alphaValue: $0.alphaValue) }
      for (view, _) in addedViews {
        view.alphaValue = 0
      }
      place(newViews, in: stackView)
      contentView.layoutSubtreeIfNeeded()
      for (view, alphaValue) in addedViews {
        view.animator().alphaValue = alphaValue
      }
    }

    private func place(_ newViews: [NSView], in stackView: NSStackView) {
      let previousViews = Set(views.map(ObjectIdentifier.init))
      let isOther = { (view: NSView) in !previousViews.contains(ObjectIdentifier(view)) }
      if let precedingGravity = gravityOfPrecedingView(in: stackView), precedingGravity != gravity {
        stackView.setViews(stackView.views(in: gravity).filter(isOther), in: gravity)
        gravity = precedingGravity
      }
      let arrangedViews = stackView.views(in: gravity)
      let otherViews = arrangedViews.filter(isOther)
      let position: Int
      if let precedingView, let index = otherViews.firstIndex(of: precedingView) {
        position = index + 1
      } else if let index = arrangedViews.firstIndex(where: { !isOther($0) }) {
        position = index
      } else {
        // NB: After the nearest of them that is still there.
        position = viewsBefore.reversed().lazy.compactMap(\.view)
          .compactMap { otherViews.firstIndex(of: $0) }.first.map { $0 + 1 } ?? 0
      }
      viewsBefore = otherViews[..<position].map(WeakView.init)
      let newArrangedViews = otherViews[..<position] + newViews + otherViews[position...]
      views = newViews
      if !newArrangedViews.elementsEqual(arrangedViews, by: ===) {
        // NB: Views that stay keep the focus and their constraints, even if they move.
        stackView.setViews(Array(newArrangedViews), in: gravity)
      }
      stretchViews(in: stackView)
    }

    private func gravityOfPrecedingView(in stackView: NSStackView) -> NSStackView.Gravity? {
      guard let precedingView else { return nil }
      return [NSStackView.Gravity.leading, .center, .trailing]
        .first { stackView.views(in: $0).contains(precedingView) }
    }

    private func stretchViews(in stackView: NSStackView) {
      let previousConstraints = stretchConstraints
      stretchConstraints = [:]
      let isVertical = stackView.orientation == .vertical
      // NB: A stack that does not hide the views it detaches takes them out of the view hierarchy.
      //     There is nothing to constrain them to then.
      for view in stretches ? views : [] where view.isDescendant(of: stackView) {
        let identifier = ObjectIdentifier(view)
        let attribute = isVertical ? NSLayoutConstraint.Attribute.width : .height
        let constraint: NSLayoutConstraint
        if let previousConstraint = previousConstraints[identifier],
          previousConstraint.firstAttribute == attribute
        {
          constraint = previousConstraint
        } else {
          constraint = isVertical
            ? view.widthAnchor.constraint(equalTo: stackView.widthAnchor)
            : view.heightAnchor.constraint(equalTo: stackView.heightAnchor)
          // NB: Gives way to a view that insists on a size of its own.
          constraint.priority = .required - 1
        }
        let insets = stackView.edgeInsets
        constraint.constant = isVertical ? -insets.left - insets.right : -insets.top - insets.bottom
        constraint.isActive = true
        stretchConstraints[identifier] = constraint
      }
      for (identifier, constraint) in previousConstraints
      where stretchConstraints[identifier] !== constraint {
        constraint.isActive = false
      }
    }
  }
#endif
