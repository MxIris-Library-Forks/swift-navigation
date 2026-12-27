# 0020 - 子页面、堆栈行与只读文本跟着状态走，停在末尾时跟着滚

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-27
- **最后更新**: 2026-12-27
- **所属愿景**: 无
- **关联提案**: [0018](0018-appkit-list-and-menu-contents.md)（列表内容跟着模型走；这里沿用它的 `observeRead`、标识与相等的约定，以及带不带动画的判断）；[0009](0009-appkit-more-control-bindings.md)（`NSTextView` 的双向绑定，只读的绑定与它共用 `unbindText()`）；[0016](0016-appkit-list-and-focus-bindings.md)（它的非目标「滚动位置」仍然不做，这里只管「是不是停在末尾」）；[0019](0019-appkit-alerts-tasks-and-commands.md)（本提案排在它之后）
- **实现分支 / PR**: `appkit-content-rows-and-text`，已合进 `main`
- **配套文档**: 无（用法写在各方法的文档注释、DocC 首页与两个示例页）
- **网页版**: 同目录同名的 `.html`

## 摘要

让四样界面内容直接跟着状态走：一块区域里显示哪个子页面；堆栈视图里有哪些行；只读文本视图里的文字；滚动视图停在末尾时，新内容来了继续停在末尾，用户滚走就不再跟。留下的行、正在编辑的文字、选中和滚动位置都不丢。都是新增，现有调用不用改；顺带修好双向文本绑定的一处崩溃：文字被模型换短之后按 ⌘Z。

## 动机

2026-12-27 重新搜了依赖本库的 11 个项目（范围与 0019 相同）。前几批落地后，还在手写、数量又集中的是这些：

| 手写的代码 | 数量 | 例子 |
|---|---|---|
| 状态变了就移走旧的子控制器、装上新的、四边贴满 | 9 个文件，8 个在 Machina，几乎逐字相同 | `Machina/…/LaunchServicesHub/Library/LibraryBrowserViewController.swift:87`、`LogInspector/Main/LogSplitViewController.swift:86` |
| 堆栈视图的行来自一个数组：整份重建，或自己按标识留住旧行 | 17 个文件 | `LogInspector/Query/QueryBarViewController.swift:103`、`HerdrSidecar/Sidecar/SidecarPanelContentView.swift:503` |
| 其中自己先比一遍，与上次显示的相同就不动 | 11 个文件 | `swift-disassembler/…/DisassemblerReferencesViewController.swift:349` |
| 其中给每一行加「与堆栈同宽」的约束 | 8 个文件 | `LaunchdHubAppKitUI/JobIssueListView.swift:33` |
| 只读文本：先比较再赋值，有的还要存下、恢复滚动位置 | 10 个文件 | `CrashInspector/Reports/ReportDetailViewController.swift:112` |
| 停在末尾时跟着新内容滚，用户滚走就停 | 4 个文件，每处几十行 | `MachXPCInspector/Calls/CallListViewController.swift:348`、`XCOrganizer/XcodeActions/CommandLineLogWindowController.swift:88` |

后两样不只是啰嗦，还容易写错：`textView.string = …` 每次都会丢掉用户的选中；「用户滚走了」要与内容变长、窗口缩放、动画途中区分开，4 处各有一套高度记录和标志位。

## 前期调研

- **现有机制**：
  - `observeRead(_:apply:)`（`Internal/ObservedRead.swift`）只订阅「读」的那一半，`withAppKitAnimation` 的动画会包住 `apply`。
  - 列表的 `bind(items:)`（`Bindings/NSTableViewItems.swift`）已经定下约定：标识决定有哪些行、什么顺序；同一标识的元素不相等才刷新那一行；标识重复就报出来，只留第一个。
  - `NSTextView.bind(text:)`（`Bindings/NSTextView.swift`）是双向的，整份赋值，再把选中范围裁剪回去。
- **AppKitPlus、UIFoundation**：都没有这四样。空状态画面 AppKitPlus 已有（`contentUnavailableConfiguration`）。
- **SwiftUI 的先例**（macOS 27.2 SDK 的 `.swiftinterface`）：`ForEach(_:id:content:)`；`defaultScrollAnchor(_:for:)`，其中 `.sizeChanges` 就是「在末尾就一直在末尾」；`NSViewRepresentable` 把「造视图」和「更新视图」分成两步，造完接着更新一次。
- **小实验**（`/tmp/spikes/ContentAndScrolling`，一次性程序，没有分支；macOS 26.6.2 虚拟机与 macOS 27.2.1 上结论相同）：
  - **小实验：移走正在编辑的页面会怎样** —— 结论：AppKit 在移走之前先结束编辑，文字写进文本框、动作照发，这时视图还在窗口里；文本框拒绝结束编辑时照样移走，没提交的文字丢掉。焦点落到窗口上。所以不用自己先收尾。证据：`Pages` 1、3、6，`end editing a “X”, window true` 在 `willDisappear` 之前。
  - **小实验：先移走还是先装上** —— 结论：先移走，新页面加载时旧页面的文字已经写回模型；先装上则相反。证据：`Pages` 1、4 的调用顺序。
  - **小实验：换页的淡入淡出** —— 结论：给容器的图层加一个 `CATransition`，视图当场换好，画面在两者之间渐变，中途再换也不用收拾。`transition(from:to:options:)` 则在动画结束前两个页面都在，焦点还留在旧页面里。证据：`Fades` 2，截图中心的颜色由红渐变为蓝；`Pages` 5。
  - **小实验：`setViews(_:in:)` 换一批行时，留下的行会不会受影响** —— 结论：不会。留下的、挪了位置的行，焦点、正在编辑的文字、选中、与堆栈之间的约束、自定义间距都还在。证据：`Stacks` 1、6、7。
  - **小实验：怎样让行与堆栈同宽** —— 结论：`alignment = .width` 不行，标签反而靠到了右边；只能给每行加约束。证据：`Stacks` 5。
  - **小实验：行进出能不能带动画** —— 结论：能。在允许隐式动画的动画组里换行、再排一次版，其余的行滑到新位置，堆栈的高度跟着变。用 `animator().isHidden` 则是等时间到了直接跳过去。证据：`Moves` 1、3。
  - **小实验：改文本怎样不丢选中** —— 结论：`string =` 把选中挪到末尾；只改文本存储里不同的那一段，前后的选中都跟着走，滚动位置不动，也不发「文字变了」的通知。选中范围里面被改时会塌成一个点，要自己算回来。空的文本视图里直接往存储写字会丢字体，要带上 `typingAttributes`。证据：`Texts` 1–4。
  - **小实验：带属性的文本能不能与存储直接比** —— 结论：不能。旧排版引擎（TextKit 1）会给缺字的地方换字体，存进去就不相等了，要留一份上次给的。证据：`Texts` 5。
  - **小实验：怎样分清用户在滚和内容变长** —— 结论：看尺寸。等这一轮 run loop 忙完再看，内容与可见区域的尺寸都没变过、位置却变了，就是有人滚的。当场判断会错：自动行高的表格滚过去才量出行高，途中自己挪位置。证据：`Follow`（当场判断，自动行高时停不到底并误判）对 `FollowTables`（延后判断，48 步全对）。
  - **小实验：日志一直在长，慢慢往上滚能不能脱开** —— 结论：只看尺寸不行，尺寸每次都变；触控板和滚动条的滚动另有通知，往上滚了就当场算离开。证据：`Race`，每次滚 3 点、同时加一行，40 次，表格与两种排版引擎都能脱开。
  - **小实验：旧排版引擎滚到末尾** —— 结论：没排完版就滚，内容高度会一行一行地涨，来回滚上千次；先让它排完版，一次到位。证据：`FollowSpeed`（2,514 次）对加上 `ensureLayout` 之后的 `Baseline`（40 行滚 40 次）。
  - **小实验：跟随的开销** —— 结论：50,000 行的文本里每次加一行，连同滚到末尾，新排版引擎 2.2 毫秒，旧的 8.2 毫秒，与直接调用 `scrollToEndOfDocument(_:)` 相当（2.3 与 8.2 毫秒）。证据：`Baseline`。

## 提议方案

### 子页面

`NSViewController.bind(content:in:)`：闭包返回哪个控制器，就显示哪个；返回 `nil` 就空着。

- 只跟随闭包里读到的状态。返回的与现在显示的是同一个，就什么都不做，所以通常把各页面存成 `lazy var` 再返回。
- 新页面成为子控制器，视图贴满容器四边；不给 `in:` 就贴满自己的视图。它垫在容器里别的视图下面，加在容器上的覆盖层不会被挡住。
- 先移走旧的再加载新的：旧页面正在编辑的文字先提交，新页面读到的已经是新值。
- 在 `withAppKitAnimation` 里改状态，换页时淡入淡出。
- 一个容器同一时间一个绑定；几个容器可以各绑各的。

### 堆栈视图的行

`NSStackView.bind(items:content:update:)`，约定与列表的 `bind(items:)` 相同：

- 标识决定有哪些行、什么顺序。留下的行还是原来那个视图，焦点和正在输入的文字都在。
- `content` 为一个元素造视图。同一标识的元素不相等时：给了 `update` 就更新原来的视图，没给就重造那一行。
- `update` 在造好之后也调用一次，所以显示内容的代码只写在 `update` 里就够了，与 `NSViewRepresentable` 相同。
- 堆栈里可以有别的视图：默认排在绑定时已有的视图后面，`after:` 指定跟在哪个视图后面，所以「标题、各行、添加按钮」放在一个堆栈里就行。
- `stretches: true` 让每一行与堆栈同宽（横向的堆栈是同高），减去边距。
- 在 `withAppKitAnimation` 里改状态，其余的行滑到新位置，新的行淡入。

### 只读文本

`NSTextView.bind(text:)` 与 `bind(attributedText:)` 收闭包，单向：

- 只替换不同的那一段，所以选中、滚动位置都在，往长文本末尾加几行也便宜。
- 选中的范围有一部分被替换时，裁到剩下的部分。
- 要换成另一份文档、从头看起的，用 `onChange(of:)` 在换的时候滚回顶部。

### 停在末尾

`NSScrollView.bind(followsEnd:)`，双向绑定一个 `Bool`：

- 为真时，内容变长、窗口缩放之后仍然停在末尾；设成真就滚到末尾，在 `withAppKitAnimation` 里带动画。
- 用户滚走就写回假，滚回末尾就写回真；代码里滚动、选中某行时滚过去，也一样算。
- 日志一直在长时，用触控板或滚动条往回滚一点就能停下。
- 表格、大纲、集合视图、文本视图都能用。

没有询问就采用的假设：

- 换页时不替新页面要焦点：焦点原来在旧页面里的话，会落到窗口上，要的话用 `bind(focus:)`。
- 停在末尾只管竖直方向。

### 非目标

- **用 `isHidden` 切换几个视图**：`observe { a.isHidden = mode != .a }` 一行就够。藏起来的页面还会响应命令，要避免时用子页面。
- **标签、图片这类单个属性**：`observe { label.stringValue = model.title }` 一行就够，系统不会改回去。
- **一个堆栈里几组行**：各用一个堆栈，再套进外面的堆栈。
- **`NSGridView` 的行**：下游没有内容会变的网格。
- **记住、恢复滚动位置**：与 0016 的结论相同，没有一处要把位置存进模型。
- **按钮里开任务、运行时变灰**：92 处都只有 `Task { await … }` 一行，变灰已有 `bind(isEnabled:)` 或 `observe`。
- **空状态画面**：AppKitPlus 的 `contentUnavailableConfiguration` 配一个 `observe {}` 就够。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Sources/AppKitNavigation/Bindings/NSViewController.swift` · `NSViewController` | 新增 | `bind(content:in:)`、`unbindContent(in:)` | 按状态换子页面 | 1 |
| `Sources/AppKitNavigation/Bindings/NSStackView.swift` · `NSStackView`、`StackItemsBinding`、`StackRun` | 新增 | `bind(items:…)` 两个重载、`unbindItems()`；一个记住每个标识的视图与上次的元素，一个管这些视图在堆栈里的位置 | 行跟着数据走 | 2 |
| `Sources/AppKitNavigation/Bindings/NSTextView.swift` · `NSTextView` | 修改 | 加收闭包的 `bind(text:)`、`bind(attributedText:)`；双向的 `bind(text:)` 换掉文字后清掉旧的撤销记录 | 只读文本；修一处已有的崩溃 | 3 |
| `Sources/AppKitNavigation/Internal/TextReplacement.swift` · `TextReplacement` | 新增 | 找出两份文本不同的那一段，算出选中范围的新位置 | 不丢选中，不重排整份文本 | 3 |
| `Sources/AppKitNavigation/Bindings/NSScrollView.swift` · `NSScrollView` | 新增 | `bind(followsEnd:)`、`unbindFollowsEnd()` | 停在末尾 | 4 |
| `Sources/AppKitNavigation/Internal/EndFollower.swift` · `EndFollower` | 新增 | 监听尺寸与位置，滚到末尾，判断是不是用户滚走的 | 同上 | 4 |
| `Sources/AppKitNavigation/Internal/ObservedRead.swift` · `observeRead` | 修改 | 加一个 `willChange`，状态将要变时当场调用 | 新值到之前不去滚动 | 4 |
| `Tests/AppKitNavigationTests/ContentBindingTests.swift` | 新增 | 换页、编辑、生命周期 | 覆盖步骤 1 | 1 |
| `Tests/AppKitNavigationTests/StackItemsBindingTests.swift` | 新增 | 增删挪、更新、位置、同宽 | 覆盖步骤 2 | 2 |
| `Tests/AppKitNavigationTests/ReadOnlyTextBindingTests.swift` | 新增 | 选中、滚动、字体、属性 | 覆盖步骤 3 | 3 |
| `Tests/AppKitNavigationTests/TextViewBindingTests.swift` | 修改 | 换掉文字后按 ⌘Z 不崩溃 | 双向绑定的旧问题 | 3 |
| `Tests/AppKitNavigationTests/FollowsEndTests.swift` | 新增 | 变长、缩放、滚走、滚回、动画 | 覆盖步骤 4 | 4 |
| `Tests/AppKitNavigationTests/OffMainThreadCancellationTests.swift` | 修改 | 新的 token 在后台线程取消不崩溃 | 各绑定的共同保证 | 1–4 |
| `Examples/CaseStudies/AppKit/AppKit+ContentViewController.swift` · `ContentViewController` | 新增 | 「Pages and rows」示例页 | 演示步骤 1、2 | 5 |
| `Examples/CaseStudies/AppKit/AppKit+LogViewController.swift` · `LogViewController` | 新增 | 「Live text」示例页 | 演示步骤 3、4 | 5 |
| `Examples/CaseStudies/AppKit/AppKitCaseStudies.swift`、`Examples/Examples.xcodeproj` | 修改 | 登记两页 | 出现在侧边栏 | 5 |
| `Sources/AppKitNavigation/Documentation.docc/AppKitNavigation.md` | 修改 | 概述加一段，登记 `NSStackView`、`NSScrollView` | 新接口要能从首页找到 | 5 |
| `swift-navigation-bindings` skill（iCloud 的 `AgentInstructions/Global/Skills/`） | 修改 | 加一节，常见错误表加几行 | 写 App 的 agent 靠它选接口 | 5 |

## 架构图

改了什么：

```text
AppKitNavigation
  Bindings/
+   NSViewController.swift
+     bind(content:in:) / unbindContent(in:)
+   NSStackView.swift
+     bind(items:after:stretches:content:update:) / unbindItems()
+     StackItemsBinding                    the view and the last item of each identifier
+     StackRun                             where these views are in the stack
    NSTextView.swift
+     bind(text: () -> String) / bind(attributedText: () -> NSAttributedString)
+   NSScrollView.swift
+     bind(followsEnd:) / unbindFollowsEnd()
  Internal/
+   TextReplacement.swift                  the part that differs, and where a selection ends up
+   EndFollower.swift                      keeps a scroll view at its end
~   ObservedRead.swift                     observeRead, now tells when a change is on its way
```

滚动视图动了，是谁动的：

```text
document or clip view has another size
+ -> EndFollower
+      followsEnd?  -> scroll to the end, once per turn of the run loop
+      decide at the end of the turn

clip view shows another place
+ -> not moved by EndFollower itself -> decide at the end of the turn

at the end of the turn
+   a size changed meanwhile  -> content or window; followsEnd? to the end again
+   no size changed           -> somebody scrolled; followsEnd = is the end in view

live scroll (trackpad, wheel, scroller)
+ -> followsEnd = is the end in view, at once, whatever changes size meanwhile
+    bouncing back from beyond the end does not count
```

## 界面原型图

两个示例页都是新的，界面沿用现有示例页的 `FormSection` 与 `FormRow`。

```text
┌─ + ContentViewController : XiblessViewController<NSView> ─────────────┐
│ A page for a state                                                    │
│ ┌ + FormSection ────────────────────────────────────────────────────┐ │
│ │ + FormRow  Page   [pageControl : NSSegmentedControl]              │ │
│ │ ┌ + pageContainer : NSView ─────────────────────────────────────┐ │ │
│ │ │ NotesPageViewController | ColorPageViewController | nothing   │ │ │
│ │ └───────────────────────────────────────────────────────────────┘ │ │
│ └───────────────────────────────────────────────────────────────────┘ │
│ A row for an element                                                  │
│ ┌ + FormSection > rowStack : NSStackView ───────────────────────────┐ │
│ │ + ConditionRowView  [nameField : NSTextField]          [Remove]   │ │
│ │ + ConditionRowView  [nameField : NSTextField]          [Remove]   │ │
│ │ + buttonRow         [Add]  [Reverse]                              │ │
│ └───────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────┘
┌─ + LogViewController : XiblessViewController<NSView> ─────────────────┐
│ Log                                                                   │
│ ┌ + FormSection ────────────────────────────────────────────────────┐ │
│ │ + FormRow  Follow the end  [followSwitch : NSSwitch]              │ │
│ │ + FormRow  Write lines     [writeSwitch : NSSwitch]               │ │
│ │ ┌ + scrollView > textView : NSTextView ─────────────────────────┐ │ │
│ │ │ 12:00:01 …                                                    │ │ │
│ │ └───────────────────────────────────────────────────────────────┘ │ │
│ └───────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────┘
```

```text
+ ContentViewController : XiblessViewController<NSView>
+   FormSection "A page for a state"
+     FormRow "Page"
+       pageControl : NSSegmentedControl   value: model.page
+     pageContainer : NSView               bind(content:in:)
+       NotesPageViewController : NSViewController
+         notesField : NSTextField         value: model.notes
+       ColorPageViewController : NSViewController
+         colorWell : NSColorWell          value: model.color
+   FormSection "A row for an element"
+     rowStack : NSStackView               bind(items: model.conditions)
+       ConditionRowView : NSStackView
+         nameField : NSTextField          value: model.conditions[id].name
+         NSButton "Remove"                model.remove(id)
+       buttonRow : NSStackView
+         NSButton "Add"                   model.addCondition()
+         NSButton "Reverse"               model.reverse(), animated
+ LogViewController : XiblessViewController<NSView>
+   FormSection "Log"
+     FormRow "Follow the end"
+       followSwitch : NSSwitch            value: model.followsEnd
+     FormRow "Write lines"
+       writeSwitch : NSSwitch             value: model.isWriting
+     scrollView : NSScrollView            bind(followsEnd: model.followsEnd)
+       textView : NSTextView              bind(text: model.log)
```

## 详细设计

### 公开接口

```swift
extension NSViewController {
  @discardableResult
  public func bind(
    content: @escaping () -> NSViewController?, in container: NSView? = nil
  ) -> ObserveToken

  public func unbindContent(in container: NSView? = nil)
}

extension NSStackView {
  @discardableResult
  public func bind<Items: Collection, ItemView: NSView>(
    items: @escaping () -> Items,
    after precedingView: NSView? = nil,
    stretches: Bool = false,
    content: @escaping (_ item: Items.Element) -> ItemView,
    update: ((_ view: ItemView, _ item: Items.Element) -> Void)? = nil
  ) -> ObserveToken where Items.Element: Identifiable & Equatable

  // The same with `id: KeyPath<Items.Element, Identifier>` after `items`, for other elements.

  public func unbindItems()
}

extension NSTextView {
  @discardableResult
  public func bind(text: @escaping () -> String) -> ObserveToken

  @discardableResult
  public func bind(attributedText: @escaping () -> NSAttributedString) -> ObserveToken
}

extension NSScrollView {
  @discardableResult
  public func bind(followsEnd: UIBinding<Bool>) -> ObserveToken

  public func unbindFollowsEnd()
}
```

用起来是这样：

```swift
bind(content: { [unowned self] in
  switch model.section {
  case .applications: applicationsViewController
  case .duplicates: duplicatesViewController
  }
})

conditionStack.bind(items: { [unowned self] in model.conditions }, after: levelButton) {
  [unowned self] condition in ConditionView(viewModel: model, id: condition.id)
} update: { view, condition in
  view.show(condition)
}

textView.bind(text: { [unowned self] in model.report })
textView.enclosingScrollView?.bind(followsEnd: $model.followsEnd)
```

### 子页面

- 绑定存在视图控制器上，每个容器一个：闭包里多半用 `[unowned self]`，容器比视图控制器活得久时就不会再调用它。`unbindContent(in:)` 停止跟随，正在显示的页面留着。再绑定同一个容器时，先前那个绑定的页面由新绑定接手：不是同一个就移走。
- 先 `view.removeFromSuperview()` 再 `removeFromParent()`，然后 `addChild`、加视图、激活四条约束。
- 动画：`apply` 里有动画时，给容器图层加 `CATransition(.fade)`，时长与曲线取自 `NSAnimationContext.current`。
- 分栏控制器、标签页控制器每加一个子控制器就多一栏或一页，所以在它们身上用时 `reportIssue`，不显示；用在它们的子控制器上就可以。

### 堆栈视图的行

- `StackItemsBinding` 记住各标识的视图与上次的元素；`StackRun` 弱引用排在前面的那个视图，还记住排在这些行前面的有哪些视图，所以没有行的时候前面那个视图被移走，位置也不乱；每次更新拼出这一格（gravity area）里完整的视图列表，一次 `setViews(_:in:)`，列表没变就不调用。再绑定时位置沿用下去，除非另给了 `after:`。
- 行放在前面那个视图所在的格子里；堆栈是空的就放进第一格，与 `addArrangedSubview(_:)` 相同。前面那个视图后来被移走，就从原来第一行的位置接着排。
- 藏起来的行（`detachesHiddenViews`）仍然算在列表里，不会丢。
- `stretches` 的约束在视图进了堆栈之后加，宽度减去 `edgeInsets`；边距变了，下次更新时跟上。堆栈暂时移出视图层级的行不加约束，加了会崩溃，回来之后的下次更新再加。
- 动画：在调用 `update` 之前先把还没排的版排完，再在动画组里换行、排版，这样 `update` 引起的高度变化也带动画；新的行从透明变为不透明。

### 只读文本

- 纯文本与文本存储现在的内容比，所以可编辑的视图里用户改过的字，下次更新时会被换回来。带属性的文本与上次给的比；存储里的文字已经被别处改过时，改与存储比。
- 文本存储把每一段的段落样式统一成段首字符的样式，所以段首被换掉之后，按新文本把这一段的样式重设一遍，不留下已经不在的字符的样式。
- 找不同：从两头各数相同的 UTF-16 单元，不切开代理对。一百万个字符约几毫秒，相等时更快。
- 替换后按改动前的范围算出选中的新位置，与 AppKit 自己挪的不同才设回去。
- 新文字一律带上 `typingAttributes`：空的文本视图里没有别的属性可沿用；TextKit 1 给缺字的地方换过字体，沿用前一个字的属性就会连带用错字体。
- 换掉文字之后，清掉用户先前输入留下的撤销记录：它们按位置记，文字变短后再撤销会抛异常。只清登记在这份文本存储名下的，App 自己的撤销不受影响。已有的双向绑定同样有这个崩溃，一起修。
- TextKit 2 的文本视图，在用户用触控板往回滚、文字又一直在长之后，会有一瞬间把自己算成只有一屏高，滚动视图就退到顶上不再回来；没有绑定的文本视图也一样。所以改完文字马上排一次版，发现被挪到上面，就把从原来看得见的地方到末尾排完，再放回原处。只在真的跳了时才花这几毫秒。

### 停在末尾

- 末尾在哪由 `constrainBoundsRect(_:)` 说了算，边距和翻转的坐标都算在内。离它 2 点以内算「在末尾」；放宽到一两行的话，日志一直在长时，慢慢滚的人会被拉回去。
- 「尺寸变过」记成一个标记，不比较前后的值：表格带动画时，高度在同一轮里会来回变，可能恰好变回原值。边距变了也算。
- 触控板、滚轮、滚动条的滚动另有通知，当场就能判断离开还是回来，不看尺寸，这样日志一直在长也分得清。内容全部看得见时，触控板下拉再弹回不算滚动。滚过头之后的回弹与「往回滚」方向相同，所以记住滚过头那一刻的末尾，回弹到那里为止都不算离开。
- 滚到末尾每轮一次，不强制表格马上排版：行高后来才量出来的，尺寸会再变一次，到时再滚；强制排版反而让动画途中来回跳。TextKit 1 先排完版；读 `layoutManager` 之前先看 `textLayoutManager`，否则会把 TextKit 2 的视图降级。
- 同一个值又送来一次时（它是某个更大的状态的一部分），补看一次这期间有没有人滚过，不当作已经处理。
- 状态一改就先记下「有新值在路上」（`observeRead` 的 `willChange`），新值到之前不滚。这样同一处改动里先加一行、再设成假、再用代码滚到别处，不会被拉回末尾。
- 自己带动画滚动的途中不判断，动画结束时再对一次；途中设成假就停在当下。
- 已知限制：按 Page Up 或用代码滚动的同一轮里内容恰好也变长，会当成内容变长，拉回末尾。

## 影响

### 源码兼容性（source compatibility）

纯新增，现有调用点不用改。`NSTextView.bind(text:)` 多了收闭包的重载，参数类型不同，不会混淆。

行为变化一处：双向的 `NSTextView.bind(text:)` 在模型换掉文字之后，用户先前输入的撤销记录会清掉；以前留着，按 ⌘Z 可能崩溃。

### 下游影响

- 本仓库：`AppKitNavigation`、它的测试和 macOS 示例。
- 下游 App 改用新接口等 fork 发版后逐个项目做。

### 文档与示例

发版说明要写：子页面、堆栈视图的行、只读文本、停在末尾四样。

## 落地步骤

1. **子页面** —— `NSViewController.swift` 与测试
   - 行为：
     - 显示闭包返回的控制器，贴满容器；状态变了换掉，返回 `nil` 就空着；返回同一个时不动，不重复调用出现与消失。
     - 换下来的不再是子控制器，再换回来还是同一个视图。
     - 旧页面正在编辑的文字先提交，再加载新页面。
     - 新页面在容器其他子视图的下面。
     - 新页面自己读到的状态变了，不会让外面再算一遍。
     - 两个容器各显示各的；同一个容器再绑定，换掉前一个；取消后页面留着、不再跟随；控制器能释放。
     - 带动画时容器有渐变，不带动画时没有。
     - 用在分栏控制器或标签页控制器上，报出来，不显示。
2. **堆栈视图的行** —— `NSStackView.swift` 与测试
   - 行为：
     - 行的顺序与元素一致；增、删、挪之后，留下的还是原来的视图。
     - 正在编辑的行，别的行增删、它自己挪位置，都不打断。
     - 元素变了：有 `update` 时更新原视图，只更新那一个；没有时只重造那一行。
     - `update` 在造好之后调用一次。
     - 默认排在已有视图后面；`after:` 排在指定的视图后面；之后加进来的视图不会混到行中间；没有行时前面那个视图被移走，位置也不乱。
     - `stretches` 时与堆栈同宽，减去边距；横向时同高。
     - 藏起来的行、自定义间距都保留；标识重复时报出来，只留第一个。
     - 造视图时读到的状态不算订阅；再绑定换掉前一批行；取消后行留着；视图能释放。
     - 带动画时，其余的行从旧位置滑过去，`update` 改了高度也一样；新的行就在自己的位置上淡入。
3. **只读文本** —— `NSTextView.swift`、`TextReplacement.swift` 与测试
   - 行为：
     - 文字跟随状态；追加、改开头、改中间时，选中的文字和滚动位置不变；文本视图排版时一瞬间缩成一屏高也不变。
     - 选中的范围有一部分被改时，裁到剩下的；整个圈住被改的那一段时，换进来的也算。
     - 空视图里的第一份文字用视图的字体与颜色，清空再填也一样。
     - 不拆开表情符号；两份文本没有共同之处时整份替换。
     - 带属性的文本：只变了属性也会更新，相同就不动；段首被换掉后，段落样式照新文本；存储里的文字被用户改过，下次更新照样换对。
     - 新文字的字体不受前面汉字、表情被换掉的字体影响。
     - 用户改过字、文字又被换掉之后按 ⌘Z，不崩溃，也不影响别的撤销；双向的绑定也一样。
     - 不发文字变化的通知，不能撤销；`unbindText()` 停止跟随；与双向的绑定互相替换。
4. **停在末尾** —— `NSScrollView.swift`、`EndFollower.swift` 与测试
   - 行为：
     - 为真时，表格加行、文本加字、窗口缩放之后都在末尾；自动行高的表格、两种排版引擎都一样。
     - 滚走写回假，之后内容变长不动；滚回末尾写回真。
     - 内容一直变长的同时慢慢往回滚，能停下；滚回末尾，能接着跟。
     - 从模型设成真就滚到末尾；带动画时途中不写回假。
     - 内容比可见区域短时一直为真，触控板下拉再弹回也不变；有内容边距时末尾不被挡住。
     - 只横向滚动不算；边距后来变了也跟上；滚过头回弹时来了新内容，不算离开。
     - 加内容的同时设成假，不会写回真，也不会被拉回末尾；动画途中设成假、解除绑定或重新绑定，都停下原来的动画。
     - 状态所在的结构体里别的字段变了，同时用代码滚走，照样写回假；远跳到还没量过高度的地方也一样。
     - 换了文档视图仍然有效；取消后不再滚动；视图能释放。
5. **示例与文档** —— 两个示例页、DocC 首页、skill
   - 行为：示例能编译；新接口在 DocC 首页能找到，生成时没有新的警告。
6. **整体验证** —— macOS 27 与 26.6 上跑全部 AppKit 测试（默认与 `AppKitPlus` 两种配置）；示例 App 编译；示例页渲染成图片检查

## 实测结果

最终库代码：

| 环境 | 配置 | XCTest | Swift Testing |
|---|---|---|---|
| macOS 27.2.1（MacBook，`swift test`） | 默认 | 369 条全过 | 165 条全过 |
| 同上 | `AppKitPlus` | 408 条全过 | 170 条全过 |
| macOS 26.6.2（虚拟机，跑本机编好的测试包） | 默认 | 369 条全过 | 165 条全过 |
| 同上 | `AppKitPlus` 0.31.0，只跑它专有的 | 39 条全过 | 5 条全过 |

- Swift Testing 里各有 2 条原本就登记着的已知问题，不算失败。最后一行跑在第 3 轮审查的修复之前，那次只改了 `EndFollower` 与 `NSTextView`，不涉及 `AppKitPlus`。
- macOS 26 上有一次 `ClosedWindowLifetimeTests` 等窗口关闭超时；分支与 `main` 各重跑 3 遍、分支再完整跑一遍都通过，判断是虚拟机当时太忙。
- 示例 App（`CaseStudies`，macOS）在 MacBook 上用 `xcodebuild` 正式编译通过，新代码没有警告。
- 文档用 `docc convert` 转换：警告与 `main` 逐条相同。
- **真触控板、滚动条与按键**（用系统注入的真事件，macOS 26 与 27）：内容一直变长时每次往回滚 3 点，能停下；滚到末尾接着跟；连续四次滚过头回弹、每 25 毫秒来一行，一直在跟；拖着滚动条往上，停下。文本视图往回滚之后再来新行，位置不动，看见的还是原来那几行。
- 两个示例页用不显示窗口的小程序渲染成图片看过，内容正确。
- 与预期不符的发现：TextKit 2 的文本视图会自己跳到顶上，没有绑定的也一样；这条的单元测试用一个故意缩高的子类模拟，真实情形只有上面的端到端检查作证。
- 没做的验证：macOS 14、15 没有环境，没测；macOS 27 上文本视图的 Home、End 键没有送到窗口，只在 macOS 26 上看过。

## 后续项

- **下游 App 改用新接口**：等 fork 发版后逐个项目做，先列清单。Machina 的各个分栏内容与 XCOrganizer 的日志窗口最合适。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-27 | Created as Draft | 用户要继续给 AppKitNavigation 加功能；计划内的后续项都在等发版，于是重新统计下游还在手写什么，排出四块 |
| 2026-12-27 | 范围 | 用户选择四块放在一份提案里做；只读文本与停在末尾常一起用在日志窗口，分开做会返工 |
| 2026-12-27 | 可选工序 | 用了做小实验，没用独立方案对比、带验收 |
| 2026-12-27 | 换页的动画用图层渐变 | 否了 `transition(from:to:options:)`：动画结束前两个页面都在，焦点还留在旧页面里，中途再换要自己收拾 |
| 2026-12-27 | 「是不是用户滚走的」等这一轮忙完再判断 | 否了收到通知当场判断：自动行高的表格会停不到底，还会误判 |
| 2026-12-27 | 换页只收一个闭包 | 否了「值 + 造页面」两个闭包：9 处下游都把页面存着重复用，一个闭包就够 |
| 2026-12-27 | Accepted | 用户批准，开始实现；没用几步同时做、每步交给 subagent |
| 2026-12-27 | 尺寸有没有变过用标记，不比较前后的值 | macOS 26 上，带动画的自动行高表格高度来回变，恰好变回原值时被误判成用户滚走 |
| 2026-12-27 | 双向的 `bind(text:)` 也清掉旧的撤销记录 | 审查只读绑定时发现同类的旧崩溃：用户打了字，模型把文字换短，再按 ⌘Z 就抛异常 |
| 2026-12-27 | 文本被 TextKit 2 挪到顶上时，由库放回去 | 问题出在 AppKit，但「往回滚着看日志，新行一来就跳到顶」正是这次要做好的场景；否了写进文档让 App 改用 TextKit 1 |
| 2026-12-27 | 滚到末尾后不强制表格排版 | 带动画时会来回跳；等尺寸再变时补滚一次，结果相同 |
| 2026-12-27 | 选中的范围把被替换的那一段整个圈住时，换进来的文字也算选中 | 只裁掉圈住一半的部分；在选中范围两端之外加的文字不算 |
| 2026-12-27 | 实现完成，待用户看过后收尾 | 不另写使用指南或实现说明：用法在文档注释、DocC 首页与两个示例页里；没有新术语 |
| 2026-12-27 | Implemented | 用户看过后验收，合进 `main` 并推送，取号 0020 |
