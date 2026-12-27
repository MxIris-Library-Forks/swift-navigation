#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit
  import SwiftNavigation

  /// Keeps a scroll view at the end of its document, until somebody scrolls away from it.
  ///
  /// A scroll view says that it shows another part of its document, but not why. It may be the user,
  /// the app, or AppKit itself: a table corrects the place as it finds out how high its rows are,
  /// and so does a scroll view that gets another size. This goes by the sizes. If the place has
  /// changed once the run loop is done with what it was at, and no size has meanwhile, somebody has
  /// scrolled.
  ///
  /// That is not enough while the document keeps growing, as a busy log does. Then this goes by what
  /// the scroll view reports of a trackpad, a wheel and the scroller, for which it needs no sizes.
  /// Only a key such as Page Up, or a scroll by code, that meets a new line in the same turn of the
  /// run loop is taken for part of the growth.
  @MainActor
  final class EndFollower {
    /// Called when somebody has scrolled away from the end, or back to it.
    var onChange: (_ followsEnd: Bool) -> Void = { _ in }
    /// Whether another value is on its way to ``setFollowsEnd(_:animation:)``. Until it is here,
    /// nothing is scrolled: the app may have asked for the end to be left alone, and have scrolled
    /// somewhere else already.
    let isNewValuePending = LockIsolated(false)
    private(set) var followsEnd = false
    private weak var scrollView: NSScrollView?
    private var scrollViewObservers: [NotificationObserver] = []
    private var documentObserver: NotificationObserver?
    private var keyValueObservations: [NSKeyValueObservation] = []
    /// Whether the document, the clip view or its insets have had another size since the last check.
    /// Comparing the sizes would not do: the height of a table can go up and down again while it
    /// animates.
    private var hasSizeChanged = false
    /// The place at the last check.
    private var settledOffset: CGFloat = 0
    /// The place the user has last scrolled to, or this has.
    private var lastOffset: CGFloat = 0
    /// Where the end was when the user scrolled beyond it. The scroll view bounces back to there,
    /// even if the end is somewhere else by then.
    private var endBeforeBounce: CGFloat?
    /// Whether the scroll view is being scrolled by this.
    private var isScrolling = false
    private var runningAnimationCount = 0
    private var hasScrolledThisTurn = false
    private var isCheckScheduled = false

    init(_ scrollView: NSScrollView) {
      self.scrollView = scrollView
      let clipView = scrollView.contentView
      clipView.postsBoundsChangedNotifications = true
      clipView.postsFrameChangedNotifications = true
      scrollViewObservers = [
        NotificationObserver(name: NSView.boundsDidChangeNotification, object: clipView) {
          [weak self] _ in self?.placeDidChange()
        },
        NotificationObserver(name: NSView.frameDidChangeNotification, object: clipView) {
          [weak self] _ in self?.sizeDidChange()
        },
        NotificationObserver(name: NSScrollView.didLiveScrollNotification, object: scrollView) {
          [weak self] _ in self?.userDidScroll()
        },
        NotificationObserver(name: NSScrollView.didEndLiveScrollNotification, object: scrollView) {
          [weak self] _ in self?.userDidEndScrolling()
        },
      ]
      observeDocumentView()
      keyValueObservations = [
        scrollView.observe(\.documentView) { [weak self] _, _ in
          MainActor._assumeIsolated {
            self?.observeDocumentView()
            self?.sizeDidChange()
          }
        },
        // NB: Neither view changes its frame for these.
        clipView.observe(\.contentInsets) { [weak self] _, _ in
          MainActor._assumeIsolated {
            self?.sizeDidChange()
          }
        },
      ]
      settle()
    }

    func stop() {
      stopAnimation()
      scrollViewObservers.forEach { $0.invalidate() }
      documentObserver?.invalidate()
      keyValueObservations.forEach { $0.invalidate() }
      scrollView = nil
    }

    /// Goes to the end and stays there, or stays where it is from now on.
    func setFollowsEnd(_ followsEnd: Bool, animation: AppKitAnimation?) {
      isNewValuePending.withLock { $0 = false }
      guard followsEnd != self.followsEnd else {
        // NB: The value may be part of something larger that has changed. What has happened to the
        //     scroll view meanwhile was not looked at yet.
        scheduleCheck()
        return
      }
      self.followsEnd = followsEnd
      if followsEnd {
        scrollToEnd(animation: animation)
      } else {
        stopAnimation()
      }
      // NB: A size that has changed in this turn of the run loop is still to be told from somebody
      //     scrolling.
      if hasSizeChanged {
        scheduleCheck()
      } else {
        settle()
      }
    }

    private func observeDocumentView() {
      documentObserver?.invalidate()
      guard let documentView = scrollView?.documentView else { return }
      documentView.postsFrameChangedNotifications = true
      documentObserver = NotificationObserver(
        name: NSView.frameDidChangeNotification, object: documentView
      ) { [weak self] _ in
        self?.sizeDidChange()
      }
    }

    // MARK: - What happens to the scroll view

    private func sizeDidChange() {
      hasSizeChanged = true
      guard !isScrolling else { return }
      // NB: Once per turn of the run loop, the rest is for the check at its end: TextKit 1 may tell
      //     the size of a long text line by line.
      if followsEnd, !hasScrolledThisTurn, !isNewValuePending.withLock({ $0 }) {
        hasScrolledThisTurn = true
        scrollToEnd(animation: nil)
      }
      scheduleCheck()
    }

    private func placeDidChange() {
      guard !isScrolling else { return }
      scheduleCheck()
    }

    private func userDidScroll() {
      guard let scrollView, let endOffset, runningAnimationCount == 0 else { return }
      let offset = scrollView.contentView.bounds.minY
      let movement = distance(from: lastOffset, to: offset)
      // NB: This is all there is to it, so that the check has nothing to find.
      lastOffset = offset
      settledOffset = offset
      if distance(from: endOffset, to: offset) > 0.5 {
        endBeforeBounce = endOffset
      }
      if isAtEnd {
        guard movement > 0 else { return }
      } else {
        guard movement < 0 else { return }
        if let endBeforeBounce, distance(from: endBeforeBounce, to: offset) >= -tolerance { return }
      }
      somebodyScrolled()
    }

    private func userDidEndScrolling() {
      endBeforeBounce = nil
      // NB: The end may have moved on while the scroll view bounced back to where it was.
      hasSizeChanged = true
      scheduleCheck()
    }

    private func scheduleCheck() {
      guard !isCheckScheduled else { return }
      isCheckScheduled = true
      // NB: In the common modes, since the user may hold on to the scroller, or resize the window.
      RunLoop.main.perform(inModes: [.common]) { [weak self] in
        MainActor._assumeIsolated {
          self?.check()
        }
      }
    }

    private func check() {
      isCheckScheduled = false
      hasScrolledThisTurn = false
      // NB: The new value comes with a check of its own.
      guard scrollView != nil, runningAnimationCount == 0, !isNewValuePending.withLock({ $0 })
      else { return }
      if hasSizeChanged {
        if followsEnd {
          scrollToEnd(animation: nil)
        }
      } else if scrollView?.contentView.bounds.minY != settledOffset {
        somebodyScrolled()
      }
      settle()
    }

    private func somebodyScrolled() {
      let isAtEnd = isAtEnd
      guard followsEnd != isAtEnd, !isAllInView else { return }
      followsEnd = isAtEnd
      onChange(isAtEnd)
    }

    private func settle() {
      hasSizeChanged = false
      settledOffset = scrollView?.contentView.bounds.minY ?? 0
      lastOffset = settledOffset
    }

    // MARK: - The end

    /// How far the clip view goes, or `nil` without a document.
    private var endOffset: CGFloat? {
      furthestOffset(towardsEnd: true)
    }

    private func furthestOffset(towardsEnd: Bool) -> CGFloat? {
      guard let scrollView, let documentView = scrollView.documentView else { return nil }
      let clipView = scrollView.contentView
      var bounds = clipView.bounds
      let distance = documentView.frame.height + bounds.height
      bounds.origin.y = clipView.isFlipped == towardsEnd
        ? documentView.frame.maxY + distance
        : documentView.frame.minY - distance
      return clipView.constrainBoundsRect(bounds).minY
    }

    /// Whether there is nowhere to scroll to. A trackpad can still pull at such a document.
    private var isAllInView: Bool {
      guard let startOffset = furthestOffset(towardsEnd: false), let endOffset else { return true }
      return distance(from: startOffset, to: endOffset) < 1
    }

    private var isAtEnd: Bool {
      guard let scrollView, let endOffset else { return true }
      return distance(from: endOffset, to: scrollView.contentView.bounds.minY) >= -tolerance
    }

    /// How far from the end still counts as being there.
    ///
    /// No more than what rounding may take away. If this were a line or two, a user who scrolls back
    /// slowly while the document grows would be taken to the end again and again.
    private var tolerance: CGFloat { 2 }

    /// How far it is from one place to another, towards the end.
    private func distance(from offset: CGFloat, to newOffset: CGFloat) -> CGFloat {
      scrollView?.contentView.isFlipped == false ? offset - newOffset : newOffset - offset
    }

    private func scrollToEnd(animation: AppKitAnimation?) {
      guard let scrollView, runningAnimationCount == 0 else { return }
      let clipView = scrollView.contentView
      finishTextLayout()
      if let animation, scrollView.window != nil {
        guard let endOffset, abs(clipView.bounds.minY - endOffset) > 0.5 else { return }
        runningAnimationCount += 1
        animation.perform {
          clipView.animator().setBoundsOrigin(NSPoint(x: clipView.bounds.minX, y: endOffset))
        } completion: { [weak self] _ in
          MainActor.runOnMainThread {
            self?.animationDidEnd()
          }
        }
        return
      }
      isScrolling = true
      defer { isScrolling = false }
      // NB: Showing the end can move it, since a document may only find out how high its last part
      //     is by then. If it does so later, as a table with automatic row heights may, its size
      //     changes once more, and that is another reason to come here. Laying out the table right
      //     away instead has it jump back and forth while it animates.
      for _ in 0..<5 {
        guard let endOffset, abs(clipView.bounds.minY - endOffset) > 0.5 else { break }
        clipView.scroll(to: NSPoint(x: clipView.bounds.minX, y: endOffset))
        scrollView.reflectScrolledClipView(clipView)
      }
      lastOffset = clipView.bounds.minY
    }

    private func stopAnimation() {
      guard let scrollView, runningAnimationCount > 0 else { return }
      let clipView = scrollView.contentView
      withoutAnimationDuration {
        clipView.animator().setBoundsOrigin(clipView.bounds.origin)
      }
    }

    private func animationDidEnd() {
      runningAnimationCount -= 1
      guard let scrollView, runningAnimationCount == 0 else { return }
      scrollView.reflectScrolledClipView(scrollView.contentView)
      if followsEnd {
        scrollToEnd(animation: nil)
      }
      settle()
    }

    /// Has a text view that uses TextKit 1 lay out its text. Otherwise it does so as it is
    /// scrolled, and its end moves away line by line.
    private func finishTextLayout() {
      // NB: A text view that uses TextKit 2 must not be asked for its layout manager, which has it go
      //     back to TextKit 1.
      guard let textView = scrollView?.documentView as? NSTextView,
        textView.textLayoutManager == nil,
        let layoutManager = textView.layoutManager,
        let textContainer = textView.textContainer
      else { return }
      layoutManager.ensureLayout(for: textContainer)
    }
  }
#endif
