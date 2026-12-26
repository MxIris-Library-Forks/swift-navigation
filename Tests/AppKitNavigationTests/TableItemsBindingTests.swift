#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import XCTest

  /// The rows of a table follow the items of a model: rows come, go and move with them, one that
  /// shows something else is configured again, and everything else about the table stays.
  final class TableItemsBindingTests: XCTestCase {
    // MARK: - Following the items

    @MainActor
    func testRowsFollowTheItems() {
      let model = TrackList(["One", "Two", "Three"])
      let table = makeTable(model)
      XCTAssertEqual(table.titles, ["One", "Two", "Three"])

      model.tracks.append(Track("Four"))
      settle()
      XCTAssertEqual(table.titles, ["One", "Two", "Three", "Four"])

      model.tracks.remove(at: 1)
      settle()
      XCTAssertEqual(table.titles, ["One", "Three", "Four"])

      model.tracks.reverse()
      settle()
      XCTAssertEqual(table.titles, ["Four", "Three", "One"])

      model.tracks = []
      settle()
      XCTAssertEqual(table.titles, [])
    }

    @MainActor
    func testUpdatesLeaveSelectionEditingAndCellsAlone() throws {
      let model = TrackList((0..<40).map { "Track \($0)" })
      let table = makeTable(model)
      table.view.selectRowIndexes([3], byExtendingSelection: false)
      let editedCell = try XCTUnwrap(table.cell("Track 2"))
      table.window.makeFirstResponder(editedCell.titleField)
      let editor = try XCTUnwrap(table.window.firstResponder as? NSTextView)
      editor.insertText("typed ", replacementRange: NSRange(location: 0, length: 0))
      let selectedCell = try XCTUnwrap(table.cell("Track 3"))

      model.tracks.insert(Track("New"), at: 0)
      model.tracks.removeAll { $0.id == "Track 5" }
      model.tracks.swapAt(1, 2)
      settle()

      XCTAssertEqual(Array(table.titles.prefix(6)), ["New", "Track 1", "Track 0", "typed Track 2", "Track 3", "Track 4"])
      XCTAssertEqual(table.selectedIdentifiers, ["Track 3"])
      XCTAssert(table.window.firstResponder === editor)
      XCTAssertEqual(editor.string, "typed Track 2")
      XCTAssert(table.cell("Track 2") === editedCell)
      XCTAssert(table.cell("Track 3") === selectedCell)
    }

    @MainActor
    func testOnlyTheRowOfAChangedItemIsConfiguredAgain() throws {
      let model = TrackList(["One", "Two", "Three"])
      let table = makeTable(model)
      table.view.selectRowIndexes([1], byExtendingSelection: false)
      let cell = try XCTUnwrap(table.cell("Two"))
      table.configuredIdentifiers = []

      model.tracks[1].title = "Second"
      settle()

      XCTAssertEqual(table.configuredIdentifiers, ["Two"])
      XCTAssertEqual(cell.titleField.stringValue, "Second")
      XCTAssert(table.cell("Two") === cell)
      XCTAssertEqual(table.selectedIdentifiers, ["Two"])
    }

    @MainActor
    func testAnItemCanChangeAndMoveAtOnce() {
      let model = TrackList(["One", "Two", "Three"])
      let table = makeTable(model)

      model.tracks[2].title = "Third"
      model.tracks.swapAt(0, 2)
      settle()

      XCTAssertEqual(table.titles, ["Third", "Two", "One"])
    }

    @MainActor
    func testEqualItemsChangeNothing() {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model)
      table.configuredIdentifiers = []
      table.view.updates = []

      model.revision += 1
      settle()

      XCTAssertEqual(model.readCount, 2)
      XCTAssertEqual(table.view.updates, [])
      XCTAssertEqual(table.configuredIdentifiers, [])
    }

    /// The cells read the model as the table asks for them, which happens while the binding applies
    /// a snapshot. The items have nothing to do with it.
    @MainActor
    func testWhatTheCellsReadIsNotFollowed() {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model, readsDecorationInCells: true)
      model.tracks.append(Track("Three"))
      settle()
      let readCount = model.readCount

      model.decoration = "!"
      settle()

      XCTAssertEqual(model.readCount, readCount)
      XCTAssertEqual(table.titles, ["One", "Two", "Three"])
    }

    @MainActor
    func testSeveralItemsWithTheSameIdentifierShowTheFirst() {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model)

      let options = XCTExpectedFailure.Options()
      options.isStrict = true
      XCTExpectFailure("Items with the same identifier report an issue", options: options) {
        model.tracks.append(Track(id: "One", title: "Another"))
        settle()
      }

      XCTAssertEqual(table.titles, ["One", "Two"])
    }

    // MARK: - Animation

    @MainActor
    func testOnlyChangesMadeWithAnAnimationAnimate() {
      let model = TrackList(["One"])
      let table = makeTable(model)
      XCTAssertEqual(table.view.updates, [.reload])

      table.view.updates = []
      model.tracks.append(Track("Two"))
      settle()
      XCTAssertEqual(table.view.updates, [.change(isVisible: false)])

      table.view.updates = []
      withAppKitAnimation {
        model.tracks.append(Track("Three"))
      }
      settle()
      XCTAssertEqual(table.view.updates, [.change(isVisible: true)])
    }

    @MainActor
    func testAnimatingDifferencesAnimatesAllButTheFirst() {
      let model = TrackList(["One"])
      let table = makeTable(model, animatingDifferences: true)
      XCTAssertEqual(table.view.updates, [.reload])

      table.view.updates = []
      model.tracks.append(Track("Two"))
      settle()
      XCTAssertEqual(table.view.updates, [.change(isVisible: true)])

      table.view.updates = []
      withUITransaction(\.appKit.disablesAnimations, true) {
        model.tracks.append(Track("Three"))
      }
      settle()
      XCTAssertEqual(table.view.updates, [.change(isVisible: false)])
    }

    @MainActor
    func testTheCompletionOfAnAnimationRuns() {
      let model = TrackList(["One"])
      let table = makeTable(model)
      let isComplete = Recorded(false)

      withAppKitAnimation(.linear(duration: 0.05)) {
        model.tracks.append(Track("Two"))
      } completion: { _ in
        MainActor.assumeIsolated { isComplete.value = true }
      }

      XCTAssert(waitUntil { isComplete.value })
      XCTAssertEqual(table.titles, ["One", "Two"])
    }

    // MARK: - Rows

    @MainActor
    func testARowTheDelegateMeasuresGetsItsNewHeight() {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model)
      let delegate = HeightDelegate { row in model.tracks[row].title.count > 10 ? 60 : 20 }
      table.view.delegate = delegate
      table.view.noteHeightOfRows(withIndexesChanged: [0, 1])
      XCTAssertEqual(table.view.rect(ofRow: 1).height, 20 + table.view.intercellSpacing.height)

      model.tracks[1].title = "A much longer title"
      settle()

      XCTAssertEqual(table.view.rect(ofRow: 1).height, 60 + table.view.intercellSpacing.height)
    }

    /// Configuring a row again ends the edit in it, which would be after the first keystroke if the
    /// text field writes each of them to the model.
    @MainActor
    func testARowBeingEditedWaitsForTheEditToEnd() throws {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model)
      let cell = try XCTUnwrap(table.cell("Two"))
      table.window.makeFirstResponder(cell.titleField)
      let editor = try XCTUnwrap(table.window.firstResponder as? NSTextView)
      table.configuredIdentifiers = []

      model.tracks[1].title = "Two."
      settle()
      model.tracks[0].title = "One."
      model.tracks[1].title = "Two.."
      settle()

      XCTAssert(table.window.firstResponder === editor)
      XCTAssertEqual(table.configuredIdentifiers, ["One"])

      table.window.makeFirstResponder(nil)
      settle()

      XCTAssertEqual(table.configuredIdentifiers, ["One", "Two"])
      XCTAssertEqual(table.titles, ["One.", "Two.."])
    }

    /// What Tab does: the edit in one row ends as the next begins, and the model has something to
    /// say about both.
    @MainActor
    func testARowIsNotForgottenWhenTheNextOneIsEdited() throws {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model)
      let nextField = try XCTUnwrap(table.cell("Two")).titleField
      table.window.makeFirstResponder(try XCTUnwrap(table.cell("One")).titleField)
      model.tracks[0].title = "One."
      settle()

      // NB: On the main queue, so that the binding hears of the second row before the run loop gets
      //     to notice that the first is not being edited any more.
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          table.window.makeFirstResponder(nextField)
          model.tracks[1].title = "Two."
        }
      }
      settle()
      XCTAssertEqual(table.cell("One")?.titleField.stringValue, "One.")

      table.window.makeFirstResponder(nil)
      settle()
      XCTAssertEqual(table.titles, ["One.", "Two."])
    }

    /// A list sorted by the text being edited moves the row along. AppKit goes on to take the cell
    /// for that of the row it was in before, and reloading that row would end the edit.
    @MainActor
    func testAnEditGoesOnInARowThatMoves() throws {
      let model = TrackList(["One", "Two", "Three", "Four"])
      let table = makeTable(model)
      let editedCell = try XCTUnwrap(table.cell("Three"))
      table.window.makeFirstResponder(editedCell.titleField)
      let editor = try XCTUnwrap(table.window.firstResponder as? NSTextView)
      editor.insertText("typed ", replacementRange: NSRange(location: 0, length: 0))
      func assertTheEditGoesOn(line: UInt = #line) {
        XCTAssert(table.window.firstResponder === editor, line: line)
        XCTAssert(editor.delegate === editedCell.titleField, line: line)
        XCTAssertEqual(editor.string, "typed Three", line: line)
        // NB: Asked for by its place on screen, which AppKit has right.
        let center = NSPoint(x: editedCell.bounds.midX, y: editedCell.bounds.midY)
        XCTAssertEqual(
          table.view.row(at: table.view.convert(center, from: editedCell)), 0, line: line
        )
        XCTAssert(editedCell.isDescendant(of: table.view), line: line)
      }

      model.tracks.insert(model.tracks.remove(at: 2), at: 0)
      settle()
      assertTheEditGoesOn()

      // NB: What is in the row where the edited one was.
      model.tracks[2].title = "Second"
      settle()
      assertTheEditGoesOn()

      model.tracks[0].title = "Third"
      model.tracks[1].title = "First"
      settle()
      assertTheEditGoesOn()
      XCTAssertEqual(table.cell("One")?.titleField.stringValue, "First")

      table.window.makeFirstResponder(nil)
      settle()
      XCTAssertEqual(table.titles, ["Third", "First", "Second", "Four"])
    }

    /// A label whose text can be selected has the focus after a click, and nothing is being edited.
    @MainActor
    func testARowWithASelectableLabelDoesNotWait() throws {
      let model = TrackList(["One"])
      let table = makeTable(model)
      let cell = try XCTUnwrap(table.cell("One"))
      cell.titleField.isEditable = false
      cell.titleField.isSelectable = true
      cell.titleField.selectText(nil)
      XCTAssert(table.window.firstResponder is NSTextView)

      model.tracks[0].title = "First"
      settle()

      XCTAssertEqual(table.titles, ["First"])
    }

    // MARK: - Data sources

    /// The cells get their items from the data source, whichever binding they come from.
    @MainActor
    func testBindingADataSourceMadeWithItemsAgainGivesTheCellsTheNewItems() {
      let model = TrackList(["One", "Two"])
      let otherModel = TrackList(["Two", "Three"])
      otherModel.tracks[0].title = "Second"
      let tableView = makeTableView(in: makeWindow(width: 300, height: 300))
      let dataSource = NSTableViewDiffableDataSource(
        tableView: tableView, items: { model.tracks }, section: 0
      ) { tableView, _, _, track in
        TitleCell.make(in: tableView, title: track.title)
      }
      tableView.window?.orderFront(nil)
      settle()

      tableView.bind(items: { otherModel.tracks }, section: 0, dataSource: dataSource)
      settle()

      XCTAssertEqual(titleTexts(of: tableView), ["Second", "Three"])
    }

    /// The row being edited still waits to be configured again when the binding that knows of it is
    /// replaced.
    @MainActor
    func testARowBeingEditedIsNotForgottenWhenTheItemsAreBoundAgain() throws {
      let model = TrackList(["One", "Two"])
      let window = makeWindow(width: 300, height: 300)
      let tableView = makeTableView(in: window)
      let dataSource = NSTableViewDiffableDataSource(
        tableView: tableView, items: { model.tracks }, section: 0
      ) { tableView, _, _, track in
        TitleCell.make(in: tableView, title: track.title)
      }
      window.orderFront(nil)
      settle()
      let cell = try XCTUnwrap(
        tableView.view(atColumn: 0, row: 1, makeIfNecessary: false) as? TitleCell
      )
      window.makeFirstResponder(cell.titleField)
      model.tracks[1].title = "Second"
      settle()

      tableView.bind(items: { model.tracks }, section: 0, dataSource: dataSource)
      settle()
      XCTAssert(window.firstResponder is NSTextView)
      window.makeFirstResponder(nil)
      settle()

      XCTAssertEqual(titleTexts(of: tableView), ["One", "Second"])
    }

    /// The rows are there already, and only what they show is news.
    @MainActor
    func testBindingShowsTheItemsInRowsThatAreThereAlready() {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model)
      table.view.unbindItems()
      model.tracks[1].title = "Second"
      settle()
      XCTAssertEqual(table.titles, ["One", "Two"])

      table.view.bind(items: { model.tracks }, section: 0, dataSource: table.dataSource)
      settle()

      XCTAssertEqual(table.titles, ["One", "Second"])
    }

    @MainActor
    func testADataSourceMadeWithItemsGivesThemToTheCells() throws {
      let model = TrackList(["One", "Two"])
      let window = makeWindow(width: 300, height: 300)
      let tableView = makeTableView(in: window)
      let dataSource = NSTableViewDiffableDataSource(
        tableView: tableView, items: { model.tracks }, section: 0
      ) { tableView, _, _, track in
        TitleCell.make(in: tableView, title: track.title)
      }
      window.orderFront(nil)
      settle()
      XCTAssertEqual(titleTexts(of: tableView), ["One", "Two"])

      model.tracks[0].title = "First"
      model.tracks.append(Track("Three"))
      settle()

      XCTAssertEqual(titleTexts(of: tableView), ["First", "Two", "Three"])
      withExtendedLifetime(dataSource) {}
    }

    @MainActor
    func testItemsThatAreTheirOwnIdentifiers() {
      @UIBinding var names = ["One", "Two"]
      let tableView = NSTableView()
      tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column")))
      let dataSource = NSTableViewDiffableDataSource<String, String>(tableView: tableView) {
        _, _, _, name in NSTextField(labelWithString: name)
      }
      tableView.bind(items: { names }, id: \.self, section: "Names", dataSource: dataSource)
      XCTAssertEqual(dataSource.snapshot().itemIdentifiers, ["One", "Two"])

      names.append("Three")
      settle()

      XCTAssertEqual(dataSource.snapshot().itemIdentifiers(inSection: "Names"), ["One", "Two", "Three"])
    }

    /// The data source holds what the table shows, whoever changed it last.
    @MainActor
    func testItemsAreComparedWithWhatTheDataSourceHolds() {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model)
      var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
      snapshot.appendSections([0])
      snapshot.appendItems(["Two", "One"])
      table.dataSource.apply(snapshot, animatingDifferences: false)
      table.view.updates = []

      model.tracks.reverse()
      settle()

      XCTAssertEqual(table.view.updates, [])
      XCTAssertEqual(table.titles, ["Two", "One"])
    }

    // MARK: - Selection

    @MainActor
    func testASingleSelectionOutlivesItsRow() {
      let model = TrackList(["One", "Two", "Three"])
      let table = makeTable(model)
      table.view.bind(selection: UIBindable(model).selectedTrackIdentifier, dataSource: table.dataSource)
      model.selectedTrackIdentifier = "Two"
      settle()
      XCTAssertEqual(table.selectedIdentifiers, ["Two"])

      model.tracks.remove(at: 1)
      settle()
      XCTAssertEqual(table.selectedIdentifiers, [])
      XCTAssertEqual(model.selectedTrackIdentifier, "Two")

      model.tracks.append(Track("Two"))
      settle()
      XCTAssertEqual(table.selectedIdentifiers, ["Two"])
    }

    @MainActor
    func testASelectionOfSeveralLosesTheItemsThatAreGone() {
      let model = TrackList(["One", "Two", "Three"])
      let table = makeTable(model)
      table.view.allowsMultipleSelection = true
      table.view.bind(selection: UIBindable(model).selectedTrackIdentifiers, dataSource: table.dataSource)
      model.selectedTrackIdentifiers = ["One", "Two"]
      settle()

      model.tracks.remove(at: 1)
      settle()

      XCTAssertEqual(model.selectedTrackIdentifiers, ["One"])
      XCTAssertEqual(table.selectedIdentifiers, ["One"])
    }

    @MainActor
    func testATableThatNeedsASelectionKeepsTheItemToo() {
      let model = TrackList(["One", "Two", "Three"])
      let table = makeTable(model)
      table.view.allowsEmptySelection = false
      table.view.bind(selection: UIBindable(model).selectedTrackIdentifier, dataSource: table.dataSource)
      model.selectedTrackIdentifier = "Two"
      settle()

      model.tracks.remove(at: 1)
      settle()

      // NB: AppKit does not select another row when an update takes the selected one away, even if
      //     the table is not to have an empty selection.
      XCTAssertEqual(table.selectedIdentifiers, [])
      XCTAssertEqual(model.selectedTrackIdentifier, "Two")

      model.selectedTrackIdentifier = "Three"
      settle()
      XCTAssertEqual(table.selectedIdentifiers, ["Three"])
    }

    /// An app that selects a neighbor when the selected row goes away means it.
    @MainActor
    func testWhatTheAppSelectsDuringAnUpdateIsWrittenBack() {
      let model = TrackList(["One", "Two", "Three"])
      let table = makeTable(model)
      let delegate = NeighborSelectingDelegate()
      table.view.delegate = delegate
      table.view.bind(
        selection: UIBindable(model).selectedTrackIdentifier, dataSource: table.dataSource
      )
      model.selectedTrackIdentifier = "One"
      settle()

      model.tracks.remove(at: 0)
      settle()

      XCTAssertEqual(table.selectedIdentifiers, ["Two"])
      XCTAssertEqual(model.selectedTrackIdentifier, "Two")
    }

    @MainActor
    func testTheUserStillDeselects() {
      let model = TrackList(["One", "Two"])
      let table = makeTable(model)
      table.view.bind(selection: UIBindable(model).selectedTrackIdentifier, dataSource: table.dataSource)
      model.selectedTrackIdentifier = "Two"
      settle()

      table.view.deselectAll(nil)

      XCTAssertNil(model.selectedTrackIdentifier)
    }

    // MARK: - Scrolling to the selection

    @MainActor
    func testTheModelsSelectionScrollsIntoView() {
      let model = TrackList((0..<200).map { "Track \($0)" })
      let table = makeTable(model)
      table.view.bind(
        selection: UIBindable(model).selectedTrackIdentifier, dataSource: table.dataSource,
        scrollsToSelection: true
      )

      model.selectedTrackIdentifier = "Track 150"
      settle()
      XCTAssert(table.isVisible("Track 150"))

      // NB: Not there yet when it is selected.
      model.selectedTrackIdentifier = "Late"
      settle()
      XCTAssert(table.isVisible("Track 150"))
      model.tracks.insert(Track("Late"), at: 0)
      settle()
      XCTAssert(table.isVisible("Late"))
    }

    /// The table hears of the selection first, and finds the item in its old row.
    @MainActor
    func testTheModelsSelectionScrollsIntoViewWhereverTheItemsMoveIt() {
      let model = TrackList((0..<10).map { "Track \($0)" })
      let table = makeTable(model)
      table.view.bind(
        selection: UIBindable(model).selectedTrackIdentifier, dataSource: table.dataSource,
        scrollsToSelection: true
      )
      settle()

      model.selectedTrackIdentifier = "Track 5"
      model.tracks.insert(contentsOf: (0..<200).map { Track("New \($0)") }, at: 0)
      settle()

      XCTAssertEqual(table.selectedIdentifiers, ["Track 5"])
      XCTAssert(table.isVisible("Track 5"))
    }

    @MainActor
    func testOtherSelectionsDoNotScroll() {
      let model = TrackList((0..<200).map { "Track \($0)" })
      let table = makeTable(model)
      table.view.bind(
        selection: UIBindable(model).selectedTrackIdentifier, dataSource: table.dataSource,
        scrollsToSelection: true
      )
      model.selectedTrackIdentifier = "Track 150"
      settle()

      // NB: Scrolled away from by the user, the selected row stays out of sight when the items
      //     change, and when a reload has the table forget its selection.
      table.view.scroll(.zero)
      model.tracks[0].title = "Changed"
      model.tracks.remove(at: 20)
      settle()
      XCTAssertEqual(table.view.visibleRect.minY, 0)
      table.view.reloadData()
      settle()
      XCTAssertEqual(table.view.visibleRect.minY, 0)
      XCTAssertEqual(table.selectedIdentifiers, ["Track 150"])

      // NB: What the table does when the user selects a row.
      table.view.selectRowIndexes([100], byExtendingSelection: false)
      settle()
      XCTAssertEqual(table.view.visibleRect.minY, 0)
    }

    @MainActor
    func testSelectingDoesNotScrollUnlessAskedTo() {
      let model = TrackList((0..<200).map { "Track \($0)" })
      let table = makeTable(model)
      table.view.bind(selection: UIBindable(model).selectedTrackIdentifier, dataSource: table.dataSource)

      model.selectedTrackIdentifier = "Track 150"
      settle()

      XCTAssertEqual(table.selectedIdentifiers, ["Track 150"])
      XCTAssertEqual(table.view.visibleRect.minY, 0)
    }

    // MARK: - Lifetime

    @MainActor
    func testBindingAgainReplacesTheItems() {
      let model = TrackList(["One"])
      let otherModel = TrackList(["Other"])
      let table = makeTable(model)

      table.view.bind(items: { otherModel.tracks }, section: 0, dataSource: table.dataSource)
      XCTAssertEqual(table.dataSource.snapshot().itemIdentifiers, ["Other"])
      model.tracks.append(Track("Two"))
      settle()

      XCTAssertEqual(table.dataSource.snapshot().itemIdentifiers, ["Other"])
      XCTAssertEqual(model.readCount, 1)
    }

    @MainActor
    func testUnboundRowsStayAsTheyAre() {
      let model = TrackList(["One"])
      let table = makeTable(model)

      table.view.unbindItems()
      model.tracks.append(Track("Two"))
      settle()

      XCTAssertEqual(table.titles, ["One"])
    }

    @MainActor
    func testNothingIsKeptAlive() {
      let model = TrackList(["One"])
      weak var weakTableView: NSTableView?
      weak var weakDataSource: AnyObject?
      weak var weakCapture: Track.Reference?
      autoreleasepool {
        let tableView = NSTableView()
        tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column")))
        let capture = Track.Reference()
        let dataSource = NSTableViewDiffableDataSource(
          tableView: tableView,
          items: { withExtendedLifetime(capture) { model.tracks } },
          section: 0
        ) { _, _, _, _ in NSView() }
        weakTableView = tableView
        weakDataSource = dataSource
        weakCapture = capture
        XCTAssertNotNil(weakTableView)
      }
      settle()

      XCTAssertNil(weakTableView)
      XCTAssertNil(weakDataSource)
      XCTAssertNil(weakCapture)
    }
  }

  // MARK: - Fixtures

  private struct Track: Identifiable, Equatable {
    final class Reference {}

    let id: String
    var title: String

    init(id: String, title: String) {
      self.id = id
      self.title = title
    }

    init(_ title: String) {
      self.init(id: title, title: title)
    }
  }

  @MainActor
  @Observable
  private final class TrackList {
    var tracks: [Track]
    var decoration = ""
    /// Changing this has a binding read the tracks again, whether or not they differ.
    var revision = 0
    var selectedTrackIdentifier: String?
    var selectedTrackIdentifiers: Set<String> = []
    /// How often a binding has read the tracks.
    @ObservationIgnored var readCount = 0

    init(_ titles: [String]) {
      tracks = titles.map { Track($0) }
    }

    func readTracks() -> [Track] {
      readCount += 1
      _ = revision
      return tracks
    }
  }

  /// Takes note of what a data source does to the table.
  private final class RecordingTableView: NSTableView, @unchecked Sendable {
    enum Update: Equatable {
      case reload
      case change(isVisible: Bool)
    }

    var updates: [Update] = []

    override func reloadData() {
      updates.append(.reload)
      super.reloadData()
    }

    // NB: A diffable data source changes the rows through methods of AppKit's own, between these.
    override func beginUpdates() {
      updates.append(.change(isVisible: NSAnimationContext.current.duration > 0))
      super.beginUpdates()
    }
  }

  private final class TitleCell: NSTableCellView {
    let titleField = NSTextField(string: "")

    static func make(in tableView: NSTableView, title: String) -> TitleCell {
      let identifier = NSUserInterfaceItemIdentifier("Title")
      let cell =
        tableView.makeView(withIdentifier: identifier, owner: nil) as? TitleCell ?? TitleCell()
      cell.identifier = identifier
      cell.titleField.stringValue = title
      return cell
    }

    init() {
      super.init(frame: .zero)
      titleField.frame = NSRect(x: 0, y: 0, width: 200, height: 20)
      addSubview(titleField)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }
  }

  private final class HeightDelegate: NSObject, NSTableViewDelegate {
    let height: (Int) -> CGFloat

    init(height: @escaping (Int) -> CGFloat) {
      self.height = height
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
      height(row)
    }
  }

  /// Selects the first row whenever nothing is selected.
  private final class NeighborSelectingDelegate: NSObject, NSTableViewDelegate {
    func tableViewSelectionDidChange(_ notification: Notification) {
      guard let tableView = notification.object as? NSTableView, tableView.selectedRow < 0
      else { return }
      tableView.selectRowIndexes([0], byExtendingSelection: false)
    }
  }

  /// A table on screen that shows the tracks of a model.
  @MainActor
  private final class TrackTable {
    let window: NSWindow
    let view: RecordingTableView
    private(set) var dataSource: NSTableViewDiffableDataSource<Int, String>!
    /// The items whose cells the table has asked for.
    var configuredIdentifiers: [String] = []

    init(model: TrackList, window: NSWindow, animatingDifferences: Bool, readsDecoration: Bool) {
      self.window = window
      view = makeTableView(in: window)
      dataSource = NSTableViewDiffableDataSource(tableView: view) {
        [unowned self] tableView, _, _, identifier in
        configuredIdentifiers.append(identifier)
        let title = model.tracks.first { $0.id == identifier }?.title ?? ""
        return TitleCell.make(
          in: tableView, title: readsDecoration ? title + model.decoration : title
        )
      }
      window.orderFront(nil)
      view.updates = []
      view.bind(
        items: { model.readTracks() }, section: 0, dataSource: dataSource,
        animatingDifferences: animatingDifferences
      )
    }

    var titles: [String] {
      titleTexts(of: view)
    }

    var selectedIdentifiers: [String] {
      view.selectedRowIndexes.compactMap { dataSource.itemIdentifier(forRow: $0) }
    }

    func cell(_ identifier: String) -> TitleCell? {
      dataSource.row(forItemIdentifier: identifier).flatMap { row in
        view.view(atColumn: 0, row: row, makeIfNecessary: false) as? TitleCell
      }
    }

    func isVisible(_ identifier: String) -> Bool {
      dataSource.row(forItemIdentifier: identifier).map { row in
        view.visibleRect.contains(view.rect(ofRow: row))
      } ?? false
    }
  }

  /// The titles in the cells of all the rows.
  @MainActor
  private func titleTexts(of tableView: NSTableView) -> [String] {
    (0..<tableView.numberOfRows).map { row in
      let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: true) as? TitleCell
      return cell?.titleField.stringValue ?? "-"
    }
  }

  @MainActor
  private func makeTableView(in window: NSWindow) -> RecordingTableView {
    let tableView = RecordingTableView()
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column"))
    column.width = 250
    tableView.addTableColumn(column)
    tableView.headerView = nil
    let scrollView = NSScrollView()
    scrollView.documentView = tableView
    window.contentView = scrollView
    return tableView
  }

  extension XCTestCase {
    @MainActor
    fileprivate func makeTable(
      _ model: TrackList, animatingDifferences: Bool = false, readsDecorationInCells: Bool = false
    ) -> TrackTable {
      let table = TrackTable(
        model: model, window: makeWindow(width: 300, height: 300),
        animatingDifferences: animatingDifferences, readsDecoration: readsDecorationInCells
      )
      settle()
      addTeardownBlock { @MainActor in
        withExtendedLifetime(table) {}
      }
      return table
    }
  }
#endif
