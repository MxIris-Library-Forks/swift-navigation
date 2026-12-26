#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import Testing

  /// Menu items and toolbar items are enabled by asking whoever receives their action. When the
  /// library takes over the target-action pair, that answer must not change.
  ///
  /// These ask the item's target directly, through the validation protocols AppKit itself uses.
  /// Going through `NSMenu.update()` instead is not deterministic in a test process: within one
  /// turn of the event loop AppKit reuses earlier validation results for the same action, so
  /// the outcome depended on which test ran first.
  /// Implements the validation methods without declaring `NSMenuItemValidation` or
  /// `NSToolbarItemValidation`, as AppKit has long allowed, so the tests also cover a receiver
  /// that only implements them informally.
  private final class Validator: NSObject {
    let isValid: Bool

    init(isValid: Bool) {
      self.isValid = isValid
    }

    @objc func performItemAction(_ sender: Any?) {}

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { isValid }

    @objc func validateToolbarItem(_ item: NSToolbarItem) -> Bool { isValid }
  }

  @MainActor
  @Suite struct ItemValidationTests {
    @Test("a menu item's target still answers as its original target would", arguments: [false, true])
    func menuItemFollowsItsOriginalTarget(isValid: Bool) throws {
      let validator = Validator(isValid: isValid)
      let menuItem = NSMenuItem(
        title: "Item", action: #selector(Validator.performItemAction(_:)), keyEquivalent: ""
      )
      menuItem.target = validator
      menuItem.addAction { _ in }

      let validation = try #require(menuItem.target as? any NSMenuItemValidation)

      #expect(validation.validateMenuItem(menuItem) == isValid)
    }

    /// A responder-chain action that nothing in the chain handles leaves the item disabled.
    @Test("a menu item stays disabled when nothing handles its responder-chain action")
    func menuItemWithUnhandledResponderChainActionStaysDisabled() throws {
      let menuItem = NSMenuItem(
        title: "Item", action: NSSelectorFromString("actionNothingHandles:"), keyEquivalent: ""
      )
      menuItem.addAction { _ in }

      let validation = try #require(menuItem.target as? any NSMenuItemValidation)

      #expect(!validation.validateMenuItem(menuItem))
    }

    @Test("a menu item with only closure actions is enabled")
    func menuItemWithOnlyClosureActionsIsEnabled() throws {
      let menuItem = NSMenuItem(title: "Item", action: nil, keyEquivalent: "")
      menuItem.addAction { _ in }

      let validation = try #require(menuItem.target as? any NSMenuItemValidation)

      #expect(validation.validateMenuItem(menuItem))
    }

    @Test("a toolbar item's target still answers as its original target would", arguments: [false, true])
    func toolbarItemFollowsItsOriginalTarget(isValid: Bool) throws {
      let validator = Validator(isValid: isValid)
      let toolbarItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("item"))
      toolbarItem.target = validator
      toolbarItem.action = #selector(Validator.performItemAction(_:))
      toolbarItem.addAction { _ in }

      let validation = try #require(toolbarItem.target as? any NSToolbarItemValidation)

      #expect(validation.validateToolbarItem(toolbarItem) == isValid)
    }

    // MARK: - What the original target sees

    @Test("a menu item's target sees its own action and target while it is asked")
    func menuItemShowsItsOriginalActionToItsTarget() throws {
      let inspector = Inspector()
      let menuItem = NSMenuItem(
        title: "Item", action: #selector(Inspector.toggle(_:)), keyEquivalent: ""
      )
      menuItem.target = inspector
      menuItem.addAction { _ in }
      let validation = try #require(menuItem.target as? any NSMenuItemValidation)

      #expect(validation.validateMenuItem(menuItem))

      #expect(inspector.seenActions == [#selector(Inspector.toggle(_:))])
      #expect(inspector.hasSeenItselfAsTheTarget)
      // NB: Changes made while validating are how an app keeps titles and checkmarks up to date.
      #expect(menuItem.title == "Hide")
      #expect(menuItem.state == .on)
      #expect(menuItem.target === validation)
      #expect(menuItem.action != #selector(Inspector.toggle(_:)))
    }

    @Test("a toolbar item's target sees its own action and target while it is asked")
    func toolbarItemShowsItsOriginalActionToItsTarget() throws {
      let inspector = Inspector()
      let toolbarItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("item"))
      toolbarItem.target = inspector
      toolbarItem.action = #selector(Inspector.toggle(_:))
      toolbarItem.addAction { _ in }
      let validation = try #require(toolbarItem.target as? any NSToolbarItemValidation)

      #expect(validation.validateToolbarItem(toolbarItem))

      #expect(inspector.seenActions == [#selector(Inspector.toggle(_:))])
      #expect(inspector.hasSeenItselfAsTheTarget)
      #expect(toolbarItem.target === validation)
      #expect(toolbarItem.action != #selector(Inspector.toggle(_:)))
    }

    // MARK: - Following a model

    @Test("a menu item follows the model at once, and stays that way when it is validated")
    func menuItemFollowsItsCondition() async throws {
      @UIBinding var canReset = false
      let menuItem = NSMenuItem(title: "Reset") { _ in }
      menuItem.bind(isEnabled: { canReset })
      let menu = NSMenu()
      menu.addItem(menuItem)
      let validation = try #require(menuItem.target as? any NSMenuItemValidation)
      #expect(!menuItem.isEnabled)
      #expect(!validation.validateMenuItem(menuItem))

      canReset = true
      await runMainQueue()
      #expect(menuItem.isEnabled)
      #expect(validation.validateMenuItem(menuItem))

      canReset = false
      await runMainQueue()
      #expect(!menuItem.isEnabled)
    }

    @Test("a closure action added after the condition is still subject to it")
    func conditionComesBeforeTheAction() throws {
      let menuItem = NSMenuItem(title: "Reset", action: nil, keyEquivalent: "")
      menuItem.bind(isEnabled: { false })
      menuItem.addAction { _ in }
      let toolbarItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("item"))
      toolbarItem.bind(isEnabled: { false })
      toolbarItem.addAction { _ in }

      let menuItemValidation = try #require(menuItem.target as? any NSMenuItemValidation)
      let toolbarItemValidation = try #require(toolbarItem.target as? any NSToolbarItemValidation)
      #expect(!menuItemValidation.validateMenuItem(menuItem))
      #expect(!toolbarItemValidation.validateToolbarItem(toolbarItem))
    }

    @Test(
      "an item with a target of its own is enabled while both agree",
      arguments: [(false, false), (false, true), (true, false), (true, true)]
    )
    func targetAndConditionHaveToAgree(isValid: Bool, isMet: Bool) throws {
      let validator = Validator(isValid: isValid)
      let menuItem = NSMenuItem(
        title: "Item", action: #selector(Validator.performItemAction(_:)), keyEquivalent: ""
      )
      menuItem.target = validator
      let menu = NSMenu()
      menu.addItem(menuItem)
      menuItem.bind(isEnabled: { isMet })
      let toolbarItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("item"))
      toolbarItem.target = validator
      toolbarItem.action = #selector(Validator.performItemAction(_:))
      toolbarItem.bind(isEnabled: { isMet })

      let menuItemValidation = try #require(menuItem.target as? any NSMenuItemValidation)
      let toolbarItemValidation = try #require(toolbarItem.target as? any NSToolbarItemValidation)
      #expect(menuItem.isEnabled == (isValid && isMet))
      #expect(menuItemValidation.validateMenuItem(menuItem) == (isValid && isMet))
      #expect(toolbarItem.isEnabled == (isValid && isMet))
      #expect(toolbarItemValidation.validateToolbarItem(toolbarItem) == (isValid && isMet))
    }

    @Test(
      "without automatic enabling, only the condition counts", arguments: [false, true]
    )
    func menuThatDoesNotEnableItsItems(isBoundBeforeItIsAdded: Bool) {
      let validator = Validator(isValid: false)
      let menu = NSMenu()
      menu.autoenablesItems = false
      let menuItem = NSMenuItem(
        title: "Item", action: #selector(Validator.performItemAction(_:)), keyEquivalent: ""
      )
      menuItem.target = validator

      if isBoundBeforeItIsAdded {
        menuItem.bind(isEnabled: { true })
        menu.addItem(menuItem)
      } else {
        menu.addItem(menuItem)
        menuItem.bind(isEnabled: { true })
      }

      #expect(menuItem.isEnabled)
    }

    @Test("an item with a submenu is disabled and keeps the submenu")
    func itemWithASubmenu() async {
      @UIBinding var hasRecentDocuments = false
      let menuItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
      let submenu = NSMenu()
      submenu.addItem(withTitle: "Document", action: nil, keyEquivalent: "")
      menuItem.submenu = submenu
      let menu = NSMenu()
      menu.addItem(menuItem)

      menuItem.bind(isEnabled: { hasRecentDocuments })
      menu.update()
      #expect(!menuItem.isEnabled)
      #expect(menuItem.submenu === submenu)

      hasRecentDocuments = true
      await runMainQueue()
      menu.update()
      #expect(menuItem.isEnabled)
      #expect(menuItem.action == #selector(NSMenu.submenuAction(_:)))
    }

    @Test("items with views and groups of items are disabled as a whole")
    func toolbarItemsThatAreNotValidated() async throws {
      @UIBinding var isConnected = false
      let button = NSButton(title: "Button", target: nil, action: nil)
      let viewItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("view"))
      viewItem.view = button
      let group = NSToolbarItemGroup(
        itemIdentifier: NSToolbarItem.Identifier("group"), titles: ["A", "B"],
        selectionMode: .momentary, labels: nil, target: nil, action: nil
      )

      viewItem.bind(isEnabled: { isConnected })
      group.bind(isEnabled: { isConnected })
      #expect(!button.isEnabled)
      #expect(!group.isEnabled)

      isConnected = true
      await runMainQueue()
      #expect(button.isEnabled)
      #expect(group.isEnabled)
    }

    @Test("once the condition is gone, the original target decides alone")
    func unbinding() throws {
      let validator = Validator(isValid: true)
      let menuItem = NSMenuItem(
        title: "Item", action: #selector(Validator.performItemAction(_:)), keyEquivalent: ""
      )
      menuItem.target = validator
      menuItem.bind(isEnabled: { false })
      let toolbarItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("item"))
      toolbarItem.target = validator
      toolbarItem.action = #selector(Validator.performItemAction(_:))
      toolbarItem.bind(isEnabled: { false })

      menuItem.unbindIsEnabled()
      toolbarItem.unbindIsEnabled()

      let menuItemValidation = try #require(menuItem.target as? any NSMenuItemValidation)
      let toolbarItemValidation = try #require(toolbarItem.target as? any NSToolbarItemValidation)
      #expect(menuItemValidation.validateMenuItem(menuItem))
      #expect(toolbarItemValidation.validateToolbarItem(toolbarItem))
    }
  }

  /// Tells its items apart by their actions, as `validateUserInterfaceItem(_:)` usually does.
  private final class Inspector: NSObject, NSUserInterfaceValidations {
    var seenActions: [Selector?] = []
    var hasSeenItselfAsTheTarget = false

    @objc func toggle(_ sender: Any?) {}

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
      seenActions.append(item.action)
      switch item {
      case let menuItem as NSMenuItem:
        hasSeenItselfAsTheTarget = menuItem.target === self
        menuItem.title = "Hide"
        menuItem.state = .on
      case let toolbarItem as NSToolbarItem:
        hasSeenItselfAsTheTarget = toolbarItem.target === self
      default:
        break
      }
      return item.action == #selector(toggle(_:))
    }
  }
#endif
