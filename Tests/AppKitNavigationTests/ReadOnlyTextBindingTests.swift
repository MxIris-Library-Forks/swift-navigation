#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  @testable import AppKitNavigation
  import XCTest

  /// A text view that only shows a text follows it without losing what the user has selected in it,
  /// or the place they are reading at.
  final class ReadOnlyTextBindingTests: XCTestCase {
    // MARK: - Following the text

    @MainActor
    func testTheSelectionAndThePlaceStay() {
      for textKit in TextKit.allCases {
        let model = Report(lines(0..<300))
        let reader = makeReader(textKit)
        reader.view.bind(text: { model.text })
        settle()
        reader.select("line 40")
        reader.scroll(to: 1000)

        model.text += "appended\n"
        settle()
        XCTAssertEqual(reader.view.string, model.text)
        XCTAssertEqual(reader.selectedText, "line 40", "\(textKit)")
        XCTAssertEqual(reader.offset, 1000, "\(textKit)")

        model.text = model.text.replacingOccurrences(of: "line 200", with: "200")
        settle()
        model.text = "a longer first line, " + model.text
        settle()
        XCTAssertEqual(reader.view.string, model.text)
        XCTAssertEqual(reader.selectedText, "line 40", "\(textKit)")
        XCTAssertEqual(reader.offset, 1000, "\(textKit)")
      }
    }

    /// After a text has grown while the user scrolls back in it with a trackpad, TextKit 2 may take it
    /// for as high as the window for a moment. The scroll view goes to the top then, and stays there.
    ///
    /// That takes real events, which a test can't send, so this text view does the same on purpose.
    @MainActor
    func testThePlaceStaysWhenTheTextViewCollapses() {
      let model = Report(lines(0..<300))
      let window = makeWindow(width: 400, height: 300)
      let scrollView = NSScrollView()
      let textView = CollapsingTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
      textView.isVerticallyResizable = true
      textView.maxSize = NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)
      scrollView.documentView = textView
      window.contentView = scrollView
      window.orderFront(nil)
      XCTAssertNotNil(textView.textLayoutManager)
      textView.bind(text: { model.text })
      settle()
      let reader = Reader(scrollView: scrollView)
      reader.scroll(to: 2000)
      settle()

      textView.collapseCount = 1
      model.text += "appended\n"
      settle()
      XCTAssertEqual(textView.collapseCount, 0)
      XCTAssertGreaterThan(textView.frame.height, 3000)
      XCTAssertEqual(reader.offset, 2000)

      // NB: This is no reason to go to the end of a text that got shorter, or to stay beyond it.
      model.text = lines(0..<100)
      settle()
      let clipView = scrollView.contentView
      XCTAssertEqual(
        clipView.bounds.maxY, textView.frame.maxY + clipView.contentInsets.bottom, accuracy: 1
      )
    }

    @MainActor
    func testWhatIsLeftOfTheSelectionStaysSelected() {
      for textKit in TextKit.allCases {
        let model = Report("one two three four")
        let reader = makeReader(textKit)
        reader.view.bind(text: { model.text })

        reader.select("two th")
        model.text = "one two 3 four"
        settle()
        XCTAssertEqual(reader.selectedText, "two ", "\(textKit)")

        reader.select("o 3 f")
        model.text = "one second 3 four"
        settle()
        XCTAssertEqual(reader.selectedText, " 3 f", "\(textKit)")

        reader.select("eco")
        model.text = "one 2 3 four"
        settle()
        XCTAssertEqual(reader.selectedText, "", "\(textKit)")

        // NB: What takes the place of a part in the middle belongs to the selection.
        reader.select("one 2 3")
        model.text = "one two 3 four"
        settle()
        XCTAssertEqual(reader.selectedText, "one two 3", "\(textKit)")
      }
    }

    @MainActor
    func testTheTextHasTheFontAndTheColorOfTheView() {
      for textKit in TextKit.allCases {
        let model = Report("")
        let reader = makeReader(textKit)
        reader.view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        reader.view.textColor = .systemRed
        reader.view.bind(text: { model.text })

        for text in ["first", "", "again", "again and again", "something else"] {
          model.text = text
          settle()
          XCTAssertEqual(reader.view.string, text)
          guard !text.isEmpty else { continue }
          var range = NSRange()
          let attributes = reader.view.textStorage?.attributes(at: 0, effectiveRange: &range)
          XCTAssertEqual(attributes?[.font] as? NSFont, .monospacedSystemFont(ofSize: 13, weight: .regular), "\(text), \(textKit)")
          XCTAssertEqual(attributes?[.foregroundColor] as? NSColor, .systemRed, "\(text), \(textKit)")
          XCTAssertEqual(range.length, (text as NSString).length, "\(text), \(textKit)")
        }
      }
    }

    /// The font has no such characters, so the text view puts others in for them. What comes after is
    /// not to have those.
    @MainActor
    func testTextAfterCharactersFromAnotherFont() {
      // NB: Where the user has clicked, or what they have selected, decides on the typing attributes.
      let selections = [NSRange(location: 0, length: 0), NSRange(location: 2, length: 0), NSRange(location: 0, length: 2)]
      for (textKit, selection) in TextKit.allCases.flatMap({ textKit in selections.map { (textKit, $0) } }) {
        let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let model = Report("漢字")
        let reader = makeReader(textKit)
        reader.view.font = font
        reader.view.bind(text: { model.text })
        settle()

        for text in ["漢字abc", "漢字abc😀", "漢字abc😀def"] {
          reader.view.setSelectedRange(selection)
          model.text = text
          settle()
          let last = reader.view.textStorage?.attribute(
            .font, at: (text as NSString).length - 1, effectiveRange: nil
          )
          if text.last?.isASCII == true {
            XCTAssertEqual(last as? NSFont, font, "\(text), \(textKit), \(selection)")
          }
        }
      }
    }

    @MainActor
    func testUndoAfterTheTextWasReplaced() {
      for textKit in TextKit.allCases {
        let model = Report("one two three")
        let reader = makeReader(textKit)
        reader.view.isEditable = true
        reader.view.allowsUndo = true
        reader.view.bind(text: { model.text })
        settle()
        reader.view.insertText(" typed", replacementRange: NSRange(location: 13, length: 0))
        XCTAssertEqual(reader.view.undoManager?.canUndo, true)

        model.text = "1"
        settle()
        reader.view.undoManager?.undo()
        XCTAssertEqual(reader.view.string, "1", "\(textKit)")
      }
    }

    @MainActor
    func testAnEditOfTheTextIsTakenBackWithTheNextChange() {
      let model = Report("one two")
      let reader = makeReader(.two)
      reader.view.bind(text: { model.text })
      reader.view.insertText("typed ", replacementRange: NSRange(location: 0, length: 0))
      XCTAssertEqual(model.text, "one two")

      model.text = "one two three"
      settle()
      XCTAssertEqual(reader.view.string, "one two three")
    }

    @MainActor
    func testNobodyIsToldOfAnEditAndNothingCanBeUndone() {
      let model = Report("one")
      let reader = makeReader(.two)
      reader.view.isEditable = true
      reader.view.allowsUndo = true
      reader.view.bind(text: { model.text })
      let changeCount = Recorded(0)
      let observer = NotificationCenter.default.addObserver(
        forName: NSText.didChangeNotification, object: reader.view, queue: nil
      ) { _ in
        MainActor.assumeIsolated { changeCount.value += 1 }
      }
      defer { NotificationCenter.default.removeObserver(observer) }

      model.text = "one two"
      settle()
      XCTAssertEqual(reader.view.string, "one two")
      XCTAssertEqual(changeCount.value, 0)
      XCTAssertEqual(reader.view.undoManager?.canUndo, false)
    }

    // MARK: - Attributed text

    @MainActor
    func testAttributedTextFollowsItsAttributes() throws {
      for textKit in TextKit.allCases {
        // NB: The font has no such characters, so the text view puts others in for them.
        let model = Report("name 漢字 😀 value")
        let reader = makeReader(textKit)
        let readCount = Recorded(0)
        reader.view.bind(attributedText: {
          readCount.value += 1
          return model.attributedText
        })
        reader.select("value")
        XCTAssertEqual(reader.view.string, model.text)
        let edits = StorageEdits(try XCTUnwrap(reader.view.textStorage))

        model.revision += 1
        settle()
        XCTAssertEqual(readCount.value, 2)
        XCTAssertEqual(edits.ranges, [], "\(textKit)")

        model.highlightedRange = NSRange(location: 0, length: 4)
        settle()
        XCTAssertEqual(edits.ranges, [NSRange(location: 0, length: 4)], "\(textKit)")
        XCTAssertEqual(reader.color(at: 1), .systemRed, "\(textKit)")
        XCTAssertEqual(reader.color(at: 5), .labelColor, "\(textKit)")
        XCTAssertEqual(reader.selectedText, "value", "\(textKit)")

        model.highlightedRange = nil
        settle()
        model.text += "!"
        settle()
        XCTAssertEqual(reader.view.string, model.text)
        XCTAssertEqual(reader.color(at: 1), .labelColor, "\(textKit)")
        XCTAssertEqual(reader.selectedText, "value", "\(textKit)")
      }
    }

    /// A text storage has one paragraph style per paragraph, that of its first character. So a
    /// character that goes can take the style with it that the rest was given.
    @MainActor
    func testParagraphStylesFollowTheText() {
      let indented = NSMutableParagraphStyle()
      indented.headIndent = 40
      for textKit in TextKit.allCases {
        let model = StyledReport()
        model.text = NSMutableAttributedString(string: "* ", attributes: [.paragraphStyle: indented])
        model.text.append(NSAttributedString(string: "Name\nmore"))
        let reader = makeReader(textKit)
        reader.view.bind(attributedText: { model.text })
        settle()
        func headIndent(at location: Int) -> CGFloat? {
          let style = reader.view.textStorage?.attribute(.paragraphStyle, at: location, effectiveRange: nil)
          return (style as? NSParagraphStyle)?.headIndent
        }
        XCTAssertEqual(headIndent(at: 0), 40, "\(textKit)")

        reader.select("am")
        model.text = NSMutableAttributedString(string: "Name\nmore")
        settle()
        XCTAssertEqual(reader.view.string, "Name\nmore")
        XCTAssertNotEqual(headIndent(at: 0), 40, "\(textKit)")
        XCTAssertNotEqual(headIndent(at: 3), 40, "\(textKit)")
        XCTAssertEqual(reader.selectedText, "am", "\(textKit)")
      }
    }

    @MainActor
    func testAnEditOfAnAttributedTextIsTakenBackWithTheNextChange() {
      for textKit in TextKit.allCases {
        let model = Report("one two")
        let reader = makeReader(textKit)
        reader.view.isEditable = true
        reader.view.bind(attributedText: { model.attributedText })
        settle()
        reader.view.insertText("typed ", replacementRange: NSRange(location: 0, length: 0))

        model.text = "one"
        settle()
        XCTAssertEqual(reader.view.string, "one", "\(textKit)")
        reader.view.insertText("", replacementRange: NSRange(location: 0, length: 3))
        model.text = "one two three"
        settle()
        XCTAssertEqual(reader.view.string, "one two three", "\(textKit)")
      }
    }

    // MARK: - Lifetime

    @MainActor
    func testUnbindingAndBindingAgain() {
      let model = Report("one")
      let reader = makeReader(.two)
      reader.view.bind(text: { model.text })
      reader.view.unbindText()
      model.text = "two"
      settle()
      XCTAssertEqual(reader.view.string, "one")

      reader.view.bind(attributedText: { model.attributedText })
      reader.view.bind(text: { "fixed" })
      model.text = "three"
      settle()
      XCTAssertEqual(reader.view.string, "fixed")

      @UIBinding var comment = "comment"
      reader.view.bind(text: $comment)
      XCTAssertEqual(reader.view.string, "comment")
      reader.view.bind(text: { model.text })
      reader.view.insertText("!", replacementRange: NSRange(location: 0, length: 0))
      XCTAssertEqual(comment, "comment")
    }

    @MainActor
    func testTheTextViewIsReleased() {
      let model = Report("one")
      weak var weakView: NSTextView?
      autoreleasepool {
        let view = NSTextView()
        view.bind(text: { [unowned view] in view.isEditable ? model.text : "" })
        weakView = view
      }
      // NB: A text view that has shown a text is kept by AppKit for a moment, bound or not.
      XCTAssert(waitUntil { weakView == nil })
      model.text = "two"
      settle()
    }

    // MARK: - What is replaced

    func testReplacementsAreTheSmallestThatWillDo() {
      func replacement(_ old: String, _ new: String) -> [NSRange]? {
        TextReplacement(from: old as NSString, to: new as NSString).map { [$0.range, $0.newRange] }
      }
      func range(_ location: Int, _ length: Int) -> NSRange {
        NSRange(location: location, length: length)
      }
      XCTAssertNil(replacement("", ""))
      XCTAssertNil(replacement("same", "same"))
      XCTAssertEqual(replacement("", "new"), [range(0, 0), range(0, 3)])
      XCTAssertEqual(replacement("old", ""), [range(0, 3), range(0, 0)])
      XCTAssertEqual(replacement("ab", "abc"), [range(2, 0), range(2, 1)])
      XCTAssertEqual(replacement("abc", "bc"), [range(0, 1), range(0, 0)])
      XCTAssertEqual(replacement("a-c", "a+c"), [range(1, 1), range(1, 1)])
      XCTAssertEqual(replacement("aaa", "aa"), [range(2, 1), range(2, 0)])
      XCTAssertEqual(replacement("aa", "aaa"), [range(2, 0), range(2, 1)])
      XCTAssertEqual(replacement("one", "two"), [range(0, 3), range(0, 3)])
    }

    /// Two emoji may have one half in common. Neither half means anything on its own.
    func testEmojiAreReplacedAsAWhole() {
      let sameLead = TextReplacement(from: "x😀y" as NSString, to: "x😁y" as NSString)
      XCTAssertEqual(sameLead?.range, NSRange(location: 1, length: 2))
      XCTAssertEqual(sameLead?.newRange, NSRange(location: 1, length: 2))

      // NB: U+1F600 and U+1F200 end in the same half.
      let sameTrail = TextReplacement(
        from: "x\u{1F600}y" as NSString, to: "x\u{1F200}y" as NSString
      )
      XCTAssertEqual(sameTrail?.range, NSRange(location: 1, length: 2))
    }

    func testLongTextsAreComparedInFull() {
      let text = String(repeating: "0123456789", count: 3000)
      for position in [0, 4095, 4096, 8192, 12_345, 25_904, 29_999] {
        let changed = (text as NSString).replacingCharacters(
          in: NSRange(location: position, length: 1), with: "x"
        )
        let replacement = TextReplacement(from: text as NSString, to: changed as NSString)
        XCTAssertEqual(replacement?.range, NSRange(location: position, length: 1))
        XCTAssertEqual(replacement?.newRange, NSRange(location: position, length: 1))
      }
    }

    // MARK: - Support

    private enum TextKit: CaseIterable {
      case one
      case two
    }

    private func lines(_ range: Range<Int>) -> String {
      range.map { "line \($0)\n" }.joined()
    }

    @MainActor
    private func makeReader(_ textKit: TextKit) -> Reader {
      let window = makeWindow(width: 400, height: 300)
      let scrollView = NSTextView.scrollableTextView()
      let reader = Reader(scrollView: scrollView)
      if textKit == .one {
        // NB: Asking for it is what has the text view go back to TextKit 1.
        _ = reader.view.layoutManager
      }
      XCTAssertEqual(reader.view.textLayoutManager == nil, textKit == .one)
      window.contentView = scrollView
      window.orderFront(nil)
      return reader
    }
  }

  @MainActor
  private struct Reader {
    let scrollView: NSScrollView

    var view: NSTextView {
      scrollView.documentView as! NSTextView
    }

    var selectedText: String {
      (view.string as NSString).substring(with: view.selectedRange())
    }

    var offset: CGFloat {
      scrollView.contentView.bounds.minY
    }

    func select(_ text: String) {
      view.setSelectedRange((view.string as NSString).range(of: text))
    }

    func scroll(to offset: CGFloat) {
      scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
      scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func color(at location: Int) -> NSColor? {
      view.textStorage?.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
    }
  }

  /// A text view that is as high as the window after a layout, as many times as it is told to.
  private final class CollapsingTextView: NSTextView {
    var collapseCount = 0

    override func layout() {
      super.layout()
      guard collapseCount > 0 else { return }
      collapseCount -= 1
      setFrameSize(NSSize(width: frame.width, height: 300))
    }
  }

  /// The ranges of a text storage that were edited, not counting fonts that were put in after that.
  @MainActor
  private final class StorageEdits: NSObject, @preconcurrency NSTextStorageDelegate {
    var ranges: [NSRange] = []

    init(_ textStorage: NSTextStorage) {
      super.init()
      textStorage.delegate = self
    }

    func textStorage(
      _ textStorage: NSTextStorage,
      willProcessEditing editedMask: NSTextStorageEditActions,
      range editedRange: NSRange,
      changeInLength delta: Int
    ) {
      ranges.append(editedRange)
    }
  }

  @Observable
  @MainActor
  private final class StyledReport {
    var text = NSMutableAttributedString()
  }

  @Observable
  @MainActor
  private final class Report {
    var text: String
    var highlightedRange: NSRange?
    var revision = 0

    init(_ text: String) {
      self.text = text
    }

    var attributedText: NSAttributedString {
      _ = revision
      let attributedText = NSMutableAttributedString(
        string: text,
        attributes: [
          .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
          .foregroundColor: NSColor.labelColor,
        ]
      )
      if let highlightedRange {
        attributedText.addAttribute(.foregroundColor, value: NSColor.systemRed, range: highlightedRange)
      }
      return attributedText
    }
  }
#endif
