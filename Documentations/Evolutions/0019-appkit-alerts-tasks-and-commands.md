# 0019 - 由状态弹警告框，随界面起停的任务，键盘命令与文件拖放

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-27
- **最后更新**: 2026-12-27
- **所属愿景**: 无
- **关联提案**: [0005](0005-appkit-presentation-redesign.md)（弹出的生命周期层，警告框直接复用）；[0012](0012-appkit-remove-shim.md)（不替换系统方法，键盘与拖放照此办理）；[0016](0016-appkit-list-and-focus-bindings.md)（焦点的定义；它的非目标「按 Return 触发双击动作」在这里换了做法）；[0018](0018-appkit-list-and-menu-contents.md)（只订阅「读」那一半的 `observeRead`，本提案排在它之后）
- **实现分支 / PR**: `appkit-alerts-tasks-and-commands`，已合进 `main`
- **配套文档**: 无（用法写在各方法的文档注释、DocC 首页与三个示例页）
- **网页版**: 同目录同名的 `.html`

## 摘要

给 AppKitNavigation 补四块：由状态弹警告框，一行就能建好，弹着时也能退出 App；任务随界面出现和消失起停，值变了才做一次；列表和文本框响应回车、Delete、Esc 与方向键，不用建子类；把文件拖进视图或窗口。都是新增，现有调用不用改；唯一的行为变化是，用 `AlertState` 建的警告框不再挡住退出。

## 动机

2026-12-27 重新搜了依赖本库的 11 个项目（范围与 0018 相同）。前几批绑定落地后，剩下最多的是这些：

| 手写的代码 | 数量 | 例子 |
|---|---|---|
| 手工拼一个 `NSAlert`：样式、标题、说明、按钮各一行 | 40 个，其中 22 个已经由状态驱动 | `Machina/…/CrashInspector/Main/CrashWindowController.swift:51` |
| 关掉 `preventsApplicationTerminationWhenModal`，否则弹着警告框时退不了 App | 7 个文件 | 同上 `:226`；`EntitlementWindowController.swift:56` |
| 视图控制器要等 `viewDidAppear` 拿到窗口，才能挂警告框或面板，再用标志位防重复 | 2 个文件 | `PrivateSymbols/…/SymbolImportView.swift:212` |
| `viewDidAppear` 建任务、`viewDidDisappear` 取消；或每次出现时刷新一次 | 9 个文件 | `LaunchpadAwakener/…/OrganizerSplitViewController.swift:69` |
| 值变了就取消旧任务、重新开一个；有的忘了取消 | 4 个文件 | `LogInspector/Entry/EntryDetailViewController.swift:74` |
| 用 `lastObserved…` 记住上次的值，变了才动作 | 6 个文件 7 处 | `MachXPCInspector/Calls/CallListViewController.swift:250`、`:261` |
| 为了响应回车、Delete、左右键，建表格子类或覆写控制器的 `keyDown` | 5 个子类、2 个控制器 | `swift-disassembler/…/ListingTableView.swift:16` |
| 实现文本框的委托，处理回车、Esc、上下键 | 3 个文件 | `LaunchdHub/Editor/KeyPaletteViewController.swift:83` |
| 接收拖进来的文件：过滤、悬停反馈、落下 | 4 个文件 | `MassKillGuard/Settings/ProtectedAppsViewController.swift:310` |

## 前期调研

- **现有机制**：
  - `NSWindow.sheet`（`Sources/AppKitNavigation/Navigation/Sheet.swift`）能弹警告框，内容由闭包返回。`NSViewController` 只有 `present(…, style: .sheet)`，内容必须是视图控制器，挂不了警告框和面板。0005 删掉过 `NSViewController.sheet`，那个的内容是视图控制器，与 `present` 重复，而且不等视图出现；这里要的内容不同。
  - `NSAlert(state:handler:)`（`Bindings/NSAlert.swift`）从 `AlertState` 建警告框，下游只有 PrivateSymbols 用；其余项目的模型里存的是自己的类型。
  - `RunLoopWait`（`Internal/RunLoopWait.swift`）在主 run loop 每次要休息前检查一个条件，弹出层靠它等视图上屏。
  - `observeRead(_:apply:)`（`Internal/ObservedRead.swift`）只订阅「读」的那一半，值变了再做动作。
  - 视图「有焦点」的定义在 `Bindings/NSView.swift`：自己是第一响应者，或自己是正在编辑的文本框；焦点在子视图里不算。
- **AppKitPlus**：有带闭包的警告框按钮 `NSAlertAction`，有视图用的 `NSDropInteraction`（靠替换类实现，窗口用不了）；没有按键命令，也没有随视图起停的任务。
- **SwiftUI 的先例**（macOS 27.2 SDK 的 `.swiftinterface`）：
  - `alert(error: Binding<E?>, actions:)`、`alert(_:item:actions:message:)`。
  - `task(id:priority:_:)`、`onChange(of:initial:_:)`，动作有不带参数和收新旧两个值两种。
  - `onCommand(_: Selector, perform:)`、`onDeleteCommand`、`onExitCommand`、`onMoveCommand`、`onSubmit`。
  - `dropDestination(for:action:isTargeted:)`。
- **小实验**（`/tmp/spikes/CommandsAndTasks`，一次性程序，没有分支；macOS 26.6.2 虚拟机与 macOS 27.2.1 上结论全部相同）：
  - **小实验：不建子类能不能截到列表的按键** —— 做法：`NSEvent` 的本地监视器先看一眼按键，再交给一个不在界面上的 `NSResponder` 用 `interpretKeyEvents(_:)` 翻译。结论：能，而且拿到的是编辑命令而不是键码：回车与小键盘 Enter 都是 `insertNewline:`，⌫ 是 `deleteBackward:`，⌦ 是 `deleteForward:`，Esc 是 `cancelOperation:`；⌥⌫、⌘⌫ 是别的命令，自动分开。监视器吞掉的回车不再触发窗口的默认按钮，放过的照旧触发。证据：`Keyboard` 1、2。
  - **小实验：文本框里行不行** —— 结论：行，焦点在字段编辑器上，由它的 `currentEditor()` 认出文本框；吞掉的键不影响正在编辑的文字。输入法组字时回车也会翻译成 `insertNewline:`，所以有待定文字时必须放过。证据：`Keyboard` 3、4、6。
  - **小实验：哪些事件监视器看得到** —— 结论：经 `NSApplication.sendEvent(_:)` 的都看得到，sheet 与 `runModal()` 里也一样；直接调用 `NSWindow.sendEvent(_:)` 或 `keyDown(with:)` 的看不到。证据：`Keyboard` 5、7，`Rest`。
  - **小实验：AppKit 什么时候说视图出现、消失** —— 结论：`viewDidAppear` / `viewDidDisappear` 与「窗口的 `isVisible` 为真，而且视图和上级都没隐藏」完全一致；最小化、隐藏 App、隐藏上级视图都算消失，被别的窗口盖住、透明不算。SwiftUI 的 `task` 不同，只在视图移出层级时取消。证据：`Appearance` 20 步。
  - **小实验：警告框为什么挡住退出** —— 结论：加过按钮的警告框，窗口的 `preventsApplicationTerminationWhenModal` 为真，作为 sheet 弹着时 AppKit 根本不问 `applicationShouldTerminate`；只有默认的「好」时，AppKit 自己会关掉它。设为假之后，AppKit 先以 `.abort` 收起警告框，再问 App。SwiftUI 的警告框弹着时本来就能退出。证据：`Alerts`、`Prevents`，`asked 0` 对 `asked 1`。
  - **小实验：阻塞式弹出时能不能退出** —— 结论：`runModal()` 期间 ⌘Q 都没有反应，与上面那个开关无关，所以这次的改动只影响 sheet。证据：`ModalQuit`。
  - **小实验：危险按钮会不会默认响应回车** —— 结论：不会，`hasDestructiveAction` 的按钮在显示时被 AppKit 去掉回车键，不用另外处理。证据：`Rest`，`shown ["Delete []", …]`。
  - **小实验：带恢复选项的错误** —— 结论：`NSAlert(error:)` 按恢复选项建按钮，但点了什么都不做，要自己调用 `recoveryAttempter`。证据：`Alerts`。
  - **小实验：两个文字不同的错误相不相等** —— 结论：转成 `NSError` 后相等，只比域和代码。所以换了错误要连描述一起比。证据：`Shapes`。
  - **小实验：系统拖放时怎样找接收的视图** —— 结论：自上而下找登记过类型的视图，不问 `hitTest(_:)`，只跳过隐藏的。所以一个不接点击的透明视图放在最底层就能接收，上面自己接收拖放的控件仍然优先。证据：`Drop`；`-[NSView _hitTest:dragTypes:]` 的反汇编一致。
  - **小实验：透明视图放在哪** —— 结论：放进窗口的框架视图（`contentView.superview`）里，换掉内容控制器也还在，没有警告；放进堆栈视图、滚动视图、分栏控制器的视图都不影响原有内容；放进普通 `NSSplitView` 会多出一栏。证据：`Places`。
  - **小实验：真的拖一次文件** —— 做法：程序拖出一个文件，用模拟的鼠标移到透明视图上松开。结论：进入、落下、结束三步都收到，读到了文件。证据：`Rest`，`real drag`。
  - **小实验：按键动作要不要返回「处理了没有」** —— 结论：「返回 `Bool`」和「不返回」两个重载并存时，多行闭包编译不过，所以只留一个签名，条件另给参数。证据：`Shapes`。

## 提议方案

### 警告框

**一行建好**：`NSAlert(title:message:style:configure:)` 收标题与说明，在闭包里加按钮、附加视图。`addButton(_:role:action:)` 加一个带闭包的按钮，角色与 `ButtonState` 相同：取消键响应 Esc，危险键不响应回车。

**由状态弹出**，三种写法：

- 模型里存自己的类型：照旧用 `sheet(item:)`，闭包里返回上面那样的警告框。
- 模型里存 `AlertState`：`alert($model.alert) { action in }`，与 SwiftUI 版同形；按钮都没有动作（`AlertState<Never>`）时不用给闭包。
- 模型里存错误：`alert(error: $model.error)`，用系统的 `NSAlert(error:)`；错误自带恢复选项时，点了哪个就执行哪个。

`alert` 在 `NSWindow` 和 `NSViewController` 上都有。

**视图控制器也能挂 sheet**：`NSViewController.sheet(…)` 收窗口、警告框、存取面板，与 `NSWindow.sheet` 同样的五种形状，等视图上屏再弹。视图控制器的内容照旧用 `present(…, style: .sheet)`。

**不挡退出**：上面两个构造器与 `alert(error:)` 建的警告框，弹着时按 ⌘Q 会先收起再退出，与 SwiftUI 相同；状态照用户关闭处理，写回 `nil`。App 自己 `NSAlert()` 建的不动。

### 随界面起停的任务

`task` 与 `task(id:)`，在 `NSViewController` 和 `NSView` 上都有：

- 视图在屏幕上时运行，离开屏幕就取消，回来再从头运行。「在屏幕上」与 `viewDidAppear` / `viewDidDisappear` 的判断一致，最小化和隐藏 App 都算离开。
- `id:` 收一个闭包，它读到的状态变了、结果也变了，就取消旧任务重新开一个。不在屏幕上时只记住，回来再开。
- 同一轮 run loop 里移走又放回的，不算离开。
- 动作运行期间，库替它留着视图或控制器，所以闭包里写 `[unowned self]` 是安全的，与 `observe` 的约定一致。

### 值变了才做一次

`onChange(of:initial:_:)`，任何 `NSObject` 上都有：

- `of:` 收一个返回可比较值的闭包，只跟随它读到的状态；动作里读了什么不算。
- 结果与上次相等就不调用。动作可以收新旧两个值，也可以什么都不收。
- 第一次默认不调用，`initial: true` 时调用，这时新旧两个值相同。

### 键盘命令

`NSView.onCommand(_:isEnabled:perform:)`：视图有焦点时，按下对应的键就执行动作，这个键不再往下走。

- 收的是命令而不是按键，由系统的键绑定翻译。常用的有现成的名字：`.submit`（回车与 Enter）、`.delete`（⌫ 与 ⌦）、`.cancel`（Esc）、`.moveUp`、`.moveDown`、`.moveLeft`、`.moveRight`；别的用 `AppKitCommand(#selector(…))` 自己建。
- `isEnabled` 返回假时当作没有登记，按键照常走，例如没有选中行时回车仍归默认按钮。
- 「有焦点」与 `bind(focus:)` 的定义相同，文本框在编辑时算有焦点。表格里正在编辑单元格时，⌫ 归文字，不会删行。
- 输入法还有待定文字时一律放过。
- 同一个视图上再登记同一个命令，换掉前一个。

### 文件拖放

`NSView.fileDropDestination(where:action:isTargeted:)`，`NSWindow` 上也有：

- `where:` 逐个判断收不收；一个都不收就不接受拖放，光标上的数字是收下的个数，动作只拿到收下的。
- `isTargeted` 在能落下的拖放进入和离开时各调用一次，用来画高亮。
- 松手那一刻再按 `where:` 查一遍，因为条件可能已经变了。
- 窗口弹着 sheet 时不接受。
- 视图里自己接收拖放的控件优先。

没有询问就采用的假设：

- 警告框不挡退出，作为默认。要挡的，建好后把 `alert.window.preventsApplicationTerminationWhenModal` 设回 `true`。
- 任务的起停照 AppKit 的「出现、消失」，不照 SwiftUI：下游手写的就是前者，最小化后继续轮询也没有意义。

### 非目标

- **`onAppear`、`onDisappear`**：控制器覆写 `viewWillAppear` 就行；要异步刷新的用 `task`。
- **`await` 一个警告框的答案**：AppKitPlus 的 `present(for:)` 与系统的 `beginSheetModal(for:)` 都已经是异步的。
- **带 ⌘ 的快捷键、全局热键**：前者归菜单项，后者是另一类功能。
- **照普通字符响应按键**：会抢走列表的输入定位（type select）。
- **拖出、排序、文件以外的内容、文件承诺（file promise）**：排序归数据源；其余下游没有用到，视图上可以用 AppKitPlus 的 `NSDropInteraction`。
- **分栏的初始宽度**：7 个文件在手写，但与状态无关，适合放进 AppKitPlus 或 UIFoundation。
- **0016 的双击动作不自动带上回车**：两者分开登记，各写一行，免得改变现有 App 的行为。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Sources/AppKitNavigation/Bindings/NSAlert.swift` · `NSAlert` | 修改 | `init(title:message:style:configure:)`、`addButton(_:role:action:)`；`init(state:handler:)` 建的不挡退出；带恢复选项的错误执行选中的恢复 | 一行建好警告框 | 1 |
| `Sources/AppKitNavigation/Navigation/Sheet.swift` · `NSViewController`、`SheetStyle` | 修改 | `NSViewController.sheet` 五个重载；`SheetStyle` 从「哪个窗口」改成「宿主现在的窗口、准备好没有」 | 视图控制器挂警告框与面板 | 1 |
| `Sources/SwiftNavigation/Observe.swift` · `ObserveToken` | 修改 | `cancel()` 在放开锁之后才调用 `onCancel` | 取消时会回调 App 的代码，那里再看这个令牌就会卡死 | 5 |
| `Sources/AppKitNavigation/Navigation/Alert.swift` · `NSWindow`、`NSViewController` | 新增 | `alert(_:onDismiss:action:)`、`alert(error:onDismiss:)` | 由状态弹警告框 | 1 |
| `Sources/AppKitNavigation/Bindings/OnChange.swift` · `NSObject` | 新增 | `onChange(of:initial:_:)` 两个重载 | 值变了才做一次 | 2 |
| `Sources/AppKitNavigation/Bindings/ViewTask.swift` · `NSView`、`NSViewController` | 新增 | `task(priority:_:)`、`task(id:priority:_:)` | 随界面起停的任务 | 3 |
| `Sources/AppKitNavigation/Internal/OnScreenTask.swift` · `OnScreenTask` | 新增 | 等上屏、开任务、等离屏、取消；`id` 变了重开 | 视图与控制器共用 | 3 |
| `Sources/AppKitNavigation/Internal/HeldTokens.swift` · `NSObject` | 新增 | 对象替数量不限的令牌留引用，已取消的顺手清掉 | `onChange` 与 `task` 没有「一个属性一个绑定」的位置可放 | 2、3 |
| `Sources/AppKitNavigation/Internal/RunLoopWait.swift` · `NSView`、`NSViewController` | 修改 | 加「与 AppKit 的出现、消失一致」的判断 | 现有的判断不看隐藏 | 3 |
| `Sources/AppKitNavigation/Bindings/NSViewCommands.swift` · `NSView`、`AppKitCommand` | 新增 | `onCommand(_:isEnabled:perform:)` 与命令类型 | 键盘命令 | 4 |
| `Sources/AppKitNavigation/Internal/CommandMonitor.swift` · `CommandMonitor`、`CommandInterpreter` | 新增 | 全 App 一个本地监视器：找到有焦点的视图，翻译按键，调用登记的动作 | 不建子类、不替换系统方法 | 4 |
| `Sources/AppKitNavigation/Bindings/NSView.swift` · `NSWindow` | 修改 | 加「窗口里哪个视图有焦点」，与焦点绑定同一个定义 | 键盘命令要从窗口找到视图 | 4 |
| `Sources/AppKitNavigation/Bindings/FileDropDestination.swift` · `NSView`、`NSWindow` | 新增 | `fileDropDestination(where:action:isTargeted:)`、`removeFileDropDestination()` | 文件拖放 | 5 |
| `Sources/AppKitNavigation/Internal/FileDropView.swift` · `FileDropView : NSView` | 新增 | 垫在最底层的透明视图，实现 `NSDraggingDestination` | 同上 | 5 |
| `Tests/AppKitNavigationTests/AlertPresentationTests.swift` | 新增 | 警告框的构造、按钮、由状态弹出、错误、退出；视图控制器的 `sheet` | 覆盖步骤 1 | 1 |
| `Tests/AppKitNavigationTests/PresentationOverloadTests.swift` | 修改 | 视图控制器的 `sheet` 五种形状都能编过 | 覆盖步骤 1 | 1 |
| `Tests/SwiftNavigationTests/ObserveTests.swift` | 修改 | 取消途中再用这个令牌不卡死 | 覆盖令牌的改动 | 5 |
| `Tests/AppKitNavigationTests/OnChangeTests.swift` | 新增 | 值变了才调用、初次、生命周期 | 覆盖步骤 2 | 2 |
| `Tests/AppKitNavigationTests/ViewTaskTests.swift` | 新增 | 起停、`id`、释放 | 覆盖步骤 3 | 3 |
| `Tests/AppKitNavigationTests/CommandTests.swift` | 新增 | 命令翻译、焦点、放过、文本框与输入法 | 覆盖步骤 4 | 4 |
| `Tests/AppKitNavigationTests/FileDropDestinationTests.swift` | 新增 | 过滤、高亮、落下、sheet、优先级 | 覆盖步骤 5 | 5 |
| `Tests/AppKitNavigationTests/OffMainThreadCancellationTests.swift` | 修改 | 新的 token 在后台线程取消不崩溃 | 各绑定的共同保证 | 1–5 |
| `Examples/CaseStudies/AppKit/AppKit+TasksViewController.swift` · `TasksViewController` | 新增 | 「Tasks and changes」示例页 | 演示步骤 2、3 | 6 |
| `Examples/CaseStudies/AppKit/AppKit+KeyboardViewController.swift` · `KeyboardViewController` | 新增 | 「Keyboard and files」示例页 | 演示步骤 4、5 | 6 |
| `Examples/CaseStudies/AppKit/AppKit+PresentationGalleryViewController.swift` · `PresentationGalleryViewController` | 修改 | 加「Alerts」一组：三种写法各一行 | 演示步骤 1 | 6 |
| `Examples/CaseStudies/AppKit/AppKitCaseStudies.swift`、`Examples/Examples.xcodeproj` | 修改 | 登记两页 | 出现在侧边栏 | 6 |
| `Sources/AppKitNavigation/Documentation.docc/AppKitNavigation.md` | 修改 | 概述加一段，登记 `AppKitCommand`；弹出一组补上警告框的说明 | 新接口要能从首页找到 | 6 |
| `swift-navigation-bindings` skill（iCloud 的 `AgentInstructions/Global/Skills/`） | 修改 | 加警告框、任务、键盘、拖放几节，常见错误表加几行 | 写 App 的 agent 靠它选接口 | 6 |

## 架构图

改了什么：

```text
AppKitNavigation
  Navigation/
+   Alert.swift
+     NSWindow, NSViewController . alert(_:onDismiss:action:)      AlertState
+     NSWindow, NSViewController . alert(error:onDismiss:)
    Sheet.swift
+     NSViewController.sheet(...)          windows, alerts, panels
~     SheetStyle                           asks its host for the window
  Bindings/
    NSAlert.swift
+     init(title:message:style:configure:) / addButton(_:role:action:)
~     init(state:handler:)                 lets the app quit
+   OnChange.swift
+     NSObject.onChange(of:initial:_:)
+   ViewTask.swift
+     NSView, NSViewController . task(priority:_:) / task(id:priority:_:)
+   NSViewCommands.swift
+     NSView.onCommand(_:isEnabled:perform:)
+     AppKitCommand                        .submit .delete .cancel .moveUp ...
+   FileDropDestination.swift
+     NSView, NSWindow . fileDropDestination(where:action:isTargeted:)
  Internal/
+   HeldTokens.swift                       tokens of onChange and task
+   OnScreenTask.swift                     uses RunLoopWait, observeRead
+   CommandMonitor.swift                   CommandMonitor, CommandInterpreter
+   FileDropView.swift                     FileDropView : NSView
~   RunLoopWait.swift                      on screen, as viewDidAppear sees it
```

一个按键怎样变成动作：

```text
NSApplication.sendEvent(keyDown)
+ -> CommandMonitor                        one local event monitor for the app
+      focused view of event.window
+        first responder is a field editor?  -> the text field it edits
+        composing with an input method?     -> let the key through
+      no command registered on that view    -> let the key through
+      CommandInterpreter.interpretKeyEvents -> [insertNewline:]
+      AppKitCommand that contains it, isEnabled()?
+        yes -> perform(), the key ends here
+        no  -> let the key through
  -> NSWindow.sendEvent -> keyDown(with:)
```

任务怎样起停：

```text
view.task(id:) { ... }
+ -> OnScreenTask
+      RunLoopWait.until(on screen)   -> start Task, keep the host while it runs
+      RunLoopWait.until(off screen)  -> cancel, wait to be on screen again
+      observeRead(id) says it changed
+        on screen   -> cancel, start again
+        off screen  -> remember it
```

## 界面原型图

两个示例页是新界面，弹出方式那一页多一组。

```text
┌─ + TasksViewController : XiblessViewController<NSView> ───────────────┐
│ While on screen                                                       │
│ ┌ + FormSection ────────────────────────────────────────────────────┐ │
│ │ + FormRow  Seconds on screen      [secondsLabel]                  │ │
│ │ + FormRow  Times started          [startsLabel]                   │ │
│ └───────────────────────────────────────────────────────────────────┘ │
│ Restarted by a value                                                  │
│ ┌ + FormSection ────────────────────────────────────────────────────┐ │
│ │ + FormRow  Look up   [queryField : NSTextField] [lookupIndicator] │ │
│ │ + FormRow  Result    [resultLabel]                                │ │
│ └───────────────────────────────────────────────────────────────────┘ │
│ Changes                                                               │
│ ┌ + FormSection ────────────────────────────────────────────────────┐ │
│ │ + FormRow  Size      [sizeControl : NSSegmentedControl] [Same]    │ │
│ │ + FormRow  [changesLabel]  "Small -> Large"                       │ │
│ └───────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────┘
┌─ + KeyboardViewController : XiblessViewController<NSView> ────────────┐
│ List                                                                  │
│ ┌ + FormSection ────────────────────────────────────────────────────┐ │
│ │ + FormRow  Filter    [filterField : NSSearchField]                │ │
│ │ ┌ NSScrollView > tableView : NSTableView ───────────────────────┐ │ │
│ │ │ Apples                                                        │ │ │
│ │ │ Bananas                                                       │ │ │
│ │ └───────────────────────────────────────────────────────────────┘ │ │
│ │ + FormRow  Opened    [openedLabel]                                │ │
│ └───────────────────────────────────────────────────────────────────┘ │
│ Files                                                                 │
│ ┌ + FormSection ────────────────────────────────────────────────────┐ │
│ │ + dropBox : NSBox   "Drop pictures here"  (accent border: target) │ │
│ │ + FormRow  Dropped   [droppedLabel]                               │ │
│ └───────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────┘
┌─ ~ PresentationGalleryViewController : XiblessViewController<NSView> ─┐
│ + FormSection "Alerts"                                                │
│ + FormRow  From an item       [itemAlertState]   [Show]               │
│ + FormRow  From an AlertState [stateAlertState]  [Show]               │
│ + FormRow  From an error      [errorAlertState]  [Show]               │
└───────────────────────────────────────────────────────────────────────┘
```

```text
+ TasksViewController : XiblessViewController<NSView>
+   FormSection "While on screen"
+     FormRow "Seconds on screen"
+       secondsLabel : NSTextField       value: model.secondsOnScreen, counted by task { }
+     FormRow "Times started"
+       startsLabel : NSTextField        value: model.startCount
+   FormSection "Restarted by a value"
+     FormRow "Look up"
+       queryField : NSTextField         value: model.query
+       lookupIndicator : NSProgressIndicator   bind(isAnimated: model.isLookingUp)
+     FormRow "Result"
+       resultLabel : NSTextField        value: model.result, set by task(id: model.query)
+   FormSection "Changes"
+     FormRow "Size"
+       sizeControl : NSSegmentedControl value: model.size
+       NSButton "Same"                  sets model.size to what it is
+     FormRow
+       changesLabel : NSTextField       value: model.changes, added to by onChange(of: model.size)
+ KeyboardViewController : XiblessViewController<NSView>
+   FormSection "List"
+     FormRow "Filter"
+       filterField : NSSearchField      onCommand: .moveUp .moveDown .submit .cancel
+     NSScrollView
+       tableView : NSTableView          bind(items:), bind(selection:); onCommand: .submit .delete
+     FormRow "Opened"
+       openedLabel : NSTextField        value: model.openedFruit
+   FormSection "Files"
+     dropBox : NSBox                    fileDropDestination(where: is a picture)
+     FormRow "Dropped"
+       droppedLabel : NSTextField       value: model.droppedFileNames
~ PresentationGalleryViewController : XiblessViewController<NSView>
+   FormSection "Alerts"
+     FormRow "From an item"
+       NSButton "Show"                  sheet(item: model.deletion) with NSAlert(title:)
+     FormRow "From an AlertState"
+       NSButton "Show"                  alert(model.alert)
+     FormRow "From an error"
+       NSButton "Show"                  alert(error: model.error)
```

## 详细设计

### 公开接口

```swift
extension NSAlert {
  public convenience init(
    title: String,
    message: String = "",
    style: NSAlert.Style = .warning,
    configure: (_ alert: NSAlert) -> Void = { _ in }
  )

  @discardableResult
  public func addButton(
    _ title: String, role: ButtonStateRole? = nil, action: @escaping () -> Void = {}
  ) -> NSButton
}

// NSWindow and NSViewController:
extension NSWindow {
  @discardableResult
  public func alert<Action>(
    _ state: UIBinding<AlertState<Action>?>,
    onDismiss: (() -> Void)? = nil,
    action handler: @escaping (_ action: Action?) -> Void
  ) -> ObserveToken

  // For an alert whose buttons only dismiss it.
  @discardableResult
  public func alert(
    _ state: UIBinding<AlertState<Never>?>, onDismiss: (() -> Void)? = nil
  ) -> ObserveToken

  @discardableResult
  public func alert<Failure: Error>(
    error: UIBinding<Failure?>, onDismiss: (() -> Void)? = nil
  ) -> ObserveToken
}

extension NSViewController {
  // The five shapes of NSWindow.sheet: isPresented, item, item with a binding, and both with `id:`.
  @discardableResult
  public func sheet<Item: Identifiable, Content: WindowBackedContent>(
    item: UIBinding<Item?>,
    onDismiss: (() -> Void)? = nil,
    content: @escaping (Item) -> Content
  ) -> ObserveToken
}

extension NSObject {
  @discardableResult
  public func onChange<Value: Equatable>(
    of value: @escaping () -> Value,
    initial: Bool = false,
    _ action: @escaping (_ oldValue: Value, _ newValue: Value) -> Void
  ) -> ObserveToken

  // The same with an action that takes nothing.
}

// NSView and NSViewController:
extension NSViewController {
  @discardableResult
  public func task(
    priority: TaskPriority = .userInitiated, _ action: @escaping @MainActor () async -> Void
  ) -> ObserveToken

  @discardableResult
  public func task<Identifier: Equatable>(
    id: @escaping () -> Identifier,
    priority: TaskPriority = .userInitiated,
    _ action: @escaping @MainActor () async -> Void
  ) -> ObserveToken
}

public struct AppKitCommand: Hashable, Sendable {
  public init(_ selectors: Selector...)

  public static let submit: Self     // insertNewline:
  public static let delete: Self     // deleteBackward:, deleteForward:
  public static let cancel: Self     // cancelOperation:
  public static let moveUp: Self
  public static let moveDown: Self
  public static let moveLeft: Self
  public static let moveRight: Self
}

extension NSView {
  @discardableResult
  public func onCommand(
    _ command: AppKitCommand,
    isEnabled: @escaping () -> Bool = { true },
    perform action: @escaping () -> Void
  ) -> ObserveToken
}

// NSView and NSWindow:
extension NSView {
  @discardableResult
  public func fileDropDestination(
    where isIncluded: @escaping (_ url: URL) -> Bool = { _ in true },
    action: @escaping (_ urls: [URL]) -> Void,
    isTargeted: @escaping (_ isTargeted: Bool) -> Void = { _ in }
  ) -> ObserveToken

  public func removeFileDropDestination()
}
```

用起来是这样：

```swift
contentWindow.sheet(item: $viewModel.trashRequest) { [unowned self] request in
  NSAlert(title: request.question, message: "macOS does not write them again.") { alert in
    alert.addButton("Move to Trash", role: .destructive) { self.viewModel.moveToTrash(request) }
    alert.addButton("Cancel", role: .cancel)
  }
}
contentWindow.sheet(item: $viewModel.failure) { NSAlert(title: $0.title, message: $0.explanation) }

task(id: { [unowned self] in viewModel.entry?.id }) { [unowned self] in
  try? await Task.sleep(for: .milliseconds(150))
  guard !Task.isCancelled else { return }
  await viewModel.findWriter()
}

tableView.onCommand(.submit, isEnabled: { [unowned self] in viewModel.hasSelection }) { [unowned self] in
  viewModel.openSelection()
}
tableView.onCommand(.delete) { [unowned self] in viewModel.removeSelection() }

contentWindow.fileDropDestination(where: { $0.pathExtension == "xniff" }) { [unowned self] urls in
  open(urls)
}
```

### 警告框与错误

- `SheetStyle` 不再存窗口，改存两个闭包：宿主准备好没有、宿主现在的窗口。窗口宿主照旧等 `isVisible`；视图控制器宿主等视图上屏，弹的时候取 `view.window`。
- 不挡退出靠 `alert.window.preventsApplicationTerminationWhenModal = false`，在构造器里设。读 `alert.window` 会提前建出窗口，不影响之后再加按钮。
- `alert(error:)` 给绑定里的错误一个编号（`ErrorIdentity`）：只在绑定被重新设置之后才再看一次错误，域、代码或本地化描述与上次不同，编号才变。编号变了，就收起旧的再弹新的。不在每次要用时现比，因为有的错误每次描述都不同、每次取 `userInfo` 都不相等，那样警告框会一直重弹、关不掉。
- 恢复：点第几个按钮，就在警告框下屏、状态清空之后，对 `(error as NSError).recoveryAttempter` 调一次 `attemptRecovery(fromError:optionIndex:)`。等清空之后才做，恢复又失败、再设回同一个错误时才会重新弹出。Swift 为 `RecoverableError` 建的那个执行者不是 `NSObject`，要按 `AnyObject` 调。没有恢复选项的只有一个「好」。
- `alert(_:onDismiss:action:)` 的 `action` 没有默认值：有默认值时，尾随闭包会被当成 `onDismiss`。

### 任务的生命周期

`OnScreenTask` 只弱引用宿主，由宿主的观察令牌持有。运行中的 `Task` 强引用宿主，做完或取消后放开，所以动作里可以写 `[unowned self]`。取消是协作式的：动作不理会取消的，会与新开的并存一段时间，宿主也晚些释放；文档写明 `Task.sleep` 之后要查 `Task.isCancelled`。

「在屏幕上」的判断：视图控制器先看 `isViewLoaded`，从不触发加载；然后是 `view.window?.isVisible == true && !view.isHiddenOrHasHiddenAncestor`。

### 键盘命令的分发

- 第一次登记时装上监视器，之后一直留着。焦点视图上没有登记过命令时，只多查一次关联对象。
- 焦点视图：`event.window` 的第一响应者；它是字段编辑器时，取它正在编辑的文本框。没有单元格视图的表格会亲自当字段编辑器的委托，这时不算表格有焦点。`NSTextInputClient.hasMarkedText()` 为真就放过。
- 系统调用各个本地监视器的先后没有保证，App 自己也装了监视器时，谁先看到按键不一定。
- `CommandInterpreter` 是一个不在响应链里的 `NSResponder`，覆写 `doCommand(by:)` 记下命令，覆写 `insertText(_:)` 丢掉文字。
- 已知限制：用户自定义的多段键绑定（先按一个前缀键）会被翻译两次；只影响登记了命令的视图。

### 文件拖放的视图

- `FileDropView` 的 `hitTest(_:)` 返回 `nil`，不进辅助功能树，不画东西。加进视图时垫在所有子视图下面，`autoresizingMask` 跟着变大小。窗口版加进 `contentView.superview`。
- 加到 `arrangesAllSubviews` 为真的 `NSSplitView` 上会多出一栏，这时 `reportIssue`，不添加。
- 操作优先 `.copy`，其次 `.generic`、`.link`，从不用 `.move`，免得来源删掉原文件。
- 动作在前、`isTargeted` 在后，与 SwiftUI 的 `dropDestination` 相同；反过来时，不写 `where:` 的调用会把第一个尾随闭包当成过滤条件。
- `performDragOperation` 只核对，动作放在 `concludeDragOperation`，这样动作里弹出阻塞的窗口时，拖着的图标已经收走。
- 悬停途中视图离开窗口，AppKit 不会说拖放已离开，所以由它自己补一次 `isTargeted(false)`；放到下一轮再补，因为窗口可能正在释放，那时回调会碰到已经没了的控制器。
- 窗口的框架视图会随 `styleMask` 换掉（例如有标题栏变成没有），之后要重新登记；写进文档注释。

## 影响

### 源码兼容性（source compatibility）

纯新增，现有调用点不用改。

行为变化一处：用 `NSAlert(state:handler:)` 建的警告框作为 sheet 弹着时，⌘Q 现在会先收起它再退出；以前没有反应。

### 下游影响

- 本仓库：`AppKitNavigation`、它的测试和 macOS 示例。
- 下游 App 改用新接口等 fork 发版后逐个项目做。

### 文档与示例

发版说明要写：由状态弹警告框与错误；视图控制器能挂警告框和面板；`task`、`onChange`、`onCommand`、`fileDropDestination`；`AlertState` 的警告框不再挡住退出。

## 落地步骤

1. **警告框** —— `NSAlert.swift`、`Alert.swift`、`Sheet.swift` 与测试
   - 行为：
     - 标题、说明、样式照参数；没加按钮时有系统的「好」。
     - 点按钮执行它的动作一次，再写回状态；取消键响应 Esc，危险键不响应回车。
     - `alert(_:)` 在状态有值时弹出，按钮的动作交给闭包，关掉后写回 `nil`，`onDismiss` 恰好一次。
     - `alert(error:)` 显示错误的描述；显示着时换成描述不同的错误，换一个警告框；相同的错误不重弹；警告框正在收起时来的新错误接着弹；描述每次都变的错误也关得掉，点按钮和退出都算。
     - 错误带恢复选项时，点哪个就执行哪个。
     - 弹着时请求退出，警告框先收起、状态写回，App 被问到；App 自己建的警告框照旧。
     - 视图控制器在 `viewDidLoad` 里挂的 sheet、警告框、面板，等视图上屏再弹；五种形状都能用；控制器释放时收起。
2. **值变了才做一次** —— `OnChange.swift` 与测试
   - 行为：
     - 值变了调用一次，收到旧值和新值；状态变了而值相等时不调用。
     - 默认第一次不调用；`initial: true` 时马上调用，新旧值相同。
     - 动作里读到的状态变了，不会再次调用。
     - 对象释放、token 取消后不再调用；动作里再改同一个值，会带着新的旧值再调用一次。
3. **随界面起停的任务** —— `OnScreenTask.swift`、`ViewTask.swift`、`RunLoopWait.swift` 与测试
   - 行为：
     - 视图上屏才开始；已经在屏幕上的马上开始。不触发视图加载。
     - 移出窗口、窗口关闭或收起、视图或上级隐藏时取消；回来重新开始。最小化也一样。
     - 同一轮里移走又放回，任务不中断。
     - `id` 变了取消旧的、开新的；`id` 相等不重开；离屏时变了，或与离屏同时变了，回来用新的。
     - 动作运行期间宿主不释放，结束或取消后能释放；token 取消后任务取消、不再开始。
4. **键盘命令** —— `NSViewCommands.swift`、`CommandMonitor.swift`、`NSView.swift` 与测试
   - 行为：
     - 表格有焦点时，回车和 Enter 执行 `.submit`，⌫ 和 ⌦ 执行 `.delete`，窗口的默认按钮不再响应；⌥⌫、⌘⌫ 不算。
     - `isEnabled` 为假、焦点在别处、没有登记的命令，按键照常走。
     - 单元格在编辑时，⌫ 删文字，不执行表格的 `.delete`；没有单元格视图的表格也一样。
     - 文本框在编辑时执行它自己的命令，文字与光标不变；输入法有待定文字时放过。
     - 同一命令再登记换掉前一个；token 取消后恢复原样；视图能释放。
     - sheet 和模态窗口里同样有效。
5. **文件拖放** —— `FileDropView.swift`、`FileDropDestination.swift` 与测试
   - 行为：
     - 有收得下的文件才接受，数字是收下的个数，动作只拿到收下的。
     - `isTargeted` 进入时为真，离开、落下、取消时为假，各一次；途中按住的键让来源不允许落下时也变假，松开再变真。
     - 松手时已经不收了，就不执行动作。
     - 窗口弹着 sheet 时不接受；里面自己接收拖放的控件优先；不挡点击。
     - 窗口换了内容控制器仍然有效；再登记换掉前一个，移除后不再接受；悬停途中移除会补一次 `isTargeted(false)`，窗口与控制器一起释放时不回调。
     - 加到会多出一栏的分栏视图上，报出来，不添加。
6. **示例与文档** —— 三个示例页、DocC 首页、skill
   - 行为：示例能编译；新接口在 DocC 首页能找到，生成时没有新的警告。
7. **整体验证** —— macOS 27 与 26.6 上跑全部 AppKit 测试（默认与 `AppKitPlus` 两种配置）；示例 App 编译；示例页渲染成图片检查

## 实测结果

最终库代码：

| 环境 | 配置 | XCTest | Swift Testing |
|---|---|---|---|
| macOS 27.2.1（MacBook，`swift test`） | 默认 | 291 条全过 | 164 条全过 |
| 同上 | `AppKitPlus` 0.34.0 | 330 条全过 | 169 条全过 |
| macOS 26.6.2（虚拟机，跑本机编好的测试包） | 默认 | 291 条全过 | 164 条全过 |
| 同上 | `AppKitPlus` 0.29.0，只跑它专有的 | 39 条全过 | 6 条全过 |

- Swift Testing 里各有 2 条原本就登记着的已知问题，不算失败。
- `SwiftNavigationTests` 在 macOS 27.2.1 上除 `ButtonStateTests.testAsyncAnimationWarning()` 外全过；那条在 `main` 上本来就失败，与令牌的改动无关。
- 示例 App（`CaseStudies`，macOS）用 `xcodebuild` 正式编译通过，新代码没有警告。
- 文档用 `docc convert` 转换：警告与 `main` 逐条相同。
- **真实 App 里的端到端检查**（用系统注入的真按键与真鼠标，macOS 26 与 27 结果相同）：回车、Enter、⌫、⌦ 执行登记的动作，⌥⌫ 与方向键照常；没有选中行时回车仍归默认按钮；文本框里 ↓ 与 Esc 执行动作而编辑不断；拖三个文件只收下两个 App；弹着警告框按 ⌘Q，警告框收起、状态写回、App 被问到；双击警告框按钮，动作只跑一次。
- 三个示例页用不显示窗口的小程序渲染成图片看过，内容正确。
- 与预期不符的发现：系统调用各个本地按键监视器的先后没有保证；只有默认「好」的警告框，AppKit 自己就不挡退出。
- 没能复现的：视图离屏的同一刻改了任务的 `id`，旧代码可能多启动一次。只补了判断，测试在旧代码上也通过。
- 没做的验证：macOS 14、15 没有环境，没测。

## 后续项

- **下游 App 改用新接口**：等 fork 发版后逐个项目做，先列清单。Machina 的几个窗口控制器最合适。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-27 | Created as Draft | 用户要继续给 AppKitNavigation 加功能；计划内的后续项都在等发版，于是重新统计下游还在手写什么，排出四块 |
| 2026-12-27 | 范围 | 用户选择四块放在一份提案里做 |
| 2026-12-27 | 可选工序 | 用了做小实验，没用独立方案对比、带验收 |
| 2026-12-27 | 重新加回 `NSViewController.sheet`，内容换成窗口、警告框、面板 | 0005 删掉的那个收视图控制器，与 `present` 重复；这个不重复，下游为它手写「等窗口再挂」 |
| 2026-12-27 | 任务的起停照 AppKit 的出现、消失 | 否了照 SwiftUI「移出层级才取消」：下游手写的都是前者，最小化后继续轮询没有意义 |
| 2026-12-27 | 按命令登记，不按键码 | 系统的键绑定已经把回车与 Enter、⌫ 与 ⌥⌫ 分好了，自己比键码容易漏 |
| 2026-12-27 | 只有视图自己有焦点才算 | 否了「焦点在子视图里也算」：监视器先于视图收到按键，那样会抢走里面表格的方向键 |
| 2026-12-27 | 命令的动作不返回「处理了没有」，条件另给 `isEnabled` | 两种返回类型的重载并存时，多行闭包编译不过 |
| 2026-12-27 | 拖放用垫底的透明视图 | 否了替换类和接管窗口的委托：前者与 0012 冲突，后者会占用 App 的委托 |
| 2026-12-27 | Accepted | 用户批准，开始实现；没用几步同时做、每步交给 subagent |
| 2026-12-27 | `alert(_:action:)` 拆出一个给 `AlertState<Never>` 的 | `action` 有默认值时，尾随闭包会被当成 `onDismiss` |
| 2026-12-27 | `fileDropDestination` 的动作放在 `isTargeted` 前面 | 与 SwiftUI 相同，尾随闭包也不会配错 |
| 2026-12-27 | `ObserveToken.cancel()` 放开锁之后才调用 `onCancel` | 拖放正悬停时移除，会在取消里回调 App 的高亮闭包；否了只在拖放这一处延后回调，因为任何在取消里回调 App 的地方都会遇到 |
| 2026-12-27 | 实现完成，待用户看过后收尾 | 不另写使用指南或实现说明：用法在文档注释、DocC 首页与示例页里；没有新术语 |
| 2026-12-27 | Implemented | 用户看过后验收，合进 `main` 并推送，取号 0019 |
