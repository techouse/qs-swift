import Foundation

extension QsSwift.Decoder {
  /// Splits a single key into segments (respecting dot-notation and depth rules),
  /// then builds the nested structure for that key and assigns `value` at the leaf.
  ///
  /// Example:
  ///   givenKey: "a[b][0][]"            → segments: ["a", "[b]", "[0]", "[]"]
  ///   givenKey: "a.b.c" (allowDots)    → segments: ["a", "[b]", "[c]"]
  ///   → `parseObject(...)` turns segments into the nested fragment and assigns the leaf.
  ///
  /// - Parameters:
  ///   - givenKey: The raw key (may include brackets and/or dots).
  ///   - value: The decoded RHS value to insert.
  ///   - options: Active `DecodeOptions`.
  ///   - valuesParsed: `true` if `value` already reflects comma splitting, decoder, etc.
  /// - Returns: A nested map/array fragment suitable for merging into the root object.
  /// - Throws: `.depthExceeded` (if `strictDepth == true` and `depth` is exceeded).
  @usableFromInline
  internal static func parseKeys(
    givenKey: String?,
    value: Any?,
    options: DecodeOptions,
    valuesParsed: Bool
  ) throws -> Any? {
    guard let givenKey, !givenKey.isEmpty else { return nil }
    return try parseKeysNode(
      givenKey: givenKey,
      value: DecodeInput.value(from: value),
      options: options,
      valuesParsed: valuesParsed
    )
    .map(DecodeFinalizer.uncompacted)
  }

  /// `parseKeys` on the decoder's own containers (see `parseObjectNode`).
  internal static func parseKeysNode(
    givenKey: String,
    value: Any,
    options: DecodeOptions,
    valuesParsed: Bool
  ) throws -> Any? {
    if givenKey.isEmpty { return nil }

    let segments = try splitKeyIntoSegments(
      originalKey: givenKey,
      allowDots: options.getAllowDots,
      maxDepth: options.depth,
      strictDepth: options.strictDepth
    )

    return try parseObjectNode(
      chain: segments,
      value: value,
      options: options,
      valuesParsed: valuesParsed
    )
  }

  /// Converts a key into bracket segments, enforcing depth and dot‑notation rules.
  ///
  /// Steps:
  /// 1. If `allowDots == true`, rewrite top‑level `.segment` into `[segment]` (dots inside brackets are ignored).
  /// 2. If `maxDepth == 0`, never split brackets (return the normalized key as a single segment).
  /// 3. Otherwise, extract up to `maxDepth` **balanced** bracket groups (including the brackets).
  /// 4. If there is a remainder:
  ///     • when `strictDepth == true` **and** all processed groups were well‑formed, throw `.depthExceeded`.
  ///     • otherwise (depth overflow **or** unterminated bracket group), stash the raw remainder
  ///       starting at the next unprocessed `'['` as a **single synthetic segment** by wrapping it:
  ///       `"[" + remainder + "]"`.
  ///
  /// Examples:
  ///   "a[b][c]"                   → ["a", "[b]", "[c]"]
  ///   "a.b.c" (allowDots)        → ["a", "[b]", "[c]"]
  ///   "a.b.c" (allowDots, depth=1, strictDepth=false) → ["a", "[b]", "[[c]]"]
  ///   "a[b][c][d]" (depth=2, strictDepth=false)      → ["a", "[b]", "[c]", "[[d]]"]
  ///   "a[b[c" (unterminated)                            → ["a", "[[b[c]"]
  ///
  /// - Parameters:
  ///   - originalKey: The input key string.
  ///   - allowDots: Whether `.` should be treated as `[segment]` at top level.
  ///   - maxDepth: Maximum number of bracket segments to extract.
  ///   - strictDepth: Throw instead of collapsing remainder when over limit and well‑formed.
  /// - Returns: An array of segments to drive `parseObject`.
  /// - Throws: `.depthExceeded` when `strictDepth == true` and the overflow is well‑formed.
  @usableFromInline
  internal static func splitKeyIntoSegments(
    originalKey: String,
    allowDots: Bool,
    maxDepth: Int,
    strictDepth: Bool
  ) throws -> [String] {
    // Apply top-level dot→bracket before depth handling. qs normalizes dots even when depth is 0.
    let key: String = allowDots ? dotToBracket(originalKey) : originalKey

    // Depth 0 semantics: never split bracket syntax.
    if maxDepth <= 0 {
      return [key]
    }

    // Prepare result; reserve based on '[' count.
    var segments: [String] = []
    // Work with a byte array for index arithmetic. A `Character` can hold a bracket and the
    // combining mark after it.
    let bytes = Array(key.utf8)
    let length = bytes.count
    segments.reserveCapacity(bytes.lazy.filter { $0 == openBracket }.count + 1)

    // Find the first '[' to separate the non-bracket parent prefix.
    var firstOpen = -1
    var idx = 0
    while idx < length, bytes[idx] != openBracket { idx += 1 }
    firstOpen = (idx < length) ? idx : -1

    // Append the parent prefix (if any).
    if firstOpen > 0 {
      segments.append(.text(bytes[0..<firstOpen]))
    } else if firstOpen == -1 {
      // No brackets at all → the whole key is a single literal segment.
      return [key]
    }

    // Walk bracket groups, collecting up to maxDepth balanced segments.
    var open = firstOpen
    var collected = 0
    var unterminated = false

    while open >= 0, collected < maxDepth {
      var i2 = open + 1
      var level = 1
      var close = -1

      // Balance nested '[' and ']' *within the same group* so "[with[inner]]" stays one segment.
      while i2 < length {
        if bytes[i2] == openBracket {
          level += 1
        } else if bytes[i2] == closeBracket {
          level -= 1
          if level == 0 {
            close = i2
            break
          }
        }
        i2 += 1
      }

      if close < 0 {
        // Unterminated bracket group: stop collecting; stash from `open` as opaque remainder.
        unterminated = true
        break
      }

      // Include the surrounding brackets for this balanced group.
      segments.append(.text(bytes[open...close]))
      collected += 1

      // Advance to the next '[' after this closed group.
      var nextOpen = close + 1
      while nextOpen < length, bytes[nextOpen] != openBracket { nextOpen += 1 }
      open = (nextOpen < length) ? nextOpen : -1
    }

    // Handle remainder (either depth overflow or unterminated group).
    if open >= 0 {
      if strictDepth && !unterminated {
        throw DecodeError.depthExceeded(maxDepth: maxDepth)
      }
      // Kotlin parity: wrap the raw remainder (from the next unprocessed '[') in one synthetic segment.
      segments.append("[" + .text(bytes[open..<length]) + "]")
    }

    return segments
  }

  // MARK: - Dot → Bracket converter (when allowDots = true)

  /// Rewrites `.segment` into `[segment]` when dot‑notation is enabled.
  ///
  /// Depth‑aware: only splits dots at **top level** (depth == 0); dots inside brackets
  /// are preserved. Skips pathological `..` and `.[` cases:
  /// - leading "." is preserved (e.g. ".a" → ".a")
  /// - the first dot in "a..b" is preserved (→ "a.[b]")
  /// - a dot before "[" is preserved ("a.[b]" stays "a.[b]", so the parent key is "a."), as in qs
  ///
  /// This is the active implementation used by `splitKeyIntoSegments` (the old regex‑based
  /// approach is retained above only for historical reference).
  #if QSBENCH_INLINE
    @inline(__always)
  #endif
  private static func dotToBracket(_ input: String) -> String {
    // Depth-aware scanner that only splits dots at top level.
    let bytes = Array(input.utf8)
    if !bytes.contains(dot) { return input }

    var out: [UInt8] = []
    out.reserveCapacity(bytes.count)
    let length = bytes.count
    var index = 0
    var depth = 0

    while index < length {
      let byte = bytes[index]
      switch byte {
      case openBracket:
        depth += 1
        out.append(byte)
        index += 1

      case closeBracket:
        if depth > 0 { depth -= 1 }
        out.append(byte)
        index += 1

      case dot:
        if depth == 0 {
          let hasNext = (index + 1) < length
          let next = hasNext ? bytes[index + 1] : 0

          if !hasNext || next == dot || next == openBracket {
            // Trailing dot, the first dot in "a..b", or a dot before a bracket: keep a
            // literal "." (qs: "a.[b]" → {"a.": {"b": …}}, like "a..b" → {"a.": {"b": …}}).
            out.append(dot)
            index += 1
          } else {
            // Normal split: ".segment" → "[segment]"
            var segmentEnd = index + 1
            while segmentEnd < length && bytes[segmentEnd] != dot && bytes[segmentEnd] != openBracket {
              segmentEnd += 1
            }
            out.append(openBracket)
            out.append(contentsOf: bytes[(index + 1)..<segmentEnd])
            out.append(closeBracket)
            index = segmentEnd
          }
        } else {
          out.append(dot)
          index += 1
        }

      case UInt8(ascii: "%"):
        // Preserve percent sequences verbatim; we never split on %2E here.
        out.append(byte)
        index += 1

      default:
        out.append(byte)
        index += 1
      }
    }

    return .text(out)
  }

  private static let openBracket = UInt8(ascii: "[")
  private static let closeBracket = UInt8(ascii: "]")
  private static let dot = UInt8(ascii: ".")
}
