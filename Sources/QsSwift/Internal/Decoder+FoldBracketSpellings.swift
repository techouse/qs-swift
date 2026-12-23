import Foundation
import OrderedCollections

extension QsSwift.Decoder {
  private struct KeyTreeNode {
    var ends: Int = 0
    var passes: Int = 0
    var next: [String: Int] = [:]
  }

  /// Checks whether `segment` is `[` + one or more ASCII digits `0`–`9` + `]`.
  private static func isBracketedASCIIDigits(_ segment: String) -> Bool {
    let bytes = segment.utf8
    guard bytes.count >= 3, bytes.first == 0x5B, bytes.last == 0x5D else { return false }
    var idx = bytes.index(after: bytes.startIndex)
    let end = bytes.index(before: bytes.endIndex)
    while idx < end {
      let byte = bytes[idx]
      if byte < 0x30 || byte > 0x39 { return false }
      idx = bytes.index(after: idx)
    }
    return true
  }

  private static func isEmptyListSentinel(_ value: Any, options: DecodeOptions) -> Bool {
    guard options.allowEmptyLists else { return false }
    return (value as? String) == "" || (options.strictNullHandling && value is NSNull)
  }

  private static func collectFoldableBases(
    in obj: OrderedDictionary<String, Any>,
    options: DecodeOptions
  ) -> [String] {
    var bases: [String] = []
    for key in obj.keys where key.utf8.count > 2 && key.hasEmptyBracketsSuffix {
      let base = key.droppingEmptyBracketsSuffix()
      if !base.hasEmptyBracketsSuffix, obj[base] != nil {
        bases.append(base)
      }
    }
    guard !bases.isEmpty else { return [] }

    var segmentsOf: [String: [String]] = [:]
    segmentsOf.reserveCapacity(obj.count)
    var trie: [KeyTreeNode] = [KeyTreeNode()]

    for key in obj.keys {
      let segments: [String]
      do {
        segments = try splitKeyIntoSegments(
          originalKey: key,
          allowDots: options.getAllowDots,
          maxDepth: options.depth,
          strictDepth: options.strictDepth
        )
      } catch {
        // `splitKeyIntoSegments` only throws `DecodeError.depthExceeded`; leave keys
        // untouched so `parseKeysNode` reports the error in original key order.
        return []
      }

      var nodeIdx = 0
      for seg in segments {
        let nextIdx: Int
        if let existing = trie[nodeIdx].next[seg] {
          nextIdx = existing
        } else {
          nextIdx = trie.count
          trie.append(KeyTreeNode())
          trie[nodeIdx].next[seg] = nextIdx
        }
        nodeIdx = nextIdx
        trie[nodeIdx].passes += 1
      }
      trie[nodeIdx].ends += 1
      segmentsOf[key] = segments
    }

    var eligible: [String] = []
    for base in bases {
      let bracketKey = base + "[]"
      guard
        let baseSegments = segmentsOf[base],
        let bracketSegments = segmentsOf[bracketKey],
        let lastBaseSeg = baseSegments.last,
        bracketSegments.count == baseSegments.count + 1,
        bracketSegments[baseSegments.count] == "[]",
        !isBracketedASCIIDigits(lastBaseSeg),
        let bracketVal = obj[bracketKey],
        !isEmptyListSentinel(bracketVal, options: options)
      else { continue }

      var nodeIdx = 0
      var foldable = true
      for (index, seg) in baseSegments.enumerated() {
        if seg == "[]" || (index > 0 && trie[nodeIdx].ends != 0) {
          foldable = false
          break
        }
        // swiftlint:disable:next force_unwrapping
        nodeIdx = trie[nodeIdx].next[seg]!
      }
      if foldable && trie[nodeIdx].passes == 2 {
        eligible.append(base)
      }
    }
    return eligible
  }

  /// Rebuilds eligible paired plain and trailing-`[]` spellings in arrival order under whichever
  /// spelling came first (upstream Node `qs` commit `0ca5fa89`). Unlike JavaScript, Swift
  /// dictionaries treat `"__proto__"` and keys containing `"__proto__"` as ordinary data, so
  /// Node's JS-only prototype substring exclusion is omitted.
  internal static func foldBracketSpellings(
    _ obj: inout OrderedDictionary<String, Any>,
    logKeys: [String],
    logValues: [Any],
    options: DecodeOptions
  ) throws {
    let eligible = collectFoldableBases(in: obj, options: options)
    guard !eligible.isEmpty else { return }

    var valsByGroup: [String: [Any]] = [:]
    valsByGroup.reserveCapacity(eligible.count)
    for base in eligible {
      valsByGroup[base] = []
    }

    var firstByGroup: [(group: String, survivor: String)] = []
    firstByGroup.reserveCapacity(eligible.count)
    for idx in logKeys.indices {
      let entryKey = logKeys[idx]
      let group = entryKey.hasEmptyBracketsSuffix ? entryKey.droppingEmptyBracketsSuffix() : entryKey
      guard valsByGroup[group] != nil else { continue }
      if valsByGroup[group]?.isEmpty == true {
        firstByGroup.append((group, entryKey))
      }
      valsByGroup[group]?.append(logValues[idx])
    }

    var replacements: [String: Any] = [:]
    replacements.reserveCapacity(firstByGroup.count)
    var removed = Set<String>()
    removed.reserveCapacity(firstByGroup.count)

    for (group, survivor) in firstByGroup {
      // swiftlint:disable:next force_unwrapping
      let vals = valsByGroup[group]!
      var folded = vals[0]
      for valIdx in 1..<vals.count {
        // `vals[0]` is never mutated on the first combine (`firstIsOwned: false`).
        folded = try DecodeMerge.combine(
          folded,
          vals[valIdx],
          options: options,
          firstIsOwned: valIdx > 1
        )
      }
      let otherKey = (survivor == group) ? (group + "[]") : group
      replacements[survivor] = folded
      removed.insert(otherKey)
    }

    // Single-pass O(n) rebuild keeps every survivor in its original position while avoiding
    // repeated interior `OrderedDictionary.removeValue(forKey:)` shifts.
    var rebuilt: OrderedDictionary<String, Any> = [:]
    rebuilt.reserveCapacity(obj.count - removed.count)
    for (key, value) in obj {
      if removed.contains(key) { continue }
      rebuilt[key] = replacements[key] ?? value
    }
    obj = rebuilt
  }
}
