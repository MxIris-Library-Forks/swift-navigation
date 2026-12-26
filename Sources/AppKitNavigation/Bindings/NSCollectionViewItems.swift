#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  public import AppKit
  public import SwiftNavigation

  extension NSCollectionView {
    /// Shows an item for each element that a closure returns, and follows the elements as they
    /// change.
    ///
    /// ```swift
    /// collectionView.bind(
    ///   items: { [unowned self] in model.visibleSymbols },
    ///   section: 0,
    ///   dataSource: dataSource
    /// )
    /// ```
    ///
    /// Works as a table's
    /// ``AppKit/NSTableView/bind(items:section:dataSource:animatingDifferences:)-(_,_,NSTableViewDiffableDataSource<SectionIdentifier,Items.Element.ID>,_)``:
    /// the identifiers of the elements decide which items there are, only what the closure reads is
    /// followed, and the items that stay keep their selection and the text being edited in them.
    ///
    /// An element that is not equal to the one that had its identifier before gets a newly made
    /// item, which is all a collection view offers for that. The item is selected again if it was
    /// before.
    ///
    /// Selected items that go away stay in a binding made with one of the `bind(selection:…)`
    /// methods, and are selected again if they come back.
    ///
    /// - Parameters:
    ///   - items: A closure that returns the elements, each with an identifier of its own.
    ///   - section: The identifier of the one section the data source gets.
    ///   - dataSource: The collection view's diffable data source.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<SectionIdentifier, Items: Collection>(
      items: @escaping () -> Items,
      section: SectionIdentifier,
      dataSource: NSCollectionViewDiffableDataSource<SectionIdentifier, Items.Element.ID>,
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

    /// Shows an item for each element that a closure returns, and follows the elements as they
    /// change.
    ///
    /// Works as ``bind(items:section:dataSource:animatingDifferences:)``, with a key path to the
    /// identifiers. For a data source whose identifiers are the elements themselves, that is
    /// `\.self`.
    ///
    /// - Parameters:
    ///   - items: A closure that returns the elements, each with an identifier of its own.
    ///   - id: The key path to an element's identifier.
    ///   - section: The identifier of the one section the data source gets.
    ///   - dataSource: The collection view's diffable data source.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind<SectionIdentifier, Items: Collection, ItemIdentifier>(
      items: @escaping () -> Items,
      id: KeyPath<Items.Element, ItemIdentifier>,
      section: SectionIdentifier,
      dataSource: NSCollectionViewDiffableDataSource<SectionIdentifier, ItemIdentifier>,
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

    /// Stops following the elements given to one of the `bind(items:…)` methods. The items stay as
    /// they are.
    public func unbindItems() {
      removeBinding(to: \NSCollectionView.dataSource)
    }

    fileprivate func bindItems<SectionIdentifier, Items: Collection, ItemIdentifier>(
      _ items: @escaping () -> Items,
      id: KeyPath<Items.Element, ItemIdentifier>,
      section: SectionIdentifier,
      dataSource: NSCollectionViewDiffableDataSource<SectionIdentifier, ItemIdentifier>,
      contents: ListContents<ItemIdentifier, Items.Element>,
      animatingDifferences: Bool
    ) -> ObserveToken where Items.Element: Equatable {
      unbindItems()
      // NB: Both held weakly: the collection view keeps this binding for as long as it lives, and
      //     the data source may hold on to the collection view.
      let deferredRefresh = DeferredRefresh<ItemIdentifier>(
        itemsBeingEdited: { [weak self, weak dataSource] in
          guard
            let self,
            let editedView = appKitNavigationEditedView,
            let item = visibleItems().first(where: { editedView.isDescendant(of: $0.view) }),
            let identifier = indexPath(for: item).flatMap({ dataSource?.itemIdentifier(for: $0) })
          else { return [] }
          return [identifier]
        },
        refresh: { [weak self, weak dataSource] identifiers in
          guard let self, let dataSource else { return }
          reloadItems(identifiers, dataSource: dataSource)
          contents.rowsDidRefresh(identifiers)
        }
      )
      let updates = FlatList(
        currentSnapshot: { [weak dataSource] in dataSource?.snapshot() },
        apply: { [weak self, weak dataSource] snapshot, style in
          // NB: Without a layout, a collection view never gets to the end of an update, and its data
          //     source keeps the items it had. It shows nothing yet that a reload could disturb.
          let style = self?.collectionViewLayout == nil ? .reload : style
          style.applySnapshot { animatingDifferences in
            dataSource?.apply(snapshot, animatingDifferences: animatingDifferences)
          }
        },
        refresh: { identifiers in deferredRefresh(identifiers) }
      )
      .follow(
        items,
        id: id,
        section: section,
        contents: contents,
        animatingDifferences: animatingDifferences
      )
      let token = ObserveToken {
        updates.cancel()
        MainActor.runOnMainThread {
          deferredRefresh.stopWaiting()
        }
      }
      observationTokens[\NSCollectionView.dataSource] = token
      return token
    }

    /// Replaces items by newly made ones, and selects those again that were selected.
    private func reloadItems<SectionIdentifier, ItemIdentifier>(
      _ identifiers: Set<ItemIdentifier>,
      dataSource: NSCollectionViewDiffableDataSource<SectionIdentifier, ItemIdentifier>
    ) {
      var snapshot = dataSource.snapshot()
      // NB: One that waited for an edit to end may be gone by now.
      let identifiers = snapshot.itemIdentifiers.filter(identifiers.contains)
      guard !identifiers.isEmpty else { return }
      snapshot.reloadItems(identifiers)
      let selectedIndexPaths = selectionIndexPaths
      ListUpdateStyle.differences.applySnapshot { animatingDifferences in
        dataSource.apply(snapshot, animatingDifferences: animatingDifferences)
      }
      // NB: A reload takes the items it replaces out of the selection, and tells no one.
      guard selectionIndexPaths != selectedIndexPaths else { return }
      selectionIndexPaths = selectedIndexPaths
      // NB: The new items are made as the collection view lays itself out, and not as selected
      //     ones, even at selected index paths.
      layoutSubtreeIfNeeded()
      for indexPath in indexPathsForVisibleItems() where selectedIndexPaths.contains(indexPath) {
        item(at: indexPath)?.isSelected = true
      }
    }
  }

  extension NSCollectionViewDiffableDataSource {
    /// Creates a diffable data source that shows an item for each element a closure returns,
    /// follows the elements as they change, and gives them to the items.
    ///
    /// ```swift
    /// dataSource = NSCollectionViewDiffableDataSource(
    ///   collectionView: collectionView,
    ///   items: { [unowned self] in model.visibleSymbols },
    ///   section: 0
    /// ) { collectionView, indexPath, symbol in
    ///   let item = collectionView.makeItem(withIdentifier: .symbol, for: indexPath)
    ///   item.textField?.stringValue = symbol.name
    ///   return item
    /// }
    /// ```
    ///
    /// The items follow the elements as described in
    /// ``AppKit/NSCollectionView/bind(items:section:dataSource:animatingDifferences:)``. To stop
    /// that, call the collection view's ``AppKit/NSCollectionView/unbindItems()``.
    ///
    /// - Parameters:
    ///   - collectionView: The collection view to show the elements in. It does not hold on to the
    ///     data source, so keep that yourself.
    ///   - items: A closure that returns the elements, each with an identifier of its own.
    ///   - section: The identifier of the one section the data source gets.
    ///   - animatingDifferences: Whether to animate changes that come without an animation.
    ///   - itemProvider: A closure that returns the item for an element, at an index path.
    @MainActor
    public convenience init<Items: Collection>(
      collectionView: NSCollectionView,
      items: @escaping () -> Items,
      section: SectionIdentifierType,
      animatingDifferences: Bool = false,
      itemProvider: @escaping (
        _ collectionView: NSCollectionView, _ indexPath: IndexPath, _ item: Items.Element
      ) -> NSCollectionViewItem?
    )
    where
      Items.Element: Identifiable & Equatable, Items.Element.ID == ItemIdentifierType
    {
      let contents = ListContents<ItemIdentifierType, Items.Element>()
      self.init(collectionView: collectionView) { collectionView, indexPath, identifier in
        // NB: The collection view only asks for its items on the main thread.
        MainActor._assumeIsolated {
          contents[identifier].flatMap { item in itemProvider(collectionView, indexPath, item) }
        }
      }
      contents.belong(to: self)
      _ = collectionView.bindItems(
        items,
        id: \.id,
        section: section,
        dataSource: self,
        contents: contents,
        animatingDifferences: animatingDifferences
      )
    }
  }
#endif
