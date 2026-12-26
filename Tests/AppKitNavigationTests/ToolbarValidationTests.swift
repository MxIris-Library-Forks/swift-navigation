#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import XCTest

  /// A toolbar on screen validates its items again and again, which undoes an `isEnabled` that was
  /// merely set.
  final class ToolbarValidationTests: XCTestCase {
    @MainActor
    func testItemsFollowTheirConditionThroughValidation() throws {
      let model = Navigation()
      let backItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("Back"))
      backItem.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Back")
      backItem.addAction { _ in }
      backItem.bind(isEnabled: { model.canGoBack })
      let toolbar = showToolbar(with: backItem)
      XCTAssertEqual(toolbar.visibleItems, [backItem])

      toolbar.validateVisibleItems()
      XCTAssertFalse(backItem.isEnabled)

      model.canGoBack = true
      settle()
      XCTAssert(backItem.isEnabled)
      toolbar.validateVisibleItems()
      XCTAssert(backItem.isEnabled)
    }

    /// AppKit does not ask the target of these, so what it says once is not to decide for good.
    @MainActor
    func testItemsThatAreNotValidatedFollowTheirConditionAlone() {
      let model = Navigation()
      let validator = NavigationValidator(model: model)
      let viewItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("View"))
      viewItem.view = NSButton(
        title: "Back", target: validator, action: #selector(NavigationValidator.goBack(_:))
      )
      let menuItem = NSMenuToolbarItem(itemIdentifier: NSToolbarItem.Identifier("Menu"))
      menuItem.menu = NSMenu()
      let group = NSToolbarItemGroup(
        itemIdentifier: NSToolbarItem.Identifier("Group"), titles: ["A", "B"],
        selectionMode: .momentary, labels: nil, target: nil, action: nil
      )
      for item in [viewItem, menuItem, group] {
        item.target = validator
        item.action = #selector(NavigationValidator.goBack(_:))
        item.addAction { _ in }

        item.bind(isEnabled: { true })

        XCTAssert(item.isEnabled, "\(item.itemIdentifier.rawValue)")
      }
    }

    /// What the documentation suggests for a toolbar that a window controller validates.
    @MainActor
    func testValidatingInAnObservationFollowsWhatTheValidationReads() {
      let model = Navigation()
      let validator = NavigationValidator(model: model)
      let backItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("Back"))
      backItem.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Back")
      backItem.target = validator
      backItem.action = #selector(NavigationValidator.goBack(_:))
      let toolbar = showToolbar(with: backItem)
      let updateCount = Recorded(0)
      validator.observe { [weak toolbar] in
        updateCount.value += 1
        toolbar?.validateVisibleItems()
      }
      XCTAssertFalse(backItem.isEnabled)

      model.canGoBack = true
      settle()

      XCTAssertEqual(updateCount.value, 2)
      XCTAssert(backItem.isEnabled)
    }

    @MainActor
    private func showToolbar(with item: NSToolbarItem) -> NSToolbar {
      let delegate = SingleItemDelegate(item: item)
      let toolbar = NSToolbar(identifier: "Toolbar")
      toolbar.delegate = delegate
      let window = makeWindow(width: 400, height: 200)
      window.toolbar = toolbar
      window.orderFront(nil)
      XCTAssert(waitUntil { toolbar.visibleItems?.isEmpty == false })
      addTeardownBlock { @MainActor in
        withExtendedLifetime(delegate) {}
      }
      return toolbar
    }
  }

  @MainActor
  @Observable
  private final class Navigation {
    var canGoBack = false
  }

  @MainActor
  private final class NavigationValidator: NSObject, NSToolbarItemValidation {
    let model: Navigation

    init(model: Navigation) {
      self.model = model
    }

    @objc func goBack(_ sender: Any?) {}

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
      model.canGoBack
    }
  }

  private final class SingleItemDelegate: NSObject, NSToolbarDelegate {
    let item: NSToolbarItem

    init(item: NSToolbarItem) {
      self.item = item
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
      [item.itemIdentifier]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
      [item.itemIdentifier]
    }

    func toolbar(
      _ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
      willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
      item
    }
  }
#endif
