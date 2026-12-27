// swiftlint:disable file_length
import Foundation

extension QsSwift.Decoder {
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
}
