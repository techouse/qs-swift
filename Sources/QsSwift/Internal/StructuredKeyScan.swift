import Foundation
import OrderedCollections

/// Holds pre-scanned key-shape information for decode fast-path routing.
@usableFromInline
internal struct StructuredKeyScan: Sendable {
  @usableFromInline
  internal static let empty = StructuredKeyScan(
    hasAnyStructuredSyntax: false,
    structuredRoots: nil,
    structuredKeys: nil
  )

  @usableFromInline
  internal let hasAnyStructuredSyntax: Bool

  @usableFromInline
  internal let structuredRoots: Set<String>?

  @usableFromInline
  internal let structuredKeys: Set<String>?

  @inline(__always)
  @usableFromInline
  internal func containsStructuredRoot(_ key: String) -> Bool {
    structuredRoots?.contains(key) ?? false
  }

  @inline(__always)
  @usableFromInline
  internal func containsStructuredKey(_ key: String) -> Bool {
    structuredKeys?.contains(key) ?? false
  }
}

extension QsSwift.Decoder {
  /// Pre-scans parsed keys to detect structured syntax and conflicting roots.
  @usableFromInline
  internal static func scanStructuredKeys(
    _ tempObj: OrderedDictionary<String, Any>,
    options: DecodeOptions
  ) -> StructuredKeyScan {
    if tempObj.isEmpty { return .empty }

    let allowDots = options.getAllowDots
    var structuredRoots: Set<String>?
    var structuredKeys: Set<String>?

    for key in tempObj.keys {
      let splitAt = firstStructuredSplitIndex(key, allowDots: allowDots)
      if splitAt < 0 { continue }

      if structuredRoots == nil { structuredRoots = [] }
      if structuredKeys == nil { structuredKeys = [] }
      structuredKeys?.insert(key)

      if splitAt == 0 {
        structuredRoots?.insert(leadingStructuredRoot(key, options: options))
      } else {
        structuredRoots?.insert(String(key[..<key.utf8.index(key.startIndex, offsetBy: splitAt)]))
      }
    }

    if structuredKeys == nil { return .empty }
    return StructuredKeyScan(
      hasAnyStructuredSyntax: true,
      structuredRoots: structuredRoots,
      structuredKeys: structuredKeys
    )
  }

  /// Returns the earliest UTF-8 offset that indicates structured key syntax, or `-1`.
  @usableFromInline
  internal static func firstStructuredSplitIndex(_ key: String, allowDots: Bool) -> Int {
    var splitAt = -1

    let bytes = key.utf8
    if let bracket = bytes.firstIndex(of: UInt8(ascii: "[")) {
      splitAt = bytes.distance(from: bytes.startIndex, to: bracket)
    }

    guard allowDots else { return splitAt }

    if let dot = bytes.firstIndex(of: UInt8(ascii: ".")) {
      let dotIdx = bytes.distance(from: bytes.startIndex, to: dot)
      if splitAt < 0 || dotIdx < splitAt { splitAt = dotIdx }
    }

    let encodedDotIdx = encodedDotSplitIndex(key)
    if encodedDotIdx >= 0 && (splitAt < 0 || encodedDotIdx < splitAt) {
      splitAt = encodedDotIdx
    }

    return splitAt
  }

  /// Extracts root key for leading-bracket structured keys (`[]` maps to `"0"`).
  @usableFromInline
  internal static func leadingStructuredRoot(
    _ key: String,
    options: DecodeOptions
  ) -> String {
    let segments =
      (try? splitKeyIntoSegments(
        originalKey: key,
        allowDots: options.getAllowDots,
        maxDepth: options.depth,
        strictDepth: false
      )) ?? [key]

    guard let first = segments.first else { return key }
    let bytes = first.utf8
    guard bytes.first == UInt8(ascii: "[") else { return first }

    let cleanRoot: String = {
      let start = bytes.index(after: bytes.startIndex)
      let end = bytes.lastIndex(of: UInt8(ascii: "]")) ?? bytes.endIndex
      return String(first[start..<end])
    }()

    return cleanRoot.isEmpty ? "0" : cleanRoot
  }

  @inline(__always)
  private static func encodedDotSplitIndex(_ key: String) -> Int {
    guard key.utf8.contains(0x25) else { return -1 }  // %

    let matches = ["%2E", "%2e"].compactMap { key.literalRange(of: $0, from: key.startIndex)?.lowerBound }
    guard let first = matches.min() else { return -1 }
    return key.utf8.distance(from: key.startIndex, to: first)
  }
}
