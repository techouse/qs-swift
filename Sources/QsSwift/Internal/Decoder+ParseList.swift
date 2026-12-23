import Foundation

extension QsSwift.Decoder {
  /// Interprets a would‑be list element and enforces list limits (used by both
  /// `parseQueryStringValues` and `parseObject`).
  ///
  /// Behavior:
  /// - If `options.comma == true` and `value` is a non-empty `String` containing commas,
  ///   split it into a `[String]` (preserving empty segments). Example: `"a,,b"` → `["a", "", "b"]`.
  /// - If `throwOnLimitExceeded == true`, validates every comma group before splitting and
  ///   validates the *next* scalar append to a non-empty list (`currentListLength`) against
  ///   `listLimit`.
  /// - Comma groups under `[]=` are nested values and count as one outer list element.
  ///
  /// - Parameters:
  ///   - value: The raw (decoded) RHS value for the current key part.
  ///   - options: The active `DecodeOptions`.
  ///   - currentListLength: The current length of the list under construction for this key, if any.
  /// - Returns: Either the original `value`, or a `[String]` when comma-splitting applies.
  /// - Throws: `.listLimitExceeded`.
  #if QSBENCH_INLINE
    @inline(__always)
  #endif
  @usableFromInline
  internal static func parseListValue(
    _ value: Any?,
    options: DecodeOptions,
    currentListLength: Int
  ) throws -> Any? {
    if let stringVal = value as? String, !stringVal.isEmpty, options.comma, stringVal.utf8.contains(0x2C) {
      if options.throwOnLimitExceeded {
        var commaCount = 0
        for byte in stringVal.utf8 where byte == 0x2C {
          commaCount += 1
          if commaCount >= options.listLimit {
            throw DecodeError.listLimitExceeded(limit: options.listLimit)
          }
        }
      }
      return splitCommaValue(stringVal)
    }

    // Only growing an existing list can exceed the limit: a scalar is not a list, even at
    // a zero or negative `listLimit` (qs 6.17.0, #627).
    if options.throwOnLimitExceeded, currentListLength > 0, currentListLength >= options.listLimit {
      throw DecodeError.listLimitExceeded(limit: options.listLimit)
    }

    return value
  }

  /// `parseListValue` for decoder values: a comma-split value becomes a `DecodeList`.
  @inline(__always)
  internal static func listValue(
    _ value: Any,
    options: DecodeOptions,
    currentListLength: Int
  ) throws -> Any {
    let parsed = try parseListValue(value, options: options, currentListLength: currentListLength)
    if let parts = parsed as? [String] {
      return DecodeList(parts.lazy.map { $0 as Any })
    }
    return parsed ?? value
  }

  /// Splits a comma-separated scalar preserving empty segments.
  private static func splitCommaValue(_ value: String) -> [String] {
    var parts: [String] = []
    let reserveHint = min(value.utf8.count, 7) + 1
    parts.reserveCapacity(reserveHint)

    var start = value.startIndex
    while true {
      let comma = value.utf8[start...].firstIndex(of: 0x2C)
      let end = comma ?? value.endIndex
      parts.append(String(value[start..<end]))

      guard let comma else { break }
      start = value.utf8.index(after: comma)
    }

    return parts
  }
}
