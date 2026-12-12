import Foundation

extension QsSwift.Decoder {
  /// Builds a nested structure from a chain of key segments, inserting `value` at the leaf.
  ///
  /// Handles:
  /// - "[]" segments:
  ///   - When `parseLists == true`:
  ///     * `allowEmptyLists` → `[]` for empty or `nil` (when `strictNullHandling`)
  ///     * otherwise wraps scalars into single‑element lists
  ///   - When `parseLists == false`: treat as a dictionary with string key "0"
  /// - Numeric bracket segments like "[0]":
  ///   - When `parseLists == true` and index < `listLimit`, produces a list shell filled with
  ///     `Undefined` up to the index, then assigns the leaf at that index.
  ///   - Otherwise produces a dictionary with the string key.
  /// - Key dot mapping: when `options.getDecodeDotInKeys == true`, `"%2E"/"%2e"` inside key segments
  ///   map to literal "." (case‑insensitive).
  /// - Array normalization: arrays of optionals are normalized to arrays of `Any` by mapping `nil → NSNull`.
  ///
  /// - Parameters:
  ///   - chain: Segments returned by `splitKeyIntoSegments`.
  ///   - value: The RHS value for the leaf (already post-processed if `valuesParsed == true`).
  ///   - options: Active `DecodeOptions`.
  ///   - valuesParsed: If `true`, `value` has already gone through decoder/comma logic.
  /// - Returns: The nested fragment (array or dictionary) to be merged into the root.
  @usableFromInline
  internal static func parseObject(
    chain: [String],
    value: Any?,
    options: DecodeOptions,
    valuesParsed: Bool
  ) throws -> Any? {
    let node = try parseObjectNode(
      chain: chain,
      value: DecodeInput.value(from: value),
      options: options,
      valuesParsed: valuesParsed
    )
    return DecodeFinalizer.uncompacted(node)
  }

  /// `parseObject` on the decoder's own containers: `value` must already be a decoder value
  /// (see `DecodeInput`), and the result is a `DecodeList` or `DecodeMap` fragment.
  internal static func parseObjectNode(
    chain: [String],
    value: Any,
    options: DecodeOptions,
    valuesParsed: Bool
  ) throws -> Any {
    // Compute current list length if the last segment is "[]"
    let currentListLength: Int = {
      guard let last = chain.last, last == "[]" else { return 0 }
      let parentKey = chain.dropLast().joined()
      guard let idx = parseJavaScriptArrayIndex(parentKey),
        let outer = value as? DecodeList,
        let item = outer[idx]
      else { return 0 }
      if let inner = item as? DecodeList {
        return inner.length
      }
      if let str = item as? String {
        return str.utf16.count
      }
      return 0
    }()

    var leaf: Any =
      valuesParsed
      ? value
      : try listValue(
        value,
        options: options,
        currentListLength: currentListLength
      )
    // A comma split of object input past `listLimit` overflows like any other list (qs 6.17.2).
    if !valuesParsed, value is String, let list = leaf as? DecodeList,
      list.length > options.listLimit
    {
      leaf = try DecodeMerge.combine(DecodeList(), list, options: options)
    }

    // Walk backwards from leaf to root
    for index in stride(from: chain.count - 1, through: 0, by: -1) {
      let root = chain[index]
      let obj: Any

      if root == "[]" && options.parseLists {
        if let overflow = leaf as? DecodeMap, overflow.isOverflow {
          obj = overflow
        } else if options.allowEmptyLists,
          (leaf as? String) == "" || (options.strictNullHandling && leaf is NSNull)
        {
          // `a[]` with no value is an empty list, also when strictNullHandling makes it null.
          obj = DecodeList()
        } else {
          obj = try DecodeMerge.combine(DecodeList(), leaf, options: options)
        }
      } else {
        // Strip surrounding brackets, e.g. "[0]" -> "0", "[]" -> ""
        let cleanRoot: String = {
          if root.hasPrefix("["), root.hasSuffix("]"), root.count >= 2 {
            let start = root.index(after: root.startIndex)
            let end = root.index(before: root.endIndex)
            return String(root[start..<end])
          }
          return root
        }()

        // Optionally decode "%2E"/"%2e" into "." for keys.
        // Use an ASCII scan to keep this hot-path check allocation-light.
        let decodedRoot: String =
          options.getDecodeDotInKeys
          ? decodeDotEscapesInKey(cleanRoot)
          : cleanRoot

        let map = DecodeMap()
        if !options.parseLists && decodedRoot.isEmpty {
          // With list parsing disabled, "[]" is the dictionary key "0".
          map.set(leaf, for: "0")
          obj = map
        } else if root != decodedRoot,  // must have been "[0]"
          options.parseLists,
          let idx = parseJavaScriptArrayIndex(decodedRoot)
        {
          if idx < options.listLimit {
            // valid bracketed numeric index ⇒ a list holding only that index
            obj = DecodeList(index: idx, value: leaf)
          } else {
            if options.throwOnLimitExceeded {
              throw DecodeError.listLimitExceeded(limit: options.listLimit)
            }
            map.set(leaf, at: idx)
            map.overflowMaxIndex = idx
            obj = map
          }
        } else {
          // default: dictionary with *string* key
          map.set(leaf, for: decodedRoot)
          obj = map
        }
      }

      leaf = obj
    }

    return leaf
  }

  /// Mirrors qs's `String(parseInt(root, 10)) === root` numeric-index check.
  private static func parseJavaScriptArrayIndex(_ root: String) -> Int? {
    guard let index = Int(root), index >= 0, String(index) == root else {
      return nil
    }
    if index <= Utils.maximumSafeJavaScriptInteger { return index }
    guard let number = Double(root), number.isFinite,
      Utils.javascriptIntegerDescription(number) == root
    else { return nil }
    return index
  }

  @inline(__always)
  private static func decodeDotEscapesInKey(_ input: String) -> String {
    let bytes = input.utf8
    var i = bytes.startIndex
    while i < bytes.endIndex {
      if matchesPercent2E(bytes, at: i) {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)

        var j = bytes.startIndex
        while j < bytes.endIndex {
          if matchesPercent2E(bytes, at: j),
            let j2 = bytes.index(j, offsetBy: 2, limitedBy: bytes.endIndex),
            j2 < bytes.endIndex
          {
            out.append(0x2E)  // "."
            j = bytes.index(after: j2)
            continue
          }

          out.append(bytes[j])
          j = bytes.index(after: j)
        }

        // swiftlint:disable:next optional_data_string_conversion
        return String(decoding: out, as: UTF8.self)
      }

      i = bytes.index(after: i)
    }

    return input
  }

  @inline(__always)
  private static func matchesPercent2E(_ bytes: String.UTF8View, at index: String.UTF8View.Index) -> Bool {
    guard bytes[index] == 0x25 else { return false }  // "%"
    guard
      let i1 = bytes.index(index, offsetBy: 1, limitedBy: bytes.endIndex),
      i1 < bytes.endIndex,
      bytes[i1] == 0x32,  // "2"
      let i2 = bytes.index(index, offsetBy: 2, limitedBy: bytes.endIndex),
      i2 < bytes.endIndex
    else {
      return false
    }

    let third = bytes[i2]
    return third == 0x45 || third == 0x65  // "E" | "e"
  }
}
