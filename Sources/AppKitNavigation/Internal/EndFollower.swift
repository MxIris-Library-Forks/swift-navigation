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
  /// That is not enough while the document keeps growing, as a busy log does. But then the user can
  /// only scroll with a trackpad, a wheel or the scroller, which the scroll view does tell apart.
  @MainActor
  final class EndFollower {
    /// Called when somebody has scrolled away from the end, or back to it.
    var onChange: (_ followsEnd: Bool) -> Void = { _ in }
    private(set) var followsEnd = false
    private weak var scrollView: NSScrollView?
    private var scrollViewObservers: [NotificationObserver] = []
    private var documentObserver: NotificationObserver?
    private var documentViewObservation: NSKeyValueObservation?
    /// Whether the document or the clip view has had another size since the last check. Comparing the
    /// sizes would not do: the height of a table can go up and down again while it animates.
    private var hasSizeChanged = false
    private var lastOffset: CGFloat = 0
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
      ]
      observeDocumentView()
      documentViewObservation = scrollView.observe(\.documentView) { [weak self] _, _ in
        MainActor._assumeIsolated {
          self?.observeDocumentView()
          self?.sizeDidChange()
        }
      }
      settle()
    }

    func stop() {
      scrollViewObservers.forEach { $0.invalidate() }
      documentObserver?.invalidate()
      documentViewObservation?.invalidate()
      scrollView = nil
    }

    /// Goes to the end and stays there, or stays where it is from now on.
    func setFollowsEnd(_ followsEnd: Bool, animation: AppKitAnimation?) {
      guard followsEnd != self.followsEnd else { return }
      self.followsEnd = followsEnd
      if followsEnd {
        scrollToEnd(animation: animation)
      }
      settle()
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
      if followsEnd, !hasScrolledThisTurn {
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
      guard let scrollView, runningAnimationCount == 0 else { return }
      let offset = scrollView.contentView.bounds.minY
      let movement = scrollView.contentView.isFlipped ? offset - lastOffset : lastOffset - offset
      lastOffset = offset
      if followsEnd, movement < 0, !isAtEnd {
        somebodyScrolled()
      }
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
      guard scrollView != nil, runningAnimationCount == 0 else { return }
      if !hasSizeChanged {
        somebodyScrolled()
      } else if followsEnd {
        scrollToEnd(animation: nil)
      }
      settle()
    }

    private func somebodyScrolled() {
      let isAtEnd = isAtEnd
      guard followsEnd != isAtEnd else { return }
      followsEnd = isAtEnd
      onChange(isAtEnd)
    }

    private func settle() {
      hasSizeChanged = false
      lastOffset = scrollView?.contentView.bounds.minY ?? 0
    }

    // MARK: - The end

    /// How far the clip view goes, or `nil` without a document.
    private var endOffset: CGFloat? {
      guard let scrollView, let documentView = scrollView.documentView else { return nil }
      let clipView = scrollView.contentView
      var bounds = clipView.bounds
      let distance = documentView.frame.height + bounds.height
      bounds.origin.y = clipView.isFlipped
        ? documentView.frame.maxY + distance
        : documentView.frame.minY - distance
      return clipView.constrainBoundsRect(bounds).minY
    }

    private var isAtEnd: Bool {
      guard let scrollView, let endOffset else { return true }
      let offset = scrollView.contentView.bounds.minY
      // NB: No more than what rounding may take away. If this were a line or two, a user who scrolls
      //     back slowly while the document grows would be taken to the end again and again.
      let tolerance: CGFloat = 2
      return scrollView.contentView.isFlipped
        ? offset >= endOffset - tolerance
        : offset <= endOffset + tolerance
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
