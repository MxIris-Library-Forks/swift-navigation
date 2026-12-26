#if canImport(AppKit) && !targetEnvironment(macCatalyst) && AppKitPlus
  public import AppKit
  public import AppKitPlus
  public import SwiftNavigation

  extension NSTableView {
    /// Establishes a two-way connection between a binding and the table's selected row, through
    /// the row lookups of an AppKitPlus reorderable diffable data source.
    ///
    /// ```swift
    /// tableView.bind(selection: $model.selectedTrackID, dataSource: dataSource)
    /// ```
    ///
    /// Works as
    /// ``AppKit/NSTableView/bind(selection:row:itemIdentifier:scrollsToSelection:)-(UIBinding<ItemIdentifier?>,_,_,_)``.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - selection: The binding to read from for the selected item, and write to when the
    ///     selection changes.
    ///   - dataSource: The table's reorderable diffable data source.
    ///   - scrollsToSelection: Whether to scroll to an item that the model selects, once it has a
    ///     row. What the user selects does not scroll, nor does an update that keeps the selection.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<SectionIdentifier: Hashable & Sendable, ItemIdentifier: Hashable & Sendable>(
      selection: UIBinding<ItemIdentifier?>,
      dataSource: NSTableViewDiffableReorderableDataSource<SectionIdentifier, ItemIdentifier>,
      scrollsToSelection: Bool = false
    ) -> ObserveToken {
      // NB: Held weakly: the table keeps this binding for as long as it lives, and the data source
      //     may hold on to the table.
      bind(
        selection: selection,
        row: { [weak dataSource] identifier in dataSource?.row(forItemIdentifier: identifier) },
        itemIdentifier: { [weak dataSource] row in dataSource?.itemIdentifier(forRow: row) },
        scrollsToSelection: scrollsToSelection
      )
    }

    /// Establishes a two-way connection between a binding and all the rows the table has selected,
    /// through the row lookups of an AppKitPlus reorderable diffable data source.
    ///
    /// ```swift
    /// tableView.allowsMultipleSelection = true
    /// tableView.bind(selection: $model.selectedTrackIDs, dataSource: dataSource)
    /// ```
    ///
    /// Works as
    /// ``AppKit/NSTableView/bind(selection:row:itemIdentifier:scrollsToSelection:)-(UIBinding<Set<ItemIdentifier>>,_,_,_)``.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - selection: The binding to read from for the selected items, and write to when the
    ///     selection changes.
    ///   - dataSource: The table's reorderable diffable data source.
    ///   - scrollsToSelection: Whether to scroll to an item that the model selects, once it has a
    ///     row. What the user selects does not scroll, nor does an update that keeps the selection.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<SectionIdentifier: Hashable & Sendable, ItemIdentifier: Hashable & Sendable>(
      selection: UIBinding<Set<ItemIdentifier>>,
      dataSource: NSTableViewDiffableReorderableDataSource<SectionIdentifier, ItemIdentifier>,
      scrollsToSelection: Bool = false
    ) -> ObserveToken {
      bind(
        selection: selection,
        row: { [weak dataSource] identifier in dataSource?.row(forItemIdentifier: identifier) },
        itemIdentifier: { [weak dataSource] row in dataSource?.itemIdentifier(forRow: row) },
        scrollsToSelection: scrollsToSelection
      )
    }

    /// Shows a row for each item that a closure returns, and follows the items as they change,
    /// through an AppKitPlus reorderable diffable data source.
    ///
    /// Works as
    /// ``AppKit/NSTableView/bind(items:section:dataSource:animatingDifferences:)-(_,_,NSTableViewDiffableDataSource<SectionIdentifier,Items.Element.ID>,_)``.
    /// Reordering stays the data source's business: change the order of the model's items in its
    /// `reorderingHandlers.didReorder`, and the rows are where they belong already.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - items: A closure that returns the items, each with an identifier of its own.
    ///   - section: The identifier of the one section the data source gets.
    ///   - dataSource: The table's reorderable diffable data source.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<SectionIdentifier: Hashable & Sendable, Items: Collection>(
      items: @escaping () -> Items,
      section: SectionIdentifier,
      dataSource: NSTableViewDiffableReorderableDataSource<SectionIdentifier, Items.Element.ID>,
      animatingDifferences: Bool = false
    ) -> ObserveToken where Items.Element: Identifiable & Equatable, Items.Element.ID: Sendable {
      bind(
        items: items,
        id: \.id,
        section: section,
        dataSource: dataSource,
        animatingDifferences: animatingDifferences
      )
    }

    /// Shows a row for each item that a closure returns, and follows the items as they change,
    /// through an AppKitPlus reorderable diffable data source.
    ///
    /// Works as
    /// ``AppKit/NSTableView/bind(items:section:dataSource:animatingDifferences:)-(_,_,NSTableViewDiffableReorderableDataSource<SectionIdentifier,Items.Element.ID>,_)``,
    /// with a key path to the identifiers.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - items: A closure that returns the items, each with an identifier of its own.
    ///   - id: The key path to an item's identifier.
    ///   - section: The identifier of the one section the data source gets.
    ///   - dataSource: The table's reorderable diffable data source.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<
      SectionIdentifier: Hashable & Sendable, Items: Collection, ItemIdentifier: Hashable & Sendable
    >(
      items: @escaping () -> Items,
      id: KeyPath<Items.Element, ItemIdentifier>,
      section: SectionIdentifier,
      dataSource: NSTableViewDiffableReorderableDataSource<SectionIdentifier, ItemIdentifier>,
      animatingDifferences: Bool = false
    ) -> ObserveToken where Items.Element: Equatable {
      bindItems(
        items,
        id: id,
        section: section,
        dataSource: dataSource,
        contents: .contents(for: dataSource),
        animatingDifferences: animatingDifferences
      )
    }

    fileprivate func bindItems<
      SectionIdentifier: Hashable & Sendable, Items: Collection, ItemIdentifier: Hashable & Sendable
    >(
      _ items: @escaping () -> Items,
      id: KeyPath<Items.Element, ItemIdentifier>,
      section: SectionIdentifier,
      dataSource: NSTableViewDiffableReorderableDataSource<SectionIdentifier, ItemIdentifier>,
      contents: ListContents<ItemIdentifier, Items.Element>,
      animatingDifferences: Bool
    ) -> ObserveToken where Items.Element: Equatable {
      bindItems(
        contents: contents,
        itemIdentifier: { [weak dataSource] row in dataSource?.itemIdentifier(forRow: row) },
        refresh: { [weak self, weak dataSource] identifiers in
          guard let self, let dataSource else { return }
          reloadRows(IndexSet(identifiers.compactMap { dataSource.row(forItemIdentifier: $0) }))
        }
      ) { [weak dataSource] refresh in
        FlatList(
          currentSnapshot: { dataSource?.snapshot() },
          apply: { [weak self] snapshot, style in
            self?.updateItems {
              style.applySnapshot { animatingDifferences in
                dataSource?.apply(
                  snapshot, animatingDifferences: animatingDifferences, completion: nil
                )
              }
            }
          },
          refresh: refresh
        )
        .follow(
          items,
          id: id,
          section: section,
          contents: contents,
          animatingDifferences: animatingDifferences
        )
      }
    }
  }

  extension NSTableViewDiffableReorderableDataSource {
    /// Creates a reorderable diffable data source that shows a row for each item a closure returns,
    /// follows the items as they change, and gives them to the cells.
    ///
    /// Works as AppKit's `NSTableViewDiffableDataSource` with the same parameters.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - tableView: The table to show the items in. It does not hold on to the data source, so
    ///     keep that yourself.
    ///   - items: A closure that returns the items, each with an identifier of its own.
    ///   - section: The identifier of the one section the data source gets.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    ///   - cellProvider: A closure that returns the cell for an item, in a column and a row.
    public convenience init<Items: Collection>(
      tableView: NSTableView,
      items: @escaping () -> Items,
      section: SectionIdentifierType,
      animatingDifferences: Bool = false,
      cellProvider: @escaping (
        _ tableView: NSTableView, _ tableColumn: NSTableColumn, _ row: Int, _ item: Items.Element
      ) -> NSView
    )
    where
      Items.Element: Identifiable & Equatable, Items.Element.ID == ItemIdentifierType
    {
      let contents = ListContents<ItemIdentifierType, Items.Element>()
      self.init(tableView: tableView) { tableView, tableColumn, row, identifier in
        // NB: The table only asks for its cells on the main thread.
        MainActor._assumeIsolated {
          contents[identifier].map { item in cellProvider(tableView, tableColumn, row, item) }
            ?? NSView()
        }
      }
      contents.belong(to: self)
      _ = tableView.bindItems(
        items,
        id: \.id,
        section: section,
        dataSource: self,
        contents: contents,
        animatingDifferences: animatingDifferences
      )
    }
  }

  extension NSOutlineView {
    /// Establishes a two-way connection between a binding and the outline's selected row, through
    /// the row lookups of an AppKitPlus outline diffable data source.
    ///
    /// ```swift
    /// outlineView.bind(selection: $model.selectedEntityID, dataSource: dataSource)
    /// ```
    ///
    /// Works as
    /// ``AppKit/NSTableView/bind(selection:row:itemIdentifier:scrollsToSelection:)-(UIBinding<ItemIdentifier?>,_,_,_)``.
    /// An item inside a collapsed group has no row, so the outline selects nothing for it, and the
    /// identifier stays in the binding; once the group is expanded, the item's row is selected.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - selection: The binding to read from for the selected item, and write to when the
    ///     selection changes.
    ///   - dataSource: The outline's diffable data source.
    ///   - scrollsToSelection: Whether to scroll to an item that the model selects, once it has a
    ///     row. What the user selects does not scroll, nor does an update that keeps the selection.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<ItemIdentifier: Hashable & Sendable>(
      selection: UIBinding<ItemIdentifier?>,
      dataSource: NSOutlineViewDiffableDataSource<ItemIdentifier>,
      scrollsToSelection: Bool = false
    ) -> ObserveToken {
      bind(
        selection: selection,
        row: { [weak dataSource] identifier in
          // NB: AppKitPlus answers -1, not nil, for an item that has no row.
          guard let row = dataSource?.row(forItemIdentifier: identifier), row >= 0 else {
            return nil
          }
          return row
        },
        itemIdentifier: { [weak dataSource] row in dataSource?.itemIdentifier(forRow: row) },
        scrollsToSelection: scrollsToSelection
      )
    }

    /// Establishes a two-way connection between a binding and all the rows the outline has
    /// selected, through the row lookups of an AppKitPlus outline diffable data source.
    ///
    /// ```swift
    /// outlineView.allowsMultipleSelection = true
    /// outlineView.bind(selection: $model.selectedEntityIDs, dataSource: dataSource)
    /// ```
    ///
    /// Works as
    /// ``AppKit/NSTableView/bind(selection:row:itemIdentifier:scrollsToSelection:)-(UIBinding<Set<ItemIdentifier>>,_,_,_)``.
    /// Collapsing a group takes the selected items inside it out of the set. Items the binding is
    /// given while their group is collapsed stay in the set, and are selected once it is expanded.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - selection: The binding to read from for the selected items, and write to when the
    ///     selection changes.
    ///   - dataSource: The outline's diffable data source.
    ///   - scrollsToSelection: Whether to scroll to an item that the model selects, once it has a
    ///     row. What the user selects does not scroll, nor does an update that keeps the selection.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<ItemIdentifier: Hashable & Sendable>(
      selection: UIBinding<Set<ItemIdentifier>>,
      dataSource: NSOutlineViewDiffableDataSource<ItemIdentifier>,
      scrollsToSelection: Bool = false
    ) -> ObserveToken {
      // NB: AppKitPlus answers -1, not nil, for an item that has no row, which the binding takes
      //     for no row as well.
      bind(
        selection: selection,
        row: { [weak dataSource] identifier in dataSource?.row(forItemIdentifier: identifier) },
        itemIdentifier: { [weak dataSource] row in dataSource?.itemIdentifier(forRow: row) },
        scrollsToSelection: scrollsToSelection
      )
    }

    /// Shows the tree of items that a closure returns, and follows it as it changes.
    ///
    /// The closures are read in an observation, so the outline follows whatever they read from an
    /// observable model:
    ///
    /// ```swift
    /// outlineView.bind(
    ///   snapshot: { [unowned self] in
    ///     var snapshot = NSDiffableDataSourceSectionSnapshot<SidebarItem>()
    ///     for group in model.groups {
    ///       snapshot.append([.group(group.id)])
    ///       snapshot.append(group.playlists.map { .playlist($0.id) }, to: .group(group.id))
    ///     }
    ///     return snapshot
    ///   },
    ///   content: { [unowned self] item in model.title(of: item) },
    ///   dataSource: dataSource
    /// )
    /// ```
    ///
    /// `content` returns what the row of an item shows. It is called for each item of the tree, and
    /// a row whose content differs from before is configured again. It can return any value that
    /// tells contents apart, which does not have to be what the cell gets.
    ///
    /// The rows that stay keep their cells, their selection, and the text being edited in them; a
    /// row being edited is configured again once the edit has ended. Only what the closures read
    /// is followed, and not what the cells read.
    ///
    /// The rows change without animating, unless the model is changed inside
    /// ``withAppKitAnimation(_:_:completion:)`` or `animatingDifferences` is `true`. After an
    /// animation, the data source reloads the whole outline, which ends an edit and drops the
    /// selection. A selection that is bound comes back.
    ///
    /// ## Expanded items
    ///
    /// What the user expands and collapses stays that way when the tree changes, and when the outline
    /// is bound again. The snapshot decides for items that are new, and for an item whose expansion
    /// it marks differently than the time before. To have the model know which items are expanded,
    /// bind them with ``AppKit/NSOutlineView/bind(expandedItems:itemIdentifier:)``. The snapshot then
    /// needs no marks: that binding decides for every item.
    ///
    /// The binding looks after everything in the data source, so do not apply snapshots yourself.
    /// To stop following the tree, call ``AppKit/NSTableView/unbindItems()``.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - snapshot: A closure that returns the tree of items.
    ///   - content: A closure that returns what the row of an item shows.
    ///   - dataSource: The outline's diffable data source.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<ItemIdentifier: Hashable & Sendable, Content: Equatable>(
      snapshot: @escaping () -> NSDiffableDataSourceSectionSnapshot<ItemIdentifier>,
      content: @escaping (_ item: ItemIdentifier) -> Content,
      dataSource: NSOutlineViewDiffableDataSource<ItemIdentifier>,
      animatingDifferences: Bool = false
    ) -> ObserveToken {
      let updater = OutlineContentUpdater<ItemIdentifier, Content>(
        outlineView: self, dataSource: dataSource, animatingDifferences: animatingDifferences
      )
      return bindItems(
        contents: updater.contents,
        itemIdentifier: { [weak dataSource] row in dataSource?.itemIdentifier(forRow: row) },
        refresh: { [weak self, weak dataSource] identifiers in
          guard let self, let dataSource else { return }
          // NB: An item inside a collapsed group has the row -1.
          let rows = identifiers.map { dataSource.row(forItemIdentifier: $0) }.filter { $0 >= 0 }
          reloadRows(IndexSet(rows))
        }
      ) { refresh in
        observeRead {
          let snapshot = snapshot()
          let contents = snapshot.items.map { item in (item, content(item)) }
          return (snapshot: snapshot, contents: Dictionary(uniqueKeysWithValues: contents))
        } apply: { tree, transaction in
          let changedItems = updater.update(
            to: tree.snapshot, contents: tree.contents, transaction: transaction
          )
          if !changedItems.isEmpty {
            refresh(changedItems)
          }
        }
      }
    }

    /// Shows the tree of items that a closure returns, and follows it as it changes.
    ///
    /// For items that never change what they show. Works as
    /// ``AppKit/NSOutlineView/bind(snapshot:content:dataSource:animatingDifferences:)`` otherwise.
    ///
    /// Available with the `AppKitPlus` package trait.
    ///
    /// - Parameters:
    ///   - snapshot: A closure that returns the tree of items.
    ///   - dataSource: The outline's diffable data source.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<ItemIdentifier: Hashable & Sendable>(
      snapshot: @escaping () -> NSDiffableDataSourceSectionSnapshot<ItemIdentifier>,
      dataSource: NSOutlineViewDiffableDataSource<ItemIdentifier>,
      animatingDifferences: Bool = false
    ) -> ObserveToken {
      bind(
        snapshot: snapshot,
        content: { _ in true },
        dataSource: dataSource,
        animatingDifferences: animatingDifferences
      )
    }
  }

  /// Brings an outline in step with the trees that a model has it show.
  @MainActor
  private final class OutlineContentUpdater<
    ItemIdentifier: Hashable & Sendable, Content: Equatable
  > {
    typealias Snapshot = NSDiffableDataSourceSectionSnapshot<ItemIdentifier>

    // NB: Both held weakly: the outline keeps the binding, which keeps this.
    private weak var outlineView: NSOutlineView?
    private weak var dataSource: NSOutlineViewDiffableDataSource<ItemIdentifier>?
    private let animatingDifferences: Bool
    let contents: ListContents<ItemIdentifier, Content>
    /// The items that the last tree marked as expanded, or `nil` before the first.
    private var markedItems: Set<ItemIdentifier>?

    init(
      outlineView: NSOutlineView,
      dataSource: NSOutlineViewDiffableDataSource<ItemIdentifier>,
      animatingDifferences: Bool
    ) {
      self.outlineView = outlineView
      self.dataSource = dataSource
      self.animatingDifferences = animatingDifferences
      contents = ListContents()
    }

    /// Shows the tree, and returns the items that were there before and show something else now.
    func update(
      to snapshot: Snapshot, contents newContents: [ItemIdentifier: Content],
      transaction: UITransaction
    ) -> Set<ItemIdentifier> {
      guard let outlineView, let dataSource else { return [] }
      let currentTree = Tree(dataSource.snapshot())
      let changedItems = contents.replace(with: newContents, shownIdentifiers: currentTree.items)
      var tree = Tree(snapshot)
      let markedItems = tree.expandedItems
      tree.expandedItems = expandedItems(
        of: tree, currentTree: currentTree,
        isDecidedByBinding: outlineView.expandedItemsMatcher != nil
      )
      let style = ListUpdateStyle(
        isFirstUpdate: self.markedItems == nil,
        animatingDifferences: animatingDifferences,
        transaction: transaction
      )
      self.markedItems = markedItems
      guard tree != currentTree else { return changedItems }
      var snapshot = snapshot
      snapshot.collapse(Array(markedItems.subtracting(tree.expandedItems)))
      snapshot.expand(Array(tree.expandedItems.subtracting(markedItems)))
      outlineView.updateItems {
        // NB: Unlike AppKit's data sources, this one changes only the rows that differ without
        //     animating too. Animated, it reloads the outline once the animation is over, which
        //     takes the selection and an edit with it.
        if case .animatedDifferences = style {
          dataSource.apply(snapshot, animatingDifferences: true, completion: nil)
        } else {
          dataSource.apply(snapshot, animatingDifferences: false, completion: nil)
        }
      }
      // NB: Only now, since the binding tells items by the rows they are in.
      outlineView.expandedItemsMatcher?.match()
      return changedItems
    }

    /// Decides which items of the new tree are expanded.
    ///
    /// - Parameter isDecidedByBinding: Whether a binding has the last word on it, so that it does not
    ///   matter how the tree marks items the outline has already.
    private func expandedItems(
      of tree: Tree, currentTree: Tree, isDecidedByBinding: Bool
    ) -> Set<ItemIdentifier> {
      tree.parents.filter { item in
        let isMarked = tree.expandedItems.contains(item)
        // NB: Without children, an item had no way to be expanded or collapsed by the user.
        guard currentTree.parents.contains(item) else { return isMarked }
        // NB: There is no telling at first whether the tree marks an item differently than before.
        //     The outline may be bound again, with items the user has collapsed.
        let hasChangedMark = markedItems.map { $0.contains(item) != isMarked } ?? false
        guard isDecidedByBinding || !hasChangedMark else { return isMarked }
        return currentTree.expandedItems.contains(item)
      }
    }

    /// What makes one snapshot show other rows than another.
    private struct Tree: Equatable {
      /// Every item, each before the items inside it.
      let items: [ItemIdentifier]
      let levels: [Int]
      /// The items that have others inside them.
      let parents: Set<ItemIdentifier>
      /// Those of the parents that are expanded.
      var expandedItems: Set<ItemIdentifier>

      init(_ snapshot: Snapshot) {
        items = snapshot.items
        levels = items.map { snapshot.level(of: $0) }
        var parents: Set<ItemIdentifier> = []
        for index in items.indices.dropFirst() where levels[index] > levels[index - 1] {
          parents.insert(items[index - 1])
        }
        self.parents = parents
        expandedItems = parents.intersection(snapshot.expandedItems)
      }
    }
  }
#endif
