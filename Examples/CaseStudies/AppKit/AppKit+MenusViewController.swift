#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import AppKitNavigation

class MenusViewController: XiblessViewController<NSView>, AppKitCaseStudy {
  let caseStudyTitle = "Menus and commands"
  let readMe = """
  A closure fills a menu from the model. It runs again whenever something it reads changes, even \
  while the menu is open: choose "Add One in 2 s", open the menu, and watch.

  A command is enabled for as long as its closure says so, whatever AppKit's own validation would \
  make of it. A spinner follows a closure too, and an open panel hands what you choose to one.
  """
  @UIBindable var model = Model()

  override func viewDidLoad() {
    super.viewDidLoad()

    // MARK: Menu

    let recentButton = NSPopUpButton(frame: .zero, pullsDown: true)
    recentButton.menu = NSMenu { [unowned self] menu in
      // A pull-down button shows its first item as its title.
      menu.addItem(withTitle: "Open Recent", action: nil, keyEquivalent: "")
      for document in model.recentDocuments {
        menu.addItem(
          NSMenuItem(title: document) { [unowned self] _ in model.lastOpenedDocument = document }
        )
      }
      menu.addItem(.separator())
      let clearItem = NSMenuItem(title: "Clear Menu") { [unowned self] _ in
        model.recentDocuments = []
      }
      clearItem.bind(isEnabled: { [unowned self] in !model.recentDocuments.isEmpty })
      menu.addItem(clearItem)
    }

    // MARK: Commands

    let commandsButton = NSPopUpButton(frame: .zero, pullsDown: true)
    let commandsMenu = NSMenu()
    commandsMenu.addItem(withTitle: "File", action: nil, keyEquivalent: "")
    let saveItem = NSMenuItem(title: "Save") { [unowned self] _ in model.savedCount += 1 }
    saveItem.bind(isEnabled: { [unowned self] in model.canSave })
    commandsMenu.addItem(saveItem)
    commandsButton.menu = commandsMenu

    let busyIndicator = NSProgressIndicator()
    busyIndicator.style = .spinning
    busyIndicator.controlSize = .small
    busyIndicator.isDisplayedWhenStopped = false
    busyIndicator.bind(isAnimated: { [unowned self] in model.isBusy })

    modal(isPresented: $model.isChoosingFiles) { [unowned self] in
      let panel = NSOpenPanel(onChooseURLs: { [unowned self] urls in
        model.chosenFiles = urls.map(\.lastPathComponent)
      })
      panel.allowsMultipleSelection = true
      return panel
    }

    let lastOpenedLabel = makeValueLabel()
    let savedLabel = makeValueLabel()
    let filesLabel = makeValueLabel()

    addForm(
      [
        FormSection(
          "Menu",
          rows: [
            FormRow("Recent documents", accessories: [recentButton]),
            FormRow("Last opened", accessories: [lastOpenedLabel]),
            FormRow(
              "Model",
              accessories: [
                makeButton("Add a Document") { [weak self] in self?.model.addDocument() },
                makeButton("Add One in 2 s") { [weak self] in
                  Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    self?.model.addDocument()
                  }
                },
              ]
            ),
          ]
        ),
        FormSection(
          "Commands",
          rows: [
            FormRow("Can save", accessories: [NSSwitch(isOn: $model.canSave)]),
            FormRow("Commands", accessories: [savedLabel, commandsButton]),
            FormRow(
              "Work",
              accessories: [
                busyIndicator,
                makeButton("Work for 2 s") { [weak self] in
                  Task { [weak self] in await self?.model.work() }
                },
              ]
            ),
            FormRow(
              "Files",
              accessories: [
                filesLabel,
                makeButton("Choose Files…") { [weak self] in self?.model.isChoosingFiles = true },
              ]
            ),
          ]
        ),
      ],
      to: view
    )

    observe { [unowned self] in
      lastOpenedLabel.stringValue = model.lastOpenedDocument ?? "None"
      savedLabel.stringValue = model.savedCount == 0 ? "Not saved" : "Saved \(model.savedCount)×"
      filesLabel.stringValue =
        model.chosenFiles.isEmpty ? "None" : model.chosenFiles.joined(separator: ", ")
    }
  }

  @MainActor
  @Observable
  class Model {
    var recentDocuments = ["Budget", "Itinerary"]
    var lastOpenedDocument: String?
    var canSave = false
    var savedCount = 0
    var isChoosingFiles = false
    var chosenFiles: [String] = []
    private var runningTaskCount = 0
    private var addedDocumentCount = 0

    /// Only computed, so there is no binding to it.
    var isBusy: Bool { runningTaskCount > 0 }

    func addDocument() {
      addedDocumentCount += 1
      recentDocuments.insert("Document \(addedDocumentCount)", at: 0)
    }

    func work() async {
      runningTaskCount += 1
      defer { runningTaskCount -= 1 }
      try? await Task.sleep(for: .seconds(2))
    }
  }
}

#Preview {
  MenusViewController()
}
#endif
