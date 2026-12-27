#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  public import AppKit
  public import SwiftNavigation

  extension NSScrollView {
    /// Establishes a two-way connection between a binding and whether the scroll view stays at the
    /// end of its document.
    ///
    /// Use this for a list or a text that grows at its end, such as a log:
    ///
    /// ```swift
    /// logTextView.bind(text: { [unowned self] in model.log })
    /// logScrollView.bind(followsEnd: $model.followsLog)
    /// ```
    ///
    /// While the value is `true`, the end stays in view as the document grows and as the window
    /// changes its size. Setting it to `true` scrolls to the end, with an animation if that happens
    /// inside ``withAppKitAnimation(_:_:completion:)``.
    ///
    /// When the user scrolls away from the end, `false` is written to the binding, and the scroll
    /// view stays where it is from then on. When they scroll to the end again, `true` is written. The
    /// same goes for scrolling by code, such as to a row that has been selected. If the document may
    /// grow at the same moment, set the value to `false` yourself as you scroll by code, or the end
    /// is brought back.
    ///
    /// The document view can be a table, a collection view, a text view, or any other view whose
    /// frame grows with its content. Only the vertical direction counts.
    ///
    /// A scroll view has one such binding at a time: another one replaces it.
    ///
    /// - Parameter followsEnd: The binding to read from for whether to stay at the end, and write to
    ///   when the user scrolls away from the end or back to it.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind(followsEnd: UIBinding<Bool>) -> ObserveToken {
      unbindFollowsEnd()
      let follower = EndFollower(self)
      follower.onChange = { followsEnd.wrappedValue = $0 }
      let isNewValuePending = follower.isNewValuePending
      let bindingToken = observeRead {
        followsEnd.wrappedValue
      } willChange: {
        isNewValuePending.withLock { $0 = true }
      } apply: { [weak follower] newValue, transaction in
        // NB: As with other bindings, the transaction of the binding itself counts if the change
        //     came without one.
        let appKit = transaction.appKit.animation == nil && !transaction.appKit.disablesAnimations
          ? followsEnd.transaction.appKit
          : transaction.appKit
        follower?.setFollowsEnd(
          newValue, animation: appKit.disablesAnimations ? nil : appKit.animation
        )
      }
      let token = ObserveToken {
        bindingToken.cancel()
        MainActor.runOnMainThread {
          follower.stop()
        }
      }
      observationTokens[\NSScrollView.documentView] = token
      return token
    }

    /// Removes the binding established with ``AppKit/NSScrollView/bind(followsEnd:)``. The scroll
    /// view stays where it is.
    public func unbindFollowsEnd() {
      removeBinding(to: \NSScrollView.documentView)
    }
  }
#endif
