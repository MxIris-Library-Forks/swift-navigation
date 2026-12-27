#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import AppKitNavigation

class TasksViewController: XiblessViewController<NSView>, AppKitCaseStudy {
  let caseStudyTitle = "Tasks and changes"
  let readMe = """
  A task runs while a view is on screen: the seconds stop when you go to another case study, or \
  minimize the window, and the task starts again when you are back.

  A task with an identifier also starts again when the identifier has changed. Type quickly, and \
  only the last text is looked up.

  An action for a changed value runs once per change. Setting the same size again is none.
  """
  @UIBindable var model = Model()

  override func viewDidLoad() {
    super.viewDidLoad()

    task { [unowned self] in
      model.startCount += 1
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        if !Task.isCancelled { model.secondsOnScreen += 1 }
      }
    }

    task(id: { [unowned self] in model.query }) { [unowned self] in
      await model.lookUp()
    }

    onChange(of: { [unowned self] in model.size }) { [unowned self] oldSize, newSize in
      model.changes.append("\(oldSize.title) → \(newSize.title)")
    }

    let secondsLabel = makeValueLabel()
    let startsLabel = makeValueLabel()
    let queryField = NSTextField(text: $model.query)
    queryField.placeholderString = "A word"
    queryField.widthAnchor.constraint(equalToConstant: 160).isActive = true
    let lookupIndicator = NSProgressIndicator()
    lookupIndicator.style = .spinning
    lookupIndicator.controlSize = .small
    lookupIndicator.isDisplayedWhenStopped = false
    lookupIndicator.bind(isAnimated: { [unowned self] in model.isLookingUp })
    let resultLabel = makeValueLabel()
    let lookupsLabel = makeValueLabel()
    let sizeControl = NSSegmentedControl(
      selection: $model.size, options: Model.Size.allCases, title: \.title
    )
    let changesLabel = makeWrappingLabel()
    changesLabel.textColor = .secondaryLabelColor

    addForm(
      [
        FormSection(
          "While on screen",
          rows: [
            FormRow("Seconds on screen", accessories: [secondsLabel]),
            FormRow("Times started", accessories: [startsLabel]),
          ]
        ),
        FormSection(
          "Restarted by a value",
          footer: "Each lookup waits a moment first, and is cancelled when the text changes.",
          rows: [
            FormRow("Look up", accessories: [lookupIndicator, queryField]),
            FormRow("Result", accessories: [resultLabel]),
            FormRow("Lookups finished", accessories: [lookupsLabel]),
          ]
        ),
        FormSection(
          "Changes",
          rows: [
            FormRow(
              "Size",
              accessories: [
                makeButton("Set the Same") { [weak self] in
                  guard let self else { return }
                  let size = model.size
                  model.size = size
                },
                sizeControl,
              ]
            ),
            FormRow(content: changesLabel),
          ]
        ),
      ],
      to: view
    )

    observe { [unowned self] in
      secondsLabel.stringValue = "\(model.secondsOnScreen)"
      startsLabel.stringValue = "\(model.startCount)"
    }
    observe { [unowned self] in
      resultLabel.stringValue = model.result ?? "None"
      lookupsLabel.stringValue = "\(model.lookupCount)"
      changesLabel.stringValue =
        model.changes.isEmpty ? "No changes yet." : model.changes.suffix(5).joined(separator: "\n")
    }
  }

  @MainActor
  @Observable
  class Model {
    enum Size: CaseIterable {
      case small, medium, large
      var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
      }
    }

    var secondsOnScreen = 0
    var startCount = 0
    var query = ""
    var result: String?
    var lookupCount = 0
    var isLookingUp = false
    var size = Size.small
    var changes: [String] = []

    /// Pretends to ask a dictionary far away.
    func lookUp() async {
      let query = query
      guard !query.isEmpty else {
        isLookingUp = false
        result = nil
        return
      }
      isLookingUp = true
      try? await Task.sleep(for: .milliseconds(700))
      // The task for the next text is running by now, and shows the spinner.
      guard !Task.isCancelled else { return }
      isLookingUp = false
      lookupCount += 1
      result = "“\(query)” has \(query.count) letters"
    }
  }
}

#Preview {
  TasksViewController()
}
#endif
