#if canImport(AppKit) && !targetEnvironment(macCatalyst) && AppKitPlus
  import AppKit
  import AppKitNavigation
  import AppKitPlus
  import XCTest

  /// Tables and outlines driven by AppKitPlus's diffable data sources follow a model: the table the
  /// way one with AppKit's own data source does, and the outline a whole tree, whose expanded items
  /// it leaves to the user.
  final class AppKitPlusItemsBindingTests: XCTestCase {
    // MARK: - Reorderable tables

    @MainActor
    func testReorderableRowsFollowTheItems() {
      @UIBinding var names = ["Intro", "Verse", "Chorus"]
      let window = makeWindow(width: 300, height: 300)
      let tableView = makeListView(NSTableView(), in: window)
      let dataSource = NSTableViewDiffableReorderableDataSource<Int, String>(tableView: tableView) {
        tableView, _, _, name in
        NameCell.make(in: tableView, name: name)
      }
      tableView.bind(items: { names }, id: \.self, section: 0, dataSource: dataSource)
      window.orderFront(nil)
      tableView.selectRowIndexes([1], byExtendingSelection: false)
      XCTAssertEqual(dataSource.snapshot().itemIdentifiers, ["Intro", "Verse", "Chorus"])

      names.insert("Count-in", at: 0)
      settle()

      XCTAssertEqual(dataSource.snapshot().itemIdentifiers, ["Count-in", "Intro", "Verse", "Chorus"])
      XCTAssertEqual(tableView.selectedRowIndexes, [2])
    }

    /// The data source reorders its rows by itself when the user drags one, and the model hears of it
    /// afterwards.
    @MainActor
    func testReorderingInTheModelWhatTheUserReorderedChangesNothing() {
      @UIBinding var names = ["Intro", "Verse", "Chorus"]
      let window = makeWindow(width: 300, height: 300)
      let tableView = makeListView(UpdateCountingTableView(), in: window)
      let dataSource = NSTableViewDiffableReorderableDataSource<Int, String>(tableView: tableView) {
        tableView, _, _, name in
        NameCell.make(in: tableView, name: name)
      }
      tableView.bind(items: { names }, id: \.self, section: 0, dataSource: dataSource)
      window.orderFront(nil)
      settle()
      var snapshot = dataSource.snapshot()
      snapshot.moveItem("Chorus", beforeItem: "Intro")
      dataSource.apply(snapshot, animatingDifferences: true, completion: nil)
      tableView.updateCount = 0

      names = ["Chorus", "Intro", "Verse"]
      settle()

      XCTAssertEqual(tableView.updateCount, 0)
      XCTAssertEqual(AppKitNavigationTests.names(in: tableView), ["Chorus", "Intro", "Verse"])
    }

    @MainActor
    func testAReorderableDataSourceMadeWithItemsGivesThemToTheCells() {
      @UIBinding var tracks = [Track(id: 1, name: "Intro"), Track(id: 2, name: "Verse")]
      let window = makeWindow(width: 300, height: 300)
      let tableView = makeListView(NSTableView(), in: window)
      let dataSource = NSTableViewDiffableReorderableDataSource(
        tableView: tableView, items: { tracks }, section: 0
      ) { tableView, _, _, track in
        NameCell.make(in: tableView, name: track.name)
      }
      window.orderFront(nil)

      tracks[1].name = "Second verse"
      settle()

      XCTAssertEqual(names(in: tableView), ["Intro", "Second verse"])
      withExtendedLifetime(dataSource) {}
    }

    // MARK: - Outlines

    @MainActor
    func testRowsFollowTheTree() {
      let library = Library([Group("Fruit", ["Apples", "Pears"]), Group("Nuts", ["Almonds"])])
      let outline = makeOutline(library)
      XCTAssertEqual(outline.names, ["Fruit", "Apples", "Pears", "Nuts", "Almonds"])

      library.groups[0].items.append(Item("Plums"))
      library.groups[1].items = []
      library.groups.append(Group("Spices", ["Cumin"]))
      settle()
      XCTAssertEqual(outline.names, ["Fruit", "Apples", "Pears", "Plums", "Nuts", "Spices", "Cumin"])

      library.groups.swapAt(0, 2)
      settle()
      XCTAssertEqual(outline.names, ["Spices", "Cumin", "Nuts", "Fruit", "Apples", "Pears", "Plums"])
    }

    @MainActor
    func testUpdatesLeaveSelectionEditingAndCellsAlone() throws {
      let library = Library([Group("Fruit", ["Apples", "Pears"]), Group("Nuts", ["Almonds"])])
      let outline = makeOutline(library)
      outline.select("Pears")
      let selectedCell = try XCTUnwrap(outline.cell("Pears"))
      outline.window.makeFirstResponder(try XCTUnwrap(outline.cell("Almonds")).nameField)
      let editor = try XCTUnwrap(outline.window.firstResponder as? NSTextView)

      func assertNothingIsLost(line: UInt = #line) {
        settle()
        XCTAssertEqual(outline.selectedItem, "Pears", line: line)
        XCTAssert(outline.cell("Pears") === selectedCell, line: line)
        XCTAssert(outline.window.firstResponder === editor, line: line)
      }

      library.groups[0].items.insert(Item("Plums"), at: 0)
      library.groups.insert(Group("Spices", ["Cumin"]), at: 0)
      assertNothingIsLost()

      library.groups[1].items.removeAll { $0.id == "Apples" }
      library.groups.removeFirst()
      assertNothingIsLost()

      library.groups[0].items.reverse()
      library.groups.reverse()
      assertNothingIsLost()

      // NB: Until then, AppKit answers with the cell being edited for two rows.
      outline.window.makeFirstResponder(nil)
      XCTAssertEqual(outline.names, ["Nuts", "Almonds", "Fruit", "Pears", "Plums"])
    }

    @MainActor
    func testOnlyTheRowsOfChangedContentAreConfiguredAgain() throws {
      let library = Library([Group("Fruit", ["Apples", "Pears"]), Group("Nuts", ["Almonds"])])
      let outline = makeOutline(library)
      outline.select("Pears")
      let cell = try XCTUnwrap(outline.cell("Pears"))
      outline.collapse("Nuts")
      settle()
      outline.configuredItems = []

      library.groups[0].items[1].name = "Ripe pears"
      // NB: Has no row, inside a collapsed group.
      library.groups[1].items[0].name = "Salted almonds"
      settle()

      XCTAssertEqual(outline.configuredItems, ["Pears"])
      XCTAssert(outline.cell("Pears") === cell)
      XCTAssertEqual(outline.selectedItem, "Pears")
      XCTAssertEqual(outline.names, ["Fruit", "Apples", "Ripe pears", "Nuts"])

      outline.expand("Nuts")
      settle()
      XCTAssertEqual(outline.names.last, "Salted almonds")
    }

    @MainActor
    func testAGroupTheUserCollapsedStaysCollapsed() {
      let library = Library([Group("Fruit", ["Apples"]), Group("Nuts", ["Almonds"])])
      let outline = makeOutline(library)

      outline.collapse("Fruit")
      library.groups[0].items.append(Item("Pears"))
      library.groups.append(Group("Spices", ["Cumin"]))
      settle()

      XCTAssertEqual(outline.names, ["Fruit", "Nuts", "Almonds", "Spices", "Cumin"])

      // NB: Empty for a while, the group has nothing the user could have collapsed.
      library.groups[0].items = []
      settle()
      library.groups[0].items = [Item("Plums")]
      settle()

      XCTAssertEqual(outline.names, ["Fruit", "Plums", "Nuts", "Almonds", "Spices", "Cumin"])
    }

    @MainActor
    func testAChangedMarkDecidesOverTheUser() {
      let library = Library([Group("Fruit", ["Apples"]), Group("Nuts", ["Almonds"])])
      library.groups[1].isExpanded = false
      let outline = makeOutline(library)
      XCTAssertEqual(outline.names, ["Fruit", "Apples", "Nuts"])

      library.groups[1].isExpanded = true
      settle()
      XCTAssertEqual(outline.names, ["Fruit", "Apples", "Nuts", "Almonds"])

      outline.collapse("Nuts")
      library.groups[0].isExpanded = false
      settle()
      XCTAssertEqual(outline.names, ["Fruit", "Nuts"])
    }

    @MainActor
    func testBoundExpandedItemsDecideForEveryItem() {
      let library = Library([Group("Fruit", ["Apples"]), Group("Nuts", ["Almonds"])])
      library.expandedItems = ["Nuts", "Spices"]
      let outline = makeOutline(library)
      outline.view.bind(
        expandedItems: UIBindable(library).expandedItems,
        itemIdentifier: { [weak outline] row in outline?.dataSource.itemIdentifier(forRow: row) }
      )
      XCTAssertEqual(outline.names, ["Fruit", "Nuts", "Almonds"])

      library.groups.append(Group("Spices", ["Cumin"]))
      library.groups.append(Group("Herbs", ["Basil"]))
      settle()
      XCTAssertEqual(outline.names, ["Fruit", "Nuts", "Almonds", "Spices", "Cumin", "Herbs"])

      // NB: Gone for a while, an expanded item is expanded again when it comes back.
      let nuts = library.groups.remove(at: 1)
      settle()
      XCTAssertEqual(library.expandedItems, ["Nuts", "Spices"])
      library.groups.append(nuts)
      settle()
      XCTAssertEqual(outline.names, ["Fruit", "Spices", "Cumin", "Herbs", "Nuts", "Almonds"])

      outline.collapse("Spices")
      XCTAssertEqual(library.expandedItems, ["Nuts"])
    }

    /// The binding of the expanded items may well go by other identifiers than the snapshot.
    @MainActor
    func testBoundExpandedItemsCanHaveIdentifiersOfTheirOwn() {
      let library = Library([Group("Fruit", ["Apples"]), Group("Nuts", ["Almonds"])])
      let numbers = ["Fruit": 1, "Nuts": 2, "Spices": 3]
      @UIBinding var expandedNumbers: Set<Int> = [2, 3]
      let outline = makeOutline(library)
      outline.view.bind(
        expandedItems: $expandedNumbers,
        itemIdentifier: { [weak outline] row in
          outline?.dataSource.itemIdentifier(forRow: row).flatMap { numbers[$0] }
        }
      )
      XCTAssertEqual(outline.names, ["Fruit", "Nuts", "Almonds"])

      library.groups[1].items.append(Item("Walnuts"))
      library.groups.append(Group("Spices", ["Cumin"]))
      settle()

      XCTAssertEqual(outline.names, ["Fruit", "Nuts", "Almonds", "Walnuts", "Spices", "Cumin"])
      XCTAssertEqual(expandedNumbers, [2, 3])
    }

    @MainActor
    func testBindingAgainLeavesWhatTheUserCollapsed() {
      let library = Library([Group("Fruit", ["Apples"]), Group("Nuts", ["Almonds"])])
      let outline = makeOutline(library)
      outline.collapse("Fruit")

      outline.follow(library)
      library.groups.append(Group("Spices", ["Cumin"]))
      settle()

      XCTAssertEqual(outline.names, ["Fruit", "Nuts", "Almonds", "Spices", "Cumin"])
    }

    @MainActor
    func testTheSameTreeChangesNothing() {
      let library = Library([Group("Fruit", ["Apples"])])
      let outline = makeOutline(library)
      outline.configuredItems = []

      library.revision += 1
      settle()

      XCTAssertEqual(outline.configuredItems, [])
      XCTAssertEqual(outline.names, ["Fruit", "Apples"])
    }

    @MainActor
    func testBindingShowsTheContentInRowsThatAreThereAlready() {
      let library = Library([Group("Fruit", ["Apples"])])
      let outline = makeOutline(library)
      outline.view.unbindItems()
      library.groups[0].items[0].name = "Ripe apples"
      settle()
      XCTAssertEqual(outline.names, ["Fruit", "Apples"])

      outline.follow(library)
      settle()

      XCTAssertEqual(outline.names, ["Fruit", "Ripe apples"])
    }

    @MainActor
    func testAnAnimatedUpdateGivesTheBoundSelectionBack() {
      let library = Library([Group("Fruit", ["Apples", "Pears"])])
      let outline = makeOutline(library)
      outline.view.bind(
        selection: UIBindable(library).selectedItem, dataSource: outline.dataSource
      )
      library.selectedItem = "Pears"
      settle()

      withAppKitAnimation {
        library.groups[0].items.insert(Item("Plums"), at: 0)
      }
      spinRunLoop(for: 0.6)
      settle()

      XCTAssertEqual(outline.names, ["Fruit", "Plums", "Apples", "Pears"])
      XCTAssertEqual(library.selectedItem, "Pears")
      XCTAssertEqual(outline.selectedItem, "Pears")
    }

    @MainActor
    func testTheModelsSelectionScrollsIntoView() {
      let library = Library([Group("Numbers", (0..<100).map(String.init))])
      let outline = makeOutline(library)
      outline.view.bind(
        selection: UIBindable(library).selectedItem, dataSource: outline.dataSource,
        scrollsToSelection: true
      )

      library.selectedItem = "80"
      settle()

      let rowRect = outline.view.rect(ofRow: outline.dataSource.row(forItemIdentifier: "80"))
      XCTAssertGreaterThanOrEqual(rowRect.minY, outline.view.visibleRect.minY)
      XCTAssertLessThanOrEqual(rowRect.maxY, outline.view.visibleRect.maxY)
    }

    @MainActor
    func testItemsThatNeverChangeNeedNoContent() {
      @UIBinding var names = ["One", "Two"]
      let window = makeWindow(width: 300, height: 300)
      let outlineView = makeListView(NSOutlineView(), in: window)
      let dataSource = NSOutlineViewDiffableDataSource<String>(outlineView: outlineView) {
        outlineView, _, _, name in
        NameCell.make(in: outlineView, name: name)
      }
      outlineView.bind(
        snapshot: {
          var snapshot = NSDiffableDataSourceSectionSnapshot<String>()
          snapshot.append(names)
          return snapshot
        },
        dataSource: dataSource
      )
      names.append("Three")
      settle()
      XCTAssertEqual(dataSource.snapshot().items, ["One", "Two", "Three"])

      outlineView.unbindItems()
      names.append("Four")
      settle()
      XCTAssertEqual(dataSource.snapshot().items, ["One", "Two", "Three"])
    }
  }

  // MARK: - Fixtures

  private struct Track: Identifiable, Equatable {
    let id: Int
    var name: String
  }

  private struct Item: Equatable {
    let id: String
    var name: String

    init(_ name: String) {
      id = name
      self.name = name
    }
  }

  private struct Group: Equatable {
    let id: String
    var isExpanded = true
    var items: [Item]

    init(_ id: String, _ names: [String]) {
      self.id = id
      items = names.map { Item($0) }
    }
  }

  @MainActor
  @Observable
  private final class Library {
    var groups: [Group]
    var expandedItems: Set<String> = []
    var selectedItem: String?
    var revision = 0

    init(_ groups: [Group]) {
      self.groups = groups
    }

    func name(of identifier: String) -> String {
      groups.lazy.flatMap(\.items).first { $0.id == identifier }?.name ?? identifier
    }
  }

  private final class NameCell: NSTableCellView {
    let nameField = NSTextField(string: "")

    static func make(in tableView: NSTableView, name: String) -> NameCell {
      let identifier = NSUserInterfaceItemIdentifier("Name")
      let cell =
        tableView.makeView(withIdentifier: identifier, owner: nil) as? NameCell ?? NameCell()
      cell.identifier = identifier
      cell.nameField.stringValue = name
      return cell
    }

    init() {
      super.init(frame: .zero)
      nameField.frame = NSRect(x: 0, y: 0, width: 200, height: 20)
      addSubview(nameField)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }
  }

  private final class UpdateCountingTableView: NSTableView, @unchecked Sendable {
    var updateCount = 0

    override func reloadData() {
      updateCount += 1
      super.reloadData()
    }

    override func beginUpdates() {
      updateCount += 1
      super.beginUpdates()
    }
  }

  /// An outline on screen that shows the groups of a library.
  @MainActor
  private final class LibraryOutline {
    let window: NSWindow
    let view: NSOutlineView
    private(set) var dataSource: NSOutlineViewDiffableDataSource<String>!
    var configuredItems: [String] = []

    init(library: Library, window: NSWindow) {
      self.window = window
      view = makeListView(NSOutlineView(), in: window)
      dataSource = NSOutlineViewDiffableDataSource<String>(outlineView: view) {
        [unowned self] outlineView, _, _, identifier in
        configuredItems.append(identifier)
        return NameCell.make(in: outlineView, name: library.name(of: identifier))
      }
      follow(library)
      window.orderFront(nil)
    }

    func follow(_ library: Library) {
      view.bind(
        snapshot: {
          _ = library.revision
          var snapshot = NSDiffableDataSourceSectionSnapshot<String>()
          for group in library.groups {
            snapshot.append([group.id])
            snapshot.append(group.items.map(\.id), to: group.id)
            if group.isExpanded {
              snapshot.expand([group.id])
            }
          }
          return snapshot
        },
        content: { library.name(of: $0) },
        dataSource: dataSource
      )
    }

    var names: [String] {
      AppKitNavigationTests.names(in: view)
    }

    var selectedItem: String? {
      dataSource.itemIdentifier(forRow: view.selectedRow)
    }

    func cell(_ identifier: String) -> NameCell? {
      let row = dataSource.row(forItemIdentifier: identifier)
      return row < 0 ? nil : view.view(atColumn: 0, row: row, makeIfNecessary: false) as? NameCell
    }

    func select(_ identifier: String) {
      let row = dataSource.row(forItemIdentifier: identifier)
      view.selectRowIndexes([row], byExtendingSelection: false)
    }

    func collapse(_ identifier: String) {
      view.collapseItem(view.item(atRow: dataSource.row(forItemIdentifier: identifier)))
    }

    func expand(_ identifier: String) {
      view.expandItem(view.item(atRow: dataSource.row(forItemIdentifier: identifier)))
    }
  }

  @MainActor
  private func names(in tableView: NSTableView) -> [String] {
    (0..<tableView.numberOfRows).map { row in
      let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCell
      return cell?.nameField.stringValue ?? "-"
    }
  }

  @MainActor
  private func makeListView<ListView: NSTableView>(
    _ listView: ListView, in window: NSWindow
  ) -> ListView {
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Name"))
    column.width = 250
    listView.addTableColumn(column)
    (listView as? NSOutlineView)?.outlineTableColumn = column
    listView.headerView = nil
    let scrollView = NSScrollView()
    scrollView.documentView = listView
    window.contentView = scrollView
    return listView
  }

  extension XCTestCase {
    @MainActor
    fileprivate func makeOutline(_ library: Library) -> LibraryOutline {
      let outline = LibraryOutline(
        library: library, window: makeWindow(width: 300, height: 300)
      )
      settle()
      addTeardownBlock { @MainActor in
        withExtendedLifetime(outline) {}
      }
      return outline
    }
  }
#endif
