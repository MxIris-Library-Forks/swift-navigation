#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public import AppKit
public import SwiftNavigation

extension NSTextView {
    /// Establishes a two-way connection between a binding and the text view's text.
    ///
    /// ```swift
    /// commentTextView.bind(text: $model.comment)
    /// ```
    ///
    /// The text view shows the bound text, and writes each of the user's edits back, as
    /// ``AppKit/NSTextField/bind(text:)`` does for a text field. While an input method is still
    /// composing text, nothing is written back until the composition ends.
    ///
    /// A change to the binding replaces the text only when it differs from what the text view
    /// shows, and keeps the selection where it can. The user can't undo their edits of the previous
    /// text any more then. Changes that arrive while an input method is
    /// composing are skipped, so that the composition survives; the user's next edit writes the
    /// text view's text back.
    ///
    /// The binding learns of edits from notifications, and leaves the text view's delegate alone.
    ///
    /// - Parameter text: The binding to read from for the text, and write to when the user edits
    ///   it.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind(text: UIBinding<String>) -> ObserveToken {
        let bindingToken = establishBinding(
            text,
            to: \NSTextView.string,
            of: self,
            through: nil,
            observesKeyPath: false
        ) { textView, newText, _ in
            guard textView.string != newText, !textView.hasMarkedText() else { return }
            let selectedRanges = textView.selectedRanges
            textView.string = newText
            textView.forgetUndoableEdits()
            let length = (newText as NSString).length
            textView.selectedRanges = selectedRanges.map { selectedRange in
                let range = selectedRange.rangeValue
                let location = min(range.location, length)
                return NSValue(range: NSRange(location: location, length: min(range.length, length - location)))
            }
        }
        let editObserver = NotificationObserver(
            name: NSText.didChangeNotification, object: self
        ) { [weak self] _ in
            guard let self, !hasMarkedText(), text.wrappedValue != string else { return }
            text.wrappedValue = string
        }
        let token = ObserveToken {
            bindingToken.cancel()
            MainActor.runOnMainThread {
                editObserver.invalidate()
            }
        }
        observationTokens[\NSTextView.string] = token
        return token
    }

    /// Shows the text that a closure returns, and follows it as it changes.
    ///
    /// Use this for text that the user reads and copies but doesn't edit, such as a report or a log:
    ///
    /// ```swift
    /// reportTextView.isEditable = false
    /// reportTextView.bind(text: { [unowned self] in model.report })
    /// ```
    ///
    /// Only the part of the text that is different is replaced. So the text the user has selected
    /// stays selected, the view stays where it is scrolled to, and it takes little to add a few lines
    /// to a long text. If part of the selected text is replaced, the rest of it stays selected.
    ///
    /// To start at the top when the closure returns another text altogether, scroll there when what
    /// the text is about changes, with `onChange(of:initial:_:)`. To have a log
    /// stay at its end, bind ``AppKit/NSScrollView/bind(followsEnd:)`` of the scroll view as well.
    ///
    /// New text has the text view's `typingAttributes`, which follow its font and its color.
    ///
    /// A text view has one binding of its text at a time: this one replaces an earlier one, also one
    /// that writes edits back.
    ///
    /// If the user can edit the text after all, the next change replaces what they have typed, which
    /// can't be undone then, and changes that arrive while an input method is composing are skipped.
    ///
    /// - Parameter text: A closure that returns the text.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind(text: @escaping () -> String) -> ObserveToken {
        removeBinding(to: \NSTextView.string)
        let token = observeRead {
            text()
        } apply: { [weak self] newText, _ in
            guard let self, let textStorage, !hasMarkedText() else { return }
            // NB: Compared with what is there, rather than with the previous text: something else may
            //     have changed it.
            guard
                let replacement = TextReplacement(
                    from: textStorage.mutableString, to: newText as NSString
                )
            else { return }
            // NB: Without attributes, the text would take over those of the character before it. It has
            //     none in an empty text view, and a font for other characters where TextKit 1 has put
            //     one in.
            let replacedText = NSAttributedString(
                string: (newText as NSString).substring(with: replacement.newRange),
                attributes: typingAttributes
            )
            replaceText(replacement) {
                textStorage.replaceCharacters(in: replacement.range, with: replacedText)
            }
        }
        observationTokens[\NSTextView.string] = token
        return token
    }

    /// Shows the attributed text that a closure returns, and follows it as it changes.
    ///
    /// Works as ``AppKit/NSTextView/bind(text:)-(()->String)``. Text whose attributes are different
    /// is replaced as well.
    ///
    /// - Parameter attributedText: A closure that returns the text with its attributes.
    /// - Returns: A cancel token.
    @discardableResult
    public func bind(attributedText: @escaping () -> NSAttributedString) -> ObserveToken {
        removeBinding(to: \NSTextView.string)
        // NB: The text view is not asked for this one. It puts in other fonts where the given ones
        //     have no characters, so what it has need not be equal to what it was given.
        var shownText: NSAttributedString?
        let token = observeRead {
            attributedText()
        } apply: { [weak self] newText, _ in
            guard let self, let textStorage, !hasMarkedText() else { return }
            let newText = NSAttributedString(attributedString: newText)
            let oldText: NSAttributedString
            if let shownText, textStorage.mutableString.isEqual(to: shownText.string) {
                oldText = shownText
            } else {
                oldText = textStorage
            }
            defer { shownText = newText }
            guard let replacement = TextReplacement(from: oldText, to: newText) else { return }
            replaceText(replacement) {
                textStorage.beginEditing()
                textStorage.replaceCharacters(
                    in: replacement.range,
                    with: newText.attributedSubstring(from: replacement.newRange)
                )
                textStorage.setParagraphStyles(of: newText, around: replacement.newRange)
                textStorage.endEditing()
            }
        }
        observationTokens[\NSTextView.string] = token
        return token
    }

    /// Edits the text storage with `edit`, and keeps the selection and the place.
    private func replaceText(_ replacement: TextReplacement, edit: () -> Void) {
        let selectedRanges = selectedRanges.map {
            NSValue(range: replacement.newLocation(of: $0.rangeValue))
        }
        let place = Place(self)
        defer { place?.restore() }
        edit()
        forgetUndoableEdits()
        // NB: AppKit moves the selection along with the text, but gives it up if the replaced text is
        //     in the middle of it.
        if self.selectedRanges != selectedRanges {
            self.selectedRanges = selectedRanges
        }
    }

    /// Takes back the offer to undo what the user has typed, after the text was replaced.
    ///
    /// The undo manager remembers edits by where they were. Undoing one that is beyond the end of the
    /// present text raises an exception.
    private func forgetUndoableEdits() {
        guard let textStorage else { return }
        // NB: Only these, since others in the window may use the same undo manager.
        undoManager?.removeAllActions(withTarget: textStorage)
    }

    /// Where a text view that uses TextKit 2 is scrolled to.
    ///
    /// Such a text view only lays out what is in view, and goes by estimates for the rest. After the
    /// text has grown while the user scrolls back in it, the estimate can be no higher than the window
    /// for a moment. Then the scroll view goes to the top, and stays there. Any text view does that,
    /// whoever adds to its text; measured on macOS 26.6 and 27.2.
    @MainActor
    private struct Place {
        private let textView: NSTextView
        private let scrollView: NSScrollView
        private let origin: NSPoint
        /// Where the text in view starts.
        private let location: Int

        init?(_ textView: NSTextView) {
            guard textView.window != nil,
                let textLayoutManager = textView.textLayoutManager,
                let scrollView = textView.enclosingScrollView, scrollView.documentView === textView,
                let viewportRange = textLayoutManager.textViewportLayoutController.viewportRange
            else { return nil }
            self.textView = textView
            self.scrollView = scrollView
            origin = scrollView.contentView.bounds.origin
            location = textLayoutManager.offset(
                from: textLayoutManager.documentRange.location, to: viewportRange.location
            )
        }

        func restore() {
            // NB: Would happen at the end of this turn of the run loop anyway.
            textView.layoutSubtreeIfNeeded()
            let clipView = scrollView.contentView
            guard clipView.bounds.minY < origin.y - 1,
                let textLayoutManager = textView.textLayoutManager
            else { return }
            // NB: With the text from there to the end laid out, the height is right. In a log, that
            //     is not much.
            let documentRange = textLayoutManager.documentRange
            let length = textView.textStorage?.length ?? 0
            let start = textLayoutManager.location(
                documentRange.location, offsetBy: min(location, length)
            )
            if let range = NSTextRange(
                location: start ?? documentRange.location, end: documentRange.endLocation
            ) {
                textLayoutManager.ensureLayout(for: range)
            }
            textView.needsLayout = true
            textView.layoutSubtreeIfNeeded()
            let bounds = clipView.constrainBoundsRect(
                NSRect(origin: origin, size: clipView.bounds.size)
            )
            clipView.scroll(to: bounds.origin)
            scrollView.reflectScrolledClipView(clipView)
        }
    }

    /// Removes the binding established with one of the `bind(text:)` methods or with
    /// ``AppKit/NSTextView/bind(attributedText:)``. The text stays.
    public func unbindText() {
        removeBinding(to: \NSTextView.string)
    }
}

extension NSTextStorage {
    /// Gives the paragraphs around a range the styles that they have in another text, which has the
    /// same characters.
    ///
    /// A text storage has one style for each paragraph, that of its first character. What is left of a
    /// paragraph whose start was replaced has the style of a character that is gone.
    @MainActor
    fileprivate func setParagraphStyles(of text: NSAttributedString, around range: NSRange) {
        let paragraphRange = (text.string as NSString).paragraphRange(for: range)
        var differences: [(style: NSParagraphStyle?, range: NSRange)] = []
        text.enumerateAttribute(.paragraphStyle, in: paragraphRange) { style, range, _ in
            let style = style as? NSParagraphStyle
            enumerateAttribute(.paragraphStyle, in: range) { presentStyle, range, _ in
                if presentStyle as? NSParagraphStyle != style {
                    differences.append((style, range))
                }
            }
        }
        for (style, range) in differences {
            if let style {
                addAttribute(.paragraphStyle, value: style, range: range)
            } else {
                removeAttribute(.paragraphStyle, range: range)
            }
        }
    }
}
#endif
