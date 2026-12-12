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
  fileprivate enum Step {
    case done(Any)
    case descend(Frame)
  }

  // swiftlint:disable:next cyclomatic_complexity function_body_length
  fileprivate static func begin(_ target: Any, _ source: Any, options: DecodeOptions) throws -> Step {
    if DecodeValue.isFalsy(source) {
      return .done(target)
    }

    if !DecodeValue.isContainer(source) {
      if let list = target as? DecodeList {
        // Count present elements, not holes: a parsed list stays sparse until it is
        // finalized, so `a[19]=x` leaves one element, not twenty (qs 6.17.1).
        if list.count >= options.listLimit {
          if options.throwOnLimitExceeded { throw limitError(options) }
          let overflow = arrayToObject(list)
          overflow.set(source, at: list.length)
          overflow.overflowMaxIndex = list.length
          return .done(overflow)
        }
        list.append(source)
        return .done(list)
      }

      if let map = target as? DecodeMap {
        if let maxIndex = map.overflowMaxIndex {
          let next = nextIndex(after: maxIndex)
          map.set(source, at: next)
          map.overflowMaxIndex = next
          return .done(map)
        }
        if options.strictMerge, let conflictMax = map.conflictMaxIndex {
          // A repeated conflict at one path appends to the container the first one built,
          // so nesting stays bounded however many conflicts the input has (qs 6.17.1).
          let next = nextIndex(after: conflictMax)
          if options.throwOnLimitExceeded, next >= options.listLimit { throw limitError(options) }
          map.set(source, at: next)
          map.conflictMaxIndex = next
          return .done(map)
        }
        if options.strictMerge {
          let conflict = try limitedPair(map, source, options: options)
          (conflict as? DecodeList)?.conflictMaxIndex = 1
          return .done(conflict)
        }
        let key = String(describing: source)
        if !key.isEmpty { map.set(true, for: key) }
        return .done(map)
      }

      return .done(try limitedPair(target, source, options: options))
    }

    if !DecodeValue.isContainer(target) {
      if let overflow = source as? DecodeMap, let sourceMax = overflow.overflowMaxIndex {
        let result = DecodeMap(minimumCapacity: overflow.count + 1)
        result.set(target, at: 0)
        for key in overflow.orderedKeys {
          // swiftlint:disable:next force_unwrapping
          let value = overflow[key]!
          if let index = DecodeKeys.numericIndex(key) {
            result.set(value, at: nextIndex(after: index))
          } else {
            result.set(value, for: key)
          }
        }
        result.overflowMaxIndex = nextIndex(after: sourceMax)
        return .done(result)
      }

      let combined = DecodeList([target])
      if let list = source as? DecodeList {
        combined.appendSpreading(list)
      } else {
        combined.append(source)
      }
      if combined.length > options.listLimit {
        if options.throwOnLimitExceeded { throw limitError(options) }
        return .done(overflowObject(combined))
      }
      return .done(combined)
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
        accumulator.conflictMaxIndex = list.length - 1
      }
    } else {
      preconditionFailure("DecodeMerge: a container target must be a DecodeList or a DecodeMap")
    }
    return .descend(MapMergeFrame(accumulator: accumulator, source: source))
  }

  // MARK: - combine

  /// Concatenates `first` and `second` into a list (spreading lists one level), or appends to
  /// `first` when it is already an overflowed list. Mirrors `qs`'s `utils.combine`.
  static func combine(_ first: Any, _ second: Any, options: DecodeOptions) throws -> Any {
    if let overflow = first as? DecodeMap, let maxIndex = overflow.overflowMaxIndex {
      if options.throwOnLimitExceeded { throw limitError(options) }
      var next = maxIndex
      if let list = second as? DecodeList {
        for index in 0..<list.length {
          next = nextIndex(after: next)
          if let value = list[index] { overflow.set(value, at: next) }
        }
      } else {
        next = nextIndex(after: next)
        overflow.set(second, at: next)
      }
      overflow.overflowMaxIndex = next
      return overflow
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
      map.set(value, at: index)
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
    map.overflowMaxIndex = list.length - 1
    return map
  }

  /// `index + 1` with JavaScript number rounding, as `qs` computes overflow indices (above
  /// 2^53 the sum rounds, so `9007199254740992 + 1` stays `9007199254740992`).
  @inline(__always)
  static func nextIndex(after index: Int) -> Int {
    Utils.nextOverflowIndex(after: index) ?? index
  }

  @inline(__always)
  static func limitError(_ options: DecodeOptions) -> DecodeError {
    .listLimitExceeded(limit: options.listLimit)
  }
}

// MARK: - Merge frames

/// One merge that has to merge child pairs before it can finish.
private class Frame {
  /// Continues the merge, consuming `completed` (the result of the child merge this frame was
  /// waiting for). Pushes a child frame and returns `false` when another child must be merged
  /// first; returns `true` when every child has been handled.
  func resume(with completed: inout Any?, stack: inout [Frame], options: DecodeOptions) throws -> Bool {
    preconditionFailure("abstract")
  }

  /// The merged value, once `resume` returned `true`.
  func finish(options: DecodeOptions) throws -> Any {
    preconditionFailure("abstract")
  }

  /// Empties the consumed source container. Its values now live in the target, and frames
  /// finish deepest first, so a deep source path is released one level at a time instead of
  /// by a recursive chain of deinitializers.
  func releaseSource() {
    preconditionFailure("abstract")
  }
}

/// Merges a list into a list: a free index takes the value, two containers at the same index
/// merge, and any other value at a taken index is appended.
private final class ListMergeFrame: Frame {
  let target: DecodeList
  let source: DecodeList
  var items: [(Int, Any)]
  var position = 0
  var pendingIndex: Int?

  init(target: DecodeList, source: DecodeList) {
    self.target = target
    self.source = source
    // swiftlint:disable:next force_unwrapping
    self.items = source.presentIndices.map { ($0, source[$0]!) }
  }

  override func releaseSource() {
    items = []
    source.removeAll()
  }

  override func resume(with completed: inout Any?, stack: inout [Frame], options: DecodeOptions) throws -> Bool {
    if let index = pendingIndex, let merged = completed {
      target.set(merged, at: index)
      pendingIndex = nil
      completed = nil
    }

    while position < items.count {
      let (index, item) = items[position]
      position += 1

      guard let existing = target[index] else {
        target.set(item, at: index)
        continue
      }
      guard DecodeValue.isContainer(existing), DecodeValue.isContainer(item) else {
        target.append(item)
        continue
      }
      switch try DecodeMerge.begin(existing, item, options: options) {
      case .done(let merged):
        target.set(merged, at: index)
      case .descend(let child):
        pendingIndex = index
        stack.append(child)
        return false
      }
    }
    return true
  }

  override func finish(options: DecodeOptions) throws -> Any {
    if target.count > options.listLimit {
      if options.throwOnLimitExceeded { throw DecodeMerge.limitError(options) }
      return DecodeMerge.overflowObject(target)
    }
    return target
  }
}

/// Merges a map (or a list, by index) into a map key by key, the way `qs` reduces
/// `Object.keys(source)` into the target.
private final class MapMergeFrame: Frame {
  let accumulator: DecodeMap
  let source: AnyObject
  var items: [(String, Any)]
  let sourceOverflowMaxIndex: Int?
  var position = 0
  var pendingKey: String?

  init(accumulator: DecodeMap, source: Any) {
    self.accumulator = accumulator
    self.source = source as AnyObject
    if let map = source as? DecodeMap {
      // swiftlint:disable:next force_unwrapping
      self.items = map.orderedKeys.map { ($0, map[$0]!) }
      self.sourceOverflowMaxIndex = map.overflowMaxIndex
    } else if let list = source as? DecodeList {
      // swiftlint:disable:next force_unwrapping
      self.items = list.presentIndices.map { (String($0), list[$0]!) }
      self.sourceOverflowMaxIndex = nil
    } else {
      preconditionFailure("MapMergeFrame: the source must be a DecodeList or a DecodeMap")
    }
  }

  override func resume(with completed: inout Any?, stack: inout [Frame], options: DecodeOptions) throws -> Bool {
    if let key = pendingKey, let merged = completed {
      accumulator.set(merged, for: key)
      pendingKey = nil
      completed = nil
      didStore(key)
    }

    while position < items.count {
      let (key, value) = items[position]
      position += 1

      if let existing = accumulator[key] {
        switch try DecodeMerge.begin(existing, value, options: options) {
        case .done(let merged):
          accumulator.set(merged, for: key)
        case .descend(let child):
          pendingKey = key
          stack.append(child)
          return false
        }
      } else {
        accumulator.set(value, for: key)
      }
      didStore(key)
    }
    return true
  }

  /// Overflow and conflict bookkeeping after each key, as in `qs`.
  private func didStore(_ key: String) {
    if let sourceMax = sourceOverflowMaxIndex, !accumulator.isOverflow {
      // Continue after the highest index either side holds (qs 6.17.1), so a later value
      // never overwrites a numeric key the target already had.
      accumulator.overflowMaxIndex = accumulator.maxNumericIndex(atLeast: sourceMax)
    }
    if let current = accumulator.overflowMaxIndex, let index = DecodeKeys.numericIndex(key),
      index > current
    {
      accumulator.overflowMaxIndex = index
    }
    if let current = accumulator.conflictMaxIndex, let index = DecodeKeys.numericIndex(key),
      index > current
    {
      accumulator.conflictMaxIndex = index
    }
  }

  override func finish(options: DecodeOptions) throws -> Any {
    accumulator
  }

  override func releaseSource() {
    items = []
    if let map = source as? DecodeMap {
      map.removeAll()
    } else if let list = source as? DecodeList {
      list.removeAll()
    }
  }
}
