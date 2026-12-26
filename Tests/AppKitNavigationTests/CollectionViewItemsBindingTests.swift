#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import XCTest

  /// The items of a collection view follow the elements of a model, as the rows of a table do.
  final class CollectionViewItemsBindingTests: XCTestCase {
    @MainActor
    func testItemsFollowTheElements() {
      let model = Palette(["Red", "Green", "Blue"])
      let grid = makeGrid(model)
      XCTAssertEqual(grid.names, ["Red", "Green", "Blue"])

      model.swatches.append(Swatch("Yellow"))
      model.swatches.remove(at: 0)
      settle()
      XCTAssertEqual(grid.names, ["Green", "Blue", "Yellow"])

      model.swatches.swapAt(0, 2)
      model.swatches[1].name = "Navy"
      settle()
      XCTAssertEqual(grid.names, ["Yellow", "Navy", "Green"])

      model.swatches = []
      settle()
      XCTAssertEqual(grid.names, [])
    }

    @MainActor
    func testUpdatesLeaveSelectionEditingAndItemsAlone() throws {
      let model = Palette(["Red", "Green", "Blue", "Yellow"])
      let grid = makeGrid(model)
      grid.select(["Blue"])
      let selectedItem = try XCTUnwrap(grid.item("Blue"))
      let editedItem = try XCTUnwrap(grid.item("Green"))
      grid.window.makeFirstResponder(editedItem.nameField)
      let editor = try XCTUnwrap(grid.window.firstResponder as? NSTextView)

      model.swatches.insert(Swatch("New"), at: 0)
      model.swatches.removeLast()
      settle()

      XCTAssertEqual(grid.names, ["New", "Red", "Green", "Blue"])
      XCTAssertEqual(grid.selectedIdentifiers, ["Blue"])
      XCTAssert(grid.item("Blue") === selectedItem)
      XCTAssert(selectedItem.isSelected)
      XCTAssert(grid.window.firstResponder === editor)

      model.swatches.swapAt(0, 2)
      model.swatches[2].name = "Newer"
      settle()
      XCTAssertEqual(grid.names, ["Green", "Red", "Newer", "Blue"])
      XCTAssert(grid.window.firstResponder === editor)
    }

    @MainActor
    func testAChangedItemStaysSelected() throws {
      let model = Palette(["Red", "Green", "Blue"])
      let grid = makeGrid(model)
      grid.select(["Red", "Green"])
      let unchangedItem = try XCTUnwrap(grid.item("Blue"))

      model.swatches[1].name = "Lime"
      settle()

      XCTAssertEqual(grid.names, ["Red", "Lime", "Blue"])
      XCTAssertEqual(grid.selectedIdentifiers, ["Red", "Green"])
      XCTAssertEqual(grid.item("Green")?.isSelected, true)
      XCTAssert(grid.item("Blue") === unchangedItem)
    }

    @MainActor
    func testAChangedItemStaysSelectedInItsBinding() {
      let model = Palette(["Red", "Green", "Blue"])
      let grid = makeGrid(model)
      grid.view.bind(
        selection: UIBindable(model).selectedIdentifiers, dataSource: grid.dataSource
      )
      model.selectedIdentifiers = ["Green"]
      settle()

      model.swatches[1].name = "Lime"
      settle()
      XCTAssertEqual(model.selectedIdentifiers, ["Green"])
      XCTAssertEqual(grid.item("Green")?.isSelected, true)

      model.swatches.remove(at: 1)
      settle()
      XCTAssertEqual(model.selectedIdentifiers, ["Green"])
      XCTAssertEqual(grid.selectedIdentifiers, [])

      model.swatches.append(Swatch("Green"))
      settle()
      XCTAssertEqual(grid.selectedIdentifiers, ["Green"])
    }

    @MainActor
    func testAnItemBeingEditedWaitsForTheEditToEnd() throws {
      let model = Palette(["Red", "Green"])
      let grid = makeGrid(model)
      grid.window.makeFirstResponder(try XCTUnwrap(grid.item("Green")).nameField)
      let editor = try XCTUnwrap(grid.window.firstResponder as? NSTextView)

      model.swatches[1].name = "Lime"
      settle()
      XCTAssert(grid.window.firstResponder === editor)

      grid.window.makeFirstResponder(nil)
      settle()
      XCTAssertEqual(grid.names, ["Red", "Lime"])
    }

    @MainActor
    func testOnlyChangesMadeWithAnAnimationAnimate() {
      let model = Palette(["Red"])
      let grid = makeGrid(model)
      grid.providerDurations = []

      model.swatches.append(Swatch("Green"))
      settle()
      XCTAssertEqual(grid.providerDurations, [0])

      grid.providerDurations = []
      withAppKitAnimation(.linear(duration: 0.1)) {
        model.swatches.append(Swatch("Blue"))
      }
      settle()
      XCTAssertEqual(grid.providerDurations, [0.1])
      XCTAssertEqual(grid.names, ["Red", "Green", "Blue"])
    }

    @MainActor
    func testBindingADataSourceMadeWithItemsAgainGivesItTheNewElements() {
      let model = Palette(["Red", "Green"])
      let otherModel = Palette(["Green", "Blue"])
      otherModel.swatches[0].name = "Lime"
      let grid = makeGrid(model)

      grid.view.bind(items: { otherModel.swatches }, section: 0, dataSource: grid.dataSource)
      settle()

      XCTAssertEqual(grid.names, ["Lime", "Blue"])
    }

    /// The items are made for the elements the data source was created with.
    @MainActor
    func testElementsOfAnotherTypeReportAnIssue() {
      let collectionView = NSCollectionView()
      let dataSource = NSCollectionViewDiffableDataSource(
        collectionView: collectionView, items: { [Swatch("Red")] }, section: 0
      ) { _, _, _ in NSCollectionViewItem() }

      let options = XCTExpectedFailure.Options()
      options.isStrict = true
      XCTExpectFailure("Elements of another type report an issue", options: options) {
        _ = collectionView.bind(items: { ["Red"] }, id: \.self, section: 0, dataSource: dataSource)
      }
    }

    @MainActor
    func testSeveralElementsWithTheSameIdentifierShowTheFirst() {
      let model = Palette(["Red"])
      let grid = makeGrid(model)

      let options = XCTExpectedFailure.Options()
      options.isStrict = true
      XCTExpectFailure("Elements with the same identifier report an issue", options: options) {
        model.swatches.append(Swatch(id: "Red", name: "Another"))
        settle()
      }

      XCTAssertEqual(grid.names, ["Red"])
    }

    @MainActor
    func testElementsThatAreTheirOwnIdentifiers() {
      @UIBinding var names = ["Red", "Green"]
      let collectionView = NSCollectionView()
      let dataSource = NSCollectionViewDiffableDataSource<Int, String>(
        collectionView: collectionView
      ) { _, _, _ in NSCollectionViewItem() }
      collectionView.bind(items: { names }, id: \.self, section: 0, dataSource: dataSource)
      XCTAssertEqual(dataSource.snapshot().itemIdentifiers, ["Red", "Green"])

      names.removeFirst()
      settle()
      XCTAssertEqual(dataSource.snapshot().itemIdentifiers, ["Green"])

      collectionView.unbindItems()
      names.append("Blue")
      settle()
      XCTAssertEqual(dataSource.snapshot().itemIdentifiers, ["Green"])
    }
  }

  // MARK: - Fixtures

  private struct Swatch: Identifiable, Equatable {
    let id: String
    var name: String

    init(id: String, name: String) {
      self.id = id
      self.name = name
    }

    init(_ name: String) {
      self.init(id: name, name: name)
    }
  }

  @MainActor
  @Observable
  private final class Palette {
    var swatches: [Swatch]
    var selectedIdentifiers: Set<String> = []

    init(_ names: [String]) {
      swatches = names.map { Swatch($0) }
    }
  }

  private final class SwatchItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("Swatch")
    let nameField = NSTextField(string: "")

    override func loadView() {
      nameField.frame = NSRect(x: 0, y: 0, width: 80, height: 22)
      view = NSView(frame: NSRect(x: 0, y: 0, width: 90, height: 30))
      view.addSubview(nameField)
    }
  }

  /// A collection view on screen that shows the swatches of a model.
  @MainActor
  private final class SwatchGrid {
    let window: NSWindow
    let view = NSCollectionView()
    private(set) var dataSource: NSCollectionViewDiffableDataSource<Int, String>!
    /// How long the animation is that each new item is made in.
    var providerDurations: [TimeInterval] = []

    init(model: Palette, window: NSWindow) {
      self.window = window
      let layout = NSCollectionViewFlowLayout()
      layout.itemSize = NSSize(width: 90, height: 30)
      view.collectionViewLayout = layout
      view.isSelectable = true
      view.allowsMultipleSelection = true
      view.register(SwatchItem.self, forItemWithIdentifier: SwatchItem.identifier)
      let scrollView = NSScrollView()
      scrollView.documentView = view
      window.contentView = scrollView
      dataSource = NSCollectionViewDiffableDataSource(
        collectionView: view, items: { model.swatches }, section: 0
      ) { [unowned self] collectionView, indexPath, swatch in
        providerDurations.append(NSAnimationContext.current.duration)
        let item = collectionView.makeItem(withIdentifier: SwatchItem.identifier, for: indexPath)
        (item as? SwatchItem)?.nameField.stringValue = swatch.name
        return item
      }
      window.orderFront(nil)
    }

    var names: [String] {
      dataSource.snapshot().itemIdentifiers.map { item($0)?.nameField.stringValue ?? "-" }
    }

    var selectedIdentifiers: [String] {
      view.selectionIndexPaths.sorted().compactMap { dataSource.itemIdentifier(for: $0) }
    }

    func item(_ identifier: String) -> SwatchItem? {
      dataSource.indexPath(for: identifier).flatMap { view.item(at: $0) } as? SwatchItem
    }

    func select(_ identifiers: [String]) {
      view.selectItems(
        at: Set(identifiers.compactMap { dataSource.indexPath(for: $0) }), scrollPosition: []
      )
    }
  }

  extension XCTestCase {
    @MainActor
    fileprivate func makeGrid(_ model: Palette) -> SwatchGrid {
      let grid = SwatchGrid(model: model, window: makeWindow(width: 420, height: 200))
      settle()
      addTeardownBlock { @MainActor in
        withExtendedLifetime(grid) {}
      }
      return grid
    }
  }
#endif
