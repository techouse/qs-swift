import Foundation

extension DecodeMerge {
  /// `qs`'s `appendOverflow`: the values of an overflow map appended at `offset`, the way
  /// `concat` spreads a list. Uses checked arithmetic, generated-index provenance, and
  /// collision avoidance for explicit non-canonical keys (Decision D9): an explicit key keeps its
  /// name, and a value that `target` holds there at a generated index moves to a free one.
  static func appendOverflow(
    _ source: DecodeMap,
    to target: DecodeMap,
    offset: Int64,
    options: DecodeOptions
  ) throws -> DecodeMap {
    var indexed: [(Int64, Any)] = []
    indexed.reserveCapacity(source.count)
    var displaced: [(Int64, Any)] = []
    for key in source.orderedKeys {
      // swiftlint:disable:next force_unwrapping
      let value = source[key]!
      if let index = DecodeKeys.canonicalIndex(key) ?? source.parseGeneratedIndex(key) {
        indexed.append((index, value))
      } else if !target.has(key) {
        target.set(value, for: key)
      } else if let index = target.parseGeneratedIndex(key) {
        // swiftlint:disable:next force_unwrapping
        displaced.append((index, target[key]!))
        target.generatedIndices?.remove(index)
        target.set(value, for: key)
      }
    }
    displaced.sort { $0.0 < $1.0 }
    indexed.sort { $0.0 < $1.0 }

    var lastAssignedDest: Int64?
    // The displaced values came first, so they go before the appended ones, from `offset` on.
    for (index, value) in displaced.map({ (0, $0.1) }) + indexed {
      let (rawDest, rawOverflow) = offset.addingReportingOverflow(index)
      if rawOverflow { throw limitError(options) }
      var dest = rawDest
      if let previous = lastAssignedDest, dest <= previous {
        let (bumped, bumpOverflow) = previous.addingReportingOverflow(1)
        if bumpOverflow { throw limitError(options) }
        dest = bumped
      }
      while target.has(String(dest)) {
        let (next, stepOverflow) = dest.addingReportingOverflow(1)
        if stepOverflow { throw limitError(options) }
        dest = next
      }
      target.set(value, at: dest)
      target.recordGeneratedIndex(dest)
      lastAssignedDest = dest
    }

    let sourceMax = source.overflowMaxIndex ?? -1
    let (expectedMax, maxOverflow) = offset.addingReportingOverflow(sourceMax)
    if maxOverflow { throw limitError(options) }
    if let lastAssignedDest, lastAssignedDest > expectedMax {
      target.overflowMaxIndex = lastAssignedDest
    } else {
      target.overflowMaxIndex = expectedMax
    }
    return target
  }

  /// Places a scalar `target` at index 0 of an overflow source.
  ///
  /// A source that already holds `"0"` is an appended list, so its canonical and tracked
  /// generated indices shift monotonically by one while skipping occupied explicit non-canonical
  /// keys; one without `"0"` (such as `a[20]` past `listLimit`) keeps its keys (qs 6.17.2, Decision D9).
  static func shiftOverflowForScalar(
    _ target: Any,
    overflow: DecodeMap,
    sourceMax: Int64,
    options: DecodeOptions
  ) throws -> DecodeMap {
    let keys = overflow.orderedKeys
    if !overflow.has("0") {
      let result = DecodeMap(minimumCapacity: overflow.count + 1)
      result.set(target, at: 0)
      for key in keys {
        // swiftlint:disable:next force_unwrapping
        result.set(overflow[key]!, for: key)
      }
      result.overflowMaxIndex = sourceMax
      result.generatedIndices = overflow.generatedIndices
      result.isNamedOverflow = overflow.isNamedOverflow
      return result
    }

    var shiftable: [(Int64, Int)] = []
    var explicitKeys: Set<String> = []
    for (pos, key) in keys.enumerated() {
      if let oldIdx = DecodeKeys.canonicalIndex(key) ?? overflow.parseGeneratedIndex(key) {
        shiftable.append((oldIdx, pos))
      } else {
        explicitKeys.insert(key)
      }
    }
    shiftable.sort { $0.0 < $1.0 }

    let (initialMax, maxOverflow) = sourceMax.addingReportingOverflow(1)
    if maxOverflow { throw limitError(options) }
    var resultMax = initialMax
    var destKeyByPos = [String?](repeating: nil, count: keys.count)
    var lastAssignedDest: Int64?
    var resultGenerated: Set<Int64>?

    for (oldIdx, pos) in shiftable {
      let start = max(oldIdx, lastAssignedDest ?? 0)
      var (dest, ov) = start.addingReportingOverflow(1)
      if ov { throw limitError(options) }
      while explicitKeys.contains(String(dest)) {
        (dest, ov) = dest.addingReportingOverflow(1)
        if ov { throw limitError(options) }
      }
      destKeyByPos[pos] = String(dest)
      lastAssignedDest = dest
      if dest > DecodeKeys.maximumSafeArrayIndex {
        if resultGenerated == nil {
          resultGenerated = [dest]
        } else {
          resultGenerated?.insert(dest)
        }
      }
      if dest > resultMax { resultMax = dest }
    }

    let result = DecodeMap(minimumCapacity: overflow.count + 1)
    result.set(target, at: 0)
    for (pos, key) in keys.enumerated() {
      // swiftlint:disable:next force_unwrapping
      let value = overflow[key]!
      result.set(value, for: destKeyByPos[pos] ?? key)
    }
    result.overflowMaxIndex = resultMax
    result.generatedIndices = resultGenerated
    result.isNamedOverflow = overflow.isNamedOverflow
    return result
  }

  /// Computes the next unoccupied index strictly above `maxIndex` using checked integer
  /// arithmetic, skipping any explicit key already stored in `map` (Decision D9).
  static func nextFreeIndex(
    in map: DecodeMap,
    after maxIndex: Int64,
    options: DecodeOptions
  ) throws -> Int64 {
    var (next, overflow) = maxIndex.addingReportingOverflow(1)
    if overflow { throw limitError(options) }
    while map.has(String(next)) {
      (next, overflow) = next.addingReportingOverflow(1)
      if overflow { throw limitError(options) }
    }
    return next
  }
}
