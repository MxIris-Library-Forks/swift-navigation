#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import AppKitNavigation

class ContentViewController: XiblessViewController<NSView>, AppKitCaseStudy {
  let caseStudyTitle = "Pages and rows"
  let readMe = """
  A closure returns the view controller for the state, and a part of the window shows it. Type a \
  note and go to the other page and back: each page is as you left it.

  A stack view has a row for each condition. Add, remove and reverse conditions while you type in \
  one of them, and the text and the cursor stay where they are.
  """
  @UIBindable var model = Model()
  private lazy var notesViewController = NotesPageViewController(model: model)
  private lazy var colorViewController = ColorPageViewController(model: model)

  override func viewDidLoad() {
    super.viewDidLoad()

    // MARK: Page

    let pageControl = NSSegmentedControl(
      selection: $model.page.animation(.default), options: Model.Page.allCases, title: \.title
    )
    let pageContainer = NSView()
    pageContainer.heightAnchor.constraint(equalToConstant: 60).isActive = true
    bind(
      content: { [unowned self] in
        switch model.page {
        case .notes: notesViewController
        case .color: colorViewController
        case .none: nil
        }
      },
      in: pageContainer
    )

    // MARK: Rows

    let hintLabel = NSTextField(labelWithString: "All of these have to be true:")
    hintLabel.textColor = .secondaryLabelColor
    let buttonRow = NSStackView(views: [
      makeButton("Add") { [weak self] in
        withAppKitAnimation { self?.model.addCondition() }
      },
      makeButton("Reverse") { [weak self] in
        withAppKitAnimation { self?.model.conditions.reverse() }
      },
    ])
    let rowStack = NSStackView(views: [hintLabel, buttonRow])
    rowStack.orientation = .vertical
    rowStack.alignment = .leading
    rowStack.bind(
      items: { [unowned self] in model.conditions }, after: hintLabel, stretches: true
    ) { [unowned self] condition in
      ConditionRowView(name: $model[nameOf: condition.id]) { [weak self] in
        withAppKitAnimation { self?.model.removeCondition(condition.id) }
      }
    } update: { rowView, condition in
      rowView.lengthLabel.stringValue = "\(condition.name.count) letters"
    }

    addForm(
      [
        FormSection(
          "A page for a state",
          rows: [
            FormRow("Page", accessories: [pageControl]),
            FormRow(content: pageContainer),
          ]
        ),
        FormSection("A row for an element", rows: [FormRow(content: rowStack)]),
      ],
      to: view
    )
  }

  @MainActor
  @Observable
  class Model {
    enum Page: CaseIterable {
      case notes, color, none
      var title: String {
        switch self {
        case .notes: "Notes"
        case .color: "Color"
        case .none: "Nothing"
        }
      }
    }

    struct Condition: Identifiable, Equatable {
      let id: Int
      var name: String
    }

    var page = Page.notes
    var notes = ""
    var color = NSColor.systemOrange
    var conditions = [
      Condition(id: 1, name: "Title is not empty"),
      Condition(id: 2, name: "Year is after 1990"),
    ]
    private var lastIdentifier = 2

    subscript(nameOf id: Int) -> String {
      get { conditions.first { $0.id == id }?.name ?? "" }
      set {
        guard let index = conditions.firstIndex(where: { $0.id == id }) else { return }
        conditions[index].name = newValue
      }
    }

    func addCondition() {
      lastIdentifier += 1
      conditions.append(Condition(id: lastIdentifier, name: "Condition \(lastIdentifier)"))
    }

    func removeCondition(_ id: Int) { conditions.removeAll { $0.id == id } }
  }
}

/// A condition, with a field for its name.
private final class ConditionRowView: NSStackView {
  let lengthLabel = makeValueLabel()

  convenience init(name: UIBinding<String>, onRemove: @escaping () -> Void) {
    let nameField = NSTextField(text: name)
    self.init(views: [nameField])
    addArrangedSubview(lengthLabel)
    addArrangedSubview(makeButton("Remove", action: onRemove))
    // The field takes the width that is left.
    nameField.setContentHuggingPriority(.init(1), for: .horizontal)
    lengthLabel.setContentHuggingPriority(.required, for: .horizontal)
  }
}

/// The page to type a note on.
private final class NotesPageViewController: XiblessViewController<NSView> {
  @UIBindable private var model: ContentViewController.Model

  init(model: ContentViewController.Model) {
    self.model = model
    super.init(nibName: nil, bundle: nil)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    let notesField = NSTextField(text: $model.notes)
    notesField.placeholderString = "A note"
    addCentered(notesField, width: 280)
  }
}

/// The page with a color, and the note that was typed on the other page.
private final class ColorPageViewController: XiblessViewController<NSView> {
  @UIBindable private var model: ContentViewController.Model

  init(model: ContentViewController.Model) {
    self.model = model
    super.init(nibName: nil, bundle: nil)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    let colorWell = NSColorWell(color: $model.color)
    let notesLabel = NSTextField(labelWithString: "")
    addCentered(NSStackView(views: [colorWell, notesLabel]))
    observe { [unowned self] in
      notesLabel.stringValue = model.notes.isEmpty ? "No note yet" : model.notes
      notesLabel.textColor = model.color
    }
  }
}

extension NSViewController {
  fileprivate func addCentered(_ subview: NSView, width: CGFloat? = nil) {
    subview.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(subview)
    NSLayoutConstraint.activate([
      subview.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      subview.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
    if let width {
      subview.widthAnchor.constraint(equalToConstant: width).isActive = true
    }
  }
}

#Preview {
  ContentViewController()
}
#endif
