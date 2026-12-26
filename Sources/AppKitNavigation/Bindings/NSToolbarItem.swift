#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit
public import SwiftNavigation

extension NSToolbarItem: @unchecked @retroactive Sendable {}
extension NSToolbarItem: TargetActionProtocol {}

extension NSToolbarItem {
  /// Enables the toolbar item while a closure returns `true`, and follows what the closure reads.
  ///
  /// ```swift
  /// backItem.addAction { [unowned self] _ in model.goBack() }
  /// backItem.bind(isEnabled: { [unowned self] in model.canGoBack })
  /// ```
  ///
  /// The item changes as soon as the model does, and stays that way when the toolbar validates its
  /// items, so there is no need to turn `autovalidates` off or to have the toolbar validate them
  /// again. If the item has a target of its own that validates it, the item is enabled only while
  /// both agree.
  ///
  /// This also works for an item with a view, whose control it enables, and for a group of items as
  /// a whole. Set a `target` and an `action` of your own before calling this.
  ///
  /// > Tip: To have a toolbar follow a `validateUserInterfaceItem(_:)` that reads an observable
  /// > model, validate the items in an observation:
  /// > `observe { [unowned self] in toolbar.validateVisibleItems() }`.
  ///
  /// - Parameter isEnabled: A closure that returns whether the item is enabled.
  /// - Returns: A cancel token.
  @discardableResult
  public func bind(isEnabled: @escaping () -> Bool) -> ObserveToken {
    // NB: A toolbar only validates items with an action, and neither one with a view, whose action
    //     is its control's, nor a group as a whole.
    if action != nil, view == nil, !(self is NSToolbarItemGroup) {
      _ = createActionProxyIfNeeded()
    }
    return EnabledCondition.bind(\.isEnabled, of: self, to: isEnabled) { item, isConditionMet in
      item.isEnabled = isConditionMet
      // NB: What else an item depends on is up to the item. A plain one asks its target, which
      //     answers for the condition as well. Others, such as one with a view, do nothing here.
      if isConditionMet, item.autovalidates {
        item.validate()
      }
    }
  }

  /// Removes the connection established by ``bind(isEnabled:)``. The item stays as it is until it
  /// is validated again.
  public func unbindIsEnabled() {
    removeBinding(to: \NSToolbarItem.isEnabled)
  }
}

#endif
