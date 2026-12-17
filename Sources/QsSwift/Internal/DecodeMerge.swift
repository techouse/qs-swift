import Foundation

/// Merge and combine rules used while decoding, following Node `qs`'s `utils.merge` and
/// `utils.combine` on the decoder's reference-typed containers (`DecodeList`, `DecodeMap`).
///
/// Values that are not `DecodeList`/`DecodeMap` are scalars here, whatever their Swift type.
///
/// `merge` descends into nested containers with an explicit work stack instead of recursion,
/// so merging two deep key paths cannot exhaust a worker thread's stack.
internal enum DecodeMerge {
  // MARK: - merge

  /// Merges `source` into `target` and returns the merged value, which is `target` itself
  /// whenever `target` could absorb `source` in place.
  ///
  /// - Throws: `DecodeError.listLimitExceeded` when `throwOnLimitExceeded` rejects growth.
  static func merge(_ target: Any, _ source: Any, options: DecodeOptions) throws -> Any {
    var stack: [Frame]
    switch try begin(target, source, options: options) {
    case .done(let merged):
      return merged
    case .descend(let frame):
      stack = [frame]
    }

    var completed: Any?
    while let frame = stack.last {
      if try frame.resume(with: &completed, stack: &stack, options: options) {
        stack.removeLast()
        completed = try frame.finish(options: options)
        frame.releaseSource()
      }
    }
    // swiftlint:disable:next force_unwrapping
    return completed!
  }

  /// The outcome of the non-recursive part of one merge step.
  enum Step {
    case done(Any)
    case descend(Frame)
  }

  // swiftlint:disable:next cyclomatic_complexity function_body_length
  static func begin(_ target: Any, _ source: Any, options: DecodeOptions) throws -> Step {
    // `null`, like `''`, `0` and `false`, is a value to merge; only `undefined` is no value.
    if source is Undefined {
      return .done(target)
    }

    if !DecodeValue.isContainer(source) {
      if let list = target as? DecodeList {
        // Count present elements, not holes: a parsed list stays sparse until it is
        // finalized, so `a[19]=x` leaves one element, not twenty (qs 6.17.1).
        if list.count >= options.listLimit {
          if options.throwOnLimitExceeded { throw limitError(options) }
          let overflow = arrayToObject(list)
          let nextIndex = Int64(list.length)
          overflow.set(source, at: nextIndex)
          overflow.overflowMaxIndex = nextIndex
          return .done(overflow)
        }
        list.append(source)
        return .done(list)
      }

      if let map = target as? DecodeMap {
        if let maxIndex = map.overflowMaxIndex {
          let next = try nextFreeIndex(in: map, after: maxIndex, options: options)
          map.set(source, at: next)
          map.overflowMaxIndex = next
          map.recordGeneratedIndex(next)
          return .done(map)
        }
        if options.strictMerge, let conflictMax = map.conflictMaxIndex {
          // A repeated conflict at one path appends to the container the first one built,
          // so nesting stays bounded however many conflicts the input has (qs 6.17.1).
          let next = try nextFreeIndex(in: map, after: conflictMax, options: options)
          if options.throwOnLimitExceeded, next >= Int64(options.listLimit) { throw limitError(options) }
          map.set(source, at: next)
          map.conflictMaxIndex = next
          return .done(map)
        }
        if options.strictMerge {
          let conflict = try limitedPair(map, source, options: options)
          (conflict as? DecodeList)?.conflictMaxIndex = 1
          return .done(conflict)
        }
        if DecodeValue.isOpaque(source) {
          return .done(try limitedPair(map, source, options: options))
        }
        if !(source is NSNull) {
          let key = source as? String ?? JsNumber.describe(source)
          if !key.isEmpty { map.set(true, for: key) }
        }
        return .done(map)
      }

      return .done(try limitedPair(target, source, options: options))
    }

    if !DecodeValue.isContainer(target) {
      if let overflow = source as? DecodeMap, let sourceMax = overflow.overflowMaxIndex {
        return .done(
          try shiftOverflowForScalar(
            target,
            overflow: overflow,
            sourceMax: sourceMax,
            options: options
          )
        )
      }

      let combined = DecodeList([target])
      if let list = source as? DecodeList {
        combined.appendSpreading(list)
      } else {
        combined.append(source)
      }
      if combined.count > options.listLimit {
        if options.throwOnLimitExceeded { throw limitError(options) }
        return .done(overflowObject(combined))
      }
      if options.strictMerge, !(source is DecodeList) {
        // A conflict that starts with the scalar also appends later conflicts (qs 6.17.2).
        combined.conflictMaxIndex = Int64(combined.length - 1)
      }
      return .done(combined)
    }

    if let overflowTarget = arrayLikeOverflowTarget(target, source) {
      return .descend(OverflowMergeFrame(target: overflowTarget, source: source))
    }

    if let targetList = target as? DecodeList, let sourceList = source as? DecodeList {
      return .descend(ListMergeFrame(target: targetList, source: sourceList))
    }

    let accumulator: DecodeMap
    if let map = target as? DecodeMap {
      accumulator = map
    } else if let list = target as? DecodeList {
      accumulator = arrayToObject(list)
      if list.conflictMaxIndex != nil {
        // The list may have grown past its last conflict, so continue after its last index.
        accumulator.conflictMaxIndex = Int64(list.length - 1)
      }
    } else {
      preconditionFailure("DecodeMerge: a container target must be a DecodeList or a DecodeMap")
    }
    return .descend(MapMergeFrame(accumulator: accumulator, source: source))
  }

  /// `qs`'s `arrayLikeOverflowTarget`: when a list, or an overflow map standing for one, merges
  /// into another, it merges as a list. Returns the overflow map to merge into (converting a
  /// list target), or `nil` when the pair is not two list-likes (qs 6.17.2).
  private static func arrayLikeOverflowTarget(_ target: Any, _ source: Any) -> DecodeMap? {
    if !(source is DecodeList) {
      guard (source as? DecodeMap)?.isOverflow == true, !DecodeValue.isConflict(target) else {
        return nil
      }
      if let list = target as? DecodeList {
        let map = arrayToObject(list)
        map.overflowMaxIndex = Int64(list.length - 1)
        return map
      }
    }
    guard let map = target as? DecodeMap, map.isOverflow, !map.isNamedOverflow else { return nil }
    return map
  }

  // MARK: - combine

  /// `combine` for repeated query keys. When `firstIsOwned` (the caller built `first` with an
  /// earlier `combine` and nothing else holds it), a list grows in place instead of being
  /// copied, so `n` repeated keys combine in linear time (qs 6.17.2 557c8624). The result,
  /// limit checks and errors are the same as `combine`'s.
  static func combine(_ first: Any, _ second: Any, options: DecodeOptions, firstIsOwned: Bool) throws -> Any {
    guard firstIsOwned, let list = first as? DecodeList, !((second as? DecodeMap)?.isOverflow ?? false) else {
      return try combine(first, second, options: options)
    }
    let addedLength = (second as? DecodeList)?.length ?? 1
    if list.length > options.listLimit || addedLength > options.listLimit - list.length {
      if options.throwOnLimitExceeded { throw limitError(options) }
      return try combine(first, second, options: options)
    }
    if let other = second as? DecodeList {
      list.appendSpreading(other)
    } else {
      list.append(second)
    }
    return list
  }

  /// Concatenates `first` and `second` into a list (spreading lists one level), or appends to
  /// `first` when it is already an overflowed list. Mirrors `qs`'s `utils.combine`.
  static func combine(_ first: Any, _ second: Any, options: DecodeOptions) throws -> Any {
    if let overflow = first as? DecodeMap, let maxIndex = overflow.overflowMaxIndex {
      if options.throwOnLimitExceeded { throw limitError(options) }
      if let other = second as? DecodeMap, other.isOverflow {
        let (offset, ov) = maxIndex.addingReportingOverflow(1)
        if ov { throw limitError(options) }
        return try appendOverflow(other, to: overflow, offset: offset, options: options)
      }
      var currentMax = maxIndex
      if let list = second as? DecodeList {
        for index in 0..<list.length {
          let next = try nextFreeIndex(in: overflow, after: currentMax, options: options)
          if let value = list[index] {
            overflow.set(value, at: next)
            overflow.recordGeneratedIndex(next)
          }
          currentMax = next
        }
      } else {
        let next = try nextFreeIndex(in: overflow, after: currentMax, options: options)
        overflow.set(second, at: next)
        overflow.recordGeneratedIndex(next)
        currentMax = next
      }
      overflow.overflowMaxIndex = currentMax
      return overflow
    }

    if let other = second as? DecodeMap, other.isOverflow {
      // An oversized group appended to an existing value is flattened after it (qs 6.17.2).
      let head = DecodeList()
      if let list = first as? DecodeList {
        head.appendSpreading(list)
      } else {
        head.append(first)
      }
      return try appendOverflow(
        other,
        to: arrayToObject(head),
        offset: Int64(head.length),
        options: options
      )
    }

    let result = DecodeList()
    for part in [first, second] {
      if let list = part as? DecodeList {
        result.appendSpreading(list)
      } else {
        result.append(part)
      }
    }
    if result.length > options.listLimit {
      if options.throwOnLimitExceeded { throw limitError(options) }
      return overflowObject(result)
    }
    return result
  }

  // MARK: - Helpers

  /// `qs`'s `arrayToObject`: the present, defined elements keyed by index.
  static func arrayToObject(_ list: DecodeList) -> DecodeMap {
    let map = DecodeMap(minimumCapacity: list.count)
    for index in list.presentIndices {
      // swiftlint:disable:next force_unwrapping
      let value = list[index]!
      if value is Undefined { continue }
      map.set(value, at: Int64(index))
    }
    return map
  }

  /// `qs`'s `limitedPair`: the two-element list built for colliding values, which is subject to
  /// `listLimit` like any other list (qs 6.17.1).
  static func limitedPair(_ first: Any, _ second: Any, options: DecodeOptions) throws -> Any {
    let pair = DecodeList([first, second])
    if pair.length > options.listLimit {
      if options.throwOnLimitExceeded { throw limitError(options) }
      return overflowObject(pair)
    }
    return pair
  }

  /// `markOverflow(arrayToObject(list), list.length - 1)`.
  static func overflowObject(_ list: DecodeList) -> DecodeMap {
    let map = arrayToObject(list)
    map.overflowMaxIndex = Int64(list.length - 1)
    return map
  }

  @inline(__always)
  static func limitError(_ options: DecodeOptions) -> DecodeError {
    .listLimitExceeded(limit: options.listLimit)
  }
}
