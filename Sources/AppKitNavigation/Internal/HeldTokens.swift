#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit
  import SwiftNavigation

  extension NSObject {
    /// Keeps a token alive for as long as this object lives, for an observation that there may be
    /// any number of. One that takes the place of an earlier one is kept in `observationTokens`.
    @MainActor
    func appKitNavigationHold(_ token: ObserveToken) {
      // NB: A cancelled token still keeps the closures it was made with. An object that is set up
      //     over and over, as a reused cell is, would collect them.
      appKitNavigationHeldTokens.removeAll(where: \.isCancelled)
      appKitNavigationHeldTokens.append(token)
    }

    @MainActor
    private var appKitNavigationHeldTokens: [ObserveToken] {
      get { objc_getAssociatedObject(self, heldTokensKey) as? [ObserveToken] ?? [] }
      set {
        objc_setAssociatedObject(self, heldTokensKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
      }
    }
  }

  @MainActor
  private let heldTokensKey = malloc(1)!

#endif
