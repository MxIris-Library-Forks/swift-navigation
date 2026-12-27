#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import XCTest

  /// A scroll view stays at the end of what it shows for as long as its binding says so, and tells
  /// the binding when somebody scrolls away from the end or back to it.
  final class FollowsEndTests: XCTestCase {
    // MARK: - Staying at the end

    @MainActor
    func testATableStaysAtItsEnd() {
      for automaticRowHeights in [false, true] {
        let log = Log(lineCount: 100)
        let shown = makeTable(log, automaticRowHeights: automaticRowHeights)
        shown.scrollView.bind(followsEnd: log.followsEndBinding)
        checkThatTheEndIsFollowed(shown, log, "automatic row heights: \(automaticRowHeights)")
      }
    }

    @MainActor
    func testAnAnimatedTableStaysAtItsEnd() {
      let log = Log(lineCount: 100)
      let shown = makeTable(log, automaticRowHeights: true, animatingDifferences: true)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      for lineCount in [101, 160] {
        log.lineCount = lineCount
        XCTAssert(waitUntil { shown.rowCount == lineCount && shown.gap == 0 }, "\(lineCount): \(shown.gap)")
        spinRunLoop(for: 0.4)
        XCTAssertEqual(shown.gap, 0, "\(lineCount)")
        XCTAssert(log.followsEnd)
      }
    }

    @MainActor
    func testATextStaysAtItsEnd() {
      for usesTextKit1 in [false, true] {
        let log = Log(lineCount: 100)
        let shown = makeText(log, usesTextKit1: usesTextKit1)
        shown.scrollView.bind(followsEnd: log.followsEndBinding)
        checkThatTheEndIsFollowed(shown, log, "TextKit 1: \(usesTextKit1)")
        XCTAssertEqual((shown.scrollView.documentView as? NSTextView)?.textLayoutManager == nil, usesTextKit1)
      }
    }

    @MainActor
    private func checkThatTheEndIsFollowed(_ shown: ShownLog, _ log: Log, _ message: String) {
      settle()
      XCTAssertEqual(shown.gap, 0, "at first, \(message)")
      for lineCount in [101, 1500, 1400] {
        log.lineCount = lineCount
        settle()
        settle()
        XCTAssertEqual(shown.gap, 0, "\(lineCount) lines, \(message)")
      }
      for size in [NSSize(width: 400, height: 150), NSSize(width: 250, height: 150), NSSize(width: 400, height: 300)] {
        shown.window.setContentSize(size)
        settle()
        settle()
        XCTAssertEqual(shown.gap, 0, "\(size), \(message)")
      }
      XCTAssert(log.followsEnd, message)
      XCTAssertEqual(log.writes, [], message)
    }

    @MainActor
    func testTheEndIsNotCoveredByInsets() {
      let log = Log(lineCount: 100)
      let shown = makeTable(log)
      shown.scrollView.automaticallyAdjustsContentInsets = false
      shown.scrollView.contentInsets = NSEdgeInsets(top: 20, left: 0, bottom: 30, right: 0)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      log.lineCount += 1
      settle()
      XCTAssertEqual(shown.gap, 0)
      let documentHeight = shown.scrollView.documentView?.frame.height
      XCTAssertEqual(shown.scrollView.contentView.bounds.maxY, (documentHeight ?? 0) + 30)
      XCTAssertEqual(log.writes, [])
    }

    @MainActor
    func testInsetsThatChangeLater() {
      let log = Log(lineCount: 100)
      let shown = makeTable(log)
      shown.scrollView.automaticallyAdjustsContentInsets = false
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      shown.scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 30, right: 0)
      settle()
      XCTAssertEqual(shown.gap, 0)
      shown.scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
      settle()
      XCTAssertEqual(shown.gap, 0)
      XCTAssertEqual(log.writes, [])
    }

    @MainActor
    func testAShortDocumentIsAlwaysAtItsEnd() {
      let log = Log(lineCount: 2)
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      log.lineCount = 3
      settle()
      shown.window.setContentSize(NSSize(width: 300, height: 200))
      settle()
      XCTAssert(log.followsEnd)
      XCTAssertEqual(shown.offset, 0)

      log.lineCount = 200
      settle()
      XCTAssertEqual(shown.gap, 0)
    }

    /// A trackpad can pull at a document that is all in view, and it bounces back.
    @MainActor
    func testPullingAtAShortDocument() {
      for followsEnd in [true, false] {
        let log = Log(lineCount: 2)
        log.followsEnd = followsEnd
        let shown = makeTable(log)
        shown.scrollView.bind(followsEnd: log.followsEndBinding)
        settle()
        log.writes = []

        for offset in [-10, -20, -5, 0, 10, 0] {
          shown.scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
          NotificationCenter.default.post(
            name: NSScrollView.didLiveScrollNotification, object: shown.scrollView
          )
          settle()
        }
        XCTAssertEqual(log.writes, [])
      }
    }

    /// The end of a view that is not flipped is at its bottom, where its coordinates start.
    @MainActor
    func testTheEndOfAViewThatIsNotFlipped() {
      let log = Log(lineCount: 0)
      let window = makeWindow(width: 200, height: 100)
      let scrollView = NSScrollView()
      let documentView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 1000))
      scrollView.documentView = documentView
      window.contentView = scrollView
      window.orderFront(nil)
      scrollView.contentView.scroll(to: NSPoint(x: 0, y: 500))
      scrollView.bind(followsEnd: log.followsEndBinding)
      XCTAssertEqual(scrollView.contentView.bounds.minY, 0)

      settle()
      scrollView.contentView.scroll(to: NSPoint(x: 0, y: 200))
      settle()
      XCTAssertEqual(log.writes, [false])
      scrollView.contentView.scroll(to: .zero)
      settle()
      XCTAssertEqual(log.writes, [false, true])
    }

    // MARK: - Scrolling away and back

    @MainActor
    func testScrollingAwayAndBack() {
      for shownKind in [ShownKind.table, .text] {
        let log = Log(lineCount: 200)
        let shown = make(shownKind, log)
        shown.scrollView.bind(followsEnd: log.followsEndBinding)
        settle()

        shown.scroll(by: -100)
        settle()
        XCTAssertEqual(log.writes, [false], "\(shownKind)")
        let offset = shown.offset

        log.lineCount += 50
        settle()
        shown.window.setContentSize(NSSize(width: 400, height: 200))
        settle()
        XCTAssertEqual(shown.offset, offset, "\(shownKind)")
        XCTAssertEqual(log.writes, [false], "\(shownKind)")

        shown.scroll(by: 100_000)
        settle()
        XCTAssertEqual(log.writes, [false, true], "\(shownKind)")
        log.lineCount += 50
        settle()
        XCTAssertEqual(shown.gap, 0, "\(shownKind)")
      }
    }

    @MainActor
    func testScrollingToARowCountsAsWell() throws {
      let log = Log(lineCount: 200)
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      let tableView = try XCTUnwrap(shown.scrollView.documentView as? NSTableView)

      tableView.scrollRowToVisible(20)
      settle()
      XCTAssertEqual(log.writes, [false])
      tableView.scrollRowToVisible(199)
      settle()
      XCTAssertEqual(log.writes, [false, true])
    }

    /// The value of the binding is part of something larger here, and the rest of that changes as the
    /// app scrolls. The value is delivered again then, although it is the same.
    @MainActor
    func testScrollingWhileSomethingNextToTheValueChanges() throws {
      let log = Log(lineCount: 200)
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.stateFollowsEndBinding)
      settle()
      let tableView = try XCTUnwrap(shown.scrollView.documentView as? NSTableView)

      log.state.selection = 20
      tableView.scrollRowToVisible(20)
      let offset = shown.offset
      settle()
      XCTAssertEqual(shown.offset, offset)
      XCTAssertFalse(log.state.followsEnd)

      log.lineCount += 1
      settle()
      XCTAssertEqual(shown.offset, offset)
    }

    /// What comes into view was not laid out before, so its size changes because of the scrolling.
    @MainActor
    func testScrollingFarAwayToWhatHasNoSizeYet() throws {
      for (kind, shown, log) in [
        makeUnmeasured("table") { makeTable($0, automaticRowHeights: true) },
        makeUnmeasured("text") { makeText($0) },
      ] {
        shown.scrollView.bind(followsEnd: log.followsEndBinding)
        settle()
        XCTAssertEqual(shown.gap, 0, kind)

        if let tableView = shown.scrollView.documentView as? NSTableView {
          tableView.scrollRowToVisible(700)
        } else {
          shown.scroll(by: -10_000)
        }
        settle()
        settle()
        XCTAssertEqual(log.writes, [false], kind)
        XCTAssertGreaterThan(shown.gap, 1000, kind)
      }
    }

    @MainActor
    private func makeUnmeasured(
      _ kind: String, _ make: (Log) -> ShownLog
    ) -> (String, ShownLog, Log) {
      let log = Log(lineCount: 3000)
      return (kind, make(log), log)
    }

    /// Every turn of the run loop has both: the user scrolls back a little, and a line is added.
    @MainActor
    func testScrollingAwayWhileTheDocumentGrows() {
      for shownKind in [ShownKind.table, .text] {
        let log = Log(lineCount: 200)
        let shown = make(shownKind, log)
        shown.scrollView.bind(followsEnd: log.followsEndBinding)
        settle()

        for _ in 0..<3 {
          shown.scroll(by: -4)
          NotificationCenter.default.post(
            name: NSScrollView.didLiveScrollNotification, object: shown.scrollView
          )
          log.lineCount += 1
          spinRunLoop(for: 0.02)
        }
        settle()

        XCTAssertEqual(log.writes, [false], "\(shownKind)")
        XCTAssertGreaterThan(shown.gap, 0, "\(shownKind)")
      }
    }

    /// The other way round, the end has to be followed again, or it moves away from the user.
    @MainActor
    func testScrollingBackWhileTheDocumentGrows() {
      for shownKind in [ShownKind.table, .text] {
        let log = Log(lineCount: 200)
        let shown = make(shownKind, log)
        shown.scrollView.bind(followsEnd: log.followsEndBinding)
        settle()
        shown.scroll(by: -100)
        settle()
        XCTAssertEqual(log.writes, [false], "\(shownKind)")

        // NB: The document grows first, in the same turn of the run loop.
        shown.scrollView.documentView?.postsFrameChangedNotifications = true
        log.lineCount += 1
        XCTAssert(waitUntil { shown.lineCount == log.lineCount })
        shown.window.layoutIfNeeded()
        shown.scroll(by: 1000)
        NotificationCenter.default.post(
          name: NSScrollView.didLiveScrollNotification, object: shown.scrollView
        )
        settle()
        XCTAssertEqual(log.writes, [false, true], "\(shownKind)")
        log.lineCount += 10
        settle()
        XCTAssertEqual(shown.gap, 0, "\(shownKind)")
      }
    }

    /// A trackpad can take the scroll view beyond its end, from where it bounces back. That is the
    /// same direction as scrolling away, and a line that is added meanwhile makes the end go further.
    @MainActor
    func testBouncingBackWhileTheDocumentGrows() {
      let log = Log(lineCount: 200)
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      let end = shown.offset
      func userScrolls(to offset: CGFloat) {
        shown.scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
        NotificationCenter.default.post(
          name: NSScrollView.didLiveScrollNotification, object: shown.scrollView
        )
      }

      NotificationCenter.default.post(
        name: NSScrollView.willStartLiveScrollNotification, object: shown.scrollView
      )
      userScrolls(to: end + 20)
      settle()
      log.lineCount += 3
      settle()
      for offset in [end + 15, end + 6, end] {
        userScrolls(to: offset)
        settle()
      }
      XCTAssertEqual(log.writes, [])
      NotificationCenter.default.post(
        name: NSScrollView.didEndLiveScrollNotification, object: shown.scrollView
      )
      settle()
      XCTAssertEqual(shown.gap, 0)
      XCTAssertEqual(log.writes, [])

      // NB: The next time, the same way back is meant.
      let newEnd = shown.offset
      userScrolls(to: newEnd - 5)
      settle()
      XCTAssertEqual(log.writes, [false])
    }

    @MainActor
    func testScrollingSidewaysDoesNotCount() {
      let log = Log(lineCount: 0)
      let window = makeWindow(width: 200, height: 100)
      let scrollView = NSScrollView()
      scrollView.documentView = FlippedView(frame: NSRect(x: 0, y: 0, width: 1000, height: 1000))
      window.contentView = scrollView
      window.orderFront(nil)
      scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      log.followsEnd = false
      settle()
      log.writes = []

      let offset = scrollView.contentView.bounds.minY
      scrollView.contentView.scroll(to: NSPoint(x: 50, y: offset))
      settle()

      XCTAssertEqual(scrollView.contentView.bounds.minX, 50)
      XCTAssertEqual(log.writes, [])
    }

    // MARK: - Setting the binding

    /// The new line reaches the scroll view before the new value of the binding does.
    @MainActor
    func testTheBindingIsSetAsTheDocumentGrows() throws {
      let log = Log(lineCount: 200)
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      log.lineCount += 1
      log.followsEnd = false
      settle()
      XCTAssertEqual(log.writes, [false])

      log.followsEnd = true
      settle()
      log.lineCount += 1
      log.followsEnd = false
      let tableView = try XCTUnwrap(shown.scrollView.documentView as? NSTableView)
      tableView.scrollRowToVisible(20)
      let offset = shown.offset
      settle()
      XCTAssertEqual(shown.offset, offset)
      XCTAssertEqual(log.writes, [false, true, false])
    }

    @MainActor
    func testSettingTheBindingToFalseStopsTheAnimation() {
      let log = Log(lineCount: 200)
      log.followsEnd = false
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      withAppKitAnimation(.linear(duration: 1)) { log.followsEnd = true }
      XCTAssert(waitUntil { shown.offset > 0 })
      log.followsEnd = false
      settle()
      let offset = shown.offset
      log.writes = []
      spinRunLoop(for: 1.2)

      XCTAssertEqual(shown.offset, offset)
      XCTAssertGreaterThan(shown.gap, 100)
      XCTAssertEqual(log.writes, [])
    }

    @MainActor
    func testSettingTheBindingScrollsToTheEnd() {
      let log = Log(lineCount: 200)
      log.followsEnd = false
      log.writes = []
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      XCTAssertEqual(shown.offset, 0)

      log.followsEnd = true
      settle()
      XCTAssertEqual(shown.gap, 0)

      log.followsEnd = false
      settle()
      log.lineCount += 10
      settle()
      XCTAssertGreaterThan(shown.gap, 0)
    }

    @MainActor
    func testSettingTheBindingInsideAnAnimation() {
      let log = Log(lineCount: 200)
      log.followsEnd = false
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      log.writes = []

      withAppKitAnimation(.linear(duration: 0.5)) { log.followsEnd = true }
      let places = Recorded<Set<CGFloat>>([])
      XCTAssert(
        waitUntil {
          places.value.insert(shown.offset)
          return shown.gap == 0
        }
      )
      XCTAssertGreaterThan(places.value.count, 3)
      spinRunLoop(for: 0.3)
      XCTAssert(log.followsEnd)
      XCTAssertEqual(log.writes, [true])

      log.lineCount += 10
      settle()
      XCTAssertEqual(shown.gap, 0)
    }

    @MainActor
    func testChangingTheMindDuringTheAnimation() {
      let log = Log(lineCount: 200)
      log.followsEnd = false
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      withAppKitAnimation(.linear(duration: 3)) { log.followsEnd = true }
      XCTAssert(waitUntil { shown.offset > 0 })
      log.followsEnd = false
      settle()
      log.followsEnd = true
      settle()
      XCTAssertEqual(shown.gap, 0)
      XCTAssert(log.followsEnd)
    }

    @MainActor
    func testEndingTheBindingStopsTheAnimation() {
      let log = Log(lineCount: 200)
      log.followsEnd = false
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      withAppKitAnimation(.linear(duration: 1)) { log.followsEnd = true }
      XCTAssert(waitUntil { shown.offset > 0 })
      shown.scrollView.unbindFollowsEnd()
      settle()
      let offset = shown.offset
      spinRunLoop(for: 1.2)
      XCTAssertEqual(shown.offset, offset)
    }

    @MainActor
    func testBindingAgainDuringTheAnimation() {
      let log = Log(lineCount: 200)
      log.followsEnd = false
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      withAppKitAnimation(.linear(duration: 0.6)) { log.followsEnd = true }
      XCTAssert(waitUntil { shown.offset > 0 })
      log.writes = []
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      XCTAssertEqual(shown.gap, 0)
      spinRunLoop(for: 0.8)
      XCTAssertEqual(shown.gap, 0)
      XCTAssertEqual(log.writes, [])
    }

    @MainActor
    func testTheDocumentGrowsDuringTheAnimation() {
      let log = Log(lineCount: 200)
      log.followsEnd = false
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      withAppKitAnimation(.linear(duration: 0.3)) { log.followsEnd = true }
      spinRunLoop(for: 0.1)
      log.lineCount += 40

      XCTAssert(waitUntil { shown.rowCount == 240 && shown.gap == 0 })
      XCTAssert(log.followsEnd)
    }

    // MARK: - Lifetime

    @MainActor
    func testAnotherDocumentViewIsFollowed() {
      let log = Log(lineCount: 200)
      let shown = makeTable(log)
      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()

      let documentView = FlippedView(frame: NSRect(x: 0, y: 0, width: 100, height: 2000))
      shown.scrollView.documentView = documentView
      settle()
      XCTAssertEqual(shown.gap, 0)
      documentView.setFrameSize(NSSize(width: 100, height: 3000))
      settle()
      XCTAssertEqual(shown.gap, 0)
      XCTAssertEqual(log.writes, [])
    }

    @MainActor
    func testNothingIsFollowedAfterwards() {
      let log = Log(lineCount: 200)
      let shown = makeTable(log)
      let token = shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      token.cancel()
      log.lineCount += 10
      settle()
      XCTAssertGreaterThan(shown.gap, 0)
      shown.scroll(by: -100)
      settle()
      XCTAssertEqual(log.writes, [])

      shown.scrollView.bind(followsEnd: log.followsEndBinding)
      settle()
      XCTAssertEqual(shown.gap, 0)
      shown.scrollView.unbindFollowsEnd()
      shown.scroll(by: -100)
      settle()
      XCTAssertEqual(log.writes, [])
    }

    @MainActor
    func testTheScrollViewIsReleased() {
      let log = Log(lineCount: 0)
      weak var weakView: NSScrollView?
      autoreleasepool {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        scrollView.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 1000))
        scrollView.bind(followsEnd: log.followsEndBinding)
        weakView = scrollView
      }
      XCTAssert(waitUntil { weakView == nil })
      log.followsEnd = false
      settle()
    }

    // MARK: - Support

    private enum ShownKind {
      case table
      case text
    }

    @MainActor
    private func make(_ kind: ShownKind, _ log: Log) -> ShownLog {
      switch kind {
      case .table: makeTable(log)
      case .text: makeText(log)
      }
    }

    @MainActor
    private func makeTable(
      _ log: Log, automaticRowHeights: Bool = false, animatingDifferences: Bool = false
    ) -> ShownLog {
      let tableView = NSTableView()
      tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Line")))
      tableView.headerView = nil
      tableView.usesAutomaticRowHeights = automaticRowHeights
      let dataSource = NSTableViewDiffableDataSource<Int, Int>(tableView: tableView) {
        _, _, _, line in
        let cellView = NSTableCellView()
        let height = automaticRowHeights ? line % 4 + 1 : 1
        let label = NSTextField(
          wrappingLabelWithString: Array(repeating: "line \(line)", count: height).joined(separator: "\n")
        )
        label.translatesAutoresizingMaskIntoConstraints = false
        cellView.addSubview(label)
        NSLayoutConstraint.activate([
          label.topAnchor.constraint(equalTo: cellView.topAnchor),
          label.bottomAnchor.constraint(equalTo: cellView.bottomAnchor),
          label.leadingAnchor.constraint(equalTo: cellView.leadingAnchor),
        ])
        return cellView
      }
      tableView.bind(
        items: { 0..<log.lineCount }, id: \.self, section: 0, dataSource: dataSource,
        animatingDifferences: animatingDifferences
      )
      let scrollView = NSScrollView()
      scrollView.documentView = tableView
      return show(scrollView, keeping: dataSource)
    }

    @MainActor
    private func makeText(_ log: Log, usesTextKit1: Bool = false) -> ShownLog {
      let scrollView = NSTextView.scrollableTextView()
      let textView = scrollView.documentView as! NSTextView
      if usesTextKit1 {
        // NB: Asking for it is what has the text view go back to TextKit 1.
        _ = textView.layoutManager
      }
      textView.bind(text: { (0..<log.lineCount).map { "line \($0)\n" }.joined() })
      return show(scrollView, keeping: nil)
    }

    @MainActor
    private func show(_ scrollView: NSScrollView, keeping object: AnyObject?) -> ShownLog {
      let window = makeWindow(width: 400, height: 300)
      window.contentView = scrollView
      window.orderFront(nil)
      window.layoutIfNeeded()
      return ShownLog(window: window, scrollView: scrollView, object: object)
    }
  }

  @MainActor
  private struct ShownLog {
    let window: NSWindow
    let scrollView: NSScrollView
    let object: AnyObject?

    var offset: CGFloat {
      scrollView.contentView.bounds.minY
    }

    /// How far it is to the end of the document, including the inset below it.
    var gap: CGFloat {
      let clipView = scrollView.contentView
      let maxY = (scrollView.documentView?.frame.maxY ?? 0) + clipView.contentInsets.bottom
      let gap = maxY - clipView.bounds.maxY
      return abs(gap) < 1 ? 0 : gap
    }

    var rowCount: Int {
      (scrollView.documentView as? NSTableView)?.numberOfRows ?? 0
    }

    var lineCount: Int {
      (scrollView.documentView as? NSTextView)?.string.split(separator: "\n").count ?? rowCount
    }

    func scroll(by distance: CGFloat) {
      let clipView = scrollView.contentView
      var bounds = clipView.bounds
      bounds.origin.y += distance
      clipView.scroll(to: clipView.constrainBoundsRect(bounds).origin)
      scrollView.reflectScrolledClipView(clipView)
    }
  }

  @Observable
  @MainActor
  private final class Log {
    var lineCount: Int
    var followsEnd = true {
      didSet { writes.append(followsEnd) }
    }
    @ObservationIgnored var writes: [Bool] = []
    var state = State()

    struct State {
      var selection: Int?
      var followsEnd = true
    }

    init(lineCount: Int) {
      self.lineCount = lineCount
    }

    var stateFollowsEndBinding: UIBinding<Bool> {
      @UIBindable var log = self
      return $log.state.followsEnd
    }

    var followsEndBinding: UIBinding<Bool> {
      @UIBindable var log = self
      return $log.followsEnd
    }
  }

  private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
  }
#endif
