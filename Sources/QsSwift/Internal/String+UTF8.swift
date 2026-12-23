/// String operations on UTF-8 bytes, for the separators of the query syntax.
///
/// A `Character` can hold a separator together with its neighbours: a combining mark joins what is
/// before it, LF joins CR, and U+0600 joins what is after it. `firstIndex(of:)`, `hasSuffix`,
/// `contains`, `count` and Foundation's searches then miss the separator. Node compares code units.
/// Separators and escapes are ASCII, so a byte that matches is always a whole code point.
extension String {
  /// Whether the text ends in `[]`.
  @inline(__always)
  var hasEmptyBracketsSuffix: Bool {
    let bytes = utf8
    guard bytes.last == UInt8(ascii: "]") else { return false }
    return bytes.dropLast().last == UInt8(ascii: "[")
  }

  /// The text without its last two bytes. Only for text that ends in `[]`.
  @inline(__always)
  func droppingEmptyBracketsSuffix() -> String {
    String(self[..<utf8.index(utf8.endIndex, offsetBy: -2)])
  }

  /// The text without one leading `?`.
  @inline(__always)
  func droppingQueryPrefix() -> String {
    utf8.first == UInt8(ascii: "?") ? String(self[utf8.index(after: utf8.startIndex)...]) : self
  }

  /// The first occurrence of `target`, which must not be empty, at or after `start`.
  func literalRange(of target: String, from start: Index) -> Range<Index>? {
    guard let first = target.utf8.first else { return nil }
    let length = target.utf8.count
    var rest = utf8[start...]
    while let candidate = rest.firstIndex(of: first) {
      rest = rest[candidate...]
      if length == 1 || rest.starts(with: target.utf8) {
        return candidate..<utf8.index(candidate, offsetBy: length)
      }
      rest = rest.dropFirst()
    }
    return nil
  }

  /// Replaces every occurrence of `target`, which must not be empty.
  func replacingLiteral(_ target: String, with replacement: String) -> String {
    var result = ""
    var copied = startIndex
    while let match = literalRange(of: target, from: copied) {
      result += self[copied..<match.lowerBound]
      result += replacement
      copied = match.upperBound
    }
    return copied == startIndex ? self : result + self[copied...]
  }

  /// The text of `bytes`, which were cut from a `String` next to ASCII characters.
  @inline(__always)
  static func text<Bytes: Collection>(_ bytes: Bytes) -> String where Bytes.Element == UInt8 {
    // swiftlint:disable:next optional_data_string_conversion
    String(decoding: bytes, as: UTF8.self)
  }
}
