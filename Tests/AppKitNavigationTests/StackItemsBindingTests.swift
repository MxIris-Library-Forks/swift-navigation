#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import XCTest

  /// The views in a stack follow the items of a model: each item keeps its view, with the focus and
  /// the text in it, while others come, go and move.
  final class StackItemsBindingTests: XCTestCase {
    // MARK: - Following the items

    @MainActor
    func testViewsFollowTheItems() {
      let model = ConditionList(["a", "b", "c"])
      let stack = makeStack()
      stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      XCTAssertEqual(stack.titles, ["a", "b", "c"])
      let views = stack.view.arrangedSubviews

      model.conditions.append(Condition("d"))
      settle()
      XCTAssertEqual(stack.titles, ["a", "b", "c", "d"])
      XCTAssert(stack.view.arrangedSubviews.starts(with: views))

      model.conditions.remove(at: 1)
      settle()
      XCTAssertEqual(stack.titles, ["a", "c", "d"])
      XCTAssertNil(views[1].superview)

      model.conditions.reverse()
      settle()
      XCTAssertEqual(stack.titles, ["d", "c", "a"])
      XCTAssert(stack.view.arrangedSubviews.last === views[0])

      model.conditions = []
      settle()
      XCTAssertEqual(stack.titles, [])
      XCTAssertEqual(stack.view.subviews, [])
    }

    @MainActor
    func testEditingGoesOnWhileOthersChangeAndTheViewMoves() throws {
      let model = ConditionList(["a", "b", "c"])
      let stack = makeStack()
      stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      let edited = try XCTUnwrap(stack.conditionViews[1])
      stack.window.makeFirstResponder(edited)
      let editor = try XCTUnwrap(stack.window.firstResponder as? NSTextView)
      editor.insertText("typed", replacementRange: editor.selectedRange())
      editor.setSelectedRange(NSRange(location: 1, length: 2))

      model.conditions.insert(Condition("new"), at: 0)
      model.conditions.removeLast()
      settle()
      model.conditions.swapAt(1, 2)
      settle()

      XCTAssertEqual(stack.titles, ["new", "typed", "a"])
      XCTAssert(stack.window.firstResponder === editor)
      XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 2))
    }

    @MainActor
    func testUpdateRunsForNewAndForChangedItems() throws {
      let model = ConditionList(["a", "b"])
      let stack = makeStack()
      let updated = Recorded<[String]>([])
      stack.view.bind(items: { model.conditions }) { _ in ConditionView() } update: { view, condition in
        updated.value.append(condition.title)
        view.stringValue = condition.title
      }
      XCTAssertEqual(updated.value, ["a", "b"])
      let views = stack.view.arrangedSubviews

      model.conditions[1].title = "changed"
      model.conditions.append(Condition("c"))
      settle()

      XCTAssertEqual(updated.value, ["a", "b", "changed", "c"])
      XCTAssertEqual(stack.titles, ["a", "changed", "c"])
      XCTAssert(stack.view.arrangedSubviews.starts(with: views))
    }

    @MainActor
    func testAChangedItemGetsANewViewWithoutUpdate() {
      let model = ConditionList(["a", "b", "c"])
      let stack = makeStack()
      stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      let views = stack.view.arrangedSubviews

      model.conditions[1].title = "changed"
      settle()

      XCTAssertEqual(stack.titles, ["a", "changed", "c"])
      XCTAssert(stack.view.arrangedSubviews[0] === views[0])
      XCTAssert(stack.view.arrangedSubviews[1] !== views[1])
      XCTAssert(stack.view.arrangedSubviews[2] === views[2])
    }

    @MainActor
    func testWhatTheViewsReadIsNotFollowed() {
      let model = ConditionList(["a"])
      let stack = makeStack()
      let readCount = Recorded(0)
      stack.view.bind(items: {
        readCount.value += 1
        return model.conditions
      }) { condition in
        _ = model.decoration
        return ConditionView(condition)
      } update: { _, _ in
        _ = model.decoration
      }

      model.decoration = "changed"
      settle()

      XCTAssertEqual(readCount.value, 1)
    }

    @MainActor
    func testItemsThatAreIdentifiersThemselves() {
      let model = ConditionList(["a", "b"])
      let stack = makeStack()
      stack.view.bind(items: { model.conditions.lazy.map(\.title) }, id: \.self) {
        NSTextField(string: $0)
      }

      model.conditions[0].title = "changed"
      settle()

      XCTAssertEqual(stack.titles, ["changed", "b"])
    }

    @MainActor
    func testItemsWithTheSameIdentifierAreReported() {
      let model = ConditionList(["a", "b"])
      model.conditions.append(Condition("a", title: "again"))
      let stack = makeStack()
      XCTExpectFailure {
        _ = stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      } issueMatcher: {
        $0.compactDescription.contains("several items with the same identifier")
      }
      XCTAssertEqual(stack.titles, ["a", "b"])
    }

    // MARK: - Other views in the stack

    @MainActor
    func testViewsComeAfterThoseInTheStack() {
      let model = ConditionList(["a"])
      let stack = makeStack(["title"])
      stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      stack.view.addArrangedSubview(NSTextField(string: "added"))
      XCTAssertEqual(stack.titles, ["title", "a", "added"])

      model.conditions.append(Condition("b"))
      settle()
      XCTAssertEqual(stack.titles, ["title", "a", "b", "added"])

      model.conditions = []
      settle()
      model.conditions = [Condition("c")]
      settle()
      XCTAssertEqual(stack.titles, ["title", "c", "added"])
    }

    @MainActor
    func testViewsComeAfterAGivenView() {
      let model = ConditionList([])
      let stack = makeStack(["title", "button"])
      stack.view.bind(items: { model.conditions }, after: stack.view.arrangedSubviews[0]) {
        ConditionView($0)
      }
      model.conditions = [Condition("a"), Condition("b")]
      settle()
      XCTAssertEqual(stack.titles, ["title", "a", "b", "button"])

      stack.view.insertArrangedSubview(NSTextField(string: "subtitle"), at: 0)
      model.conditions.removeFirst()
      settle()
      XCTAssertEqual(stack.titles, ["subtitle", "title", "b", "button"])
    }

    @MainActor
    func testViewsKeepTheirPlaceOnceThePrecedingViewIsGone() {
      let model = ConditionList(["a"])
      let stack = makeStack(["first", "second", "button"])
      stack.view.bind(items: { model.conditions }, after: stack.view.arrangedSubviews[1]) {
        ConditionView($0)
      }
      stack.view.arrangedSubviews[1].removeFromSuperview()

      model.conditions.append(Condition("b"))
      settle()
      XCTAssertEqual(stack.titles, ["first", "a", "b", "button"])
    }

    @MainActor
    func testTheirPlaceIsKeptWhileThereAreNoViews() {
      let model = ConditionList(["a"])
      let stack = makeStack(["first", "second", "button"])
      stack.view.bind(items: { model.conditions }, after: stack.view.arrangedSubviews[1]) {
        ConditionView($0)
      }
      model.conditions = []
      settle()
      stack.view.arrangedSubviews[1].removeFromSuperview()

      model.conditions = [Condition("b")]
      settle()
      XCTAssertEqual(stack.titles, ["first", "b", "button"])
    }

    @MainActor
    func testViewsJoinTheGravityAreaOfThePrecedingView() {
      let model = ConditionList(["a"])
      let stack = makeStack()
      let trailing = NSTextField(string: "trailing")
      stack.view.setViews([NSTextField(string: "leading")], in: .leading)
      stack.view.setViews([trailing], in: .trailing)
      stack.view.bind(items: { model.conditions }, after: trailing) { ConditionView($0) }

      model.conditions.append(Condition("b"))
      settle()

      XCTAssertEqual(stack.view.views(in: .leading).count, 1)
      XCTAssertEqual(stack.view.views(in: .trailing).map { ($0 as? NSTextField)?.stringValue }, ["trailing", "a", "b"])
    }

    @MainActor
    func testHiddenViewsAndCustomSpacingStay() {
      let model = ConditionList(["a", "b"])
      let stack = makeStack()
      stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      let views = stack.view.arrangedSubviews
      stack.view.setCustomSpacing(30, after: views[0])
      views[1].isHidden = true
      stack.window.layoutIfNeeded()
      XCTAssertEqual(stack.view.detachedViews, [views[1]])

      model.conditions.append(Condition("c"))
      settle()

      XCTAssertEqual(stack.titles, ["a", "b", "c"])
      XCTAssertEqual(stack.view.detachedViews, [views[1]])
      XCTAssertEqual(stack.view.customSpacing(after: views[0]), 30)
    }

    // MARK: - Stretching

    @MainActor
    func testViewsStretchAcrossTheStack() {
      let model = ConditionList(["a", "b"])
      let stack = makeStack()
      stack.view.edgeInsets = NSEdgeInsets(top: 1, left: 10, bottom: 2, right: 20)
      stack.view.bind(items: { model.conditions }, stretches: true) {
        NSTextField(labelWithString: $0.title)
      }
      stack.window.layoutIfNeeded()
      XCTAssertEqual(stack.view.frame.width, 300)
      XCTAssertEqual(stack.view.arrangedSubviews.map(\.alignmentWidth), [270, 270])

      model.conditions.append(Condition("c"))
      stack.view.edgeInsets.left = 0
      settle()
      stack.window.layoutIfNeeded()
      XCTAssertEqual(stack.view.arrangedSubviews.map(\.alignmentWidth), [280, 280, 280])
    }

    /// The stack takes such a view out of the view hierarchy, where it can't be constrained to it.
    @MainActor
    func testAViewThatIsNotInTheStackAtTheMoment() {
      let model = ConditionList(["a", "b"])
      let stack = makeStack()
      stack.view.detachesHiddenViews = false
      stack.view.bind(items: { model.conditions }, stretches: true) {
        NSTextField(labelWithString: $0.title)
      }
      let view = stack.view.arrangedSubviews[0]
      stack.view.setVisibilityPriority(.notVisible, for: view)
      stack.window.layoutIfNeeded()

      model.conditions.append(Condition("c"))
      settle()
      XCTAssertEqual(stack.titles, ["a", "b", "c"])

      stack.view.setVisibilityPriority(.mustHold, for: view)
      model.conditions.removeLast()
      settle()
      stack.window.layoutIfNeeded()
      XCTAssertEqual(view.alignmentWidth, 300)
    }

    @MainActor
    func testViewsStretchAcrossAHorizontalStack() {
      let model = ConditionList(["a"])
      let stack = makeStack(orientation: .horizontal)
      stack.view.heightAnchor.constraint(equalToConstant: 90).isActive = true
      stack.view.bind(items: { model.conditions }, stretches: true) { _ in NSView() }
      stack.window.layoutIfNeeded()
      XCTAssertEqual(stack.view.arrangedSubviews[0].frame.height, 90)
    }

    // MARK: - Lifetime

    @MainActor
    func testBindingAgainReplacesTheViewsInTheirPlace() {
      let model = ConditionList(["a", "b"])
      let stack = makeStack(["title", "button"])
      stack.view.bind(items: { model.conditions }, after: stack.view.arrangedSubviews[0]) {
        ConditionView($0)
      }
      stack.view.bind(items: { model.conditions.map(\.title) }, id: \.self) {
        NSTextField(string: "new \($0)")
      }
      XCTAssertEqual(stack.titles, ["title", "new a", "new b", "button"])

      model.conditions.removeFirst()
      settle()
      XCTAssertEqual(stack.titles, ["title", "new b", "button"])
    }

    @MainActor
    func testViewsStayOnceNothingIsFollowed() {
      let model = ConditionList(["a"])
      let stack = makeStack()
      stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      stack.view.unbindItems()
      model.conditions.append(Condition("b"))
      settle()
      XCTAssertEqual(stack.titles, ["a"])

      let token = stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      XCTAssertEqual(stack.titles, ["a", "b"])
      token.cancel()
      model.conditions = []
      settle()
      XCTAssertEqual(stack.titles, ["a", "b"])
    }

    @MainActor
    func testTheStackAndItsViewsAreReleased() {
      let model = ConditionList(["a"])
      weak var weakStack: NSStackView?
      weak var weakView: NSView?
      autoreleasepool {
        let stackView = NSStackView()
        stackView.bind(items: { model.conditions }) { ConditionView($0) } update: { [unowned stackView] _, _ in
          _ = stackView.orientation
        }
        (weakStack, weakView) = (stackView, stackView.arrangedSubviews.first)
        XCTAssertNotNil(weakView)
      }
      XCTAssertNil(weakStack)
      XCTAssertNil(weakView)

      model.conditions[0].title = "changed"
      settle()
    }

    // MARK: - Animation

    @MainActor
    func testViewsMoveToTheirPlacesInsideAnAnimation() throws {
      let model = ConditionList(["a", "b"])
      let stack = makeStack()
      stack.window.contentView?.wantsLayer = true
      stack.view.bind(items: { model.conditions }) { ConditionView($0) }
      stack.window.layoutIfNeeded()
      settle()
      let last = stack.view.arrangedSubviews[1]
      let animations = { (view: NSView) in view.layer?.animationKeys() ?? [] }
      XCTAssertEqual(animations(last), [])

      model.conditions.append(Condition("c"))
      settle()
      XCTAssertEqual(animations(last), [])

      withAppKitAnimation(.linear(duration: 5)) {
        model.conditions.insert(Condition("new"), at: 1)
      }
      settle()
      let added = stack.view.arrangedSubviews[1]
      XCTAssertEqual(stack.titles, ["a", "new", "b", "c"])
      // NB: In a view that is not flipped, the first view moves up as the stack grows.
      XCTAssert(!stack.view.arrangedSubviews.filter { $0 !== added }.flatMap(animations).isEmpty)
      let opacity = try XCTUnwrap(added.layer?.presentation()?.opacity)
      XCTAssertLessThan(opacity, 0.5)
      // NB: It appears where it belongs, rather than come from a corner of the stack.
      XCTAssertEqual(animations(added).filter { $0 != "opacity" }, [])
    }

    @MainActor
    func testAViewThatUpdatesToAnotherHeightIsAnimated() {
      let model = ConditionList(["a", "b"])
      let stack = makeStack()
      stack.window.contentView?.wantsLayer = true
      stack.view.bind(items: { model.conditions }) { _ in ConditionView() } update: { view, condition in
        view.stringValue = condition.title
        view.constraints.forEach { $0.isActive = false }
        view.heightAnchor.constraint(equalToConstant: condition.title == "tall" ? 80 : 20).isActive = true
      }
      stack.window.layoutIfNeeded()
      settle()
      let first = stack.view.arrangedSubviews[0]
      XCTAssertEqual(first.frame.height, 20)

      withAppKitAnimation(.linear(duration: 5)) {
        model.conditions[1].title = "tall"
      }
      settle()

      XCTAssertNotNil(first.layer?.animationKeys())
    }

    @MainActor
    func testNewViewsAreOpaqueAfterAnAnimation() throws {
      let model = ConditionList(["a"])
      let stack = makeStack()
      stack.view.bind(items: { model.conditions }) { _ in ConditionView() } update: { view, _ in
        view.alphaValue = 0.75
      }

      withAppKitAnimation(.linear(duration: 0.05)) {
        model.conditions.append(Condition("b"))
      }
      settle()

      let added = try XCTUnwrap(stack.view.arrangedSubviews.last)
      XCTAssert(waitUntil { added.alphaValue == 0.75 })
    }

    // MARK: - Support

    @MainActor
    private func makeStack(
      _ titles: [String] = [], orientation: NSUserInterfaceLayoutOrientation = .vertical
    ) -> ShownStack {
      let host = makeHost()
      let stackView = NSStackView(views: titles.map { NSTextField(string: $0) })
      stackView.orientation = orientation
      stackView.alignment = orientation == .vertical ? .leading : .centerY
      stackView.translatesAutoresizingMaskIntoConstraints = false
      host.viewController.view.addSubview(stackView)
      NSLayoutConstraint.activate([
        stackView.topAnchor.constraint(equalTo: host.viewController.view.topAnchor),
        stackView.leadingAnchor.constraint(equalTo: host.viewController.view.leadingAnchor),
        stackView.widthAnchor.constraint(equalToConstant: 300),
      ])
      host.window.layoutIfNeeded()
      return ShownStack(window: host.window, view: stackView)
    }
  }

  @MainActor
  private struct ShownStack {
    let window: NSWindow
    let view: NSStackView

    var conditionViews: [NSTextField?] {
      view.arrangedSubviews.map { $0 as? NSTextField }
    }

    var titles: [String?] {
      conditionViews.map { $0?.currentEditor()?.string ?? $0?.stringValue }
    }
  }

  private struct Condition: Identifiable, Equatable {
    let id: String
    var title: String

    init(_ id: String, title: String? = nil) {
      self.id = id
      self.title = title ?? id
    }
  }

  @Observable
  @MainActor
  private final class ConditionList {
    var conditions: [Condition]
    var decoration = ""

    init(_ identifiers: [String]) {
      conditions = identifiers.map { Condition($0) }
    }
  }

  private final class ConditionView: NSTextField {
    convenience init(_ condition: Condition) {
      self.init(string: condition.title)
    }
  }

  extension NSView {
    /// The width that constraints are about.
    fileprivate var alignmentWidth: CGFloat {
      alignmentRect(forFrame: frame).width
    }
  }
#endif
