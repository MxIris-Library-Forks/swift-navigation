#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  public import AppKit
  public import SwiftNavigation

  extension NSTableView {
    /// Shows a row for each item that a closure returns, and follows the items as they change.
    ///
    /// The closure is read in an observation, so the rows follow whatever it reads from an
    /// observable model:
    ///
    /// ```swift
    /// tableView.bind(
    ///   items: { [unowned self] in model.visibleTracks },
    ///   section: 0,
    ///   dataSource: dataSource
    /// )
    /// ```
    ///
    /// The identifiers of the items decide which rows there are, and in which order. An item that
    /// is not equal to the one that had its identifier before has its row configured again, and
    /// only that row. The rows that stay keep their cells, their selection, and the text being
    /// edited in them.
    ///
    /// Only what the closure reads is followed, and not what the data source's cells read as they
    /// are configured, so an item should carry everything its row shows. To have the cells given
    /// the items rather than their identifiers, create the data source with its
    /// `init(tableView:items:section:animatingDifferences:cellProvider:)` instead.
    ///
    /// ## Animation
    ///
    /// The rows change without animating, unless the model is changed inside
    /// ``withAppKitAnimation(_:_:completion:)``. Pass `true` for `animatingDifferences` to animate
    /// every change but the first.
    ///
    /// ## Selection
    ///
    /// Bind the selection with one of the `bind(selection:…)` methods. When the items no longer
    /// include a selected one, that does not count as the user deselecting it: a binding of a
    /// single selection keeps its identifier, and its row is selected again if the item comes back.
    /// A binding of a set leaves it out.
    ///
    /// ## Editing
    ///
    /// If an item changes while the user edits text in its row, the row is configured again once
    /// the edit has ended.
    ///
    /// The binding looks after everything in the data source, so do not apply snapshots yourself.
    /// It takes a closure rather than a binding, since the items go one way, from the model to the
    /// table; a data source that lets the user reorder rows reports that by itself.
    ///
    /// - Parameters:
    ///   - items: A closure that returns the items, each with an identifier of its own.
    ///   - section: The identifier of the one section the data source gets.
    ///   - dataSource: The table's diffable data source.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    /// - Returns: A cancel token.
    @available(macOS 11, *)
    @discardableResult
    public func bind<SectionIdentifier, Items: Collection>(
      items: @escaping () -> Items,
      section: SectionIdentifier,
      dataSource: NSTableViewDiffableDataSource<SectionIdentifier, Items.Element.ID>,
      animatingDifferences: Bool = false
    ) -> ObserveToken where Items.Element: Identifiable & Equatable {
      bind(
        items: items,
        id: \.id,
        section: section,
        dataSource: dataSource,
        animatingDifferences: animatingDifferences
      )
    }

    /// Shows a row for each item that a closure returns, and follows the items as they change.
    ///
    /// Works as ``AppKit/NSTableView/bind(items:section:dataSource:animatingDifferences:)-(_,_,NSTableViewDiffableDataSource<SectionIdentifier,Items.Element.ID>,_)``,
    /// with a key path to the identifiers. For a data source whose identifiers are the items
    /// themselves, that is `\.self`.
    ///
    /// - Parameters:
    ///   - items: A closure that returns the items, each with an identifier of its own.
    ///   - id: The key path to an item's identifier.
    ///   - section: The identifier of the one section the data source gets.
    ///   - dataSource: The table's diffable data source.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    /// - Returns: A cancel token.
    @available(macOS 11, *)
    @discardableResult
    public func bind<SectionIdentifier, Items: Collection, ItemIdentifier>(
      items: @escaping () -> Items,
      id: KeyPath<Items.Element, ItemIdentifier>,
      section: SectionIdentifier,
      dataSource: NSTableViewDiffableDataSource<SectionIdentifier, ItemIdentifier>,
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

    /// Stops following the items given to one of the `bind(items:…)` methods, or the snapshot given
    /// to one of an outline's `bind(snapshot:…)`. The rows stay as they are.
    public func unbindItems() {
      removeBinding(to: \NSTableView.dataSource)
    }

    @available(macOS 11, *)
    fileprivate func bindItems<SectionIdentifier, Items: Collection, ItemIdentifier>(
      _ items: @escaping () -> Items,
      id: KeyPath<Items.Element, ItemIdentifier>,
      section: SectionIdentifier,
      dataSource: NSTableViewDiffableDataSource<SectionIdentifier, ItemIdentifier>,
      contents: ListContents<ItemIdentifier, Items.Element>,
      animatingDifferences: Bool
    ) -> ObserveToken where Items.Element: Equatable {
      // NB: Both held weakly: the table keeps this binding for as long as it lives, and the data
      //     source may hold on to the table.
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
                dataSource?.apply(snapshot, animatingDifferences: animatingDifferences)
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

    /// Replaces the binding of the table's rows.
    ///
    /// - Parameters:
    ///   - contents: Keeps what the rows show, and hears of the rows that were refreshed.
    ///   - itemIdentifier: The identifier of the item in a row.
    ///   - refresh: Shows the present contents of items the table keeps.
    ///   - follow: Starts to follow the rows. It gets a `refresh` that leaves the row alone in which
    ///     the user is editing text, until that ends.
    func bindItems<ItemIdentifier: Hashable, Content: Equatable>(
      contents: ListContents<ItemIdentifier, Content>,
      itemIdentifier: @escaping @MainActor (_ row: Int) -> ItemIdentifier?,
      refresh: @escaping @MainActor (Set<ItemIdentifier>) -> Void,
      follow: (_ refresh: @escaping @MainActor (Set<ItemIdentifier>) -> Void) -> ObserveToken
    ) -> ObserveToken {
      unbindItems()
      let deferredRefresh = DeferredRefresh<ItemIdentifier>(
        itemsBeingEdited: { [weak self] in
          guard let self else { return [] }
          return Set(rowsBeingEdited.compactMap(itemIdentifier))
        },
        refresh: { [weak self] identifiers in
          self?.updateItems {
            refresh(identifiers)
          }
          contents.rowsDidRefresh(identifiers)
        }
      )
      let updates = follow { identifiers in deferredRefresh(identifiers) }
      let token = ObserveToken {
        updates.cancel()
        MainActor.runOnMainThread {
          deferredRefresh.stopWaiting()
        }
      }
      observationTokens[\NSTableView.dataSource] = token
      return token
    }

    /// The rows that must not be reloaded while the user is editing text, lest the edit ends.
    ///
    /// That is the row being edited, and one more after that row has moved: until the edit ends,
    /// AppKit goes on to take the cell being edited for that of the row it was in before, and
    /// reloading that one ends the edit as well. Measured on macOS 26.6 and 27.2.
    private var rowsBeingEdited: IndexSet {
      guard let editedView = appKitNavigationEditedView else { return [] }
      // NB: Where the cell is on screen is right in any case.
      let center = NSPoint(x: editedView.bounds.midX, y: editedView.bounds.midY)
      let rows = [row(at: convert(center, from: editedView)), row(for: editedView)]
      return IndexSet(rows.filter { $0 >= 0 })
    }

    /// Asks for the cells of rows again.
    ///
    /// The table hands out the cells that are there already, as long as the data source reuses
    /// cells, and takes others as well. It ends an edit in one of the rows, but leaves the selection
    /// alone.
    func reloadRows(_ rows: IndexSet) {
      guard !rows.isEmpty else { return }
      reloadData(
        forRowIndexes: rows,
        columnIndexes: IndexSet(integersIn: 0..<numberOfColumns)
      )
      // NB: Automatic row heights are measured again on their own.
      let delegateGivesRowHeights =
        self is NSOutlineView
        ? delegate?.responds(to: #selector((any NSOutlineViewDelegate).outlineView(_:heightOfRowByItem:)))
        : delegate?.responds(to: #selector((any NSTableViewDelegate).tableView(_:heightOfRow:)))
      if delegateGivesRowHeights == true {
        withoutAnimationDuration {
          noteHeightOfRows(withIndexesChanged: rows)
        }
      }
    }

    // MARK: - Telling updates from the user's changes

    /// Whether the rows are being changed to match bound items, so that a selected row that goes
    /// away does so because of the model, and not because of the user.
    var isUpdatingItems: Bool {
      objc_getAssociatedObject(self, isUpdatingItemsKey) != nil
    }

    func updateItems(_ update: () -> Void) {
      let wasUpdatingItems = isUpdatingItems
      objc_setAssociatedObject(self, isUpdatingItemsKey, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
      defer {
        if !wasUpdatingItems {
          objc_setAssociatedObject(
            self, isUpdatingItemsKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
          )
        }
      }
      update()
    }
  }

  @available(macOS 11, *)
  extension NSTableViewDiffableDataSource {
    /// Creates a diffable data source that shows a row for each item a closure returns, follows the
    /// items as they change, and gives them to the cells.
    ///
    /// ```swift
    /// dataSource = NSTableViewDiffableDataSource(
    ///   tableView: tableView,
    ///   items: { [unowned self] in model.visibleTracks },
    ///   section: 0
    /// ) { tableView, column, row, track in
    ///   let cell = tableView.makeView(withIdentifier: .track, owner: nil) as! TrackCell
    ///   cell.titleLabel.stringValue = track.title
    ///   return cell
    /// }
    /// ```
    ///
    /// The rows follow the items as described in
    /// ``AppKit/NSTableView/bind(items:section:dataSource:animatingDifferences:)-(_,_,NSTableViewDiffableDataSource<SectionIdentifier,Items.Element.ID>,_)``.
    /// To stop that, call the table's ``AppKit/NSTableView/unbindItems()``.
    ///
    /// - Parameters:
    ///   - tableView: The table to show the items in. It does not hold on to the data source, so
    ///     keep that yourself.
    ///   - items: A closure that returns the items, each with an identifier of its own.
    ///   - section: The identifier of the one section the data source gets.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    ///   - cellProvider: A closure that returns the cell for an item, in a column and a row.
    @MainActor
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

  @MainActor
  private let isUpdatingItemsKey = malloc(1)!
#endif
