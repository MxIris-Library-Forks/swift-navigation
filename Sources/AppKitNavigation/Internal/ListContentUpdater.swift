#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit
  import SwiftNavigation

  /// What the items of a list show, by their identifiers.
  ///
  /// A diffable data source only knows identifiers. This holds what goes with them, for the cells
  /// to look up, and to find the rows that show something else after the model has changed.
  @MainActor
  final class ListContents<ItemIdentifier: Hashable, Content: Equatable> {
    private var contents: [ItemIdentifier: Content] = [:]

    subscript(identifier: ItemIdentifier) -> Content? {
      contents[identifier]
    }

    /// Replaces the contents, and returns the identifiers that had others before.
    func replace(with newContents: [ItemIdentifier: Content]) -> Set<ItemIdentifier> {
      var changedIdentifiers: Set<ItemIdentifier> = []
      for (identifier, content) in newContents {
        if let previousContent = contents[identifier], previousContent != content {
          changedIdentifiers.insert(identifier)
        }
      }
      contents = newContents
      return changedIdentifiers
    }
  }

  /// How a list goes from one set of rows to the next.
  enum ListUpdateStyle {
    /// Loads the rows from scratch, which is right for a list that has none yet.
    case reload
    /// Changes the rows that differ, without showing an animation.
    case differences
    /// Animates the differences.
    case animatedDifferences

    init(isFirstUpdate: Bool, animatingDifferences: Bool, transaction: UITransaction) {
      if isFirstUpdate {
        self = .reload
      } else if transaction.appKit.disablesAnimations {
        self = .differences
      } else if animatingDifferences || transaction.appKit.animation != nil {
        self = .animatedDifferences
      } else {
        self = .differences
      }
    }

    /// Applies a snapshot through one of AppKit's diffable data sources, or one derived from them.
    ///
    /// Applied with `animatingDifferences: false`, those reload the whole list: the selection, the
    /// text being edited and every cell are gone afterwards, even if not a single row differs. An
    /// animation of no duration changes just the rows that differ, and looks the same. Measured on
    /// macOS 26.6 and 27.2, for tables and collection views, it takes no longer either.
    @MainActor
    func applySnapshot(_ apply: (_ animatingDifferences: Bool) -> Void) {
      switch self {
      case .reload:
        apply(false)
      case .differences:
        withoutAnimationDuration {
          apply(true)
        }
      case .animatedDifferences:
        apply(true)
      }
    }
  }

  @MainActor
  func withoutAnimationDuration(_ body: () -> Void) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0
      context.allowsImplicitAnimation = false
      body()
    }
  }

  /// The parts of a list that following a collection takes: a table or a collection view, and its
  /// diffable data source.
  struct FlatList<SectionIdentifier: Hashable, ItemIdentifier: Hashable> {
    typealias Snapshot = NSDiffableDataSourceSnapshot<SectionIdentifier, ItemIdentifier>

    /// The snapshot the list shows, or `nil` once the list or its data source is gone.
    let currentSnapshot: @MainActor () -> Snapshot?
    let apply: @MainActor (Snapshot, ListUpdateStyle) -> Void
    /// Shows the present contents of items the list keeps.
    let refresh: @MainActor (Set<ItemIdentifier>) -> Void

    /// Keeps the list in step with the elements that `items` returns.
    ///
    /// - Parameter contents: Receives the elements before the list asks for the cells that show
    ///   them.
    @MainActor
    func follow<Items: Collection>(
      _ items: @escaping () -> Items,
      id: KeyPath<Items.Element, ItemIdentifier>,
      section: SectionIdentifier,
      contents: ListContents<ItemIdentifier, Items.Element>,
      animatingDifferences: Bool
    ) -> ObserveToken where Items.Element: Equatable {
      observeRead {
        // NB: Made into an array here, where it is observed, since a lazy collection only reads the
        //     model as it is gone through.
        Array(items())
      } apply: { elements, transaction in
        guard let currentSnapshot = currentSnapshot() else { return }
        var identifiers: [ItemIdentifier] = []
        identifiers.reserveCapacity(elements.count)
        var newContents: [ItemIdentifier: Items.Element] = [:]
        newContents.reserveCapacity(elements.count)
        var duplicateIdentifiers: [ItemIdentifier] = []
        for element in elements {
          let identifier = element[keyPath: id]
          if newContents[identifier] == nil {
            newContents[identifier] = element
            identifiers.append(identifier)
          } else {
            duplicateIdentifiers.append(identifier)
          }
        }
        if !duplicateIdentifiers.isEmpty {
          reportIssue(
            """
            A list was given several items with the same identifier. It shows the first of them \
            and leaves out the others: \(duplicateIdentifiers.prefix(5).map { "\($0)" }
              .joined(separator: ", ")).
            """
          )
        }
        var changedIdentifiers = contents.replace(with: newContents)
        // NB: Compared with what the data source holds, and not with what it was given last: the
        //     user may have reordered the rows since.
        if currentSnapshot.sectionIdentifiers != [section]
          || currentSnapshot.itemIdentifiers != identifiers
        {
          var snapshot = Snapshot()
          snapshot.appendSections([section])
          snapshot.appendItems(identifiers, toSection: section)
          let style = ListUpdateStyle(
            isFirstUpdate: currentSnapshot.numberOfSections == 0,
            animatingDifferences: animatingDifferences,
            transaction: transaction
          )
          apply(snapshot, style)
          if case .reload = style {
            changedIdentifiers = []
          }
        }
        if !changedIdentifiers.isEmpty {
          refresh(changedIdentifiers)
        }
      }
    }
  }

  /// Shows the present contents of a list's items, except of one that is being edited, which waits
  /// for the edit to end.
  ///
  /// Reloading a row ends the edit in it. If its text field writes every keystroke to the model,
  /// that would be after the first one.
  @MainActor
  final class DeferredRefresh<ItemIdentifier: Hashable> {
    private let editedItem: @MainActor () -> ItemIdentifier?
    private let refresh: @MainActor (Set<ItemIdentifier>) -> Void
    private var waitingItem: ItemIdentifier?
    private var cancelWait: (@MainActor () -> Void)?

    init(
      editedItem: @escaping @MainActor () -> ItemIdentifier?,
      refresh: @escaping @MainActor (Set<ItemIdentifier>) -> Void
    ) {
      self.editedItem = editedItem
      self.refresh = refresh
    }

    func callAsFunction(_ identifiers: Set<ItemIdentifier>) {
      var identifiers = identifiers
      if let editedItem = editedItem(), identifiers.remove(editedItem) != nil {
        waitUntilEditingEnds(in: editedItem)
      }
      if !identifiers.isEmpty {
        refresh(identifiers)
      }
    }

    private func waitUntilEditingEnds(in item: ItemIdentifier) {
      guard waitingItem != item else { return }
      stopWaiting()
      waitingItem = item
      cancelWait = RunLoopWait.until { [weak self] in
        guard let self else { return true }
        return editedItem() != item
      } then: { [weak self] in
        guard let self else { return }
        waitingItem = nil
        cancelWait = nil
        refresh([item])
      }
    }

    func stopWaiting() {
      cancelWait?()
      cancelWait = nil
      waitingItem = nil
    }
  }

  extension NSView {
    /// The view that has the text the user is editing, if it is this view or inside it: the text
    /// field in front of the window's field editor, or a text view.
    var appKitNavigationEditedView: NSView? {
      guard let textView = window?.firstResponder as? NSTextView else { return nil }
      let editedView = textView.isFieldEditor ? textView.delegate as? NSView : textView
      guard let editedView, editedView.isDescendant(of: self) else { return nil }
      return editedView
    }
  }

#endif
