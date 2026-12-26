#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit
  import SwiftNavigation

  /// What a model has to say about whether a menu item or a toolbar item is enabled.
  ///
  /// AppKit enables these items by asking their target, over and over, so setting `isEnabled` does
  /// not last. ``TargetActionProxy``, which is the target of an item with closures or bindings,
  /// looks here first.
  @MainActor
  final class EnabledCondition {
    let isMet: () -> Bool

    init(isMet: @escaping () -> Bool) {
      self.isMet = isMet
    }

    /// Has an item follow the condition that a closure states, and returns the binding's token.
    ///
    /// - Parameters:
    ///   - keyPath: The item's `isEnabled`, which the binding is stored under.
    ///   - setEnabled: Enables or disables the item. It is told whether the condition is met, and
    ///     has to see to what else the item depends on.
    static func bind<Item: TargetActionProtocol>(
      _ keyPath: KeyPath<Item, Bool>,
      of item: Item,
      to isMet: @escaping () -> Bool,
      setEnabled: @escaping @MainActor (_ item: Item, _ isConditionMet: Bool) -> Void
    ) -> ObserveToken {
      item.removeBinding(to: keyPath)
      let condition = EnabledCondition(isMet: isMet)
      item.enabledCondition = condition
      let updates = observeRead {
        isMet()
      } apply: { [weak item] isMet, _ in
        guard let item else { return }
        setEnabled(item, isMet)
      }
      let token = ObserveToken { [weak item] in
        updates.cancel()
        MainActor.runOnMainThread {
          // NB: Cancelled off the main thread, this may come after another binding took over.
          guard let item, item.enabledCondition === condition else { return }
          item.enabledCondition = nil
        }
      }
      item.observationTokens[keyPath] = token
      return token
    }
  }

  @MainActor
  extension NSObject {
    fileprivate(set) var enabledCondition: EnabledCondition? {
      get { objc_getAssociatedObject(self, enabledConditionKey) as? EnabledCondition }
      set {
        objc_setAssociatedObject(
          self, enabledConditionKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
      }
    }
  }

  @MainActor
  private let enabledConditionKey = malloc(1)!

#endif
