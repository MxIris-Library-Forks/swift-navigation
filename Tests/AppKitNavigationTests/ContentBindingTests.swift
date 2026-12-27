#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  import XCTest

  /// A container shows the view controller that a closure returns, one at a time, and hands over
  /// from one to the next without losing what the user typed.
  final class ContentBindingTests: XCTestCase {
    @MainActor
    func testThePageFollowsTheState() {
      let model = PageModel()
      let host = makePageHost()
      let (first, second) = (Page("first"), Page("second"))
      host.controller.bind(content: { model.page == 0 ? first : model.page == 1 ? second : nil })
      XCTAssertEqual(host.controller.children, [first])
      XCTAssert(first.view.superview === host.view)
      host.window.layoutIfNeeded()
      XCTAssertEqual(first.view.frame, host.view.bounds)

      model.page = 1
      settle()
      XCTAssertEqual(host.controller.children, [second])
      XCTAssertNil(first.view.superview)
      XCTAssertNil(first.parent)
      host.window.setContentSize(NSSize(width: 300, height: 200))
      host.window.layoutIfNeeded()
      XCTAssertEqual(second.view.frame, host.view.bounds)

      model.page = 2
      settle()
      XCTAssertEqual(host.controller.children, [])
      XCTAssertEqual(host.view.subviews, [])

      model.page = 0
      settle()
      XCTAssertEqual(host.controller.children, [first])
      XCTAssertEqual(first.events, ["load", "will appear", "will disappear", "will appear"])
    }

    @MainActor
    func testTheSamePageIsLeftAlone() {
      let model = PageModel()
      let host = makePageHost()
      let page = Page("page")
      host.controller.bind(content: {
        _ = model.page
        return page
      })
      page.events = []

      model.page = 1
      settle()

      XCTAssertEqual(page.events, [])
      XCTAssertEqual(host.controller.children, [page])
    }

    /// The next page may show what is edited in this one, so it must not be loaded any earlier.
    @MainActor
    func testAnEditIsCommittedBeforeTheNextPageLoads() throws {
      let model = PageModel()
      let host = makePageHost()
      let (first, second) = (Page("first"), Page("second"))
      first.onEndEditing = { model.text = $0 }
      let textAsItLoaded = Recorded("")
      second.onLoad = { textAsItLoaded.value = model.text }
      host.controller.bind(content: { model.page == 0 ? first : second })
      host.window.makeFirstResponder(first.field)
      let editor = try XCTUnwrap(host.window.firstResponder as? NSTextView)
      editor.insertText("typed", replacementRange: editor.selectedRange())
      XCTAssertEqual(model.text, "")

      model.page = 1
      settle()

      XCTAssertEqual(model.text, "typed")
      XCTAssertEqual(textAsItLoaded.value, "typed")
      XCTAssertEqual(host.controller.children, [second])
    }

    @MainActor
    func testThePageIsBehindTheOtherSubviews() {
      let model = PageModel()
      let host = makePageHost()
      let banner = NSView()
      host.view.addSubview(banner)
      let (first, second) = (Page("first"), Page("second"))
      host.controller.bind(content: { model.page == 0 ? first : second })
      XCTAssertEqual(host.view.subviews, [first.view, banner])

      model.page = 1
      settle()
      XCTAssertEqual(host.view.subviews, [second.view, banner])
    }

    @MainActor
    func testWhatAPageReadsIsNotFollowed() {
      let model = PageModel()
      let host = makePageHost()
      let page = Page("page")
      page.onLoad = { _ = model.text }
      let readCount = Recorded(0)
      host.controller.bind(content: {
        readCount.value += 1
        return model.page == 0 ? page : nil
      })

      model.text = "changed"
      settle()

      XCTAssertEqual(readCount.value, 1)
    }

    @MainActor
    func testContainersShowTheirOwnPages() {
      let model = PageModel()
      let host = makePageHost()
      let (left, right) = (NSView(), NSView())
      host.view.addSubview(left)
      host.view.addSubview(right)
      let (first, second, third) = (Page("first"), Page("second"), Page("third"))
      host.controller.bind(content: { model.page == 0 ? first : third }, in: left)
      host.controller.bind(content: { second }, in: right)
      XCTAssertEqual(left.subviews, [first.view])
      XCTAssertEqual(right.subviews, [second.view])

      model.page = 1
      settle()
      XCTAssertEqual(left.subviews, [third.view])
      XCTAssertEqual(right.subviews, [second.view])
      XCTAssertEqual(Set(host.controller.children), [second, third])
    }

    /// A page can be in one place at a time, and the state may have it change places.
    @MainActor
    func testAPageCanMoveToAnotherContainer() {
      let model = PageModel()
      let host = makePageHost()
      let (left, right) = (NSView(), NSView())
      host.view.addSubview(left)
      host.view.addSubview(right)
      let page = Page("page")
      host.controller.bind(content: { model.page == 0 ? page : nil }, in: left)
      host.controller.bind(content: { model.page == 1 ? page : nil }, in: right)

      model.page = 1
      settle()
      XCTAssertEqual(left.subviews, [])
      XCTAssertEqual(right.subviews, [page.view])

      model.page = 0
      settle()
      XCTAssertEqual(left.subviews, [page.view])
      XCTAssertEqual(right.subviews, [])
      XCTAssertEqual(host.controller.children, [page])
    }

    @MainActor
    func testBindingAgainReplacesThePage() {
      let model = PageModel()
      let host = makePageHost()
      let (first, second, third) = (Page("first"), Page("second"), Page("third"))
      host.controller.bind(content: { model.page == 0 ? first : third })
      host.controller.bind(content: { second })
      XCTAssertEqual(host.controller.children, [second])

      model.page = 1
      settle()
      XCTAssertEqual(host.controller.children, [second])

      host.controller.unbindContent()
      host.controller.bind(content: { third })
      XCTAssertEqual(host.controller.children, [third])
    }

    @MainActor
    func testThePageStaysOnceNothingIsFollowed() {
      let model = PageModel()
      let host = makePageHost()
      let (first, second) = (Page("first"), Page("second"))
      let token = host.controller.bind(content: { model.page == 0 ? first : second })
      token.cancel()
      model.page = 1
      settle()
      XCTAssertEqual(host.controller.children, [first])

      host.controller.bind(content: { model.page == 0 ? first : second })
      host.controller.unbindContent()
      model.page = 0
      settle()
      XCTAssertEqual(host.controller.children, [second])
    }

    @MainActor
    func testAPageThatTheAppTookAwayComesBack() {
      let model = PageModel()
      let host = makePageHost()
      let page = Page("page")
      host.controller.bind(content: {
        _ = model.page
        return page
      })
      page.view.removeFromSuperview()
      page.removeFromParent()

      model.page = 1
      settle()
      XCTAssertEqual(host.controller.children, [page])
      XCTAssertEqual(host.view.subviews, [page.view])
    }

    @MainActor
    func testTheClosureIsNotCalledOnceTheViewControllerIsGone() {
      let model = PageModel()
      let readCount = Recorded(0)
      let container = NSView()
      weak var weakController: NSViewController?
      weak var weakPage: NSViewController?
      autoreleasepool {
        let controller = makeViewController()
        let page = Page("page")
        controller.view.addSubview(container)
        controller.bind(
          content: { [unowned controller] in
            _ = controller.view
            readCount.value += 1
            return model.page == 0 ? page : nil
          },
          in: container
        )
        (weakController, weakPage) = (controller, page)
      }
      // NB: The page's view is still in the container, which this test keeps.
      container.subviews.forEach { $0.removeFromSuperview() }
      settle()
      XCTAssertNil(weakController)
      XCTAssertNil(weakPage)

      model.page = 1
      settle()
      XCTAssertEqual(readCount.value, 1)
    }

    @MainActor
    func testPagesFadeInsideAnAnimation() throws {
      let model = PageModel()
      let host = makePageHost()
      host.view.wantsLayer = true
      let (first, second) = (Page("first"), Page("second"))
      withAppKitAnimation(.linear(duration: 5)) {
        _ = host.controller.bind(content: { model.page == 0 ? first : second })
      }
      let layer = try XCTUnwrap(host.view.layer)
      func transition() -> CATransition? {
        (layer.animationKeys() ?? []).lazy.compactMap { layer.animation(forKey: $0) as? CATransition }.first
      }
      XCTAssertNil(transition())

      model.page = 1
      settle()
      XCTAssertNil(transition())

      withAppKitAnimation(.linear(duration: 5)) { model.page = 0 }
      settle()
      XCTAssertEqual(transition()?.type, .fade)
      XCTAssertEqual(transition()?.duration, 5)
      XCTAssertEqual(host.controller.children, [first])
    }

    @MainActor
    func testAControllerThatLooksAfterItsChildrenIsReported() {
      let splitViewController = NSSplitViewController()
      _ = splitViewController.view
      XCTExpectFailure {
        _ = splitViewController.bind(content: { Page("page") })
      } issueMatcher: {
        $0.compactDescription.contains("looks after its children itself")
      }
      XCTAssertEqual(splitViewController.children, [])
      XCTAssertEqual(splitViewController.splitViewItems, [])
    }

    // MARK: - Support

    /// A window on screen, with a view controller whose view is empty.
    @MainActor
    private func makePageHost() -> (window: NSWindow, controller: NSViewController, view: NSView) {
      let host = makeHost()
      return (host.window, host.viewController, host.viewController.view)
    }
  }

  @Observable
  @MainActor
  private final class PageModel {
    var page = 0
    var text = ""
  }

  private final class Page: NSViewController, NSTextFieldDelegate {
    let field = NSTextField(string: "")
    var events: [String] = []
    var onLoad: () -> Void = {}
    var onEndEditing: (String) -> Void = { _ in }

    init(_ title: String) {
      super.init(nibName: nil, bundle: nil)
      self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
      events.append("load")
      view = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 60))
      field.frame = NSRect(x: 0, y: 0, width: 80, height: 24)
      field.delegate = self
      view.addSubview(field)
      onLoad()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
      onEndEditing(field.stringValue)
    }

    override func viewWillAppear() {
      super.viewWillAppear()
      events.append("will appear")
    }

    override func viewWillDisappear() {
      super.viewWillDisappear()
      events.append("will disappear")
    }
  }
#endif
