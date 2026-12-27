#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  public import AppKit

  extension NSWindow {
    /// Attaches a window, an alert, or a save or open panel to this window as a sheet while a
    /// binding to a Boolean value you provide is true.
    ///
    /// Like SwiftUI's `sheet(isPresented:onDismiss:content:)`, but for AppKit. Setting the binding
    /// to `false` ends the sheet. When the user ends it — a button that ends the sheet, a button of
    /// the alert, the panel's Cancel button — the binding is set to `false`. A sheet set to show
    /// before this window is on screen waits until it is; one set to show while this window
    /// already has a sheet is queued by AppKit until that sheet ends.
    ///
    /// To present a view controller as a sheet, use
    /// ``AppKit/NSViewController/present(isPresented:style:onDismiss:content:)`` with the
    /// ``AppKit/NSViewController/TransitionStyle/sheet`` style. A view controller attaches a window,
    /// an alert or a panel to its own window with
    /// ``AppKit/NSViewController/sheet(isPresented:onDismiss:content:)``.
    ///
    /// - Parameters:
    ///   - isPresented: A binding to a Boolean value that determines whether to attach the sheet.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach.
    /// - Returns: A token that stops following the binding once cancelled. An attached sheet then
    ///   stays until the user ends it.
    @discardableResult
    public func sheet<Content: WindowBackedContent>(
      isPresented: UIBinding<Bool>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping () -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(parentWindow: self),
        item: isPresented.toOptionalUnit,
        id: { $0.id },
        onDismiss: onDismiss
      ) { _ in
        content()
      }
    }

    /// Attaches a window, an alert, or a save or open panel to this window as a sheet while a
    /// binding to an optional item holds a value.
    ///
    /// The sheet behaves as with ``sheet(isPresented:onDismiss:content:)``. If the item's identity
    /// changes, the sheet ends, and once it has left the screen, a sheet for the new item is
    /// attached.
    ///
    /// - Parameters:
    ///   - item: A binding to an optional source of truth for the sheet. While it holds a value,
    ///     the value is passed to `content`. When the user ends the sheet, the binding is set to
    ///     `nil`.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach for the item.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func sheet<Item: Identifiable, Content: WindowBackedContent>(
      item: UIBinding<Item?>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping (Item) -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(parentWindow: self), item: item, id: { $0.id }, onDismiss: onDismiss
      ) {
        content($0.wrappedValue)
      }
    }

    /// Attaches a window, an alert, or a save or open panel to this window as a sheet while a
    /// binding to an optional item holds a value, passing the content a binding to the item.
    ///
    /// - Parameters:
    ///   - item: A binding to an optional source of truth for the sheet. While it holds a value,
    ///     a binding to the value is passed to `content`. When the user ends the sheet, the
    ///     binding is set to `nil`.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach for the item.
    /// - Returns: A token that stops following the binding once cancelled.
    @_disfavoredOverload
    @discardableResult
    public func sheet<Item: Identifiable, Content: WindowBackedContent>(
      item: UIBinding<Item?>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping (UIBinding<Item>) -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(parentWindow: self),
        item: item,
        id: { $0.id },
        onDismiss: onDismiss,
        content: content
      )
    }

    /// Attaches a window, an alert, or a save or open panel to this window as a sheet while a
    /// binding to an optional item holds a value, telling items apart by the identifier at a key
    /// path.
    ///
    /// - Parameters:
    ///   - item: A binding to an optional source of truth for the sheet. While it holds a value,
    ///     the value is passed to `content`. When the user ends the sheet, the binding is set to
    ///     `nil`.
    ///   - id: The key path to the item's identifier. When it changes, the sheet ends, and once it
    ///     has left the screen, a sheet for the new item is attached.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach for the item.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func sheet<Item, Identifier: Hashable, Content: WindowBackedContent>(
      item: UIBinding<Item?>,
      id: KeyPath<Item, Identifier>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping (Item) -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(parentWindow: self),
        item: item,
        id: { $0[keyPath: id] },
        onDismiss: onDismiss
      ) {
        content($0.wrappedValue)
      }
    }

    /// Attaches a window, an alert, or a save or open panel to this window as a sheet while a
    /// binding to an optional item holds a value, telling items apart by the identifier at a key
    /// path and passing the content a binding to the item.
    ///
    /// - Parameters:
    ///   - item: A binding to an optional source of truth for the sheet. While it holds a value,
    ///     a binding to the value is passed to `content`. When the user ends the sheet, the
    ///     binding is set to `nil`.
    ///   - id: The key path to the item's identifier. When it changes, the sheet ends, and once it
    ///     has left the screen, a sheet for the new item is attached.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach for the item.
    /// - Returns: A token that stops following the binding once cancelled.
    @_disfavoredOverload
    @discardableResult
    public func sheet<Item, Identifier: Hashable, Content: WindowBackedContent>(
      item: UIBinding<Item?>,
      id: KeyPath<Item, Identifier>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping (UIBinding<Item>) -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(parentWindow: self),
        item: item,
        id: { $0[keyPath: id] },
        onDismiss: onDismiss,
        content: content
      )
    }
  }

  extension NSViewController {
    /// Attaches a window, an alert, or a save or open panel as a sheet to the window that shows
    /// this view controller, while a binding to a Boolean value you provide is true.
    ///
    /// Behaves as ``AppKit/NSWindow/sheet(isPresented:onDismiss:content:)`` does. A view controller
    /// has no window yet when its view loads, so this waits until the view is on screen, and
    /// `viewDidLoad` is a good place to call it:
    ///
    /// ```swift
    /// override func viewDidLoad() {
    ///   super.viewDidLoad()
    ///   sheet(isPresented: $model.isExporting) { [unowned self] in
    ///     NSSavePanel { [unowned self] url in model.export(to: url) }
    ///   }
    /// }
    /// ```
    ///
    /// To present another view controller as a sheet, use
    /// ``AppKit/NSViewController/present(isPresented:style:onDismiss:content:)`` with the
    /// ``AppKit/NSViewController/TransitionStyle/sheet`` style.
    ///
    /// - Parameters:
    ///   - isPresented: A binding to a Boolean value that determines whether to attach the sheet.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach.
    /// - Returns: A token that stops following the binding once cancelled. An attached sheet then
    ///   stays until the user ends it.
    @discardableResult
    public func sheet<Content: WindowBackedContent>(
      isPresented: UIBinding<Bool>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping () -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(presenter: self),
        item: isPresented.toOptionalUnit,
        id: { $0.id },
        onDismiss: onDismiss
      ) { _ in
        content()
      }
    }

    /// Attaches a window, an alert, or a save or open panel as a sheet to the window that shows
    /// this view controller, while a binding to an optional item holds a value.
    ///
    /// The sheet behaves as with ``sheet(isPresented:onDismiss:content:)``. If the item's identity
    /// changes, the sheet ends, and once it has left the screen, a sheet for the new item is
    /// attached.
    ///
    /// - Parameters:
    ///   - item: A binding to an optional source of truth for the sheet. While it holds a value,
    ///     the value is passed to `content`. When the user ends the sheet, the binding is set to
    ///     `nil`.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach for the item.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func sheet<Item: Identifiable, Content: WindowBackedContent>(
      item: UIBinding<Item?>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping (Item) -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(presenter: self), item: item, id: { $0.id }, onDismiss: onDismiss
      ) {
        content($0.wrappedValue)
      }
    }

    /// Attaches a window, an alert, or a save or open panel as a sheet to the window that shows
    /// this view controller, while a binding to an optional item holds a value, passing the content
    /// a binding to the item.
    ///
    /// - Parameters:
    ///   - item: A binding to an optional source of truth for the sheet. While it holds a value,
    ///     a binding to the value is passed to `content`. When the user ends the sheet, the
    ///     binding is set to `nil`.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach for the item.
    /// - Returns: A token that stops following the binding once cancelled.
    @_disfavoredOverload
    @discardableResult
    public func sheet<Item: Identifiable, Content: WindowBackedContent>(
      item: UIBinding<Item?>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping (UIBinding<Item>) -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(presenter: self),
        item: item,
        id: { $0.id },
        onDismiss: onDismiss,
        content: content
      )
    }

    /// Attaches a window, an alert, or a save or open panel as a sheet to the window that shows
    /// this view controller, while a binding to an optional item holds a value, telling items apart
    /// by the identifier at a key path.
    ///
    /// - Parameters:
    ///   - item: A binding to an optional source of truth for the sheet. While it holds a value,
    ///     the value is passed to `content`. When the user ends the sheet, the binding is set to
    ///     `nil`.
    ///   - id: The key path to the item's identifier. When it changes, the sheet ends, and once it
    ///     has left the screen, a sheet for the new item is attached.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach for the item.
    /// - Returns: A token that stops following the binding once cancelled.
    @discardableResult
    public func sheet<Item, Identifier: Hashable, Content: WindowBackedContent>(
      item: UIBinding<Item?>,
      id: KeyPath<Item, Identifier>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping (Item) -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(presenter: self),
        item: item,
        id: { $0[keyPath: id] },
        onDismiss: onDismiss
      ) {
        content($0.wrappedValue)
      }
    }

    /// Attaches a window, an alert, or a save or open panel as a sheet to the window that shows
    /// this view controller, while a binding to an optional item holds a value, telling items apart
    /// by the identifier at a key path and passing the content a binding to the item.
    ///
    /// - Parameters:
    ///   - item: A binding to an optional source of truth for the sheet. While it holds a value,
    ///     a binding to the value is passed to `content`. When the user ends the sheet, the
    ///     binding is set to `nil`.
    ///   - id: The key path to the item's identifier. When it changes, the sheet ends, and once it
    ///     has left the screen, a sheet for the new item is attached.
    ///   - onDismiss: The closure to execute once the sheet has ended and left the screen.
    ///   - content: A closure that returns the window, alert or panel to attach for the item.
    /// - Returns: A token that stops following the binding once cancelled.
    @_disfavoredOverload
    @discardableResult
    public func sheet<Item, Identifier: Hashable, Content: WindowBackedContent>(
      item: UIBinding<Item?>,
      id: KeyPath<Item, Identifier>,
      onDismiss: (() -> Void)? = nil,
      content: @escaping (UIBinding<Item>) -> Content
    ) -> ObserveToken {
      bindPresentation(
        SheetStyle<Content>(presenter: self),
        item: item,
        id: { $0[keyPath: id] },
        onDismiss: onDismiss,
        content: content
      )
    }
  }

  /// Attaches content as a sheet to a window, or to the window that shows a view controller.
  @MainActor
  struct SheetStyle<Content: WindowBackedContent>: PresentationStyle {
    /// Whether a sheet can be attached now.
    private let isReady: @MainActor () -> Bool
    /// The window to attach a sheet to.
    private let currentParentWindow: @MainActor () -> NSWindow?
    private let attachment = SheetAttachment()

    init(parentWindow: NSWindow) {
      isReady = { [weak parentWindow] in parentWindow?.isVisible == true }
      currentParentWindow = { [weak parentWindow] in parentWindow }
    }

    init(presenter: NSViewController) {
      isReady = { [weak presenter] in presenter?.appKitNavigationIsViewOnScreen == true }
      currentParentWindow = { [weak presenter] in presenter?.view.window }
    }

    func whenReady(_ body: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
      RunLoopWait.until(isReady, then: body)
    }

    func begin(
      _ content: Content,
      transaction: UITransaction,
      didEnd: @escaping @MainActor () -> Void
    ) {
      guard
        let parentWindow = currentParentWindow(),
        let presentableContent = content.presentableContent()
      else {
        didEnd()
        return
      }
      attachment.parentWindow = parentWindow
      let sheetWindow = presentableContent.appKitNavigationWindow
      presentableContent.appKitNavigationBeginSheet(attachedTo: parentWindow) {
        // NB: The completion handler runs as the sheet starts to leave, while it is still on
        //     screen.
        _ = RunLoopWait.until({ !sheetWindow.isVisible }, then: didEnd)
      }
    }

    func end(_ content: Content, transaction: UITransaction) {
      // NB: Content that could not be shown has already ended.
      guard let presentableContent = content as? any PresentableWindowBackedContent else { return }
      let sheetWindow = presentableContent.appKitNavigationWindow
      // NB: A sheet still queued behind another one has no sheet parent yet.
      (sheetWindow.sheetParent ?? attachment.parentWindow)?.endSheet(sheetWindow)
    }
  }

  /// Remembers which window a sheet was attached to: a view controller may be in another window, or
  /// be gone, by the time the sheet is to end.
  @MainActor
  private final class SheetAttachment {
    weak var parentWindow: NSWindow?
  }

#endif
