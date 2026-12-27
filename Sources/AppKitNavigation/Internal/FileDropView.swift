#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit

  /// A clear view that takes files dropped on the view it is in, behind everything else there.
  ///
  /// AppKit gives a drag to the frontmost view under the pointer that has registered for what is
  /// dragged, and does not go by `hitTest(_:)` for that. So this view gets the drags that nothing in
  /// front of it takes, and none of the clicks.
  final class FileDropView: NSView {
    private let isIncluded: (_ url: URL) -> Bool
    private let isTargetedDidChange: (_ isTargeted: Bool) -> Void
    private let action: (_ urls: [URL]) -> Void
    private weak var host: NSObject?
    /// How many files the drag over the view has that are to be taken.
    private var includedURLCount = 0
    /// The files that were dropped, until the drag is over.
    private var droppedURLs: [URL] = []
    private var isTargeted = false {
      didSet {
        if isTargeted != oldValue { isTargetedDidChange(isTargeted) }
      }
    }

    init(
      isIncluded: @escaping (_ url: URL) -> Bool,
      isTargeted: @escaping (_ isTargeted: Bool) -> Void,
      action: @escaping (_ urls: [URL]) -> Void
    ) {
      self.isIncluded = isIncluded
      self.isTargetedDidChange = isTargeted
      self.action = action
      super.init(frame: .zero)
      autoresizingMask = [.width, .height]
      registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    /// Puts the view behind everything that is in `container`, for the view or window that files
    /// are to be dropped on.
    func attach(to container: NSView, of host: NSObject) {
      self.host = host
      frame = container.bounds
      container.addSubview(self, positioned: .below, relativeTo: nil)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    // MARK: - Dragging

    /// The files of a drag that are to be taken.
    private func includedURLs(of sender: any NSDraggingInfo) -> [URL] {
      let urls = sender.draggingPasteboard.readObjects(
        forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
      )
      return (urls as? [URL] ?? []).filter(isIncluded)
    }

    /// What to tell the source is being done with its files.
    ///
    /// Never a move, after which the source may delete them.
    private func operation(for sender: any NSDraggingInfo) -> NSDragOperation {
      let allowedOperations = sender.draggingSourceOperationMask
      return [.copy, .generic, .link].first(where: allowedOperations.contains) ?? []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
      // NB: Behind a sheet, nothing could be shown for the files.
      includedURLCount = window?.attachedSheet == nil ? includedURLs(of: sender).count : 0
      return draggingUpdated(sender)
    }

    // NB: Without looking at the files again each time the pointer moves. What the source allows is
    //     looked at again, which the keys that the user holds decide as well.
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
      let operation = includedURLCount > 0 ? operation(for: sender) : []
      if !operation.isEmpty { sender.numberOfValidItemsForDrop = includedURLCount }
      isTargeted = !operation.isEmpty
      return operation
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
      forgetDrag()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
      forgetDrag()
    }

    private func forgetDrag() {
      includedURLCount = 0
      isTargeted = false
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
      forgetDrag()
      guard window?.attachedSheet == nil else { return false }
      // NB: What is included may have changed since the files came in.
      droppedURLs = includedURLs(of: sender)
      return !droppedURLs.isEmpty
    }

    // NB: Here rather than above: the dragged image is gone by now, whatever the action takes its
    //     time with, such as an alert that runs modally.
    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
      let urls = droppedURLs
      droppedURLs = []
      if !urls.isEmpty { action(urls) }
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard window == nil, isTargeted else { return }
      // NB: A view that is taken away from under a drag is not told that the drag has left. On the
      //     next turn, because the window may be going away here, together with everything the
      //     app's closure refers to. This view is gone by then as well.
      DispatchQueue.main.async { [weak self] in
        guard let self, self.window == nil else { return }
        self.forgetDrag()
      }
    }

    /// Takes the view away again, and tells the app that a drag over it has left.
    func detach() {
      removeFromSuperview()
      // NB: Without a host, this happens because the host is going away. What the app's closure
      //     refers to may be gone already.
      if host != nil { forgetDrag() }
    }
  }

#endif
