#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import AppKitNavigation

class LogViewController: XiblessViewController<NSView>, AppKitCaseStudy {
  let caseStudyTitle = "Live text"
  let readMe = """
  The log stays at its end as lines are added. Scroll back a little and it stops, even while lines \
  keep coming, and the switch goes off. Scroll to the end or turn the switch on to follow it again.

  Only the text that is new is added, so what you have selected in the log stays selected.
  """
  @UIBindable var model = Model()

  override func viewDidLoad() {
    super.viewDidLoad()

    let scrollView = NSTextView.scrollableTextView()
    scrollView.drawsBackground = false
    scrollView.heightAnchor.constraint(equalToConstant: 260).isActive = true
    if let textView = scrollView.documentView as? NSTextView {
      textView.isEditable = false
      textView.drawsBackground = false
      textView.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
      textView.bind(text: { [unowned self] in model.log })
    }
    scrollView.bind(followsEnd: $model.followsEnd)

    task(id: { [unowned self] in model.isWriting }) { [unowned self] in
      while model.isWriting, !Task.isCancelled {
        model.addLine()
        try? await Task.sleep(for: .milliseconds(300))
      }
    }

    let followSwitch = NSSwitch()
    followSwitch.bind(isOn: $model.followsEnd.animation(.default))
    let writeSwitch = NSSwitch()
    writeSwitch.bind(isOn: $model.isWriting)

    addForm(
      [
        FormSection(
          "Log",
          rows: [
            FormRow("Follow the end", accessories: [followSwitch]),
            FormRow("Write lines", accessories: [writeSwitch]),
            FormRow(
              content: scrollView, insets: NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
            ),
            FormRow(
              "Contents",
              accessories: [
                makeButton("Add 50 Lines") { [weak self] in
                  for _ in 0..<50 { self?.model.addLine() }
                },
                makeButton("Clear") { [weak self] in self?.model.log = "" },
              ]
            ),
          ]
        )
      ],
      to: view
    )
  }

  @MainActor
  @Observable
  class Model {
    var followsEnd = true
    var isWriting = false
    var log = ""
    private var lineCount = 0

    init() {
      for _ in 0..<30 { addLine() }
    }

    func addLine() {
      lineCount += 1
      let time = Date.now.formatted(date: .omitted, time: .standard)
      log += "\(time)  Line \(lineCount) of the log\n"
    }
  }
}

#Preview {
  LogViewController()
}
#endif
