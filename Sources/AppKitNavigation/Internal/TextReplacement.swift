#if canImport(AppKit) && !targetEnvironment(macCatalyst)

  import AppKit

  /// The one part of a text that has to be replaced to turn it into another.
  ///
  /// Replacing no more than that leaves alone what a text view knows about the rest: its layout, the
  /// selection, and with that what the user is about to copy.
  struct TextReplacement: Equatable {
    /// The part of the old text that goes.
    let range: NSRange
    /// The part of the new text that takes its place.
    let newRange: NSRange

    /// Compares two texts. The result is `nil` if they are equal.
    init?(from oldText: NSString, to newText: NSString) {
      self.init(from: oldText, to: newText, limits: { ($0, $1) })
    }

    /// Compares two texts and their attributes. The result is `nil` if they are equal.
    init?(from oldText: NSAttributedString, to newText: NSAttributedString) {
      self.init(from: oldText.string as NSString, to: newText.string as NSString) { prefix, suffix in
        let prefix = Self.commonPrefixLength(oldText, newText, limit: prefix)
        let shorterLength = min(oldText.length, newText.length)
        let suffix = Self.commonSuffixLength(
          oldText, newText, limit: min(suffix, shorterLength - prefix)
        )
        return (prefix, suffix)
      }
    }

    /// - Parameter limits: Reduces how much the texts have in common at their start and their end.
    private init?(
      from oldText: NSString,
      to newText: NSString,
      limits: (_ prefix: Int, _ suffix: Int) -> (prefix: Int, suffix: Int)
    ) {
      let (oldLength, newLength) = (oldText.length, newText.length)
      let shorterLength = min(oldLength, newLength)
      var prefix = shorterLength
      var suffix = shorterLength
      if oldLength != newLength || !oldText.isEqual(to: newText as String) {
        let (old, new) = (oldText.characters, newText.characters)
        prefix = Self.commonPrefixLength(old, new)
        if prefix > 0, UTF16.isLeadSurrogate(old[prefix - 1]) {
          prefix -= 1
        }
        suffix = Self.commonSuffixLength(old, new, limit: shorterLength - prefix)
        if suffix > 0, UTF16.isTrailSurrogate(old[oldLength - suffix]) {
          suffix -= 1
        }
      }
      (prefix, suffix) = limits(prefix, suffix)
      guard prefix < oldLength || prefix < newLength else { return nil }
      suffix = min(suffix, shorterLength - prefix)
      range = NSRange(location: prefix, length: oldLength - prefix - suffix)
      newRange = NSRange(location: prefix, length: newLength - prefix - suffix)
    }

    /// Where a range of the old text is in the new one, without the parts of it that are replaced.
    func newLocation(of oldRange: NSRange) -> NSRange {
      let start = oldRange.location
      let end = NSMaxRange(oldRange)
      let growth = newRange.length - range.length
      guard oldRange.length > 0 else {
        let location = start <= range.location ? start : max(start + growth, range.location)
        return NSRange(location: location, length: 0)
      }
      let newStart: Int
      if start >= NSMaxRange(range) {
        newStart = start + growth
      } else if start <= range.location {
        newStart = start
      } else {
        newStart = NSMaxRange(newRange)
      }
      let newEnd: Int
      if end <= range.location {
        newEnd = end
      } else if end >= NSMaxRange(range) {
        newEnd = end + growth
      } else {
        newEnd = range.location
      }
      guard newStart < newEnd else {
        return NSRange(location: min(newStart, newEnd), length: 0)
      }
      return NSRange(location: newStart, length: newEnd - newStart)
    }

    // MARK: - Comparing

    // NB: The characters are compared in blocks first. One by one, it takes a build without
    //     optimization a noticeable time to go through a long log.
    private static let blockLength = 4096

    private static func commonPrefixLength(_ old: [unichar], _ new: [unichar]) -> Int {
      let limit = min(old.count, new.count)
      var length = 0
      old.withUnsafeBufferPointer { old in
        new.withUnsafeBufferPointer { new in
          while length + blockLength <= limit,
            memcmp(old.baseAddress! + length, new.baseAddress! + length, blockLength * 2) == 0
          {
            length += blockLength
          }
          while length < limit, old[length] == new[length] {
            length += 1
          }
        }
      }
      return length
    }

    private static func commonSuffixLength(
      _ old: [unichar], _ new: [unichar], limit: Int
    ) -> Int {
      var length = 0
      old.withUnsafeBufferPointer { old in
        new.withUnsafeBufferPointer { new in
          while length + blockLength <= limit,
            memcmp(
              old.baseAddress! + (old.count - length - blockLength),
              new.baseAddress! + (new.count - length - blockLength),
              blockLength * 2
            ) == 0
          {
            length += blockLength
          }
          while length < limit, old[old.count - length - 1] == new[new.count - length - 1] {
            length += 1
          }
        }
      }
      return length
    }

    private static func commonPrefixLength(
      _ old: NSAttributedString, _ new: NSAttributedString, limit: Int
    ) -> Int {
      var length = 0
      while length < limit {
        var (oldRun, newRun) = (NSRange(), NSRange())
        let oldAttributes = old.attributes(at: length, effectiveRange: &oldRun)
        let newAttributes = new.attributes(at: length, effectiveRange: &newRun)
        guard (oldAttributes as NSDictionary).isEqual(to: newAttributes) else { break }
        length = min(NSMaxRange(oldRun), NSMaxRange(newRun))
      }
      return min(length, limit)
    }

    private static func commonSuffixLength(
      _ old: NSAttributedString, _ new: NSAttributedString, limit: Int
    ) -> Int {
      var length = 0
      while length < limit {
        var (oldRun, newRun) = (NSRange(), NSRange())
        let oldAttributes = old.attributes(at: old.length - length - 1, effectiveRange: &oldRun)
        let newAttributes = new.attributes(at: new.length - length - 1, effectiveRange: &newRun)
        guard (oldAttributes as NSDictionary).isEqual(to: newAttributes) else { break }
        length = min(old.length - oldRun.location, new.length - newRun.location)
      }
      return min(length, limit)
    }
  }

  extension NSString {
    fileprivate var characters: [unichar] {
      [unichar](unsafeUninitializedCapacity: length) { buffer, initializedCount in
        if let baseAddress = buffer.baseAddress {
          getCharacters(baseAddress, range: NSRange(location: 0, length: length))
        }
        initializedCount = length
      }
    }
  }
#endif
