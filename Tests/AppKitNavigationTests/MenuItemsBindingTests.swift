#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import XCTest

  /// A menu has the items that a closure makes out of a model, whether it is open or not.
  final class MenuItemsBindingTests: XCTestCase {
    @MainActor
    func testTheItemsFollowTheModel() {
      let model = Downloads(["One", "Two"])
      let menu = NSMenu(title: "Downloads") { menu in
        for name in model.names {
          menu.addItem(withTitle: name, action: nil, keyEquivalent: "")
        }
      }
      XCTAssertEqual(menu.title, "Downloads")
      XCTAssertEqual(menu.items.map(\.title), ["One", "Two"])

      model.names.removeFirst()
      model.names.append("Three")
      settle()

      XCTAssertEqual(menu.items.map(\.title), ["Two", "Three"])
    }

    @MainActor
    func testAMenuIsFilledAgainBeforeItOpens() {
      var minutesAgo = 1
      let menu = NSMenu { menu in
        menu.addItem(withTitle: "\(minutesAgo) min ago", action: nil, keyEquivalent: "")
      }

      minutesAgo = 5
      XCTAssertEqual(menu.items.map(\.title), ["1 min ago"])
      menu.delegate?.menuNeedsUpdate?(menu)

      XCTAssertEqual(menu.items.map(\.title), ["5 min ago"])
    }

    /// Opening a menu over and over does not leave it filled once more for each time.
    @MainActor
    func testOpeningDoesNotMultiplyTheUpdates() {
      let model = Downloads(["One"])
      let fillCount = Recorded(0)
      let menu = NSMenu { menu in
        fillCount.value += 1
        menu.addItem(withTitle: model.names[0], action: nil, keyEquivalent: "")
      }
      for _ in 0..<3 {
        menu.delegate?.menuNeedsUpdate?(menu)
      }
      fillCount.value = 0

      model.names = ["Two"]
      settle()

      XCTAssertEqual(fillCount.value, 1)
    }

    @MainActor
    func testAnOpenMenuFollowsTheModel() {
      let model = Downloads(["One"])
      let menu = NSMenu { menu in
        for name in model.names {
          menu.addItem(withTitle: name, action: nil, keyEquivalent: "")
        }
      }
      let titlesWhileOpen = Recorded<[String]>([])
      perform(after: 0.3) { model.names = ["One", "Two", "Three"] }
      // NB: The first menu a process opens can take a while.
      closeOnceFilled(menu, count: 3, deadline: Date(timeIntervalSinceNow: 5)) {
        titlesWhileOpen.value = menu.items.map(\.title)
      }

      open(menu)

      XCTAssertEqual(titlesWhileOpen.value, ["One", "Two", "Three"])
    }

    /// The menu closes, the state changes that the items depend on, and only then is the action of
    /// the item sent that the user chose.
    @MainActor
    func testChoosingAnItemRunsItsHandlerWhileTheItemsChange() {
      let model = Downloads(["One", "Two"])
      let chosenTitles = Recorded<[String?]>([])
      let menu = NSMenu { menu in
        for name in model.names {
          menu.addItem(NSMenuItem(title: name) { item in chosenTitles.value.append(item.title) })
        }
      }
      let delegate = RecordingDelegate()
      delegate.didClose = { model.names = ["Other"] }
      menu.delegate = delegate
      let highlightedTitle = Recorded<String?>(nil)
      chooseItem(of: menu, deadline: Date(timeIntervalSinceNow: 5)) { item in
        highlightedTitle.value = item.title
      }

      open(menu)
      settle()

      XCTAssertNotNil(highlightedTitle.value)
      XCTAssert(delegate.highlightedTitles.contains(highlightedTitle.value))
      XCTAssertEqual(chosenTitles.value, [highlightedTitle.value])
      XCTAssertEqual(menu.items.map(\.title), ["Other"])
    }

    /// AppKit looks for a key equivalent among the items a menu has, and does not have the menu
    /// filled for it.
    @MainActor
    func testKeyEquivalentsWorkBeforeTheMenuHasOpened() throws {
      let model = Downloads(["One"])
      let chosenTitles = Recorded<[String]>([])
      let menuItem = NSMenuItem(title: "Downloads", action: nil, keyEquivalent: "")
      menuItem.submenu = NSMenu { menu in
        menu.addItem(
          NSMenuItem(title: model.names[0], keyEquivalent: "j") { item in
            chosenTitles.value.append(item.title)
          }
        )
      }
      let mainMenu = NSMenu()
      mainMenu.addItem(menuItem)

      XCTAssert(mainMenu.performKeyEquivalent(with: try keyEvent("j", keyCode: 38)))
      model.names = ["Two"]
      settle()
      XCTAssert(mainMenu.performKeyEquivalent(with: try keyEvent("j", keyCode: 38)))

      XCTAssertEqual(chosenTitles.value, ["One", "Two"])
    }

    // MARK: - The app's delegate

    @MainActor
    func testTheAppsDelegateStillHearsFromTheMenu() {
      let model = Downloads(["One"])
      let earlierDelegate = RecordingDelegate()
      let menu = NSMenu()
      menu.delegate = earlierDelegate
      menu.bindItems { menu in
        menu.addItem(withTitle: model.names[0], action: nil, keyEquivalent: "")
      }

      perform(after: 0.3) { menu.cancelTracking() }
      open(menu)
      XCTAssertEqual(earlierDelegate.messages, ["needsUpdate", "willOpen", "didClose"])

      let laterDelegate = RecordingDelegate()
      menu.delegate = laterDelegate
      earlierDelegate.messages = []
      menu.removeAllItems()
      perform(after: 0.3) { menu.cancelTracking() }
      open(menu)
      XCTAssertEqual(laterDelegate.messages, ["needsUpdate", "willOpen", "didClose"])
      XCTAssertEqual(earlierDelegate.messages, [])
      XCTAssertEqual(menu.items.map(\.title), ["One"])
    }

    /// What a cancellation leaves for the main thread runs only after the next binding is in place.
    @MainActor
    func testBindingAgainBeforeAnOffMainThreadCancellationEndsKeepsTheAppsDelegate() {
      let model = Downloads(["One"])
      let delegate = RecordingDelegate()
      let menu = NSMenu()
      menu.delegate = delegate
      let token = menu.bindItems { menu in
        menu.addItem(withTitle: "Replaced", action: nil, keyEquivalent: "")
      }

      cancelOnAnotherThread(token)
      menu.bindItems { menu in
        menu.addItem(withTitle: model.names[0], action: nil, keyEquivalent: "")
      }
      settle()
      model.names = ["Two"]
      settle()
      perform(after: 0.3) { menu.cancelTracking() }
      open(menu)

      XCTAssertEqual(delegate.messages, ["needsUpdate", "willOpen", "didClose"])
      XCTAssertEqual(menu.items.map(\.title), ["Two"])

      menu.unbindItems()
      XCTAssert(menu.delegate === delegate)
    }

    /// AppKit validates the items of a menu as it opens. The ones an open menu gets later have to be
    /// validated as well.
    @MainActor
    func testItemsAddedToAnOpenMenuAreValidated() {
      checkItemsAddedToAnOpenMenuAreValidated(bindsWhileOpen: false)
    }

    @MainActor
    func testItemsAreValidatedInAMenuThatIsOpenWhenItIsBound() {
      checkItemsAddedToAnOpenMenuAreValidated(bindsWhileOpen: true)
    }

    @MainActor
    private func checkItemsAddedToAnOpenMenuAreValidated(bindsWhileOpen: Bool) {
      final class Refuser: NSObject, NSMenuItemValidation {
        @objc func act(_ sender: Any?) {}
        func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { false }
      }
      let refuser = Refuser()
      let model = Downloads(["One"])
      let menu = NSMenu()
      menu.addItem(withTitle: "Placeholder", action: nil, keyEquivalent: "")
      func bindItems() {
        menu.bindItems { menu in
          for name in model.names {
            menu.addItem(withTitle: name, action: #selector(Refuser.act(_:)), keyEquivalent: "")
              .target = refuser
          }
        }
      }
      if !bindsWhileOpen {
        bindItems()
      }
      let areEnabled = Recorded<[Bool]>([])
      perform(after: 0.3) {
        model.names = ["One", "Two"]
        if bindsWhileOpen {
          bindItems()
        }
      }
      closeOnceFilled(menu, count: 2, deadline: Date(timeIntervalSinceNow: 5)) {
        areEnabled.value = menu.items.map(\.isEnabled)
      }

      open(menu)

      XCTAssertEqual(areEnabled.value, [false, false])
    }

    @MainActor
    func testUnbindingLeavesTheItemsAndGivesTheDelegateBack() {
      let model = Downloads(["One"])
      let delegate = RecordingDelegate()
      let menu = NSMenu()
      menu.delegate = delegate
      menu.bindItems { menu in
        menu.addItem(withTitle: model.names[0], action: nil, keyEquivalent: "")
      }

      menu.unbindItems()
      model.names = ["Two"]
      settle()

      XCTAssert(menu.delegate === delegate)
      XCTAssertEqual(menu.items.map(\.title), ["One"])
    }

    @MainActor
    func testBindingAgainReplacesTheClosure() {
      let model = Downloads(["One"])
      let menu = NSMenu { menu in
        menu.addItem(withTitle: model.names[0], action: nil, keyEquivalent: "")
      }

      menu.bindItems { menu in menu.addItem(withTitle: "Fixed", action: nil, keyEquivalent: "") }
      model.names = ["Two"]
      settle()

      XCTAssertEqual(menu.items.map(\.title), ["Fixed"])
    }

    @MainActor
    func testNothingIsKeptAlive() {
      final class Capture {}
      let model = Downloads(["One"])
      weak var weakMenu: NSMenu?
      weak var weakCapture: Capture?
      autoreleasepool {
        let capture = Capture()
        let menu = NSMenu { menu in
          _ = capture
          menu.addItem(withTitle: model.names[0], action: nil, keyEquivalent: "")
        }
        weakMenu = menu
        weakCapture = capture
        XCTAssertNotNil(weakMenu)
      }
      settle()

      XCTAssertNil(weakMenu)
      XCTAssertNil(weakCapture)
    }

    // MARK: - Helpers

    /// Moves to an item of an open menu with the arrow keys, and chooses it with Return.
    @MainActor
    private func chooseItem(
      of menu: NSMenu, deadline: Date, willChoose: @escaping @MainActor (NSMenuItem) -> Void
    ) {
      perform(after: 0.2) {
        if let highlightedItem = menu.highlightedItem {
          willChoose(highlightedItem)
          self.press("\r", keyCode: 36)
        } else if Date() < deadline {
          self.press("\u{F701}", keyCode: 125)
          self.chooseItem(of: menu, deadline: deadline, willChoose: willChoose)
        } else {
          menu.cancelTracking()
        }
      }
    }

    /// Closes an open menu when it has as many items as it should get, or when time is up.
    @MainActor
    private func closeOnceFilled(
      _ menu: NSMenu, count: Int, deadline: Date, willClose: @escaping @MainActor () -> Void
    ) {
      perform(after: 0.05) {
        guard menu.numberOfItems == count || Date() > deadline else {
          return self.closeOnceFilled(menu, count: count, deadline: deadline, willClose: willClose)
        }
        willClose()
        menu.cancelTracking()
      }
    }

    /// Opens a menu the way a right click does, and returns once it is closed.
    @MainActor
    private func open(_ menu: NSMenu) {
      let window = makeWindow()
      window.orderFront(nil)
      let event = NSEvent.mouseEvent(
        with: .rightMouseDown, location: NSPoint(x: 100, y: 100), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1
      )
      guard let event, let contentView = window.contentView else {
        return XCTFail("There is no click to open the menu with")
      }
      NSMenu.popUpContextMenu(menu, with: event, for: contentView)
    }

    @MainActor
    private func press(_ characters: String, keyCode: UInt16) {
      for type in [NSEvent.EventType.keyDown, .keyUp] {
        if let event = try? keyEvent(characters, keyCode: keyCode, type: type, modifierFlags: []) {
          NSApplication.shared.postEvent(event, atStart: false)
        }
      }
    }

    private func keyEvent(
      _ characters: String, keyCode: UInt16, type: NSEvent.EventType = .keyDown,
      modifierFlags: NSEvent.ModifierFlags = .command
    ) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: modifierFlags,
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
          characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
          keyCode: keyCode
        )
      )
    }
  }

  @MainActor
  @Observable
  private final class Downloads {
    var names: [String]

    init(_ names: [String]) {
      self.names = names
    }
  }

  @MainActor
  private final class RecordingDelegate: NSObject, NSMenuDelegate {
    var messages: [String] = []
    var highlightedTitles: [String?] = []
    var didClose: () -> Void = {}

    func menuNeedsUpdate(_ menu: NSMenu) { messages.append("needsUpdate") }
    func menuWillOpen(_ menu: NSMenu) { messages.append("willOpen") }
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
      highlightedTitles.append(item?.title)
    }
    func menuDidClose(_ menu: NSMenu) {
      messages.append("didClose")
      didClose()
    }
  }
#endif
