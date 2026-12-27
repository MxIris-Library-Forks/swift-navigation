#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import XCTest

  /// Alerts made in one go, and shown from alert state or an error by a window or a view controller.
  final class AlertPresentationTests: XCTestCase {
    override func setUp() {
      super.setUp()
      MainActor.assumeIsolated {
        _ = NSApplication.shared
      }
    }

    // MARK: - Making an alert

    @MainActor
    func testAnAlertSaysWhatItIsGiven() {
      let alert = NSAlert(title: "Failed", message: "The disk is full.", style: .critical)

      XCTAssertEqual(alert.messageText, "Failed")
      XCTAssertEqual(alert.informativeText, "The disk is full.")
      XCTAssertEqual(alert.alertStyle, .critical)
      XCTAssertEqual(alert.buttons.count, 1, "An alert without buttons has no OK button")
      XCTAssertEqual(NSAlert(title: "Failed").alertStyle, .warning)
      XCTAssertEqual(NSAlert(title: "Failed").informativeText, "")
    }

    @MainActor
    func testTheClosureConfiguresTheAlertOnce() {
      var configureCount = 0
      let accessoryView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))

      let alert = NSAlert(title: "Name?") { alert in
        configureCount += 1
        alert.accessoryView = accessoryView
        alert.addButton("Save")
        alert.addButton("Cancel", role: .cancel)
      }

      XCTAssertEqual(configureCount, 1)
      XCTAssertIdentical(alert.accessoryView, accessoryView)
      XCTAssertEqual(alert.buttons.map(\.title), ["Save", "Cancel"])
    }

    @MainActor
    func testAButtonRunsItsActionOnceBeforeTheStateIsCleared() throws {
      let host = makeHost()
      @UIBinding var isPresented = true
      var events: [String] = []
      var alert: NSAlert?
      host.window.sheet(isPresented: $isPresented, onDismiss: { events.append("dismissed") }) {
        let newAlert = NSAlert(title: "Delete?") { alert in
          alert.addButton("Delete", role: .destructive) {
            events.append("deleted while \(isPresented ? "presented" : "cleared")")
          }
          alert.addButton("Cancel", role: .cancel) { events.append("cancelled") }
        }
        alert = newAlert
        return newAlert
      }
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")

      try XCTUnwrap(alert?.buttons.first).performClick(nil)

      XCTAssertTrue(waitUntil { events.count == 2 }, "The alert did not end")
      settle()
      XCTAssertEqual(events, ["deleted while presented", "dismissed"])
      XCTAssertFalse(isPresented)
    }

    @MainActor
    func testEscapeCancelsAndReturnDoesNotDelete() {
      let host = makeHost()
      let alert = NSAlert(title: "Delete?") { alert in
        alert.addButton("Delete", role: .destructive)
        alert.addButton("Keep", role: .cancel)
      }
      @UIBinding var isPresented = true
      host.window.sheet(isPresented: $isPresented) { alert }
      XCTAssertTrue(waitUntil { host.window.attachedSheet === alert.window })

      XCTAssertTrue(alert.buttons[0].hasDestructiveAction)
      XCTAssertEqual(alert.buttons[0].keyEquivalent, "", "Return clicks the destructive button")
      XCTAssertEqual(alert.buttons[1].keyEquivalent, "\u{1b}")
    }

    // MARK: - Alert state

    private enum Action { case delete }

    private static let deletion = AlertState<Action> {
      TextState("Delete the item?")
    } actions: {
      ButtonState(role: .destructive, action: .delete) { TextState("Delete") }
      ButtonState(role: .cancel) { TextState("Cancel") }
    } message: {
      TextState("This can't be undone.")
    }

    @MainActor
    func testAlertStateIsShownAndHandsOverTheAction() throws {
      let host = makeHost()
      for (title, expectedAction) in [("Delete", Action.delete), ("Cancel", nil)] {
        @UIBinding var alert: AlertState<Action>?
        var actions: [Action?] = []
        var dismissCount = 0
        let token = host.window.alert($alert, onDismiss: { dismissCount += 1 }) {
          actions.append($0)
        }

        alert = Self.deletion
        XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")
        let sheet = try XCTUnwrap(host.window.attachedSheet)
        XCTAssertTrue(texts(in: sheet).contains("Delete the item?"))
        XCTAssertTrue(texts(in: sheet).contains("This can't be undone."))
        try button(title, in: sheet).performClick(nil)

        XCTAssertTrue(waitUntil { dismissCount == 1 }, "The alert did not end")
        settle()
        XCTAssertEqual(actions, [expectedAction])
        XCTAssertNil(alert)
        XCTAssertEqual(dismissCount, 1)
        token.cancel()
      }
    }

    // NB: The closure after the parentheses is the action of an alert that has one, and what to do on
    //     dismissal of one that has none.
    @MainActor
    func testAnAlertWithoutActionsNeedsNoHandler() throws {
      let host = makeHost()
      @UIBinding var alert: AlertState<Never>? = AlertState { TextState("Saved.") }
      var dismissCount = 0
      host.window.alert($alert) { dismissCount += 1 }
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")

      try XCTUnwrap(buttons(in: XCTUnwrap(host.window.attachedSheet)).first).performClick(nil)

      XCTAssertTrue(waitUntil { dismissCount == 1 && alert == nil }, "The alert did not end")
    }

    // MARK: - Errors

    private struct Failure: LocalizedError, Equatable {
      var text: String
      var errorDescription: String? { text }
    }

    @MainActor
    func testAnErrorIsDescribedAndClearedOnceDismissed() throws {
      let host = makeHost()
      @UIBinding var error: (any Error)?
      var dismissCount = 0
      host.window.alert(error: $error) { dismissCount += 1 }

      error = Failure(text: "The disk is full.")

      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")
      let sheet = try XCTUnwrap(host.window.attachedSheet)
      XCTAssertTrue(texts(in: sheet).contains("The disk is full."), "\(texts(in: sheet))")
      try XCTUnwrap(buttons(in: sheet).first).performClick(nil)
      XCTAssertTrue(waitUntil { dismissCount == 1 && error == nil }, "The error was not cleared")
    }

    @MainActor
    func testAnotherErrorReplacesTheAlertAndTheSameOneDoesNot() throws {
      let host = makeHost()
      @UIBinding var error: Failure?
      var dismissCount = 0
      host.window.alert(error: $error, onDismiss: { dismissCount += 1 })
      error = Failure(text: "First")
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")
      let firstSheet = try XCTUnwrap(host.window.attachedSheet)

      error = Failure(text: "First")
      settle()
      XCTAssertIdentical(host.window.attachedSheet, firstSheet)
      XCTAssertEqual(dismissCount, 0)

      error = Failure(text: "Second")
      XCTAssertTrue(
        waitUntil { host.window.attachedSheet.map { self.texts(in: $0).contains("Second") } == true },
        "The alert still describes the first error"
      )
      XCTAssertEqual(dismissCount, 1)
      XCTAssertEqual(error, Failure(text: "Second"))
    }

    /// An error that is never quite the same when it is looked at again.
    private struct UnstableFailure: LocalizedError, CustomNSError {
      static var errorDomain: String { "Unstable" }
      var errorUserInfo: [String: Any] {
        [NSLocalizedDescriptionKey: "It failed, \(UUID().uuidString)", "Context": NSObject()]
      }
    }

    @MainActor
    func testAnErrorThatIsNeverTheSameStaysDismissed() throws {
      let host = makeHost()
      @UIBinding var error: UnstableFailure?
      var dismissCount = 0
      host.window.alert(error: $error) { dismissCount += 1 }
      error = UnstableFailure()
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")

      try XCTUnwrap(buttons(in: XCTUnwrap(host.window.attachedSheet)).first).performClick(nil)

      XCTAssertTrue(waitUntil { dismissCount > 0 }, "The alert did not end")
      spinRunLoop(for: 0.5)
      XCTAssertNil(error)
      XCTAssertNil(host.window.attachedSheet, "The alert came back")
      XCTAssertEqual(dismissCount, 1)
    }

    // NB: AppKit ends the alert itself then, without a click.
    @MainActor
    func testAnErrorThatIsNeverTheSameIsClearedWhenTheUserQuits() {
      let application = NSApplication.shared
      let recorder = QuitRecorder()
      let previousDelegate = application.delegate
      application.delegate = recorder
      defer { application.delegate = previousDelegate }
      let host = makeHost()
      @UIBinding var error: UnstableFailure? = UnstableFailure()
      var dismissCount = 0
      host.window.alert(error: $error) { dismissCount += 1 }
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")

      application.terminate(nil)

      XCTAssertEqual(recorder.requestCount, 1)
      XCTAssertTrue(waitUntil { dismissCount > 0 }, "The alert did not end")
      spinRunLoop(for: 0.5)
      XCTAssertNil(error)
      XCTAssertNil(host.window.attachedSheet, "The alert came back")
    }

    // NB: An error may well come up while the alert for the one before is still leaving, and the
    //     user may click twice.
    @MainActor
    func testAnErrorSetWhileTheAlertIsLeavingIsShownNext() throws {
      let host = makeHost()
      @UIBinding var error: Failure? = Failure(text: "First")
      host.window.alert(error: $error)
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")
      let firstSheet = try XCTUnwrap(host.window.attachedSheet)

      let button = try XCTUnwrap(buttons(in: firstSheet).first)
      button.performClick(nil)
      error = Failure(text: "Second")
      button.performClick(nil)

      XCTAssertTrue(
        waitUntil { host.window.attachedSheet.map { self.texts(in: $0).contains("Second") } == true },
        "The second error was lost"
      )
    }

    private struct RecoverableFailure: LocalizedError, RecoverableError {
      let recover: @MainActor @Sendable (_ optionIndex: Int) -> Void
      var errorDescription: String? { "It failed." }
      var recoveryOptions: [String] { ["Retry", "Give Up"] }
      func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool {
        MainActor.assumeIsolated { recover(recoveryOptionIndex) }
        return true
      }
    }

    @MainActor
    func testTheChosenRecoveryIsAttemptedAndMayFailAgain() throws {
      let host = makeHost()
      @UIBinding var error: RecoverableFailure?
      var events: [String] = []
      @MainActor func fail() {
        error = RecoverableFailure { optionIndex in
          events.append("option \(optionIndex) while \(error == nil ? "cleared" : "set")")
          // A retry that fails as before.
          if optionIndex == 0 { fail() }
        }
      }
      host.window.alert(error: $error) { events.append("dismissed") }

      fail()
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")
      let firstSheet = try XCTUnwrap(host.window.attachedSheet)
      XCTAssertEqual(buttons(in: firstSheet).map(\.title).sorted(), ["Give Up", "Retry"])
      try button("Retry", in: firstSheet).performClick(nil)
      XCTAssertTrue(
        waitUntil { host.window.attachedSheet.map { $0 !== firstSheet } == true },
        "The alert did not come back"
      )
      try button("Give Up", in: XCTUnwrap(host.window.attachedSheet)).performClick(nil)

      XCTAssertTrue(waitUntil { events.count == 4 }, "\(events)")
      settle()
      XCTAssertEqual(
        events, ["dismissed", "option 0 while cleared", "dismissed", "option 1 while cleared"]
      )
      XCTAssertNil(host.window.attachedSheet)
    }

    @MainActor
    func testClearingAnErrorAttemptsNoRecovery() {
      let host = makeHost()
      @UIBinding var error: RecoverableFailure?
      var options: [Int] = []
      host.window.alert(error: $error)
      error = RecoverableFailure { options.append($0) }
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The alert never appeared")

      error = nil

      XCTAssertTrue(waitUntil { host.window.attachedSheet == nil })
      settle()
      XCTAssertEqual(options, [])
    }

    // MARK: - Quitting

    private final class QuitRecorder: NSObject, NSApplicationDelegate {
      var requestCount = 0
      func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requestCount += 1
        return .terminateCancel
      }
    }

    @MainActor
    func testQuittingEndsAnAlertThatTheLibraryMade() {
      let application = NSApplication.shared
      let recorder = QuitRecorder()
      let previousDelegate = application.delegate
      application.delegate = recorder
      defer { application.delegate = previousDelegate }

      let alerts: [(String, () -> NSAlert)] = [
        ("title", { NSAlert(title: "Delete?") }),
        ("state", { NSAlert(state: Self.deletion) { _ in } }),
      ]
      for (name, makeAlert) in alerts {
        let host = makeHost()
        @UIBinding var isPresented = true
        host.window.sheet(isPresented: $isPresented) { makeAlert() }
        XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "\(name) never appeared")
        recorder.requestCount = 0

        application.terminate(nil)

        XCTAssertEqual(recorder.requestCount, 1, "The app was not asked past the alert (\(name))")
        XCTAssertTrue(
          waitUntil { host.window.attachedSheet == nil && !isPresented },
          "The alert is still up (\(name))"
        )
      }

      let host = makeHost()
      @UIBinding var error: Failure? = Failure(text: "Failed")
      host.window.alert(error: $error)
      XCTAssertTrue(waitUntil { host.window.attachedSheet != nil }, "The error never appeared")
      recorder.requestCount = 0
      application.terminate(nil)
      XCTAssertEqual(recorder.requestCount, 1, "The app was not asked past the error")
      XCTAssertTrue(waitUntil { error == nil }, "The error is still set")
    }

    @MainActor
    func testAnAlertOfTheAppsOwnKeepsItsSettingAboutQuitting() {
      let alert = NSAlert()
      // NB: AppKit turns the setting off by itself for an alert that has nothing but an OK button.
      alert.addButton(withTitle: "Delete")
      let host = makeHost()
      @UIBinding var isPresented = true
      host.window.sheet(isPresented: $isPresented) { alert }
      XCTAssertTrue(waitUntil { host.window.attachedSheet === alert.window })
      XCTAssertTrue(alert.window.preventsApplicationTerminationWhenModal)
    }

    // MARK: - View controllers

    private final class LoadingViewController: NSViewController {
      let whenLoaded: (LoadingViewController) -> Void
      init(whenLoaded: @escaping (LoadingViewController) -> Void) {
        self.whenLoaded = whenLoaded
        super.init(nibName: nil, bundle: nil)
      }
      required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
      override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200)) }
      override func viewDidLoad() {
        super.viewDidLoad()
        whenLoaded(self)
      }
    }

    @MainActor
    func testAViewControllerWaitsForItsViewToBeOnScreen() throws {
      @UIBinding var alert: AlertState<Action>? = Self.deletion
      @UIBinding var error: Failure?
      var actions: [Action?] = []
      let viewController = LoadingViewController { viewController in
        viewController.alert($alert) { actions.append($0) }
        viewController.alert(error: $error)
      }
      let window = NSWindow(contentViewController: viewController)
      window.isReleasedWhenClosed = false
      defer { window.close() }
      settle()
      XCTAssertNil(window.attachedSheet)

      window.orderFront(nil)

      XCTAssertTrue(waitUntil { window.attachedSheet != nil }, "The alert never appeared")
      try button("Delete", in: XCTUnwrap(window.attachedSheet)).performClick(nil)
      XCTAssertTrue(waitUntil { alert == nil && window.attachedSheet == nil })
      XCTAssertEqual(actions, [.delete])

      error = Failure(text: "It could not be deleted.")
      XCTAssertTrue(waitUntil { window.attachedSheet != nil }, "The error never appeared")
      XCTAssertTrue(try texts(in: XCTUnwrap(window.attachedSheet)).contains("It could not be deleted."))
      error = nil
      XCTAssertTrue(waitUntil { window.attachedSheet == nil })
    }

    @MainActor
    func testAViewControllerAttachesWindowsAndPanels() {
      let host = makeHost()
      let sheetWindow = makeWindow()
      let savePanel = NSSavePanel()
      @UIBinding var isWindowPresented = false
      @UIBinding var isPanelPresented = false
      host.viewController.sheet(isPresented: $isWindowPresented) { sheetWindow }
      host.viewController.sheet(isPresented: $isPanelPresented) { savePanel }

      isWindowPresented = true
      XCTAssertTrue(waitUntil { host.window.attachedSheet === sheetWindow })
      isWindowPresented = false
      XCTAssertTrue(waitUntil { host.window.attachedSheet == nil })

      isPanelPresented = true
      XCTAssertTrue(waitUntil { host.window.attachedSheet === savePanel })
      savePanel.cancel(nil)
      XCTAssertTrue(waitUntil { host.window.attachedSheet == nil && !isPanelPresented })
    }

    @MainActor
    func testTheSheetOfAViewControllerEndsWithIt() {
      let window = makeWindow()
      window.orderFront(nil)
      let sheetWindow = makeWindow()
      @UIBinding var isPresented = true
      weak var weakViewController: NSViewController?
      autoreleasepool {
        let viewController = makeViewController()
        weakViewController = viewController
        window.contentViewController = viewController
        viewController.sheet(isPresented: $isPresented) { sheetWindow }
        XCTAssertTrue(waitUntil { window.attachedSheet === sheetWindow }, "The sheet never appeared")
        window.contentViewController = nil
      }

      XCTAssertTrue(waitUntil { weakViewController == nil }, "The view controller is kept")
      XCTAssertTrue(waitUntil { window.attachedSheet == nil }, "The sheet outlived its presenter")
    }

    // NB: A sheet that waits behind another one has no parent yet, so ending it takes knowing the
    //     window it was begun on.
    @MainActor
    func testClearingTheStateEndsASheetThatWaitsBehindAnother() {
      let host = makeHost()
      let first = makeWindow()
      let second = makeWindow()
      @UIBinding var isFirstPresented = true
      @UIBinding var isSecondPresented = false
      host.viewController.sheet(isPresented: $isFirstPresented) { first }
      host.viewController.sheet(isPresented: $isSecondPresented) { second }
      XCTAssertTrue(waitUntil { host.window.attachedSheet === first })
      isSecondPresented = true
      settle()

      isSecondPresented = false
      settle()
      isFirstPresented = false

      XCTAssertTrue(waitUntil { host.window.attachedSheet == nil })
      settle()
      XCTAssertNil(host.window.attachedSheet, "The second sheet came up after its state was cleared")
    }

    // MARK: - Reading a sheet

    @MainActor
    private func texts(in window: NSWindow) -> [String] {
      descendants(of: window.contentView).compactMap { ($0 as? NSTextField)?.stringValue }
    }

    @MainActor
    private func buttons(in window: NSWindow) -> [NSButton] {
      descendants(of: window.contentView).compactMap { $0 as? NSButton }
        .filter { !$0.isHiddenOrHasHiddenAncestor && !$0.title.isEmpty }
    }

    @MainActor
    private func button(_ title: String, in window: NSWindow) throws -> NSButton {
      try XCTUnwrap(buttons(in: window).first { $0.title == title }, "No button titled \(title)")
    }

    @MainActor
    private func descendants(of view: NSView?) -> [NSView] {
      guard let view else { return [] }
      return [view] + view.subviews.flatMap { descendants(of: $0) }
    }
  }
#endif
