#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import AppKitNavigation
import UniformTypeIdentifiers

class KeyboardViewController: XiblessViewController<NSView>, AppKitCaseStudy {
  let caseStudyTitle = "Keyboard and files"
  let readMe = """
  Views run actions for the keys that stand for a command, without a subclass. In the list, Return \
  opens the selected fruit and Delete removes it. In the filter, the arrow keys move the selection \
  of the list, Return opens it as well, and Escape clears the text.

  Files are dropped on a view in the same way. The box takes pictures and leaves out the rest.
  """
  @UIBindable var model = Model()
  private let tableView = NSTableView()
  private var dataSource: NSTableViewDiffableDataSource<Int, String>?

  override func viewDidLoad() {
    super.viewDidLoad()

    // MARK: List

    tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Fruit")))
    tableView.headerView = nil
    tableView.style = .inset
    tableView.backgroundColor = .clear
    tableView.rowHeight = 24
    let dataSource = NSTableViewDiffableDataSource<Int, String>(tableView: tableView) {
      _, _, _, fruit in Self.makeCell(title: fruit)
    }
    self.dataSource = dataSource
    tableView.bind(
      items: { [unowned self] in model.shownFruits }, id: \.self, section: 0, dataSource: dataSource
    )
    tableView.bind(
      selection: $model.selectedFruit, dataSource: dataSource, scrollsToSelection: true
    )
    tableView.onCommand(.submit, isEnabled: { [unowned self] in model.selectedFruit != nil }) {
      [unowned self] in model.openSelectedFruit()
    }
    tableView.onCommand(.delete) { [unowned self] in model.removeSelectedFruit() }

    let filterField = NSSearchField(text: $model.filter)
    filterField.widthAnchor.constraint(equalToConstant: 180).isActive = true
    filterField.onCommand(.moveDown) { [unowned self] in model.moveSelection(by: 1) }
    filterField.onCommand(.moveUp) { [unowned self] in model.moveSelection(by: -1) }
    filterField.onCommand(.submit) { [unowned self] in model.openSelectedFruit() }
    filterField.onCommand(.cancel) { [unowned self] in model.filter = "" }

    // MARK: Files

    let dropBox = NSBox()
    dropBox.boxType = .custom
    dropBox.cornerRadius = 8
    dropBox.heightAnchor.constraint(equalToConstant: 90).isActive = true
    let dropLabel = NSTextField(labelWithString: "Drop pictures here")
    dropLabel.translatesAutoresizingMaskIntoConstraints = false
    dropBox.contentView?.addSubview(dropLabel)
    if let contentView = dropBox.contentView {
      NSLayoutConstraint.activate([
        dropLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
        dropLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
      ])
    }
    dropBox.fileDropDestination(where: Self.isPicture) { [unowned self] urls in
      model.droppedFileNames = urls.map(\.lastPathComponent)
    } isTargeted: { [unowned self] isTargeted in
      model.isDropBoxTargeted = isTargeted
    }

    let openedLabel = makeValueLabel()
    let droppedLabel = makeValueLabel()
    let scrollView = NSScrollView()
    scrollView.documentView = tableView
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false
    scrollView.heightAnchor.constraint(equalToConstant: 150).isActive = true

    addForm(
      [
        FormSection(
          "List",
          rows: [
            FormRow("Filter", accessories: [filterField]),
            FormRow(
              content: scrollView, insets: NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
            ),
            FormRow(
              "Opened",
              accessories: [
                openedLabel,
                makeButton("Restore the List") { [weak self] in self?.model.restoreFruits() },
              ]
            ),
          ]
        ),
        FormSection(
          "Files",
          rows: [
            FormRow(content: dropBox),
            FormRow("Dropped", accessories: [droppedLabel]),
          ]
        ),
      ],
      to: view
    )

    observe { [unowned self] in
      openedLabel.stringValue = model.openedFruit ?? "None"
      droppedLabel.stringValue =
        model.droppedFileNames.isEmpty ? "None" : model.droppedFileNames.joined(separator: ", ")
      dropBox.borderColor = model.isDropBoxTargeted ? .controlAccentColor : .separatorColor
      dropBox.borderWidth = model.isDropBoxTargeted ? 3 : 1
    }
  }

  private static func makeCell(title: String) -> NSView {
    let cell = NSTableCellView()
    let label = NSTextField(labelWithString: title)
    label.translatesAutoresizingMaskIntoConstraints = false
    cell.addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
      label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
    ])
    return cell
  }

  private static func isPicture(_ url: URL) -> Bool {
    UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
  }

  @MainActor
  @Observable
  class Model {
    private static let allFruits = [
      "Apples", "Bananas", "Cherries", "Dates", "Elderberries", "Figs", "Grapes",
    ]

    var filter = ""
    var selectedFruit: String?
    var openedFruit: String?
    var droppedFileNames: [String] = []
    var isDropBoxTargeted = false
    private var fruits = allFruits

    var shownFruits: [String] {
      filter.isEmpty ? fruits : fruits.filter { $0.localizedCaseInsensitiveContains(filter) }
    }

    func moveSelection(by offset: Int) {
      let shownFruits = shownFruits
      guard !shownFruits.isEmpty else { return }
      let index = selectedFruit.flatMap(shownFruits.firstIndex(of:)).map { $0 + offset } ?? 0
      selectedFruit = shownFruits[min(max(index, 0), shownFruits.count - 1)]
    }

    func openSelectedFruit() {
      // The selection stays with a fruit that the filter hides.
      if let selectedFruit, shownFruits.contains(selectedFruit) { openedFruit = selectedFruit }
    }

    func removeSelectedFruit() {
      guard let selectedFruit, let index = shownFruits.firstIndex(of: selectedFruit) else { return }
      fruits.removeAll { $0 == selectedFruit }
      let shownFruits = shownFruits
      self.selectedFruit = shownFruits.isEmpty ? nil : shownFruits[min(index, shownFruits.count - 1)]
    }

    func restoreFruits() { fruits = Self.allFruits }
  }
}

#Preview {
  KeyboardViewController()
}
#endif
