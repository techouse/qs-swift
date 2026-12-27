// swiftlint:disable file_length
import Foundation
import OrderedCollections

extension QsSwift.Decoder {
  /// Parses a raw query string into an ordered map of `key → value`, where `value` may be:
  /// - a `String`
  /// - an array of strings (when `comma == true`, preserving empty segments)
  /// - `NSNull` when `strictNullHandling == true` and no `=` was present
  ///
  /// Features handled here:
  /// - Custom delimiter (`Delimiter`) — string or regex‑based splitter
  /// - `ignoreQueryPrefix` — drops a leading `?`
  /// - Charset sentinel (`utf8=✓` or numeric‑entity) to auto‑select `.utf8` vs `.isoLatin1`
  /// - `parameterLimit` + `throwOnLimitExceeded`
  /// - Duplicate keys according to `duplicates` policy
  /// - `strictNullHandling` (parameters without `=` become `NSNull`)
  /// - Optional interpretation of numeric entities in latin‑1 mode
  /// - Special case of `"[]="`: if the RHS has already become an **array** (via `comma`), wrap it
  ///   to form a list‑of‑lists; otherwise leave scalars alone and let `parseObject` handle the `[]` segment
  ///
  /// This function **does not** build nested structures from bracketed keys; it only returns the
  /// ordered flat view that `parseKeys`/`parseObject` will assemble later. Default decoding falls back
  /// to the original literal when percent‑decoding fails.
  ///
  /// - Parameters:
  ///   - str: The raw query string (without or with a leading `?`).
  ///   - options: Decoding options.
  /// - Returns: An `OrderedDictionary` preserving parameter insertion order (post‑split).
  /// - Throws: `.parameterLimitNotPositive`, `.parameterLimitExceeded`, `.listLimitExceeded`.
  @usableFromInline
  internal static func parseQueryStringValues(
    _ str: String,
    options: DecodeOptions = .init()
  ) throws -> OrderedDictionary<String, Any> {
    let nodes = try parseQueryStringNodes(str, options: options)
    return nodes.mapValues(DecodeFinalizer.uncompacted)
  }

  /// `parseQueryStringValues` on the decoder's own containers: lists are `DecodeList`s and
  /// lists past `listLimit` are overflow `DecodeMap`s.
  internal static func parseQueryStringNodes(
    _ str: String,
    options: DecodeOptions = .init()
  ) throws -> OrderedDictionary<String, Any> {
    var obj: OrderedDictionary<String, Any> = [:]
    // Keys whose value an earlier duplicate combine built (see `DecodeMerge.combine(_:_:options:firstIsOwned:)`).
    var combinedKeys = Set<String>()
    let trackFold = options.duplicates == .combine && options.parseLists
    var logKeys: [String] = []
    var logValues: [Any] = []
    var hasBracketKey = false
    var hasPair = false

    // Strip "?" if requested (do not globally normalize %5B/%5D; normalize only within the key slice).
    let cleanStr = options.ignoreQueryPrefix ? str.droppingQueryPrefix() : str

    // Parameter limit handling (Int.max == effectively unlimited)
    let limit: Int? = (options.parameterLimit == .max) ? nil : options.parameterLimit
    if let limit, limit <= 0 {
      throw DecodeError.parameterLimitNotPositive
    }

    let takeCount: Int? = {
      guard let limit else { return nil }
      guard options.throwOnLimitExceeded else { return limit }
      let (peek, overflowed) = limit.addingReportingOverflow(1)
      return overflowed ? nil : peek
    }()

    // Split into raw parts using the provided delimiter.
    let (parts, literalBracketEquals) = try collectRawParts(
      cleanStr,
      delimiter: options.delimiter,
      maxParts: takeCount
    )

    if let limit, options.throwOnLimitExceeded, parts.count > limit {
      throw DecodeError.parameterLimitExceeded(limit: limit)
    }

    // Charset sentinel support
    var skipIndex = -1
    var charset = options.charset

    if options.charsetSentinel {
      for index in parts.indices {
        let token = parts[index]
        // The first `utf8=` part is the sentinel and is always dropped; only a known value
        // selects the charset (qs). UTF8 case and hex-digit case variations are allowed.
        if hasASCIIUtf8Prefix(token) {
          if let kind = Sentinel.match(encodedPart: token, caseInsensitive: true) {
            charset = (kind == .charset) ? .utf8 : .isoLatin1
          }
          skipIndex = index
          break
        }
      }
    }

    // Walk all parts
    for index in parts.indices {
      if index == skipIndex { continue }
      let part = parts[index]

      // A literal ]= can end the key anywhere. An encoded close needs an
      // opening bracket before the first equals sign (qs #658).
      let pos = splitPosition(in: part, literalBracketEquals: literalBracketEquals?[index])
      // `[]` belongs to the key, which is the whole part when there is no `=` (qs 6.17.2).
      let keyEnd = pos ?? part.endIndex
      let hadBracketedEmpty = hasBracketedEmptySuffix(part, keyEnd: keyEnd)

      let key: String
      var value: Any

      if pos == nil {
        guard
          let decodedKey = decodeQueryKey(part, options: options, charset: charset),
          !decodedKey.isEmpty
        else {
          continue
        }
        key = canonicalDotEscapes(decodedKey, options: options)
        value = options.strictNullHandling ? NSNull() : ""
      } else {
        let keyRaw = String(part[..<keyEnd])
        let rhs = String(part[part.utf8.index(after: keyEnd)...])

        guard let decodedKey = decodeQueryKey(keyRaw, options: options, charset: charset) else {
          continue
        }
        key = canonicalDotEscapes(decodedKey, options: options)

        // The list this value would grow, for limit checks: only an existing list that the
        // value is combined with counts, not one that `duplicates` keeps or replaces.
        let currentLen: Int = {
          guard options.duplicates == .combine || hadBracketedEmpty else { return 0 }
          return Int(clamping: (obj[key] as? DecodeList)?.length ?? 0)
        }()

        let parsed = try parseListValue(
          rhs,
          options: options,
          currentListLength: currentLen
        )

        if let parts = parsed as? [String] {
          value = DecodeList(
            parts.lazy.map { decodeValueToken($0, options: options, charset: charset, isListElement: true) }
          )
        } else {
          value = decodeValueToken(rhs, options: options, charset: charset)
        }
      }

      // Interpret numeric entities if asked (ISO‑8859‑1 only). A comma list stays a list:
      // each truthy element is interpreted on its own (qs 6.17.1, #629), so an entity
      // that spells `,` (`&#44;`) never splits or joins elements.
      if options.interpretNumericEntities, charset == .isoLatin1 {
        if let list = value as? DecodeList {
          for index in list.presentIndices {
            if let element = list[index], !DecodeValue.isFalsy(element) {
              list.set(interpretedEntities(element), at: index)
            }
          }
        } else if !DecodeValue.isFalsy(value) {
          value = interpretedEntities(value)
        }
      }

      // Force list-of-lists only when RHS is already a list (comma path).
      if hadBracketedEmpty, value is DecodeList {
        value = DecodeList([value])
      }

      // Logged before soft comma-overflow promotion below, since later duplicates grow an
      // overflow map in place (upstream Node `qs` commit `0ca5fa89`).
      if trackFold {
        logKeys.append(key)
        logValues.append(value)
      }

      // Match qs ordering: numeric-entity interpretation may collapse a comma
      // list to a scalar before the soft list limit is applied. Bracketed
      // comma groups are wrapped first, so each group counts as one element.
      if options.comma, let list = value as? DecodeList, list.length > Int64(options.listLimit) {
        value = try DecodeMerge.combine(DecodeList(), list, options: options)
      }

      // Duplicates handling (only arrayify on subsequent duplicates, like Kotlin)
      if let existing = obj[key] {
        if options.duplicates == .combine || hadBracketedEmpty {
          // A value an earlier combine built is ours to grow in place.
          obj[key] = try DecodeMerge.combine(
            existing,
            value,
            options: options,
            firstIsOwned: combinedKeys.contains(key)
          )
          combinedKeys.insert(key)
        } else if options.duplicates == .last {
          obj[key] = value
          combinedKeys.remove(key)
        }
      } else {
        if trackFold && !hasPair {
          if key.hasEmptyBracketsSuffix {
            hasBracketKey = true
            if key.utf8.count > 2 {
              hasPair = obj[key.droppingEmptyBracketsSuffix()] != nil
            }
          } else if hasBracketKey {
            hasPair = obj[key + "[]"] != nil
          }
        }
        obj[key] = value
      }
    }

    if hasPair {
      try foldBracketSpellings(&obj, logKeys: logKeys, logValues: logValues, options: options)
    }

    return obj
  }

  /// Decodes one value token with the custom decoder (a `nil` result is `null`) or the
  /// default decoder (see `Utils.decodeOrKeep`).
  @inline(__always)
  private static func decodeValueToken(
    _ token: String,
    options: DecodeOptions,
    charset: String.Encoding,
    isListElement: Bool = false
  ) -> Any {
    if let custom = options._decoder {
      let raw = custom(token, charset, .value)
      return options.interpretNumericEntities && charset == .isoLatin1
        ? DecodeInput.textValue(from: raw, isListElement: isListElement)
        : DecodeInput.value(from: raw)
    }
    return Utils.decodeOrKeep(token, charset: charset)
  }

  /// Numeric entities interpreted in `String(value)` (qs stringifies non-string decoder results).
  @inline(__always)
  private static func interpretedEntities(_ value: Any) -> String {
    Utils.interpretNumericEntities(value as? String ?? String(describing: value))
  }

  /// With `decodeDotInKeys`, `%2e` and `%2E` decode to the same `.` later, so give each one a
  /// single spelling here, where `duplicates` compares keys (qs 6.17.2).
  @inline(__always)
  private static func canonicalDotEscapes(_ key: String, options: DecodeOptions) -> String {
    options.getDecodeDotInKeys ? key.replacingLiteral("%2e", with: "%2E") : key
  }

  @inline(__always)
  private static func decodeQueryKey(
    _ raw: String,
    options: DecodeOptions,
    charset: String.Encoding
  ) -> String? {
    guard options._decoder == nil, !options.hasLegacyDecoder else {
      return options.decodeKey(raw, charset: charset)
    }
    return Utils.decodeOrKeep(raw, charset: charset)
  }

  /// Attempts a fast, allocation-light decode path for *flat* query strings.
  ///
  /// Returns `nil` when the query contains any structured key syntax, or when
  /// options require the generic parser path.
  @usableFromInline
  internal static func decodeFlatQueryStringFast(
    _ str: String,
    options: DecodeOptions = .init()
  ) throws -> [String: Any]? {
    guard options._decoder == nil, !options.hasLegacyDecoder else { return nil }
    guard !options.interpretNumericEntities else { return nil }
    guard let stringDelimiter = options.delimiter as? StringDelimiter else { return nil }
    guard !stringDelimiter.value.isEmpty else { throw DecodeError.emptyDelimiter }
    guard stringDelimiter.value.utf8.count == 1,
      let delimiterByte = stringDelimiter.value.utf8.first,
      delimiterByte != 0x5B, delimiterByte != 0x5D
    else {
      return nil
    }

    let cleanStr = options.ignoreQueryPrefix ? str.droppingQueryPrefix() : str

    let limit: Int? = (options.parameterLimit == .max) ? nil : options.parameterLimit
    if let limit, limit <= 0 {
      throw DecodeError.parameterLimitNotPositive
    }

    var parsed: [String: Any]?
    let usedContiguousStorage: Void? = try cleanStr.utf8.withContiguousStorageIfAvailable { bytes in
      parsed = try decodeFlatQueryFastBytes(
        bytes,
        options: options,
        delimiter: delimiterByte,
        limit: limit
      )
    }
    if usedContiguousStorage != nil {
      return parsed
    }

    let copied = Array(cleanStr.utf8)
    return try copied.withUnsafeBufferPointer { bytes in
      try decodeFlatQueryFastBytes(
        bytes,
        options: options,
        delimiter: delimiterByte,
        limit: limit
      )
    }
  }

  /// Common byte-oriented flat decoder used by contiguous and copied UTF-8 storage.
  private static func decodeFlatQueryFastBytes(
    _ bytes: UnsafeBufferPointer<UInt8>,
    options: DecodeOptions,
    delimiter: UInt8,
    limit: Int?
  ) throws -> [String: Any]? {
    let maxTokens: Int? = {
      guard let limit else { return nil }
      guard options.throwOnLimitExceeded else { return limit }
      let (peek, overflowed) = limit.addingReportingOverflow(1)
      return overflowed ? nil : peek
    }()

    if let limit, options.throwOnLimitExceeded {
      let preview = collectRawTokenByteRanges(
        bytes,
        delimiter: delimiter,
        maxParts: maxTokens
      )
      if preview.count > limit {
        throw DecodeError.parameterLimitExceeded(limit: limit)
      }
    }

    if !options.charsetSentinel {
      return try decodeFlatQuerySinglePass(
        bytes,
        options: options,
        delimiter: delimiter,
        limit: limit,
        charset: options.charset,
        skipTokenIndex: -1
      )
    }

    // Fast sentinel branch for common shape: first token is `utf8=...`.
    var firstTokenEnd = 0
    while firstTokenEnd < bytes.count, bytes[firstTokenEnd] != delimiter {
      firstTokenEnd &+= 1
    }
    let firstRange = 0..<firstTokenEnd
    if hasASCIIUtf8Prefix(bytes, range: firstRange) {
      let sentinel = sentinelKind(in: bytes, tokenRange: firstRange)
      let charset: String.Encoding =
        sentinel.map { $0 == .charset ? .utf8 : .isoLatin1 } ?? options.charset
      return try decodeFlatQuerySinglePass(
        bytes,
        options: options,
        delimiter: delimiter,
        limit: limit,
        charset: charset,
        skipTokenIndex: 0
      )
    }

    // Fallback to the tokenized path so charset-sentinel parity is preserved
    // even when `utf8=...` is not the first token.
    let tokenRanges = collectRawTokenByteRanges(
      bytes,
      delimiter: delimiter,
      maxParts: maxTokens
    )

    if let limit, options.throwOnLimitExceeded, tokenRanges.count > limit {
      throw DecodeError.parameterLimitExceeded(limit: limit)
    }

    var charset = options.charset
    var skipIndex = -1
    for index in tokenRanges.indices {
      let tokenRange = tokenRanges[index]
      if hasASCIIUtf8Prefix(bytes, range: tokenRange) {
        if let kind = sentinelKind(in: bytes, tokenRange: tokenRange) {
          charset = (kind == .charset) ? .utf8 : .isoLatin1
        }
        skipIndex = index
        break
      }
    }

    var obj: [String: Any] = [:]
    obj.reserveCapacity(tokenRanges.count)

    for index in tokenRanges.indices {
      if index == skipIndex { continue }
      if try !consumeFlatToken(
        bytes,
        tokenRange: tokenRanges[index],
        options: options,
        charset: charset,
        obj: &obj
      ) {
        return nil
      }
    }

    if obj[""] != nil {
      obj.removeValue(forKey: "")
    }

    return obj
  }

  // swiftlint:disable function_parameter_count
  /// Single-pass flat parser that enforces parameter limits while decoding.
  private static func decodeFlatQuerySinglePass(
    _ bytes: UnsafeBufferPointer<UInt8>,
    options: DecodeOptions,
    delimiter: UInt8,
    limit: Int?,
    charset: String.Encoding,
    skipTokenIndex: Int
  ) throws -> [String: Any]? {
    var obj: [String: Any] = [:]
    let reserveHint = min(limit ?? 16, min(bytes.count, 15) + 1)
    obj.reserveCapacity(reserveHint)

    var tokenIndex = 0
    var tokenStart = 0
    var idx = 0

    while true {
      while idx < bytes.count, bytes[idx] != delimiter {
        idx &+= 1
      }

      let tokenRange = tokenStart..<idx
      tokenIndex &+= 1

      if let limit {
        if options.throwOnLimitExceeded {
          if tokenIndex > limit {
            throw DecodeError.parameterLimitExceeded(limit: limit)
          }
        } else if tokenIndex > limit {
          break
        }
      }

      if tokenIndex - 1 != skipTokenIndex {
        if try !consumeFlatToken(
          bytes,
          tokenRange: tokenRange,
          options: options,
          charset: charset,
          obj: &obj
        ) {
          return nil
        }
      }

      if idx >= bytes.count { break }
      idx &+= 1
      tokenStart = idx
    }

    if obj[""] != nil {
      obj.removeValue(forKey: "")
    }

    return obj
  }
  // swiftlint:enable function_parameter_count

  /// Parses one flat token into `obj`.
  ///
  /// Returns `false` when structured key syntax or duplicates require fallback.
  @inline(__always)
  private static func consumeFlatToken(
    _ bytes: UnsafeBufferPointer<UInt8>,
    tokenRange: Range<Int>,
    options: DecodeOptions,
    charset: String.Encoding,
    obj: inout [String: Any]
  ) throws -> Bool {
    // Bare empty parts (e.g. "&&") are ignored after parameterLimit counting, matching qs.
    if tokenRange.isEmpty { return true }

    let splitOffset = splitPosition(in: bytes, range: tokenRange)
    let keyRange: Range<Int> = {
      guard splitOffset >= 0 else { return tokenRange }
      return tokenRange.lowerBound..<(tokenRange.lowerBound + splitOffset)
    }()

    if hasStructuredSyntax(in: bytes, keyRange: keyRange, allowDots: options.getAllowDots) {
      return false
    }

    var key = decodeBytesRange(bytes, range: keyRange, charset: charset)
    if options.getDecodeDotInKeys {
      key = decodeDotEscapesInFlatKey(key)
    }
    if obj[key] != nil {
      return false
    }

    let value: Any = try {
      if splitOffset == -1 {
        return options.strictNullHandling ? NSNull() : ""
      }

      let rhsRange = (tokenRange.lowerBound + splitOffset + 1)..<tokenRange.upperBound
      if options.comma, rangeContainsByte(bytes, range: rhsRange, byte: 0x2C) {
        return try decodeCommaListValue(bytes, range: rhsRange, options: options, charset: charset)
      }
      return decodeBytesRange(bytes, range: rhsRange, charset: charset)
    }()

    _ = obj.updateValue(value, forKey: key)
    return true
  }

  @inline(__always)
  private static func decodeCommaListValue(
    _ bytes: UnsafeBufferPointer<UInt8>,
    range: Range<Int>,
    options: DecodeOptions,
    charset: String.Encoding
  ) throws -> Any {
    if options.throwOnLimitExceeded {
      let maxParts: Int? = {
        let (peek, overflowed) = options.listLimit.addingReportingOverflow(1)
        return overflowed ? nil : peek
      }()
      let preview = collectCommaElementRanges(bytes, range: range, maxParts: maxParts)
      if preview.count > options.listLimit {
        throw DecodeError.listLimitExceeded(limit: options.listLimit)
      }

      var out: [Any] = []
      out.reserveCapacity(preview.count)
      for segment in preview {
        out.append(decodeBytesRange(bytes, range: segment, charset: charset))
      }
      return out
    }

    if options.listLimit >= 0 {
      let maxParts: Int? = {
        let (peek, overflowed) = options.listLimit.addingReportingOverflow(1)
        return overflowed ? nil : peek
      }()
      let preview = collectCommaElementRanges(bytes, range: range, maxParts: maxParts)
      if preview.count > options.listLimit {
        let full = collectCommaElementRanges(bytes, range: range, maxParts: nil)
        var overflow: [AnyHashable: Any] = [:]
        overflow.reserveCapacity(full.count + 1)
        for (index, segment) in full.enumerated() {
          overflow[index] = decodeBytesRange(bytes, range: segment, charset: charset)
        }
        return Utils.markOverflow(overflow, maxIndex: full.count - 1)
      }

      var out: [Any] = []
      out.reserveCapacity(preview.count)
      for segment in preview {
        out.append(decodeBytesRange(bytes, range: segment, charset: charset))
      }
      return out
    }

    let full = collectCommaElementRanges(bytes, range: range, maxParts: nil)
    var overflow: [AnyHashable: Any] = [:]
    overflow.reserveCapacity(full.count + 1)
    for (index, segment) in full.enumerated() {
      overflow[index] = decodeBytesRange(bytes, range: segment, charset: charset)
    }
    return Utils.markOverflow(overflow, maxIndex: full.count - 1)
  }

  @inline(__always)
  private static func collectCommaElementRanges(
    _ bytes: UnsafeBufferPointer<UInt8>,
    range: Range<Int>,
    maxParts: Int?
  ) -> [Range<Int>] {
    if let maxParts, maxParts <= 0 { return [] }

    var ranges: [Range<Int>] = []
    ranges.reserveCapacity(4)

    var start = range.lowerBound
    var idx = range.lowerBound
    while idx < range.upperBound {
      if bytes[idx] == 0x2C {  // ,
        ranges.append(start..<idx)
        if let maxParts, ranges.count >= maxParts { return ranges }
        start = idx + 1
      }
      idx += 1
    }

    ranges.append(start..<range.upperBound)
    return ranges
  }

  @inline(__always)
  private static func decodeBytesRange(
    _ bytes: UnsafeBufferPointer<UInt8>,
    range: Range<Int>,
    charset: String.Encoding
  ) -> String {
    var needsDecode = false
    for idx in range {
      let byte = bytes[idx]
      if byte == 0x2B || byte == 0x25 {  // + or %
        needsDecode = true
        break
      }
    }

    // swiftlint:disable:next optional_data_string_conversion
    let raw = String(decoding: bytes[range], as: UTF8.self)
    if !needsDecode { return raw }
    return Utils.decodeOrKeep(raw, charset: charset)
  }

  @inline(__always)
  private static func decodeDotEscapesInFlatKey(_ input: String) -> String {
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

  /// Returns `true` when key bytes contain literal or encoded structured syntax.
  @inline(__always)
  private static func hasStructuredSyntax(
    in bytes: UnsafeBufferPointer<UInt8>,
    keyRange: Range<Int>,
    allowDots: Bool
  ) -> Bool {
    var idx = keyRange.lowerBound
    while idx < keyRange.upperBound {
      let byte = bytes[idx]

      if byte == 0x5B || byte == 0x5D {  // [ or ]
        return true
      }
      if allowDots, byte == 0x2E {  // .
        return true
      }

      if byte == 0x25, idx + 2 < keyRange.upperBound {  // %
        let b1 = bytes[idx + 1]
        let b2 = bytes[idx + 2]
        let foldedB2 = (b2 >= 0x41 && b2 <= 0x5A) ? (b2 | 0x20) : b2

        // %5B / %5D
        if b1 == 0x35, foldedB2 == 0x62 || foldedB2 == 0x64 {
          return true
        }

        // %2E when allowDots is enabled
        if allowDots, b1 == 0x32, foldedB2 == 0x65 {
          return true
        }
      }

      idx += 1
    }
    return false
  }

  @inline(__always)
  private static func rangeContainsByte(
    _ bytes: UnsafeBufferPointer<UInt8>,
    range: Range<Int>,
    byte: UInt8
  ) -> Bool {
    for idx in range where bytes[idx] == byte { return true }
    return false
  }

  /// Collects raw token ranges split by a single-byte delimiter.
  @inline(__always)
  private static func collectRawTokenByteRanges(
    _ bytes: UnsafeBufferPointer<UInt8>,
    delimiter: UInt8,
    maxParts: Int?
  ) -> [Range<Int>] {
    if let maxParts, maxParts <= 0 { return [] }

    var ranges: [Range<Int>] = []
    ranges.reserveCapacity(16)

    var start = 0
    var idx = 0
    while idx < bytes.count {
      if bytes[idx] == delimiter {
        ranges.append(start..<idx)
        if let maxParts, ranges.count >= maxParts { return ranges }
        start = idx + 1
      }
      idx += 1
    }

    ranges.append(start..<bytes.count)
    return ranges
  }

  /// Returns split position inside `range` (`]=` preferred over first `=`).
  @inline(__always)
  private static func splitPosition(in bytes: UnsafeBufferPointer<UInt8>, range: Range<Int>) -> Int {
    var offset = 0
    var firstEqualsOffset = -1
    var previousWasCloseBracket = false

    for idx in range {
      let ch = bytes[idx]
      if ch == 0x3D {  // =
        if previousWasCloseBracket { return offset }
        if firstEqualsOffset == -1 { firstEqualsOffset = offset }
      }
      previousWasCloseBracket = (ch == 0x5D)  // ]
      offset += 1
    }

    return firstEqualsOffset
  }

  /// Exact sentinel check for raw token ranges (case-insensitive on ASCII bytes).
  @inline(__always)
  private static func sentinelKind(
    in bytes: UnsafeBufferPointer<UInt8>,
    tokenRange: Range<Int>
  ) -> Sentinel? {
    guard hasASCIIUtf8Prefix(bytes, range: tokenRange) else { return nil }
    if asciiCaseInsensitiveEquals(bytes, tokenRange: tokenRange, expected: sentinelCharsetBytes) {
      return .charset
    }
    if asciiCaseInsensitiveEquals(bytes, tokenRange: tokenRange, expected: sentinelISOBytes) {
      return .iso
    }
    return nil
  }

  @inline(__always)
  private static func hasASCIIUtf8Prefix(_ token: String) -> Bool {
    let utf8 = token.utf8
    guard utf8.count >= 5 else { return false }

    var iterator = utf8.makeIterator()
    guard
      let b0 = iterator.next(),
      let b1 = iterator.next(),
      let b2 = iterator.next(),
      let b3 = iterator.next(),
      let b4 = iterator.next()
    else { return false }

    let f0 = (b0 >= 0x41 && b0 <= 0x5A) ? (b0 | 0x20) : b0
    let f1 = (b1 >= 0x41 && b1 <= 0x5A) ? (b1 | 0x20) : b1
    let f2 = (b2 >= 0x41 && b2 <= 0x5A) ? (b2 | 0x20) : b2

    return f0 == 0x75  // u
      && f1 == 0x74  // t
      && f2 == 0x66  // f
      && b3 == 0x38  // 8
      && b4 == 0x3D  // =
  }

  @inline(__always)
  private static func hasASCIIUtf8Prefix(
    _ bytes: UnsafeBufferPointer<UInt8>,
    range: Range<Int>
  ) -> Bool {
    guard range.count >= 5 else { return false }
    let base = range.lowerBound
    let b0 = bytes[base]
    let b1 = bytes[base + 1]
    let b2 = bytes[base + 2]
    let b3 = bytes[base + 3]
    let b4 = bytes[base + 4]

    let f0 = (b0 >= 0x41 && b0 <= 0x5A) ? (b0 | 0x20) : b0
    let f1 = (b1 >= 0x41 && b1 <= 0x5A) ? (b1 | 0x20) : b1
    let f2 = (b2 >= 0x41 && b2 <= 0x5A) ? (b2 | 0x20) : b2

    return f0 == 0x75  // u
      && f1 == 0x74  // t
      && f2 == 0x66  // f
      && b3 == 0x38  // 8
      && b4 == 0x3D  // =
  }

  @inline(__always)
  private static func asciiCaseInsensitiveEquals(
    _ bytes: UnsafeBufferPointer<UInt8>,
    tokenRange: Range<Int>,
    expected: [UInt8]
  ) -> Bool {
    guard tokenRange.count == expected.count else { return false }

    var idx = tokenRange.lowerBound
    var expectedIndex = 0
    while idx < tokenRange.upperBound {
      let left = bytes[idx]
      let right = expected[expectedIndex]

      let foldedLeft: UInt8 = (left >= 0x41 && left <= 0x5A) ? (left | 0x20) : left
      let foldedRight: UInt8 = (right >= 0x41 && right <= 0x5A) ? (right | 0x20) : right
      if foldedLeft != foldedRight { return false }

      idx += 1
      expectedIndex += 1
    }

    return true
  }

  /// Cached sentinel bytes for case-insensitive byte matching.
  private static let sentinelCharsetBytes = Array(Sentinel.charsetString.utf8)
  private static let sentinelISOBytes = Array(Sentinel.isoString.utf8)

  /// Splits query tokens using the configured delimiter and preserves raw parts.
  ///
  /// For a delimiter that holds a bracket, `literalBracketEquals` tells for each part whether a
  /// literal `]=` may end its key, since the parts no longer show which brackets were escaped.
  private static func collectRawParts(
    _ input: String,
    delimiter: Delimiter,
    maxParts: Int?
  ) throws -> (parts: [String], literalBracketEquals: [Bool]?) {
    if let maxParts, maxParts <= 0 { return ([], nil) }

    if let literal = delimiter as? StringDelimiter {
      // qs recognizes escaped brackets before splitting. Only unescape brackets
      // used by the delimiter here, retaining the other escapes for splitPosition.
      let hasOpen = literal.value.utf8.contains(UInt8(ascii: "["))
      let hasClose = literal.value.utf8.contains(UInt8(ascii: "]"))
      var unescaped = input
      if hasOpen {
        unescaped = unescaped.replacingLiteral("%5B", with: "[").replacingLiteral("%5b", with: "[")
      }
      if hasClose {
        unescaped = unescaped.replacingLiteral("%5D", with: "]").replacingLiteral("%5d", with: "]")
      }
      let parts = try collectRawStringParts(unescaped, delimiter: literal.value, maxParts: maxParts)
      guard hasOpen || hasClose else { return (parts, nil) }

      // qs also splits the raw query. A literal `]=` there counts for its own part. If an escaped
      // delimiter made the two splits differ in length, any `]=` counts.
      let rawParts = try collectRawStringParts(input, delimiter: literal.value, maxParts: maxParts)
      guard rawParts.count == parts.count else { return (parts, parts.map { _ in true }) }
      return (parts, rawParts.map { $0.literalRange(of: "]=", from: $0.startIndex) != nil })
    }

    return (collectRawIterableParts(delimiter.split(input: input), maxParts: maxParts), nil)
  }

  /// Fast path for string delimiters using ordinal scanning.
  private static func collectRawStringParts(
    _ input: String,
    delimiter: String,
    maxParts: Int?
  ) throws -> [String] {
    if delimiter.isEmpty {
      throw DecodeError.emptyDelimiter
    }
    if let maxParts, maxParts <= 0 { return [] }

    var parts: [String] = []
    parts.reserveCapacity(16)

    var start = input.startIndex
    while true {
      if let maxParts, parts.count >= maxParts { break }

      let nextRange = input.literalRange(of: delimiter, from: start)
      let end = nextRange?.lowerBound ?? input.endIndex
      parts.append(String(input[start..<end]))

      guard let nextRange else { break }
      start = nextRange.upperBound
    }

    return parts
  }

  /// Fallback path for regex/custom delimiters.
  private static func collectRawIterableParts(
    _ parts: [String],
    maxParts: Int?
  ) -> [String] {
    if let maxParts, maxParts <= 0 { return [] }
    guard let maxParts else { return parts }
    return Array(parts.prefix(maxParts))
  }

  /// The key/value split position of one raw part (`nil` when there is no `=`).
  ///
  /// `]=` lets a bracket group contain `=` (`a[>=]=23`), but only a group that opens before the
  /// first `=`: a `%5D=` inside a value (a URL from `encodeURI`, say) must not move the split
  /// (qs 6.17.2, #658). A literal `]=` still ends the key wherever it is. Encoded brackets
  /// (`%5B`/`%5D`, either hex case) count as brackets, as `qs` decodes them before splitting.
  /// `literalBracketEquals` replaces the check for a literal `]=` when the part cannot show it.
  @inline(__always)
  private static func splitPosition(in part: String, literalBracketEquals: Bool?) -> String.Index? {
    let utf8 = part.utf8
    var firstEquals: String.Index?
    var bracketEquals: String.Index?
    var opensBeforeFirstEquals = false
    var hasLiteralBracketEquals = literalBracketEquals ?? false
    var previousWasClose = false
    var previousWasLiteralClose = false

    var index = utf8.startIndex
    while index != utf8.endIndex {
      let byte = utf8[index]
      var next = utf8.index(after: index)
      var isOpen = false
      var isClose = false
      var isLiteralClose = false

      switch byte {
      case 0x3D:  // =
        if firstEquals == nil { firstEquals = index }
        if previousWasClose, bracketEquals == nil { bracketEquals = index }
        if previousWasLiteralClose, literalBracketEquals == nil { hasLiteralBracketEquals = true }
      case 0x5B:  // [
        isOpen = true
      case 0x5D:  // ]
        isClose = true
        isLiteralClose = true
      case 0x25:  // %5B / %5D
        let first = next
        if first != utf8.endIndex, utf8[first] == 0x35 {
          let second = utf8.index(after: first)
          if second != utf8.endIndex {
            let folded = utf8[second] | 0x20
            if folded == 0x62 || folded == 0x64 {
              isOpen = folded == 0x62
              isClose = folded == 0x64
              next = utf8.index(after: second)
            }
          }
        }
      default:
        break
      }

      if isOpen, firstEquals == nil { opensBeforeFirstEquals = true }
      if hasLiteralBracketEquals, bracketEquals != nil, firstEquals != nil { break }
      previousWasClose = isClose
      previousWasLiteralClose = isLiteralClose
      index = next
    }

    guard let firstEquals else { return nil }
    if let bracketEquals, bracketEquals != firstEquals,
      opensBeforeFirstEquals || hasLiteralBracketEquals
    {
      return bracketEquals
    }
    return firstEquals
  }

  /// Detects normalized key suffix `[]`, allowing literal and encoded brackets to mix.
  @inline(__always)
  private static func hasBracketedEmptySuffix(_ part: String, keyEnd: String.Index) -> Bool {
    let bytes = part[..<keyEnd].utf8

    guard
      let beforeClose = consumeTrailingBracket(
        bytes,
        end: bytes.endIndex,
        literal: 0x5D,
        encodedNibble: 0x64
      ),
      consumeTrailingBracket(
        bytes,
        end: beforeClose,
        literal: 0x5B,
        encodedNibble: 0x62
      ) != nil
    else {
      return false
    }

    return true
  }

  @inline(__always)
  private static func consumeTrailingBracket(
    _ bytes: Substring.UTF8View,
    end: Substring.UTF8View.Index,
    literal: UInt8,
    encodedNibble: UInt8
  ) -> Substring.UTF8View.Index? {
    guard end > bytes.startIndex else { return nil }

    let last = bytes.index(before: end)
    if bytes[last] == literal { return last }

    guard last > bytes.startIndex else { return nil }
    let middle = bytes.index(before: last)
    guard middle > bytes.startIndex else { return nil }
    let first = bytes.index(before: middle)

    let lastByte = bytes[last]
    let foldedLast = (lastByte >= 0x41 && lastByte <= 0x5A) ? (lastByte | 0x20) : lastByte

    guard
      bytes[first] == 0x25,  // %
      bytes[middle] == 0x35,  // 5
      foldedLast == encodedNibble
    else {
      return nil
    }

    return first
  }
}
