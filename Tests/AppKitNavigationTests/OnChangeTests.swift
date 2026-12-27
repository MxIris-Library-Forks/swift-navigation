#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import AppKitNavigation
  #if compiler(<6.4)
    // NB: Swift 6.2 treats the model's 'Observable' conformance as public, and a public
    //     conformance needs a public import.
    public import Observation
  #endif
  import XCTest

  /// `onChange` runs its action for a value that has changed, rather than for state that has.
  final class OnChangeTests: XCTestCase {
    @MainActor
    func testTheActionGetsTheOldAndTheNewValueOncePerChange() {
      let model = Model(), owner = NSView()
      var changes: [[Int]] = []
      owner.onChange(of: { model.count }) { changes.append([$0, $1]) }
      settle()
      XCTAssertEqual(changes, [], "The action ran without a change")

      model.count = 1
      settle()
      model.count = 2
      model.count = 3
      settle()

      XCTAssertEqual(changes, [[0, 1], [1, 3]])
    }

    @MainActor
    func testStateThatChangesWithoutTheValueRunsNothing() {
      let model = Model(), owner = NSView()
      var callCount = 0
      owner.onChange(of: { model.count / 10 }) { callCount += 1 }

      model.count = 5
      settle()
      model.count = 5
      settle()
      XCTAssertEqual(callCount, 0)

      model.count = 10
      settle()
      XCTAssertEqual(callCount, 1)
    }

    @MainActor
    func testTheActionRunsAtOnceWhenAskedTo() {
      let model = Model(), owner = NSView()
      model.count = 7
      var changes: [[Int]] = []
      var callCount = 0

      owner.onChange(of: { model.count }, initial: true) { changes.append([$0, $1]) }
      owner.onChange(of: { model.count }, initial: true) { callCount += 1 }
      XCTAssertEqual(changes, [[7, 7]])
      XCTAssertEqual(callCount, 1)

      model.count = 8
      settle()
      XCTAssertEqual(changes, [[7, 7], [7, 8]])
      XCTAssertEqual(callCount, 2)
    }

    // NB: An optional value that is 'nil' at first has been seen all the same.
    @MainActor
    func testAnOptionalValueMayBeginAndEndAsNil() {
      let model = Model(), owner = NSView()
      var changes: [[String?]] = []
      owner.onChange(of: { model.name }) { changes.append([$0, $1]) }

      model.name = "First"
      settle()
      model.name = nil
      settle()

      XCTAssertEqual(changes, [[nil, "First"], ["First", nil]])
    }

    @MainActor
    func testWhatTheActionReadsIsNotFollowed() {
      let model = Model(), owner = NSView()
      var names: [String?] = []
      owner.onChange(of: { model.count }) { names.append(model.name) }
      model.count = 1
      settle()
      XCTAssertEqual(names, [nil])

      model.name = "Read by the action"
      settle()

      XCTAssertEqual(names, [nil], "The action ran for state that only it reads")
    }

    @MainActor
    func testAnActionThatChangesTheValueRunsAgain() {
      let model = Model(), owner = NSView()
      var changes: [[Int]] = []
      owner.onChange(of: { model.count }) {
        changes.append([$0, $1])
        if $1 < 3 { model.count += 1 }
      }

      model.count = 1
      settle()

      XCTAssertTrue(waitUntil { changes.count == 3 }, "\(changes)")
      XCTAssertEqual(changes, [[0, 1], [1, 2], [2, 3]])
    }

    @MainActor
    func testNothingRunsOnceTheTokenIsCancelledOrTheObjectIsGone() {
      let model = Model()
      var callCount = 0
      let owner = NSView()
      let token = owner.onChange(of: { model.count }) { callCount += 1 }
      model.count = 1
      // Cancelled between the change and the run it leads to.
      token.cancel()
      settle()
      XCTAssertEqual(callCount, 0)

      weak var weakOwner: NSObject?
      autoreleasepool {
        let shortLivedOwner = NSObject()
        weakOwner = shortLivedOwner
        shortLivedOwner.onChange(of: { [unowned shortLivedOwner] in
          _ = shortLivedOwner
          return model.count
        }) { callCount += 1 }
      }
      XCTAssertNil(weakOwner, "The observation keeps its object alive")
      model.count = 2
      settle()
      XCTAssertEqual(callCount, 0)
    }
  }

  @MainActor
  @Observable
  private final class Model {
    var count = 0
    var name: String?
  }
#endif
