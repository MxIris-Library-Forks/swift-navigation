# ``AppKitNavigation``

Tools for making AppKit navigation simpler, more ergonomic and more precise.

## Overview

AppKitNavigation drives AppKit from observable models. Controls bind to a model's state in both
directions: they show its value and write the user's changes back, and so does the focus of any
view and window. Sheets, modal windows, popovers and windows of their own follow optional state:
they are presented when it gains a value, dismissed when it becomes `nil`, and write `nil` back when
the user dismisses them. Their `onDismiss` closures run once for each presentation, after it has
left the screen, however it ended.

A collection can have a window for each of its elements. Adding an element opens its window, and
closing the window removes the element:

```swift
windows(items: $model.openNotes) { [unowned self] note in
  let windowController = NoteWindowController(note: note)
  windowController.window?.bind(focus: $model.focusedNoteID, equals: note.id)
  return windowController
}
```

An alert takes a line for each button, and shows what a model asks or what has failed. A view
controller waits until its view is on screen, so all of this can be set up in `viewDidLoad`:

```swift
sheet(item: $model.deletionRequest) { [unowned self] request in
  NSAlert(title: "Delete “\(request.name)”?", message: "This can't be undone.") { alert in
    alert.addButton("Delete", role: .destructive) { [unowned self] in model.delete(request) }
    alert.addButton("Cancel", role: .cancel)
  }
}
alert(error: $model.error)
```

### Lists and menus

What a table, a collection view or a menu shows follows a model as well. Give a diffable data source
a closure that returns the items, and rows come, go and move with them. A row whose item changed is
configured again, while the selection, the text being edited and all the other cells are left alone:

```swift
dataSource = NSTableViewDiffableDataSource(
  tableView: tableView,
  items: { [unowned self] in model.visibleTracks },
  section: 0
) { [unowned self] tableView, column, row, track in
  makeCell(for: track, in: tableView)
}
```

A closure fills a menu, and fills it again whenever something it reads changes, even while the menu
is open. A command is enabled for as long as its closure returns `true`:

```swift
statusItem.menu = NSMenu { [unowned self] menu in
  let pauseItem = NSMenuItem(title: "Pause") { [unowned self] _ in model.pause() }
  pauseItem.bind(isEnabled: { [unowned self] in model.isPlaying })
  menu.addItem(pauseItem)
}
```

### Pages, rows and text

A part of a window shows the view controller that a closure returns, and hands over to another one
when the state it reads changes. A stack view has a view for each item of a collection, which stays,
with the text being edited in it, for as long as the item does:

```swift
bind(content: { [unowned self] in
  switch model.section {
  case .tracks: tracksViewController
  case .albums: albumsViewController
  }
})

stackView.bind(items: { [unowned self] in model.conditions }) { [unowned self] condition in
  ConditionView(model: model, id: condition.id)
} update: { view, condition in
  view.titleLabel.stringValue = condition.title
}
```

A text view that only shows a text replaces the part that has changed, so what the user has selected
stays selected. A scroll view stays at the end of a log as it grows, until the user scrolls away:

```swift
logTextView.bind(text: { [unowned self] in model.log })
logScrollView.bind(followsEnd: $model.followsLog)
```

### Tasks and changes

A task runs while a view is on screen, and is cancelled when it no longer is. With an identifier, it
also starts again whenever that has changed. An action for a changed value runs once per change:

```swift
task(id: { [unowned self] in model.query }) { [unowned self] in
  await model.search()
}

onChange(of: { [unowned self] in model.document?.id }) { [unowned self] in
  scrollToTop()
}
```

### Keys and files

Views run actions for the keys that stand for a command, such as Return or Delete, and take files
that the user drops on them. Neither needs a subclass or a delegate:

```swift
tableView.onCommand(.submit) { [unowned self] in model.openSelection() }
tableView.onCommand(.delete) { [unowned self] in model.removeSelection() }

window.fileDropDestination(where: { $0.pathExtension == "trace" }) { [unowned self] urls in
  model.open(urls)
}
```

### Observing from a view or view controller

`observe` called on an object keeps its observation for as long as the object lives, and never
calls the closure again once the object is gone. So the closure can capture the object `unowned`,
which keeps `self` implicit inside it:

```swift
override func viewDidLoad() {
  super.viewDidLoad()

  observe { [unowned self] in
    titleLabel.stringValue = model.title
    saveButton.isEnabled = model.canSave
  }
}
```

This holds as long as only the object keeps the token that `observe` returns, which is the case
when you ignore the token or store it in one of the object's own properties. If you hand the token
to something that can outlive the object, capture the object `weak` instead.

## Additional Resources

- [GitHub Repo](https://github.com/pointfreeco/swift-navigation)
- [Discussions](https://github.com/pointfreeco/swift-navigation/discussions)
- [Point-Free Videos](https://www.pointfree.co/collections/ukit)

## Topics

### Essentials

- <doc:StackNavigationWithAppKitPlus>

### Animations

- ``withAppKitAnimation(_:_:completion:)``
- ``AppKitAnimation``
- ``SwiftNavigation/UIBinding``
- ``SwiftNavigation/UITransaction``

### Xcode previews

- ``NSViewRepresenting``
- ``NSViewControllerRepresenting``

### Binding controls to state

- ``TargetActionProtocol``
- ``AppKit/NSControl``
- ``AppKit/NSView``
- ``AppKit/NSTextField``
- ``AppKitTextSelection``
- ``AppKitCommand``
- ``AppKit/NSButton``
- ``AppKit/NSSwitch``
- ``AppKit/NSSlider``
- ``AppKit/NSStepper``
- ``AppKit/NSDatePicker``
- ``AppKit/NSColorWell``
- ``AppKit/NSPathControl``
- ``AppKit/NSPopUpButton``
- ``AppKit/NSSegmentedControl``
- ``AppKit/NSProgressIndicator``
- ``AppKit/NSTextView``
- ``AppKit/NSScrollView``
- ``AppKit/NSStackView``
- ``AppKit/NSTableView``
- ``AppKit/NSOutlineView``
- ``AppKit/NSCollectionView``
- ``AppKit/NSTableViewDiffableDataSource``
- ``AppKit/NSCollectionViewDiffableDataSource``
- ``AppKit/NSMenu``
- ``AppKit/NSMenuItem``
- ``AppKit/NSGestureRecognizer``
- ``AppKit/NSSplitViewItem``
- ``AppKit/NSTabViewController``
- ``AppKit/NSColorPanel``
- ``AppKit/NSFontManager``
- ``AppKit/NSSavePanel``
- ``AppKit/NSOpenPanel``

### Presenting content from state

- ``WindowBackedContent``
- ``StandaloneWindowContent``
- ``AppKit/NSViewController``
- ``AppKit/NSWindow``
- ``AppKit/NSView``
- ``AppKit/NSToolbarItem``
- ``ObjectiveC/NSObject``
- ``AppKit/NSAlert``
