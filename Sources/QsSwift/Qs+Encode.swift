import Algorithms
import Foundation
import OrderedCollections

extension Qs {
  /// Encode a Dictionary- or Array-like value into a query string.
  ///
  /// Accepts:
  /// - `[String: Any]`, or an `OrderedDictionary` of any key and value type. Keys that are not
  ///   `String` are written as text.
  /// - `[Any]` (becomes `["0": v0, "1": v1, ...]`)
  ///
  /// Behavior highlights:
  /// - **Nulls / undefined**:
  ///   - When `skipNulls == true`, both missing and `NSNull()` entries are skipped.
  ///   - Otherwise, absent values are treated as `""` if `strictNullHandling == false`,
  ///     and as `nil` (no `=`) if `strictNullHandling == true`.
  /// - **Dates** use `options.getDateSerializer` (ISO 8601 by default).
  /// - **Lists** follow `listFormat` (`.indices`, `.brackets`, `.repeatKey`, `.comma`),
  ///   with optional `commaRoundTrip` behavior for single-item comma lists.
  /// - **Dots** in keys can be left as-is, allowed as path separators (`allowDots`),
  ///   or percent-encoded with `encodeDotInKeys`.
  /// - **Charset sentinel** (Rails-style `utf8=✓`) is optionally prefixed.
  ///
  /// Ordering rules:
  /// - If `options.sort != nil`, that sorter decides order everywhere.
  /// - If `options.sort == nil` **and** `options.encode == false`, key order follows the input
  ///   container’s traversal order (e.g., `OrderedDictionary` preserves insertion order). Below the
  ///   top level, the plain values of an `OrderedDictionary` come before its dictionaries and lists.
  /// - If `options.sort == nil` **and** `options.encode == true`, a deterministic default is applied
  ///   at the top level: non-empty keys sorted A→Z with empty keys (`""`) moved to the end.
  /// - Arrays preserve input order in all list formats.
  ///
  /// - Parameters:
  ///   - data: The value to encode. `nil` yields `""`.
  ///   - options: Encoder settings. See `EncodeOptions`.
  /// - Returns: The encoded query string (no leading `?` unless `addQueryPrefix` is set).
  ///
  /// - Throws: If a cycle is detected in the object graph (e.g. a collection that refers to itself).
  ///
  /// - Tip: For fully deterministic output across platforms, either pass an explicit `sort`
  ///   or supply an `OrderedDictionary` as input.
  public static func encode(
    _ data: Any?,
    options: EncodeOptions = EncodeOptions()
  ) throws -> String {
    guard options.charset == .utf8 || options.charset == .isoLatin1 else { throw EncodeError.unsupportedCharset }
    guard let data = data else { return "" }

    var obj: [String: Any] = [:]
    var objKeys: [Any]?
    var arrayIndexKeys: [Any]?
    var keysLockedByFilter = false  // set when IterableFilter provides explicit order

    // Normalize the top-level container to [String: Any] and capture a stable key order.
    if let map = data as? [String: Any] {
      // Preserve caller traversal order by building an ordered view.
      let od = OrderedDictionary(uniqueKeysWithValues: map.map { ($0.key, $0.value) })
      obj = map
      objKeys = Array(od.keys)

    } else if let od = data as? OrderedDictionary<String, Any> {
      obj = Dictionary(uniqueKeysWithValues: od.map { ($0.key, $0.value) })
      objKeys = Array(od.keys)  // preserves insertion order

    } else if let other = Utils.otherOrderedDictionary(data) {
      // Every other `OrderedDictionary`: preserve insertion order, keys become text
      let od = textKeyed(other)
      obj = Dictionary(uniqueKeysWithValues: od.map { ($0.key, $0.value) })
      objKeys = Array(od.keys)

    } else if let dictAH = data as? [AnyHashable: Any] {
      // Plain dictionary with non-String keys → stringified keys; order = hash map traversal
      var od = OrderedDictionary<String, Any>()
      od.reserveCapacity(dictAH.count)
      for (key, value) in dictAH { od[JsNumber.describe(key)] = value }
      obj = Dictionary(uniqueKeysWithValues: od.map { ($0.key, $0.value) })
      objKeys = Array(od.keys)

    } else if let arr = data as? [Any] {
      // Promote array → object with string indices.
      var od = OrderedDictionary<String, Any>()
      for (index, element) in arr.enumerated() { od[String(index)] = element }
      obj = Dictionary(uniqueKeysWithValues: od.map { ($0.key, $0.value) })
      arrayIndexKeys = Array(od.keys)

    } else {
      // Unsupported top-level type → empty output (matches other ports’ behavior).
      return ""
    }

    if obj.isEmpty { return "" }

    // Root-level filters:
    // - IterableFilter provides an explicit key order (authoritative).
    // - FunctionFilter allows transforming the root object, but only adopt it if the result is container-shaped (map or array).
    if let functionFilter = options.filter as? FunctionFilter {
      let filtered = functionFilter.function("", obj)

      // Adopt container results only; primitives are ignored at the root.
      if let map = filtered as? [String: Any] {
        obj = map
        objKeys = Array(
          OrderedDictionary(uniqueKeysWithValues: map.map { ($0.key, $0.value) }).keys
        )
      } else if let mapAnyHashable = filtered as? [AnyHashable: Any] {
        var out: [String: Any] = [:]
        out.reserveCapacity(mapAnyHashable.count)
        for (key, value) in mapAnyHashable { out[JsNumber.describe(key)] = value }
        obj = out
        objKeys = Array(
          OrderedDictionary(uniqueKeysWithValues: out.map { ($0.key, $0.value) }).keys
        )
      } else if let ordered = filtered as? OrderedDictionary<String, Any> {
        obj = Dictionary(uniqueKeysWithValues: ordered.map { ($0.key, $0.value) })
        objKeys = Array(ordered.keys)
      } else if let other = filtered.flatMap(Utils.otherOrderedDictionary) {
        let od = textKeyed(other)
        obj = Dictionary(uniqueKeysWithValues: od.map { ($0.key, $0.value) })
        objKeys = Array(od.keys)
      } else if let array = filtered as? [Any] {
        var od = OrderedDictionary<String, Any>()
        for (index, element) in array.enumerated() { od[String(index)] = element }
        obj = Dictionary(uniqueKeysWithValues: od.map { ($0.key, $0.value) })
        objKeys = Array(od.keys)
      }
    }

    var effectiveFilter = options.filter
    if let it = options.filter as? IterableFilter {
      objKeys = it.iterable
      keysLockedByFilter = true
    }

    // If no custom key list from filter, use the map keys (or array indices).
    if objKeys == nil {
      objKeys = arrayIndexKeys ?? Array(obj.keys)  // fallback
    }

    // --------- Ordering policy (see doc above) ---------
    if let sorter = options.sort, let keys = objKeys {
      let sortedKeys = keys.sorted { sorter($0, $1) < 0 }
      objKeys = sortedKeys
      if keysLockedByFilter {
        effectiveFilter = IterableFilter(sortedKeys)
      }
    } else if arrayIndexKeys == nil && options.encode && !keysLockedByFilter, let keys = objKeys {
      // Deterministic default only when percent-encoding is on and filter did not lock keys.
      var ks = keys.compactMap { $0 as? String }  // top-level keys are Strings
      let split = ks.stablePartition { $0.isEmpty }  // empties → back, **stable**
      ks[..<split].sort()  // sort non-empty keys lexically
      objKeys = ks
    }
    // else: preserve traversal order (or filter’s order) as-is

    // Side-channel is kept for Encoder API compatibility.
    let sideChannel = NSMapTable<AnyObject, AnyObject>.weakToWeakObjects()
    let listFormat = options.getListFormat
    let commaRoundTrip = (listFormat == .comma) && (options.commaRoundTrip == true)
    let commaCompactNulls = (listFormat == .comma) && options.commaCompactNulls
    let valueEncoder: ValueEncoder? =
      options.encode
      ? { @Sendable (value: Any?, charset: String.Encoding?, format: Format?) -> String in
        // The comma format hands the encoder each element; the default encoder writes a
        // nested list as its joined text (`[["x", "y"], "z"]` → `x%2Cy,z`), like qs.
        if listFormat == .comma, !options.hasCustomEncoder, let list = value,
          type(of: list) != String.self, CommaList.isList(list) || CommaList.isMap(list)
        {
          let text = CommaList.joined(list) { item in
            guard let item = Utils.eraseOptionalLike(item), !(item is NSNull) else { return "" }
            if let data = item as? Data { return Utils.text(of: data, charset: charset ?? options.charset) }
            return JsNumber.describe(item)
          }
          return options.getEncoder(text, charset: charset, format: format)
        }
        return options.getEncoder(value, charset: charset, format: format)
      }
      : nil
    let dateSerializer: DateSerializer = { @Sendable (date: Date) -> String in
      options.getDateSerializer(date)
    }

    // Build key=value parts
    var parts: [Any] = []
    parts.reserveCapacity(objKeys?.count ?? 0)

    if let keys = objKeys {
      for anyKey in keys {
        guard let key = anyKey as? String else { continue }

        let containsKey = obj.keys.contains(key)
        // nil if absent; a `nil` from `[String: Any?]` input is boxed in `Any`, so unbox it to null.
        let value = obj[key].flatMap { Utils.eraseOptionalLike($0) }

        // Optionally skip nulls
        if options.skipNulls {
          // Treat both missing and explicit null (NSNull) as "skip"
          if value == nil { continue }
          if value is NSNull { continue }
        }

        let prefix =
          options.encodeDotInKeys ? key.replacingLiteral(".", with: "%2E") : key

        // Delegate to the lower-level encoder for nested traversal & formatting.
        let encoded = try QsSwift.Encoder.encode(
          data: value,
          undefined: !containsKey,
          sideChannel: sideChannel,
          prefix: prefix,
          generateArrayPrefix: nil,
          listFormat: listFormat,
          commaRoundTrip: commaRoundTrip,
          commaCompactNulls: commaCompactNulls,
          allowEmptyLists: options.allowEmptyLists,
          strictNullHandling: options.strictNullHandling,
          skipNulls: options.skipNulls,
          encodeDotInKeys: options.encodeDotInKeys,
          encoder: valueEncoder,
          serializeDate: dateSerializer,
          sort: options.sort,
          filter: effectiveFilter,
          allowDots: options.getAllowDots,
          format: options.format,
          formatter: options.formatter,
          encodeValuesOnly: options.encodeValuesOnly,
          charset: options.charset,
          addQueryPrefix: options.addQueryPrefix,
          depth: 1,
          maxDepth: options.depth
        )

        if let array = encoded as? [Any] {
          parts.append(contentsOf: array)
        } else {
          parts.append(encoded)
        }
      }
    }

    // Join with the chosen delimiter
    let joined = parts.lazy.map { String(describing: $0) }.joined(separator: options.delimiter)
    guard !joined.isEmpty else { return "" }

    // Build final string with optional '?' and charset sentinel
    var out = ""
    if options.addQueryPrefix { out.append("?") }

    if options.charsetSentinel {
      switch options.charset {
      case .isoLatin1:
        // encodeURIComponent('&#10003;') ("numeric entity" of checkmark)
        out.append(Sentinel.isoString)
        out.append(options.delimiter)
      case .utf8:
        // encodeURIComponent('✓')
        out.append(Sentinel.charsetString)
        out.append(options.delimiter)
      default:
        break
      }
    }

    out.append(joined)

    return out
  }

  /// Keys as text. Of two keys with the same text the last wins, in the place of the first.
  private static func textKeyed(
    _ dictionary: OrderedDictionary<AnyHashable, Any>
  ) -> OrderedDictionary<String, Any> {
    var out = OrderedDictionary<String, Any>()
    out.reserveCapacity(dictionary.count)
    for (key, value) in dictionary { out[JsNumber.describe(key)] = value }
    return out
  }
}
