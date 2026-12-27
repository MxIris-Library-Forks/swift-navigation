#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  @testable import AppKitNavigation
  import XCTest

  /// `onCommand` runs an action for the keys that stand for a command, for the view with focus.
  final class CommandTests: XCTestCase {
    override func setUp() {
      super.setUp()
      MainActor.assumeIsolated {
        _ = NSApplication.shared
      }
    }

    // MARK: - Which keys

    @MainActor
    func testEveryKeyThatStandsForACommandRunsItsAction() {
      let list = makeList()
      var log: [String] = []
      let commands: [(String, AppKitCommand)] = [
        ("submit", .submit), ("delete", .delete), ("cancel", .cancel), ("moveUp", .moveUp),
        ("moveDown", .moveDown), ("moveLeft", .moveLeft), ("moveRight", .moveRight),
        ("wordLeft", AppKitCommand(#selector(NSResponder.moveWordLeft(_:)))),
      ]
      for (name, command) in commands {
        list.table.onCommand(command) { log.append(name) }
      }

      for key in [
        Key.return, .enter, .delete, .forwardDelete, .escape, .upArrow, .downArrow, .leftArrow,
        .rightArrow, .leftArrow.with(.option),
      ] {
        press(key, in: list.window)
      }

      XCTAssertEqual(
        log,
        [
          "submit", "submit", "delete", "delete", "cancel", "moveUp", "moveDown", "moveLeft",
          "moveRight", "wordLeft",
        ]
      )
      XCTAssertEqual(list.table.keys, [], "A key went on although an action had run for it")
      XCTAssertEqual(list.table.selectedRow, 1)
    }

    @MainActor
    func testTheAppHasTheActionRunForAKeyItReceives() throws {
      let list = makeList()
      var callCount = 0
      list.table.onCommand(.submit) { callCount += 1 }

      NSApplication.shared.sendEvent(try XCTUnwrap(keyEvent(.return, in: list.window)))

      XCTAssertEqual(callCount, 1)
    }

    @MainActor
    func testOtherKeysGoOnToTheView() {
      let list = makeList()
      var callCount = 0
      list.table.onCommand(.delete) { callCount += 1 }

      for key in [
        Key.delete.with(.option), .delete.with(.command), .return, .character("x"), .downArrow,
      ] {
        press(key, in: list.window)
      }

      XCTAssertEqual(callCount, 0)
      XCTAssertEqual(list.table.keys.count, 5)
      XCTAssertEqual(list.table.selectedRow, 2, "The arrow key did not move the selection")
    }

    @MainActor
    func testAKeyGoesOnWhileTheActionIsNotEnabled() {
      let list = makeList()
      var isEnabled = false
      var callCount = 0
      list.table.onCommand(.submit, isEnabled: { isEnabled }) { callCount += 1 }

      press(.return, in: list.window)
      XCTAssertEqual(callCount, 0)
      XCTAssertEqual(list.table.keys.count, 1)

      isEnabled = true
      press(.return, in: list.window)
      XCTAssertEqual(callCount, 1)
      XCTAssertEqual(list.table.keys.count, 1)
    }

    // MARK: - Which view

    @MainActor
    func testOnlyTheViewWithFocusRunsItsAction() {
      let list = makeList()
      let other = FocusableView()
      list.window.contentView?.addSubview(other)
      var log: [String] = []
      list.table.onCommand(.submit) { log.append("list") }
      list.window.contentView?.onCommand(.submit) { log.append("container") }
      other.onCommand(.submit) { log.append("other") }

      press(.return, in: list.window)
      XCTAssertEqual(log, ["list"])

      XCTAssertTrue(list.window.makeFirstResponder(other))
      press(.return, in: list.window)
      XCTAssertEqual(log, ["list", "other"])

      XCTAssertTrue(list.window.makeFirstResponder(nil))
      press(.return, in: list.window)
      XCTAssertEqual(log, ["list", "other"])
    }

    @MainActor
    func testATextFieldRunsItsActionsWhileItIsEdited() throws {
      let window = makeWindow()
      window.orderFront(nil)
      let field = NSTextField(string: "abc")
      field.frame = NSRect(x: 10, y: 10, width: 120, height: 24)
      window.contentView?.addSubview(field)
      var log: [String] = []
      field.onCommand(.submit) { log.append("submit") }
      field.onCommand(.moveDown) { log.append("down") }
      field.onCommand(.cancel) { log.append("cancel") }
      XCTAssertTrue(window.makeFirstResponder(field))
      let editor = try XCTUnwrap(field.currentEditor())
      editor.selectedRange = NSRange(location: 1, length: 0)

      for key in [Key.return, .downArrow, .escape] { press(key, in: window) }

      XCTAssertEqual(log, ["submit", "down", "cancel"])
      XCTAssertIdentical(field.currentEditor(), editor, "The field is no longer edited")
      XCTAssertEqual(editor.string, "abc")
      XCTAssertEqual(editor.selectedRange, NSRange(location: 1, length: 0))

      press(.delete, in: window)
      XCTAssertEqual(editor.string, "bc", "A key without an action did not reach the text")
    }

    // NB: The Delete key would otherwise remove the row whose name the user is correcting.
    @MainActor
    func testTheTextBeingEditedInACellComesBeforeTheTable() throws {
      let list = makeList(isEditable: true)
      var callCount = 0
      list.table.onCommand(.delete) { callCount += 1 }
      let field = try XCTUnwrap(
        list.table.view(atColumn: 0, row: 1, makeIfNecessary: true) as? NSTextField
      )
      XCTAssertTrue(list.window.makeFirstResponder(field))
      let editor = try XCTUnwrap(field.currentEditor())
      editor.selectedRange = NSRange(location: 5, length: 0)

      press(.delete, in: list.window)

      XCTAssertEqual(callCount, 0)
      XCTAssertEqual(editor.string, "Row 1".dropLast().description)
    }

    // NB: Such a table is the delegate of the field editor itself, in place of a text field.
    @MainActor
    func testTheTextBeingEditedInATableWithoutViewsComesBeforeTheTable() throws {
      let window = makeWindow()
      let table = NSTableView()
      let values = Values()
      table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("only")))
      table.dataSource = values
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 160))
      scrollView.documentView = table
      window.contentView?.addSubview(scrollView)
      window.orderFront(nil)
      window.layoutIfNeeded()
      var callCount = 0
      table.onCommand(.delete) { callCount += 1 }
      table.selectRowIndexes([1], byExtendingSelection: false)
      table.editColumn(0, row: 1, with: nil, select: false)
      let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
      editor.selectedRange = NSRange(location: 5, length: 0)

      press(.delete, in: window)

      XCTAssertEqual(callCount, 0, "The row was deleted while its text was being edited")
      XCTAssertEqual(editor.string, "Row ")

      window.makeFirstResponder(table)
      press(.delete, in: window)
      XCTAssertEqual(callCount, 1)
    }

    @MainActor
    func testTheDefaultButtonIsLeftAloneOnceAnActionHasRun() {
      let list = makeList()
      var isEnabled = true
      var openCount = 0
      var clickCount = 0
      let button = NSButton(title: "Done", target: nil, action: nil)
      button.keyEquivalent = "\r"
      button.addAction { _ in clickCount += 1 }
      list.window.contentView?.addSubview(button)
      list.table.onCommand(.submit, isEnabled: { isEnabled }) { openCount += 1 }

      press(.return, in: list.window)
      XCTAssertEqual(openCount, 1)
      XCTAssertEqual(clickCount, 0)

      isEnabled = false
      press(.return, in: list.window)
      XCTAssertEqual(openCount, 1)
      XCTAssertEqual(clickCount, 1, "Return does not click the default button any more")
    }

    @MainActor
    func testAnInputMethodGetsTheKeysItNeeds() throws {
      let window = makeWindow()
      window.orderFront(nil)
      let field = NSTextField(string: "")
      field.frame = NSRect(x: 10, y: 10, width: 120, height: 24)
      window.contentView?.addSubview(field)
      var callCount = 0
      field.onCommand(.submit) { callCount += 1 }
      XCTAssertTrue(window.makeFirstResponder(field))
      let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
      editor.setMarkedText(
        "ni", selectedRange: NSRange(location: 2, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      XCTAssertTrue(editor.hasMarkedText())

      press(.return, in: window)
      XCTAssertEqual(callCount, 0, "Return submitted text that is still being composed")

      editor.unmarkText()
      press(.return, in: window)
      XCTAssertEqual(callCount, 1)
    }

    // MARK: - Other windows

    @MainActor
    func testKeysInASheetAndAModalWindow() {
      let host = makeHost()
      let sheet = makeList()
      sheet.window.orderOut(nil)
      var log: [String] = []
      sheet.table.onCommand(.submit) { log.append("sheet") }
      host.window.beginSheet(sheet.window) { _ in }
      XCTAssertTrue(waitUntil { host.window.attachedSheet === sheet.window })
      sheet.window.makeFirstResponder(sheet.table)
      press(.return, in: sheet.window)
      host.window.endSheet(sheet.window)
      XCTAssertEqual(log, ["sheet"])

      let modal = makeList()
      modal.table.onCommand(.submit) { log.append("modal") }
      perform(after: 0.2) {
        self.press(.return, in: modal.window)
        NSApplication.shared.stopModal()
      }
      abortModalLoops(after: 3)
      NSApplication.shared.runModal(for: modal.window)
      XCTAssertEqual(log, ["sheet", "modal"])
    }

    // MARK: - Lifetime

    @MainActor
    func testTheLatestActionForACommandReplacesTheOneBefore() {
      let list = makeList()
      var log: [String] = []
      let firstToken = list.table.onCommand(.submit) { log.append("first") }
      let secondToken = list.table.onCommand(.submit) { log.append("second") }
      list.table.onCommand(.delete) { log.append("delete") }

      press(.return, in: list.window)
      XCTAssertEqual(log, ["second"])

      // The action it was for is gone already.
      firstToken.cancel()
      press(.return, in: list.window)
      XCTAssertEqual(log, ["second", "second"])

      secondToken.cancel()
      press(.return, in: list.window)
      press(.delete, in: list.window)
      XCTAssertEqual(log, ["second", "second", "delete"])
      XCTAssertEqual(list.table.keys.count, 1, "Return does not reach the table any more")
    }

    @MainActor
    func testAnActionDoesNotKeepItsView() {
      weak var weakView: NSView?
      autoreleasepool {
        let view = NSView()
        weakView = view
        view.onCommand(.submit) { [unowned view] in view.needsDisplay = true }
      }
      XCTAssertNil(weakView)
    }

    // MARK: - Support

    @MainActor
    private struct List {
      let window: NSWindow
      let table: KeyRecordingTableView
      let rows: Rows
    }

    /// A window on screen with a table that has focus, and its second row selected.
    @MainActor
    private func makeList(isEditable: Bool = false) -> List {
      let window = makeWindow()
      let table = KeyRecordingTableView()
      let rows = Rows(isEditable: isEditable)
      table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("only")))
      table.dataSource = rows
      table.delegate = rows
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 160))
      scrollView.documentView = table
      window.contentView?.addSubview(scrollView)
      window.orderFront(nil)
      window.layoutIfNeeded()
      table.selectRowIndexes([1], byExtendingSelection: false)
      XCTAssertTrue(window.makeFirstResponder(table))
      return List(window: window, table: table, rows: rows)
    }

    private struct Key {
      var characters: String
      var keyCode: UInt16
      var modifierFlags: NSEvent.ModifierFlags = []

      func with(_ flags: NSEvent.ModifierFlags) -> Key {
        Key(
          characters: characters, keyCode: keyCode, modifierFlags: modifierFlags.union(flags)
        )
      }

      static func character(_ character: String) -> Key { Key(characters: character, keyCode: 7) }
      private static func function(_ character: Int, _ keyCode: UInt16) -> Key {
        Key(
          characters: String(UnicodeScalar(character)!), keyCode: keyCode,
          modifierFlags: [.function, .numericPad]
        )
      }

      static let `return` = Key(characters: "\r", keyCode: 36)
      static let enter = Key(characters: "\u{3}", keyCode: 76, modifierFlags: .numericPad)
      static let delete = Key(characters: "\u{7f}", keyCode: 51)
      static let forwardDelete = Key(
        characters: String(UnicodeScalar(NSDeleteFunctionKey)!), keyCode: 117,
        modifierFlags: .function
      )
      static let escape = Key(characters: "\u{1b}", keyCode: 53)
      static let upArrow = function(NSUpArrowFunctionKey, 126)
      static let downArrow = function(NSDownArrowFunctionKey, 125)
      static let leftArrow = function(NSLeftArrowFunctionKey, 123)
      static let rightArrow = function(NSRightArrowFunctionKey, 124)
    }

    /// Handles a key as if the user had pressed it in `window`.
    ///
    /// A test runner is not the active app, and an app that is not hands a key to no window. So this
    /// asks what the event monitor asks, and hands the key to the window unless an action took it.
    @MainActor
    private func press(_ key: Key, in window: NSWindow, line: UInt = #line) {
      guard let event = keyEvent(key, in: window) else {
        return XCTFail("No event for the key", line: line)
      }
      if !CommandMonitor.shared.handles(event) { window.sendEvent(event) }
    }

    @MainActor
    private func keyEvent(_ key: Key, in window: NSWindow) -> NSEvent? {
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: key.modifierFlags,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, characters: key.characters, charactersIgnoringModifiers: key.characters,
        isARepeat: false, keyCode: key.keyCode
      )
    }
  }

  /// A table that notes the keys that reach it.
  private final class KeyRecordingTableView: NSTableView, @unchecked Sendable {
    private(set) var keys: [String] = []

    override func keyDown(with event: NSEvent) {
      keys.append(event.charactersIgnoringModifiers ?? "")
      super.keyDown(with: event)
    }
  }

  private final class Values: NSObject, NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int { 4 }

    func tableView(
      _ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int
    ) -> Any? {
      "Row \(row)"
    }
  }

  private final class FocusableView: NSView {
    override var acceptsFirstResponder: Bool { true }
  }

  private final class Rows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let isEditable: Bool
    init(isEditable: Bool) { self.isEditable = isEditable }

    func numberOfRows(in tableView: NSTableView) -> Int { 4 }

    func tableView(
      _ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int
    ) -> NSView? {
      let field = NSTextField(labelWithString: "Row \(row)")
      field.isEditable = isEditable
      return field
    }
  }
#endif
