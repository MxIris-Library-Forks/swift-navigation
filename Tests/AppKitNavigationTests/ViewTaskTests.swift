#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  #if compiler(<6.4)
    // NB: Swift 6.2 treats the model's 'Observable' conformance as public, and a public
    //     conformance needs a public import.
    public import Observation
  #endif
  import XCTest

  /// `task` runs an action while a view is on screen, in the sense of `viewDidAppear` and
  /// `viewDidDisappear`.
  final class ViewTaskTests: XCTestCase {
    override func setUp() {
      super.setUp()
      MainActor.assumeIsolated {
        _ = NSApplication.shared
      }
    }

    // MARK: - On and off screen

    @MainActor
    func testTheActionStartsOnceTheViewIsOnScreenAndIsCancelledOnceItIsNot() {
      let window = makeWindow()
      let log = TaskLog()
      window.contentView?.task { await log.run() }
      settle()
      XCTAssertEqual(log.startCount, 0, "The action started before the view was on screen")

      window.orderFront(nil)
      XCTAssertTrue(waitUntil { log.startCount == 1 }, "The action never started")
      settle()
      XCTAssertEqual(log.cancelCount, 0)

      window.orderOut(nil)
      XCTAssertTrue(waitUntil { log.cancelCount == 1 }, "The action was not cancelled")

      window.orderFront(nil)
      XCTAssertTrue(waitUntil { log.startCount == 2 }, "The action did not start again")
      window.close()
      XCTAssertTrue(waitUntil { log.cancelCount == 2 }, "Closing the window did not cancel it")
    }

    @MainActor
    func testTheActionStartsRightAwayForAViewThatIsOnScreen() {
      let host = makeHost()
      let log = TaskLog()

      host.view.task { await log.run() }

      XCTAssertTrue(waitUntil(timeout: 1) { log.startCount == 1 })
    }

    @MainActor
    func testHidingTheViewOrOneItIsInCancelsTheAction() {
      let host = makeHost()
      let container = NSView(frame: host.view.bounds)
      let view = NSView(frame: container.bounds)
      container.addSubview(view)
      host.view.addSubview(container)
      let log = TaskLog()
      view.task { await log.run() }
      XCTAssertTrue(waitUntil { log.startCount == 1 })

      view.isHidden = true
      XCTAssertTrue(waitUntil { log.cancelCount == 1 }, "Hiding the view did not cancel the action")
      view.isHidden = false
      XCTAssertTrue(waitUntil { log.startCount == 2 })

      container.isHidden = true
      XCTAssertTrue(waitUntil { log.cancelCount == 2 }, "Hiding its superview did not cancel it")
      container.isHidden = false
      XCTAssertTrue(waitUntil { log.startCount == 3 })

      view.removeFromSuperview()
      XCTAssertTrue(waitUntil { log.cancelCount == 3 }, "Removing the view did not cancel it")
    }

    @MainActor
    func testAViewThatMovesWithinOneTurnKeepsItsAction() {
      let host = makeHost()
      let first = NSView(frame: host.view.bounds)
      let second = NSView(frame: host.view.bounds)
      host.view.subviews = [first, second]
      let view = NSView(frame: first.bounds)
      first.addSubview(view)
      let log = TaskLog()
      view.task { await log.run() }
      XCTAssertTrue(waitUntil { log.startCount == 1 })

      view.removeFromSuperview()
      second.addSubview(view)
      settle()

      XCTAssertEqual(log.startCount, 1)
      XCTAssertEqual(log.cancelCount, 0)
    }

    // NB: What 'task' goes by has to be what AppKit goes by.
    @MainActor
    func testTheActionFollowsWhatTheViewControllerIsTold() {
      let viewController = AppearanceRecorder()
      let window = NSWindow(contentViewController: viewController)
      window.isReleasedWhenClosed = false
      window.styleMask.insert(.miniaturizable)
      defer { window.close() }
      let log = TaskLog()
      viewController.task { await log.run() }
      let steps: [(String, @MainActor () -> Void)] = [
        ("shown", { window.orderFront(nil) }),
        ("ordered out", { window.orderOut(nil) }),
        ("shown again", { window.orderFront(nil) }),
        ("hidden", { viewController.view.isHidden = true }),
        ("not hidden", { viewController.view.isHidden = false }),
        ("minimized", { window.miniaturize(nil) }),
        ("not minimized", { window.deminiaturize(nil) }),
      ]
      for (name, step) in steps {
        step()
        XCTAssertTrue(
          waitUntil {
            log.startCount == viewController.appearCount
              && log.cancelCount == viewController.disappearCount
              && log.startCount + log.cancelCount > 0
          },
          """
          \(name): appeared \(viewController.appearCount), started \(log.startCount), disappeared \
          \(viewController.disappearCount), cancelled \(log.cancelCount)
          """
        )
        settle()
      }
      XCTAssertEqual(viewController.appearCount, 4)
    }

    @MainActor
    func testATaskDoesNotLoadTheView() {
      let viewController = AppearanceRecorder()
      let token = viewController.task {}
      settle()
      XCTAssertFalse(viewController.isViewLoaded)
      token.cancel()
    }

    // MARK: - Identifiers

    @MainActor
    func testAnotherIdentifierStartsTheActionAgain() {
      let host = makeHost()
      let model = Model()
      let log = TaskLog()
      host.viewController.task(id: { model.query.lowercased() }) { await log.run(model.query) }
      XCTAssertTrue(waitUntil { log.starts == [""] })

      model.query = "a"
      XCTAssertTrue(waitUntil { log.starts == ["", "a"] && log.cancelCount == 1 }, "\(log.starts)")

      // Another state, the same identifier.
      model.query = "A"
      settle()
      XCTAssertEqual(log.starts, ["", "a"])
      XCTAssertEqual(log.cancelCount, 1)
    }

    @MainActor
    func testAnIdentifierThatChangesOffScreenIsUsedOnceBack() {
      let host = makeHost()
      let model = Model()
      let log = TaskLog()
      host.view.task(id: { model.query }) { await log.run(model.query) }
      XCTAssertTrue(waitUntil { log.starts == [""] })
      host.window.orderOut(nil)
      XCTAssertTrue(waitUntil { log.cancelCount == 1 })

      model.query = "b"
      settle()
      XCTAssertEqual(log.starts, [""], "The action started while the view was off screen")

      host.window.orderFront(nil)
      XCTAssertTrue(waitUntil { log.starts == ["", "b"] }, "\(log.starts)")
    }

    // NB: The change arrives before anything has looked at whether the view is still on screen.
    @MainActor
    func testAnIdentifierThatChangesAsTheViewLeavesStartsNothing() {
      let host = makeHost()
      let model = Model()
      let log = TaskLog()
      host.view.task(id: { model.query }) { await log.run(model.query) }
      XCTAssertTrue(waitUntil { log.starts == [""] })

      host.window.orderOut(nil)
      model.query = "b"
      settle()
      XCTAssertEqual(log.starts, [""], "The action started while the view was off screen")
      XCTAssertEqual(log.cancelCount, 1)

      host.window.orderFront(nil)
      XCTAssertTrue(waitUntil { log.starts == ["", "b"] }, "\(log.starts)")
    }

    @MainActor
    func testWhatTheActionReadsIsNotFollowed() {
      let host = makeHost()
      let model = Model()
      let log = TaskLog()
      host.view.task(id: { 0 }) { await log.run(model.query) }
      XCTAssertTrue(waitUntil { log.startCount == 1 })

      model.query = "read by the action"
      settle()

      XCTAssertEqual(log.startCount, 1)
    }

    // MARK: - Lifetime

    @MainActor
    func testCancellingTheTokenCancelsTheActionForGood() {
      let host = makeHost()
      let model = Model()
      let log = TaskLog()
      let token = host.view.task(id: { model.query }) { await log.run() }
      XCTAssertTrue(waitUntil { log.startCount == 1 })

      token.cancel()
      XCTAssertTrue(waitUntil { log.cancelCount == 1 })
      model.query = "c"
      host.window.orderOut(nil)
      settle()
      host.window.orderFront(nil)
      settle()

      XCTAssertEqual(log.startCount, 1)
    }

    // NB: The action resumes after its host has been let go of everywhere else, and reads it.
    @MainActor
    func testTheViewControllerIsKeptWhileTheActionRunsAndNoLonger() {
      let window = makeWindow()
      window.orderFront(nil)
      weak var weakViewController: TitledViewController?
      var titles: [String] = []
      autoreleasepool {
        let viewController = TitledViewController()
        weakViewController = viewController
        window.contentViewController = viewController
        viewController.task { [unowned viewController] in
          try? await Task.sleep(for: .seconds(60))
          await Task.yield()
          titles.append(viewController.name)
        }
      }
      settle()
      XCTAssertNotNil(weakViewController)

      autoreleasepool { window.contentViewController = nil }

      XCTAssertTrue(waitUntil { weakViewController == nil }, "The view controller is never freed")
      XCTAssertEqual(titles, ["Titled"])
    }

    @MainActor
    func testATaskThatNeverRanDoesNotKeepItsView() {
      weak var weakView: NSView?
      autoreleasepool {
        let view = NSView()
        weakView = view
        view.task { [unowned view] in view.needsDisplay = true }
      }
      XCTAssertNil(weakView)
    }
  }

  /// Counts how often an action started, and how often it was cancelled.
  @MainActor
  private final class TaskLog {
    private(set) var starts: [String] = []
    private(set) var cancelCount = 0
    var startCount: Int { starts.count }

    func run(_ name: String = "") async {
      starts.append(name)
      try? await Task.sleep(for: .seconds(60))
      if Task.isCancelled { cancelCount += 1 }
    }
  }

  private final class AppearanceRecorder: NSViewController {
    private(set) var appearCount = 0
    private(set) var disappearCount = 0

    override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100)) }

    override func viewDidAppear() {
      super.viewDidAppear()
      appearCount += 1
    }

    override func viewDidDisappear() {
      super.viewDidDisappear()
      disappearCount += 1
    }
  }

  private final class TitledViewController: NSViewController {
    let name = "Titled"
    override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100)) }
  }

  @MainActor
  @Observable
  private final class Model {
    var query = ""
  }
#endif
