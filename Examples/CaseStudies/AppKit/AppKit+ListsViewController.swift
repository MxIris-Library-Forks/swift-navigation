#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import AppKitNavigation
import AppKitPlus

class ListsViewController: XiblessViewController<NSView>, AppKitCaseStudy {
  let caseStudyTitle = "Lists"
  let readMe = """
  The rows of a table follow an array: give its data source a closure that returns the elements, \
  and rows come, go and move with them. A row whose element changed is configured again, and \
  nothing else about the table is touched. Select a fruit, scroll, and then change the array.

  An outline follows a whole tree in the same way, which takes a data source of AppKitPlus's. What \
  you collapse stays collapsed as the tree changes.

  Changes do not animate unless the model is changed with an animation.
  """
  @UIBindable var model = Model()
  private let tableView = NSTableView()
  private var tableDataSource: AppKit.NSTableViewDiffableDataSource<Int, Fruit.ID>?
  private let outlineView = NSOutlineView()
  private var outlineDataSource: NSOutlineViewDiffableDataSource<ErrandItem>?

  override func viewDidLoad() {
    super.viewDidLoad()

    // MARK: Table

    tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Fruit")))
    let tableDataSource = AppKit.NSTableViewDiffableDataSource(
      tableView: tableView,
      items: { [model] in model.fruits },
      section: 0
    ) { tableView, _, _, fruit in
      CountCell.make(in: tableView, title: fruit.name, count: fruit.count)
    }
    self.tableDataSource = tableDataSource
    tableView.bind(
      selection: $model.selectedFruitIdentifier, dataSource: tableDataSource, scrollsToSelection: true
    )

    // MARK: Outline

    let outlineColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Errand"))
    outlineView.addTableColumn(outlineColumn)
    outlineView.outlineTableColumn = outlineColumn
    let outlineDataSource = NSOutlineViewDiffableDataSource<ErrandItem>(outlineView: outlineView) {
      [model] outlineView, _, _, item in
      let row = model.row(of: item)
      return CountCell.make(in: outlineView, title: row.title, count: row.count)
    }
    self.outlineDataSource = outlineDataSource
    outlineView.bind(
      snapshot: { [model] in
        var snapshot = NSDiffableDataSourceSectionSnapshot<ErrandItem>()
        for list in Model.List.allCases {
          snapshot.append([.list(list)])
          snapshot.append((model.errands[list] ?? []).map(ErrandItem.errand), to: .list(list))
          snapshot.expand([.list(list)])
        }
        return snapshot
      },
      content: { [model] item in model.row(of: item) },
      dataSource: outlineDataSource
    )

    let selectionLabel = makeValueLabel()

    addForm(
      [
        FormSection(
          "Table",
          footer: "Adding one of each changes what the rows show, but not which rows there are.",
          rows: [
            FormRow(
              content: Self.scrollView(containing: tableView, height: 150),
              insets: NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
            ),
            FormRow(
              "Rows",
              accessories: [
                makeButton("Add") { [weak self] in self?.change { $0.addFruit() } },
                makeButton("Remove First") { [weak self] in
                  self?.change { model in
                    if !model.fruits.isEmpty { model.fruits.removeFirst() }
                  }
                },
                makeButton("Shuffle") { [weak self] in self?.change { $0.fruits.shuffle() } },
              ]
            ),
            FormRow(
              "Contents",
              accessories: [
                makeButton("Add One of Each") { [weak self] in
                  self?.change { model in
                    for index in model.fruits.indices { model.fruits[index].count += 1 }
                  }
                }
              ]
            ),
            FormRow("Animate changes", accessories: [NSSwitch(isOn: $model.animatesChanges)]),
            FormRow(
              "Selection",
              accessories: [
                selectionLabel,
                makeButton("Select the Last") { [weak self] in
                  self?.model.selectedFruitIdentifier = self?.model.fruits.last?.id
                },
              ]
            ),
          ]
        ),
        FormSection(
          "Outline",
          rows: [
            FormRow(
              content: Self.scrollView(containing: outlineView, height: 170),
              insets: NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
            ),
            FormRow(
              "Errands",
              accessories: [
                makeButton("Add") { [weak self] in self?.change { $0.addErrand() } },
                makeButton("Finish the First") { [weak self] in
                  self?.change { $0.finishFirstErrand() }
                },
              ]
            ),
          ]
        ),
      ],
      to: view
    )

    observe { [unowned self] in
      let selectedFruit = model.fruits.first { $0.id == model.selectedFruitIdentifier }
      selectionLabel.stringValue = selectedFruit?.name ?? "None"
    }
  }

  /// Changes the model, with an animation if the switch asks for one.
  private func change(_ change: (Model) -> Void) {
    if model.animatesChanges {
      withAppKitAnimation { change(model) }
    } else {
      change(model)
    }
  }

  /// A scroll view, as tall as `height`, showing `tableView` without a header.
  private static func scrollView(containing tableView: NSTableView, height: CGFloat) -> NSScrollView {
    tableView.headerView = nil
    tableView.style = .inset
    tableView.backgroundColor = .clear
    tableView.rowHeight = 24
    let scrollView = NSScrollView()
    scrollView.documentView = tableView
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false
    scrollView.heightAnchor.constraint(equalToConstant: height).isActive = true
    return scrollView
  }

  struct Fruit: Identifiable, Equatable {
    let id: Int
    let name: String
    var count: Int
  }

  @Observable
  class Model {
    enum List: String, CaseIterable {
      case shopping = "Shopping"
      case done = "Done"
    }

    /// What a row of the outline shows.
    struct Row: Equatable {
      var title: String
      var count: Int?
    }

    var fruits = ["Apples", "Bananas", "Cherries", "Dates"].enumerated().map { index, name in
      Fruit(id: index, name: name, count: index + 1)
    }
    var selectedFruitIdentifier: Fruit.ID?
    var animatesChanges = false
    var errands: [List: [String]] = [.shopping: ["Bread", "Coffee", "Milk"]]
    private var addedFruitCount = 0
    private var addedErrandCount = 0

    func addFruit() {
      let names = ["Elderberries", "Figs", "Grapes", "Kiwis", "Lemons", "Mangos"]
      let name = names[addedFruitCount % names.count]
      fruits.append(Fruit(id: 100 + addedFruitCount, name: name, count: 1))
      addedFruitCount += 1
    }

    func addErrand() {
      addedErrandCount += 1
      errands[.shopping, default: []].append("Errand \(addedErrandCount)")
    }

    func finishFirstErrand() {
      guard let errand = errands[.shopping]?.first else { return }
      errands[.shopping]?.removeFirst()
      errands[.done, default: []].append(errand)
    }

    func row(of item: ErrandItem) -> Row {
      switch item {
      case .list(let list): Row(title: list.rawValue, count: errands[list]?.count ?? 0)
      case .errand(let errand): Row(title: errand)
      }
    }
  }

  enum ErrandItem: Hashable, Sendable {
    case list(Model.List)
    case errand(String)
  }
}

/// A title, and a number at the end of the row.
private final class CountCell: NSTableCellView {
  private static let reuseIdentifier = NSUserInterfaceItemIdentifier("Count")
  private let titleLabel = NSTextField(labelWithString: "")
  private let countLabel = makeValueLabel()

  /// A cell for a row of `tableView`, one it has no use for any more if there is any.
  static func make(in tableView: NSTableView, title: String, count: Int?) -> CountCell {
    let cell =
      tableView.makeView(withIdentifier: reuseIdentifier, owner: nil) as? CountCell ?? CountCell()
    cell.titleLabel.stringValue = title
    cell.countLabel.stringValue = count.map(String.init) ?? ""
    return cell
  }

  private init() {
    super.init(frame: .zero)
    identifier = Self.reuseIdentifier
    for label in [titleLabel, countLabel] {
      label.translatesAutoresizingMaskIntoConstraints = false
      addSubview(label)
      label.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
    }
    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
      countLabel.leadingAnchor.constraint(
        greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8
      ),
      countLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}

#Preview {
  ListsViewController()
}
#endif
