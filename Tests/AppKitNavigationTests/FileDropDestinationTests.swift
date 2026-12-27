#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  @testable import AppKitNavigation
  import XCTest

  /// Files dropped on a view or a window with a `fileDropDestination`.
  ///
  /// The drags here are made up: the view that takes files is told about them as AppKit would.
  final class FileDropDestinationTests: XCTestCase {
    override func setUp() {
      super.setUp()
      MainActor.assumeIsolated {
        _ = NSApplication.shared
      }
    }

    // MARK: - Taking files

    @MainActor
    func testTheActionGetsTheFilesThatAreIncluded() throws {
      let view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
      var dropped: [[String]] = []
      view.fileDropDestination(where: { $0.pathExtension == "txt" }) {
        dropped.append($0.map(\.lastPathComponent))
      }
      let drag = Drag(["a.txt", "b.png", "c.txt"])

      let dropView = try dropView(in: view)
      XCTAssertEqual(dropView.draggingEntered(drag), .copy)
      XCTAssertEqual(drag.numberOfValidItemsForDrop, 2)
      XCTAssertEqual(dropView.draggingUpdated(drag), .copy)
      XCTAssertTrue(dropView.performDragOperation(drag))
      XCTAssertEqual(dropped, [], "The action ran before the drag was over")
      dropView.concludeDragOperation(drag)
      dropView.draggingEnded(drag)

      XCTAssertEqual(dropped, [["a.txt", "c.txt"]])
    }

    @MainActor
    func testFilesThatAreNotIncludedAreNotTaken() throws {
      let view = NSView()
      var isTargetedChanges: [Bool] = []
      view.fileDropDestination(where: { $0.pathExtension == "txt" }) { _ in
        XCTFail("The action ran")
      } isTargeted: {
        isTargetedChanges.append($0)
      }

      let dropView = try dropView(in: view)
      for drag in [Drag(["b.png"]), Drag([])] {
        XCTAssertEqual(dropView.draggingEntered(drag), [])
        XCTAssertEqual(dropView.draggingUpdated(drag), [])
        dropView.draggingExited(drag)
      }

      XCTAssertEqual(isTargetedChanges, [])
    }

    @MainActor
    func testTheHighlightFollowsTheDrag() throws {
      let view = NSView()
      var isTargetedChanges: [Bool] = []
      view.fileDropDestination { _ in } isTargeted: { isTargetedChanges.append($0) }
      let dropView = try dropView(in: view)

      // Leaves again.
      _ = dropView.draggingEntered(Drag(["a.txt"]))
      _ = dropView.draggingUpdated(Drag(["a.txt"]))
      XCTAssertEqual(isTargetedChanges, [true])
      dropView.draggingExited(nil)
      dropView.draggingEnded(Drag(["a.txt"]))
      XCTAssertEqual(isTargetedChanges, [true, false])

      // Is dropped.
      _ = dropView.draggingEntered(Drag(["a.txt"]))
      XCTAssertTrue(dropView.performDragOperation(Drag(["a.txt"])))
      dropView.concludeDragOperation(nil)
      dropView.draggingEnded(Drag(["a.txt"]))
      XCTAssertEqual(isTargetedChanges, [true, false, true, false])

      // Is cancelled over the view.
      _ = dropView.draggingEntered(Drag(["a.txt"]))
      dropView.draggingEnded(Drag(["a.txt"]))
      XCTAssertEqual(isTargetedChanges, [true, false, true, false, true, false])
    }

    @MainActor
    func testFilesThatAreNoLongerIncludedWhenDroppedAreRefused() throws {
      let view = NSView()
      var isOpen = true
      view.fileDropDestination(where: { _ in isOpen }) { _ in XCTFail("The action ran") }
      let dropView = try dropView(in: view)
      XCTAssertEqual(dropView.draggingEntered(Drag(["a.txt"])), .copy)

      isOpen = false

      XCTAssertFalse(dropView.performDragOperation(Drag(["a.txt"])))
    }

    @MainActor
    func testFilesAreNeverMoved() throws {
      let view = NSView()
      view.fileDropDestination { _ in }
      let dropView = try dropView(in: view)

      XCTAssertEqual(dropView.draggingEntered(Drag(["a.txt"], mask: [.move, .generic])), .generic)
      XCTAssertEqual(dropView.draggingUpdated(Drag(["a.txt"], mask: .link)), .link)
      dropView.draggingExited(nil)
      XCTAssertEqual(dropView.draggingEntered(Drag(["a.txt"], mask: .move)), [])
    }

    @MainActor
    func testNothingIsTakenBehindASheet() throws {
      let host = makeHost()
      host.window.fileDropDestination { _ in XCTFail("The action ran") }
      let dropView = try dropView(in: XCTUnwrap(host.window.contentView?.superview))
      XCTAssertEqual(dropView.draggingEntered(Drag(["a.txt"])), .copy)

      let sheet = makeWindow()
      host.window.beginSheet(sheet) { _ in }
      XCTAssertTrue(waitUntil { host.window.attachedSheet === sheet })

      XCTAssertFalse(dropView.performDragOperation(Drag(["a.txt"])))
      XCTAssertEqual(dropView.draggingEntered(Drag(["a.txt"])), [])
      host.window.endSheet(sheet)
    }

    // NB: Which keys the user holds decides what the source allows, and may change on the way.
    @MainActor
    func testTheHighlightFollowsWhatTheSourceAllows() throws {
      let view = NSView()
      var isTargetedChanges: [Bool] = []
      view.fileDropDestination { _ in } isTargeted: { isTargetedChanges.append($0) }
      let dropView = try dropView(in: view)

      XCTAssertEqual(dropView.draggingEntered(Drag(["a.txt"], mask: .move)), [])
      XCTAssertEqual(isTargetedChanges, [])
      XCTAssertEqual(dropView.draggingUpdated(Drag(["a.txt"], mask: .copy)), .copy)
      XCTAssertEqual(isTargetedChanges, [true])
      XCTAssertEqual(dropView.draggingUpdated(Drag(["a.txt"], mask: .move)), [])
      XCTAssertEqual(isTargetedChanges, [true, false])
      dropView.draggingExited(nil)
      XCTAssertEqual(isTargetedChanges, [true, false])
    }

    // MARK: - Where it is

    // NB: AppKit's own search for the view to give a drag to, which nothing public runs.
    @MainActor
    func testAViewThatTakesFilesItselfComesFirst() throws {
      let window = makeWindow()
      window.fileDropDestination { _ in }
      window.contentViewController = makeViewController(width: 240, height: 160)
      window.orderFront(nil)
      let content = try XCTUnwrap(window.contentView)
      let frameView = try XCTUnwrap(content.superview)
      let own = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
      own.registerForDraggedTypes([.fileURL])
      content.addSubview(own)
      let button = NSButton(title: "Button", target: nil, action: nil)
      button.frame = NSRect(x: 120, y: 20, width: 80, height: 30)
      content.addSubview(button)
      let selector = NSSelectorFromString("_hitTest:dragTypes:")
      try XCTSkipUnless(frameView.responds(to: selector))
      typealias Search = @convention(c) (
        NSView, Selector, UnsafeMutablePointer<NSPoint>, NSSet
      ) -> Unmanaged<NSView>?
      let search = unsafeBitCast(frameView.method(for: selector), to: Search.self)
      func destination(at point: NSPoint) -> NSView? {
        var point = point
        let types = NSSet(object: NSPasteboard.PasteboardType.fileURL.rawValue)
        return search(frameView, selector, &point, types)?.takeUnretainedValue()
      }

      XCTAssertIdentical(destination(at: NSPoint(x: 50, y: 50)), own)
      XCTAssertIdentical(destination(at: NSPoint(x: 150, y: 35)), try dropView(in: frameView))
      XCTAssertIdentical(destination(at: NSPoint(x: 200, y: 140)), try dropView(in: frameView))
    }

    @MainActor
    func testTheDestinationIsBehindEverythingAndTakesNoClicks() throws {
      let view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
      let button = NSButton(title: "Button", target: nil, action: nil)
      button.frame = NSRect(x: 10, y: 10, width: 80, height: 30)
      view.addSubview(button)
      view.fileDropDestination { _ in }

      XCTAssertIdentical(view.subviews.first, try dropView(in: view))
      XCTAssertIdentical(view.hitTest(NSPoint(x: 150, y: 50)), view)
      XCTAssertIdentical(view.hitTest(NSPoint(x: 20, y: 20)), button)

      view.setFrameSize(NSSize(width: 300, height: 200))
      XCTAssertEqual(try dropView(in: view).frame, view.bounds)
    }

    @MainActor
    func testTheDestinationOfAWindowOutlivesItsContent() throws {
      let window = makeWindow()
      var dropCount = 0
      window.fileDropDestination { _ in dropCount += 1 }
      let frameView = try XCTUnwrap(window.contentView?.superview)

      window.contentViewController = makeViewController(width: 300, height: 200)

      XCTAssertIdentical(window.contentView?.superview, frameView)
      let dropView = try dropView(in: frameView)
      XCTAssertEqual(dropView.frame, frameView.bounds)
      XCTAssertEqual(dropView.draggingEntered(Drag(["a.txt"])), .copy)
      XCTAssertTrue(dropView.performDragOperation(Drag(["a.txt"])))
      dropView.concludeDragOperation(nil)
      XCTAssertEqual(dropCount, 1)
    }

    @MainActor
    func testASplitViewKeepsItsPanes() {
      let splitView = NSSplitView()
      splitView.addArrangedSubview(NSView())
      splitView.addArrangedSubview(NSView())

      XCTExpectFailure("A split view that would make a pane of the destination is refused") {
        _ = splitView.fileDropDestination { _ in }
      }

      XCTAssertEqual(splitView.arrangedSubviews.count, 2)

      splitView.arrangesAllSubviews = false
      splitView.fileDropDestination { _ in }
      XCTAssertEqual(splitView.arrangedSubviews.count, 2)
      XCTAssertNoThrow(try dropView(in: splitView))
    }

    // MARK: - Lifetime

    @MainActor
    func testAnotherDestinationReplacesTheOneBefore() throws {
      let window = makeWindow()
      let view = try XCTUnwrap(window.contentView)
      let token = view.fileDropDestination { _ in }
      let first = try dropView(in: view)

      view.fileDropDestination { _ in }
      XCTAssertNil(first.superview)
      let second = try dropView(in: view)
      token.cancel()
      XCTAssertIdentical(second.superview, view, "The token of the first removed the second")

      view.removeFileDropDestination()
      XCTAssertNil(second.superview)
      XCTAssertTrue(view.subviews.isEmpty)
    }

    @MainActor
    func testCancellingTheTokenRemovesTheDestination() {
      let view = NSView()
      let token = view.fileDropDestination { _ in }
      XCTAssertEqual(view.subviews.count, 1)
      token.cancel()
      XCTAssertTrue(view.subviews.isEmpty)
    }

    // NB: Removing the view under a drag is what tells the app that the drag has left, while the
    //     token is being cancelled.
    @MainActor
    func testTheDestinationMayBeRemovedByItsOwnHighlight() throws {
      let window = makeWindow()
      let view = try XCTUnwrap(window.contentView)
      var isTargetedChanges: [Bool] = []
      view.fileDropDestination { _ in } isTargeted: { [unowned view] isTargeted in
        isTargetedChanges.append(isTargeted)
        view.removeFileDropDestination()
      }

      _ = try dropView(in: view).draggingEntered(Drag(["a.txt"]))

      XCTAssertEqual(isTargetedChanges, [true, false])
      XCTAssertTrue(view.subviews.isEmpty)
    }

    // NB: The closure captures its owner weakly here. One that captures it 'unowned', as closures
    //     that a view keeps are meant to, would crash.
    @MainActor
    func testTheHighlightIsNotToldOnceItsOwnerIsGone() throws {
      for takesTheWholeWindow in [true, false] {
        var callsWithoutOwner = 0
        weak var weakOwner: NSWindowController?
        try autoreleasepool {
          let window = NSWindow(contentViewController: makeViewController())
          window.isReleasedWhenClosed = false
          let owner = NSWindowController(window: window)
          weakOwner = owner
          let isTargeted: (Bool) -> Void = { [weak owner] _ in
            if owner == nil { callsWithoutOwner += 1 }
          }
          let content = try XCTUnwrap(window.contentView)
          let container: NSView
          if takesTheWholeWindow {
            window.fileDropDestination(action: { _ in }, isTargeted: isTargeted)
            container = try XCTUnwrap(content.superview)
          } else {
            content.fileDropDestination(action: { _ in }, isTargeted: isTargeted)
            container = content
          }
          _ = try dropView(in: container).draggingEntered(Drag(["a.txt"]))
        }
        XCTAssertNil(weakOwner, "The window controller is kept")
        settle()
        XCTAssertEqual(callsWithoutOwner, 0, "whole window: \(takesTheWholeWindow)")
      }
    }

    @MainActor
    func testTheDestinationDoesNotKeepItsView() {
      weak var weakView: NSView?
      autoreleasepool {
        let view = NSView()
        weakView = view
        view.fileDropDestination { [unowned view] _ in view.needsDisplay = true }
      }
      XCTAssertNil(weakView)
    }

    // MARK: - Support

    @MainActor
    private func dropView(in view: NSView) throws -> FileDropView {
      try XCTUnwrap(view.subviews.lazy.compactMap { $0 as? FileDropView }.first)
    }
  }

  /// A drag of files, as a destination sees it.
  private final class Drag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingSourceOperationMask: NSDragOperation
    var numberOfValidItemsForDrop = 1
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false

    @MainActor
    init(_ fileNames: [String], mask: NSDragOperation = [.copy, .generic, .link, .move]) {
      draggingSourceOperationMask = mask
      super.init()
      draggingPasteboard.writeObjects(
        fileNames.map { NSURL(fileURLWithPath: "/tmp").appendingPathComponent($0)! as NSURL }
      )
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
      options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?,
      classes classArray: [AnyClass],
      searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
      using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
  }
#endif
