// swiftlint:disable file_length
import Foundation

extension Utils {
  // Avoid downcasting between `[String: Any]` and `[String: Any?]` (and the array/hashable
  // equivalents) while traversing deep graphs. Swift 6.3 can recursively walk the entire
  // subtree for those conversions, which overflows worker-thread stacks on long chains.
  internal enum ExactContainer {
    case stringAny([String: Any])
    case stringOptional([String: Any?])
    case anyHashableAny([AnyHashable: Any])
    case anyHashableOptional([AnyHashable: Any?])
    case arrayAny([Any])
    case arrayOptional([Any?])
    case foundationDictionary(NSDictionary)
    case foundationArray(NSArray)
    case genericDictionary(any QsErasedDictionaryContainer)
    case genericArray(any QsErasedArrayContainer)
  }

  @inline(__always)
  internal static func exactContainer(_ value: Any) -> ExactContainer? {
    let valueType = Swift.type(of: value)

    @inline(__always)
    func exactCast<T>(_ type: T.Type) -> T? {
      // `value as? T` alone is too permissive here: it can trigger recursive bridging
      // between container shapes such as `[String: Any]` and `[String: Any?]`.
      // Matching the runtime type first keeps traversal classification exact.
      guard valueType == type else { return nil }
      guard let typed = value as? T else {
        assertionFailure("Exact cast failed for runtime type \(valueType)")
        return nil
      }
      return typed
    }

    if let dict = exactCast([String: Any].self) {
      return .stringAny(dict)
    }
    if let dict = exactCast([String: Any?].self) {
      return .stringOptional(dict)
    }
    if let dict = exactCast([AnyHashable: Any].self) {
      return .anyHashableAny(dict)
    }
    if let dict = exactCast([AnyHashable: Any?].self) {
      return .anyHashableOptional(dict)
    }
    if let array = exactCast([Any].self) {
      return .arrayAny(array)
    }
    if let array = exactCast([Any?].self) {
      return .arrayOptional(array)
    }
    if valueType is AnyClass, let dict = value as? NSDictionary {
      return .foundationDictionary(dict)
    }
    if valueType is AnyClass, let array = value as? NSArray {
      return .foundationArray(array)
    }
    if let dict = value as? any QsErasedDictionaryContainer {
      return .genericDictionary(dict)
    }
    if let array = value as? any QsErasedArrayContainer {
      return .genericArray(array)
    }

    return nil
  }

  // Tracks stringified dictionary entries while resolving collisions such as `1` vs `"1"`.
  // We keep the first stable insertion slot for a logical key, but allow a higher-ranked
  // string key to replace the value later.
  private struct EntryMergeState {
    var entries: [(String, Any?)] = []
    var indexByKey: [String: Int] = [:]
    var ranksByKey: [String: Int] = [:]

    init(capacity: Int) {
      entries.reserveCapacity(capacity)
      indexByKey.reserveCapacity(capacity)
      ranksByKey.reserveCapacity(capacity)
    }
  }

  private struct SingleLogicalEntry {
    let value: Any?
  }

  @inline(__always)
  private static func mergeStringifiedEntry(
    _ keyString: String,
    rank: Int,
    value: Any?,
    state: inout EntryMergeState
  ) {
    // Higher rank means "more string-like". This preserves the public collision policy
    // where real string keys win over non-string keys with the same textual form.
    if let existingIndex = state.indexByKey[keyString] {
      guard let existingRank = state.ranksByKey[keyString], rank >= existingRank else { return }
      state.entries[existingIndex] = (keyString, value)
      state.ranksByKey[keyString] = rank
      return
    }

    state.indexByKey[keyString] = state.entries.count
    state.ranksByKey[keyString] = rank
    state.entries.append((keyString, value))
  }

  @inline(__always)
  internal static func stringifiedEntriesPreservingStringKeyPrecedence<Value>(
    _ dict: [AnyHashable: Value]
  ) -> [(String, Any?)] {
    var state = EntryMergeState(capacity: dict.count)

    for (keyHash, child) in dict {
      if Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: keyHash),
        rank: keyHash.base is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
    }

    return state.entries
  }

  @inline(__always)
  internal static func stringifiedEntriesPreservingStringKeyPrecedence(
    _ entriesByKey: [(AnyHashable, Any?)]
  ) -> [(String, Any?)] {
    var state = EntryMergeState(capacity: entriesByKey.count)

    for (keyHash, child) in entriesByKey {
      if Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: keyHash),
        rank: keyHash.base is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
    }

    return state.entries
  }

  @inline(__always)
  internal static func stringifiedEntriesPreservingStringKeyPrecedence(
    _ dict: NSDictionary
  ) -> [(String, Any?)] {
    var state = EntryMergeState(capacity: dict.count)

    for (rawKey, child) in dict {
      if let keyHash = rawKey as? AnyHashable, Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: rawKey),
        rank: rawKey is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
    }

    return state.entries
  }

  @inline(__always)
  private static func singleValueIfSingleLogicalEntry<Value>(
    _ dict: [String: Value]
  ) -> SingleLogicalEntry? {
    guard dict.count == 1, let entry = dict.first else { return nil }
    return SingleLogicalEntry(value: eraseOptionalLike(entry.value))
  }

  @inline(__always)
  private static func singleValueIfSingleLogicalEntry<Value>(
    _ dict: [AnyHashable: Value]
  ) -> SingleLogicalEntry? {
    var state = EntryMergeState(capacity: min(dict.count, 2))

    for (keyHash, child) in dict {
      if Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: keyHash),
        rank: keyHash.base is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
      if state.entries.count > 1 { return nil }
    }

    guard state.entries.count == 1 else { return nil }
    return SingleLogicalEntry(value: state.entries[0].1)
  }

  @inline(__always)
  private static func singleValueIfSingleLogicalEntry(
    _ dict: NSDictionary
  ) -> SingleLogicalEntry? {
    var state = EntryMergeState(capacity: min(dict.count, 2))

    for (rawKey, child) in dict {
      if let keyHash = rawKey as? AnyHashable, Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: rawKey),
        rank: rawKey is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
      if state.entries.count > 1 { return nil }
    }

    guard state.entries.count == 1 else { return nil }
    return SingleLogicalEntry(value: state.entries[0].1)
  }

  @inline(__always)
  private static func singleValueIfSingleLogicalEntry(
    _ dict: any QsErasedDictionaryContainer
  ) -> SingleLogicalEntry? {
    var state = EntryMergeState(capacity: min(dict._qsCount, 2))

    dict._qsForEachEntry { keyHash, child in
      guard state.entries.count <= 1 else { return }
      if Utils.isOverflowKey(keyHash) { return }
      mergeStringifiedEntry(
        String(describing: keyHash),
        rank: keyHash.base is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
    }

    guard state.entries.count == 1 else { return nil }
    return SingleLogicalEntry(value: state.entries[0].1)
  }

  // MARK: - Deep bridge to Any WITHOUT recursion

  @inline(never)
  internal static func deepBridgeToAnyIterative(_ root: Any?) -> Any {
    final class DictBox {
      var dict: [String: Any]
      init(_ capacity: Int) {
        self.dict = [:]
        self.dict.reserveCapacity(capacity)
      }
    }
    final class ArrayBox {
      var arr: [Any]
      init(_ count: Int) { self.arr = Array(repeating: NSNull(), count: count) }
    }

    typealias Assign = (Any) -> Void
    enum Task {
      case build(node: Any?, assign: Assign)
      case commitDict(DictBox, ObjectIdentifier?, Assign)
      case commitArray(ArrayBox, ObjectIdentifier?, Assign)
    }

    var result: Any = NSNull()
    var stack: [Task] = [.build(node: root, assign: { result = $0 })]
    var activeFoundationContainers: Set<ObjectIdentifier> = []
    var completedFoundationContainers: [ObjectIdentifier: Any] = [:]

    @inline(__always)
    func scheduleDictionaryEntries(
      _ entries: [(String, Any?)],
      assign: @escaping Assign,
      foundationID: ObjectIdentifier? = nil
    ) {
      let box = DictBox(entries.count)
      stack.append(.commitDict(box, foundationID, assign))
      // The traversal stack is LIFO, so we enqueue children in reverse to preserve the
      // original logical insertion order in the final dictionary.
      for (key, child) in entries.reversed() {
        stack.append(.build(node: Utils.eraseOptionalLike(child), assign: { value in box.dict[key] = value }))
      }
    }

    @inline(__always)
    func scheduleStringDictionary<Value>(
      _ dict: [String: Value],
      assign: @escaping Assign
    ) {
      var entries: [(String, Any?)] = []
      entries.reserveCapacity(dict.count)
      for (key, child) in dict {
        entries.append((key, Utils.eraseOptionalLike(child)))
      }
      scheduleDictionaryEntries(entries, assign: assign)
    }

    @inline(__always)
    func scheduleAnyHashableDictionary<Value>(
      _ dict: [AnyHashable: Value],
      assign: @escaping Assign
    ) {
      scheduleDictionaryEntries(
        Utils.stringifiedEntriesPreservingStringKeyPrecedence(dict),
        assign: assign
      )
    }

    @inline(__always)
    func scheduleFoundationDictionary(
      _ dict: NSDictionary,
      assign: @escaping Assign
    ) {
      let foundationID = ObjectIdentifier(dict)
      // Foundation containers can be self-referential. While a node is actively being built,
      // a recursive reference collapses to `NSNull()`. Once completed, sibling references
      // can reuse the cached bridged value instead of rebuilding the subtree.
      if let cached = completedFoundationContainers[foundationID] {
        assign(cached)
        return
      }
      guard activeFoundationContainers.insert(foundationID).inserted else {
        assign(NSNull())
        return
      }

      scheduleDictionaryEntries(
        Utils.stringifiedEntriesPreservingStringKeyPrecedence(dict),
        assign: assign,
        foundationID: foundationID
      )
    }

    @inline(__always)
    func scheduleFoundationArray(
      _ array: NSArray,
      assign: @escaping Assign
    ) {
      let foundationID = ObjectIdentifier(array)
      if let cached = completedFoundationContainers[foundationID] {
        assign(cached)
        return
      }
      guard activeFoundationContainers.insert(foundationID).inserted else {
        assign(NSNull())
        return
      }

      let box = ArrayBox(array.count)
      stack.append(.commitArray(box, foundationID, assign))
      for (index, child) in array.enumerated() {
        stack.append(.build(node: Utils.eraseOptionalLike(child), assign: { value in box.arr[index] = value }))
      }
    }

    while let task = stack.popLast() {
      switch task {
      case .build(let node, let assign):
        guard let node = Utils.eraseOptionalLike(node) else {
          assign(NSNull())
          continue
        }

        switch exactContainer(node) {
        case .stringOptional(let dict):
          scheduleStringDictionary(dict, assign: assign)
          continue
        case .stringAny(let dict):
          scheduleStringDictionary(dict, assign: assign)
          continue
        case .anyHashableOptional(let dictAHOpt):
          scheduleAnyHashableDictionary(dictAHOpt, assign: assign)
          continue
        case .anyHashableAny(let dictAH):
          scheduleAnyHashableDictionary(dictAH, assign: assign)
          continue
        case .arrayAny(let arr):
          let box = ArrayBox(arr.count)
          stack.append(.commitArray(box, nil, assign))
          for (index, child) in arr.enumerated() {
            stack.append(
              .build(node: Utils.eraseOptionalLike(child), assign: { value in box.arr[index] = value })
            )
          }
          continue
        case .arrayOptional(let arrOpt):
          let box = ArrayBox(arrOpt.count)
          stack.append(.commitArray(box, nil, assign))
          for (index, child) in arrOpt.enumerated() {
            stack.append(
              .build(node: Utils.eraseOptionalLike(child), assign: { value in box.arr[index] = value })
            )
          }
          continue
        case .foundationDictionary(let dict):
          scheduleFoundationDictionary(dict, assign: assign)
          continue
        case .foundationArray(let array):
          scheduleFoundationArray(array, assign: assign)
          continue
        case .genericDictionary(let dict):
          var rawEntries: [(AnyHashable, Any?)] = []
          rawEntries.reserveCapacity(dict._qsCount)
          dict._qsForEachEntry { keyHash, child in
            rawEntries.append((keyHash, child))
          }
          scheduleDictionaryEntries(
            Utils.stringifiedEntriesPreservingStringKeyPrecedence(rawEntries),
            assign: assign
          )
          continue
        case .genericArray(let array):
          let box = ArrayBox(array._qsCount)
          stack.append(.commitArray(box, nil, assign))
          array._qsForEachElement { index, child in
            stack.append(.build(node: child, assign: { value in box.arr[index] = value }))
          }
          continue
        case nil:
          break
        }

        assign(node)

      case .commitDict(let box, let foundationID, let assign):
        if let foundationID {
          activeFoundationContainers.remove(foundationID)
          completedFoundationContainers[foundationID] = box.dict
        }
        assign(box.dict)

      case .commitArray(let box, let foundationID, let assign):
        if let foundationID {
          activeFoundationContainers.remove(foundationID)
          completedFoundationContainers[foundationID] = box.arr
        }
        assign(box.arr)
      }
    }

    return result
  }

  // MARK: - Main-thread teardown & depth heuristics

  /// Very fast estimator for single-key-chain depth; caps work.
  @inline(__always)
  internal static func estimateSingleKeyChainDepth(_ value: Any?, cap: Int = 20_000) -> Int {
    var depth = 0
    var current = eraseOptionalLike(value)
    while depth < cap {
      guard let currentValue = eraseOptionalLike(current) else { return depth }

      // Follow only the logically single child after overflow-bookkeeping keys and
      // string/non-string key collisions have been normalized away.
      switch exactContainer(currentValue) {
      case .stringOptional(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .stringAny(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .anyHashableOptional(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .anyHashableAny(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .foundationDictionary(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .genericDictionary(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .arrayAny, .arrayOptional, .foundationArray, .genericArray, nil:
        return depth
      }
      depth += 1
    }
    return depth
  }

  /// Decide if we should drop on main based on a quick scan of top-level values.
  /// This is cheap and catches the pathological "p→p→p..." shape.
  internal static func needsMainDrop(_ root: [String: Any?], threshold: Int) -> Bool {
    // fast exit for small graphs
    if threshold <= 0 { return false }
    for value in root.values where estimateSingleKeyChainDepth(value, cap: threshold + 1) >= threshold {
      return true
    }
    return false
  }

  /// Drop an object on the main thread, retaining it until the async block runs.
  /// This is useful for cleaning up resources that should be released on the main thread.
  @inline(__always)
  internal static func dropOnMainThread(_ obj: AnyObject?) {
    guard let obj else { return }
    let token = _RetainedToken(raw: Unmanaged.passRetained(obj))
    DispatchQueue.main.async { token.raw.release() }
  }

  // Keep the existing Any? convenience that forwards:
  @inline(__always)
  internal static func dropOnMainThread(_ payload: Any?) {
    dropOnMainThread(payload as AnyObject?)
  }
}

// A tiny wrapper so we can capture the retained token in a @Sendable closure.
private struct _RetainedToken: @unchecked Sendable {
  let raw: Unmanaged<AnyObject>
}

// A simple box to hold a payload for deferred execution on the main thread.
private final class _DropBox: @unchecked Sendable {
  var payload: Any?
  init(_ payload: Any?) { self.payload = payload }
  deinit { payload = nil }
}
