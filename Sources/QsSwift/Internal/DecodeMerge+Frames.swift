import Foundation

// MARK: - Merge frames

/// One merge that has to merge child pairs before it can finish.
class Frame {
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
final class ListMergeFrame: Frame {
  let target: DecodeList
  let source: DecodeList
  var items: [(Int64, Any)]
  var position = 0
  var pendingIndex: Int64?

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
      try target.trySet(merged, at: index, limit: options.listLimit)
      pendingIndex = nil
      completed = nil
    }

    while position < items.count {
      let (index, item) = items[position]
      position += 1

      guard let existing = target[index] else {
        try target.trySet(item, at: index, limit: options.listLimit)
        continue
      }
      guard DecodeValue.isObjectLike(existing), DecodeValue.isObjectLike(item) else {
        try target.tryAppend(item, limit: options.listLimit)
        continue
      }
      switch try DecodeMerge.begin(existing, item, options: options) {
      case .done(let merged):
        try target.trySet(merged, at: index, limit: options.listLimit)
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
final class MapMergeFrame: Frame {
  let accumulator: DecodeMap
  let source: AnyObject
  var items: [(String, Any)]
  let sourceOverflowMaxIndex: Int64?
  var sourceGeneratedIndices: Set<Int64>?
  var position = 0
  var pendingKey: String?

  init(accumulator: DecodeMap, source: Any) {
    self.accumulator = accumulator
    self.source = source as AnyObject
    if let map = source as? DecodeMap {
      map.pruneGeneratedIndices()
      // swiftlint:disable:next force_unwrapping
      self.items = map.orderedKeys.map { ($0, map[$0]!) }
      self.sourceOverflowMaxIndex = map.overflowMaxIndex
      self.sourceGeneratedIndices = map.generatedIndices
    } else if let list = source as? DecodeList {
      // swiftlint:disable:next force_unwrapping
      self.items = list.presentIndices.map { (String($0), list[$0]!) }
      self.sourceOverflowMaxIndex = nil
      self.sourceGeneratedIndices = nil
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

  /// Overflow and conflict bookkeeping after each key, as in `qs` (with Decision D9 cap).
  private func didStore(_ key: String) {
    if let sourceMax = sourceOverflowMaxIndex {
      if !accumulator.isOverflow {
        // Continue after the highest canonical index either side holds (qs 6.17.1, Decision D9),
        // so a later value never overwrites a numeric key the target already had.
        accumulator.overflowMaxIndex = accumulator.maxNumericIndex(atLeast: sourceMax)
      } else if let current = accumulator.overflowMaxIndex, sourceMax > current {
        accumulator.overflowMaxIndex = sourceMax
      }
      if let generated = sourceGeneratedIndices {
        accumulator.unionGeneratedIndices(generated)
        sourceGeneratedIndices = nil
      }
    }
    if let current = accumulator.overflowMaxIndex {
      // A map merged key by key is a map past `listLimit`, not a list stand-in (qs 6.17.2).
      accumulator.isNamedOverflow = true
      if let index = DecodeKeys.canonicalIndex(key), index > current {
        accumulator.overflowMaxIndex = index
      }
    }
    if let current = accumulator.conflictMaxIndex, let index = DecodeKeys.canonicalIndex(key),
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

/// `qs`'s `mergeIntoOverflow`: a list, or an overflow map standing for one, merged into an
/// overflow map the way a list merges into a list. A free index takes the value, two objects at
/// the same index merge, and any other value at a taken index goes after the highest index
/// (qs 6.17.2).
final class OverflowMergeFrame: Frame {
  let target: DecodeMap
  let source: AnyObject
  let sourceOverflowMaxIndex: Int64?
  let sourceGeneratedIndices: Set<Int64>?
  var items: [(String, Any)]
  var position = 0
  var pendingKey: String?

  init(target: DecodeMap, source: Any) {
    self.target = target
    self.source = source as AnyObject
    target.pruneGeneratedIndices()
    if let map = source as? DecodeMap {
      map.pruneGeneratedIndices()
      // swiftlint:disable:next force_unwrapping
      self.items = map.orderedKeys.map { ($0, map[$0]!) }
      self.sourceOverflowMaxIndex = map.overflowMaxIndex
      self.sourceGeneratedIndices = map.generatedIndices
    } else if let list = source as? DecodeList {
      // swiftlint:disable:next force_unwrapping
      self.items = list.presentIndices.map { (String($0), list[$0]!) }
      self.sourceOverflowMaxIndex = nil
      self.sourceGeneratedIndices = nil
    } else {
      preconditionFailure("OverflowMergeFrame: the source must be a DecodeList or a DecodeMap")
    }
  }

  override func resume(with completed: inout Any?, stack: inout [Frame], options: DecodeOptions) throws -> Bool {
    if let key = pendingKey, let merged = completed {
      target.set(merged, for: key)
      pendingKey = nil
      completed = nil
    }

    while position < items.count {
      let (key, item) = items[position]
      position += 1

      if let existing = target[key] {
        guard DecodeValue.isObjectLike(existing), DecodeValue.isObjectLike(item) else {
          let currentMax = target.overflowMaxIndex ?? -1
          let next = try DecodeMerge.nextFreeIndex(
            in: target,
            after: currentMax,
            options: options
          )
          target.set(item, at: next)
          target.overflowMaxIndex = next
          target.recordGeneratedIndex(next)
          continue
        }
        switch try DecodeMerge.begin(existing, item, options: options) {
        case .done(let merged):
          target.set(merged, for: key)
        case .descend(let child):
          pendingKey = key
          stack.append(child)
          return false
        }
      } else {
        target.set(item, for: key)
        if let index = DecodeKeys.canonicalIndex(key)
          ?? DecodeKeys.generatedIndex(
            key,
            maxIndex: sourceOverflowMaxIndex,
            generatedIndices: sourceGeneratedIndices
          )
        {
          // swiftlint:disable:next force_unwrapping
          if index > target.overflowMaxIndex! { target.overflowMaxIndex = index }
          target.recordGeneratedIndex(index)
        } else {
          target.isNamedOverflow = true
        }
      }
    }
    return true
  }

  override func finish(options: DecodeOptions) throws -> Any {
    target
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
