import Foundation

extension Utils {
  /// Interpret numeric entities in a string, converting them to their Unicode characters.
  ///
  /// Supports **decimal** (`&#9731;`) and, as a QsSwift extension, **hexadecimal** (`&#x2603;` /
  /// `&#X2603;`) forms, with ASCII digits only. Following Node `qs` 6.17.2 (and HTML):
  /// - a high-surrogate entity immediately followed by a low-surrogate entity combines into one
  ///   scalar (older ISO-8859-1 output wrote astral characters that way);
  /// - any other surrogate half, and any value above U+10FFFF, becomes U+FFFD.
  ///
  /// Digit runs of any length are consumed in linear time: the value stops growing once it is past
  /// U+10FFFF, so it never overflows.
  ///
  /// - Parameter str: The input string potentially containing numeric entities.
  /// - Returns: A new string with numeric entities replaced by their corresponding characters.
  @usableFromInline
  static func interpretNumericEntities(_ str: String) -> String {
    guard str.utf8.count >= 4, str.utf8.contains(0x26) else { return str }

    let utf8 = str.utf8
    var result = ""
    result.reserveCapacity(utf8.count)
    var copiedUpTo = utf8.startIndex
    var index = utf8.startIndex

    while index != utf8.endIndex {
      guard utf8[index] == 0x26, let (code, afterEntity) = numericEntity(in: utf8, at: index) else {
        index = utf8.index(after: index)
        continue
      }

      result += str[copiedUpTo..<index]
      var next = afterEntity
      switch code {
      case 0xD800...0xDBFF:
        if let (low, afterLow) = numericEntity(in: utf8, at: afterEntity), (0xDC00...0xDFFF).contains(low) {
          let combined = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
          result.unicodeScalars.append(Unicode.Scalar(UInt32(combined))!)  // swiftlint:disable:this force_unwrapping
          next = afterLow
        } else {
          result.unicodeScalars.append(replacementScalar)
        }
      default:
        result.unicodeScalars.append(Unicode.Scalar(UInt32(code)) ?? replacementScalar)
      }
      index = next
      copiedUpTo = next
    }

    if copiedUpTo == utf8.startIndex { return str }
    result += str[copiedUpTo...]
    return result
  }

  private static let replacementScalar: Unicode.Scalar = "\u{FFFD}"

  /// Parses `&#digits;` or `&#xhex;` at `start` (which holds `&`). Returns the value, capped just
  /// above U+10FFFF, and the index after `;`; `nil` when the text there is not an entity.
  @inline(__always)
  private static func numericEntity(
    in utf8: String.UTF8View,
    at start: String.UTF8View.Index
  ) -> (Int, String.UTF8View.Index)? {
    guard start != utf8.endIndex, utf8[start] == 0x26 else { return nil }  // &
    var index = utf8.index(after: start)
    guard index != utf8.endIndex, utf8[index] == 0x23 else { return nil }  // #
    index = utf8.index(after: index)
    guard index != utf8.endIndex else { return nil }

    var radix = 10
    if utf8[index] == 0x78 || utf8[index] == 0x58 {  // x / X
      radix = 16
      index = utf8.index(after: index)
    }

    let cap = 0x110000
    var value = 0
    var digits = 0
    while index != utf8.endIndex, let digit = digitValue(utf8[index], radix: radix) {
      if value < cap { value = min(value * radix + digit, cap) }
      digits += 1
      index = utf8.index(after: index)
    }
    guard digits > 0, index != utf8.endIndex, utf8[index] == 0x3B else { return nil }  // ;
    return (value, utf8.index(after: index))
  }

  @inline(__always)
  private static func digitValue(_ byte: UInt8, radix: Int) -> Int? {
    switch byte {
    case 0x30...0x39: return Int(byte - 0x30)
    case 0x61...0x66 where radix == 16: return Int(byte - 0x61) + 10
    case 0x41...0x46 where radix == 16: return Int(byte - 0x41) + 10
    default: return nil
    }
  }
}
