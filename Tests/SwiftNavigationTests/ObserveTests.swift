import SwiftNavigation
import XCTest

class ObserveTests: XCTestCase {
  #if swift(>=6)
    func testIsolation() async {
      await MainActor.run {
        var count = 0
        let token = SwiftNavigation.observe {
          count = 1
        }
        XCTAssertEqual(count, 1)
        _ = token
      }
    }
  #endif

  #if !os(WASI)
    @MainActor
    func testTokenStorage() async {
      var count = 0
      var tokens: Set<ObserveToken> = []
      observe {
        count += 1
      }
      .store(in: &tokens)
      observe {
        count += 1
      }
      .store(in: &tokens)
      XCTAssertEqual(count, 2)
    }

    // NB: On a thread of its own, so that a lock that is taken twice fails the test, rather than
    //     keep it from ever ending.
    func testTokenCanBeUsedWhileItIsBeingCancelled() {
      let isDone = expectation(description: "The token was cancelled")
      Thread {
        let reference = TokenReference()
        let token = ObserveToken {
          reference.wasCancelled = reference.token?.isCancelled
          reference.token?.cancel()
          reference.cancelCount += 1
        }
        reference.token = token
        token.cancel()
        XCTAssertEqual(reference.wasCancelled, true)
        XCTAssertEqual(reference.cancelCount, 1)
        reference.token = nil
        isDone.fulfill()
      }
      .start()
      wait(for: [isDone], timeout: 5)
    }
  #endif
}

#if !os(WASI)
  /// Only used on one thread.
  private final class TokenReference: @unchecked Sendable {
    var token: ObserveToken?
    var wasCancelled: Bool?
    var cancelCount = 0
  }
#endif
