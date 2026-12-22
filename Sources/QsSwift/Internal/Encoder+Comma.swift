import Foundation
import OrderedCollections

/// Helpers for `ListFormat.comma`, which joins a list into one value like JavaScript's
/// `Array.prototype.join(',')`.
///
/// Both helpers walk nested lists with an explicit stack, so a deeply nested list cannot
/// exhaust the thread's stack, and a Foundation list that contains itself is rendered as an
/// empty string at the back-reference instead of looping (as `qs` does).
internal enum CommaList {
  /// Whether `value` is a list that the comma format joins: a Swift array or an `NSArray`.
  @inline(__always)
  static func isList(_ value: Any) -> Bool {
    value is [Any] || value is NSArray
  }

  /// In comma mode a dictionary occupies one slot. Its keys are not serialized as subfields.
  static func isMap(_ value: Any) -> Bool {
    value is [AnyHashable: Any] || value is OrderedDictionary<String, Any>
      || value is OrderedDictionary<AnyHashable, Any>
  }

  /// `value` with every `Date` serialized, also inside nested lists. A list without dates
  /// is returned unchanged (same type and identity), like `qs`'s `serializeJoinedDates`.
  ///
  /// Every value goes through the same casts, in the same order, as a plain post-order walk.
  /// The one exception is `state`'s memo: a finished, unchanged built-in Foundation array is
  /// not walked again while no user or bridged code can have run since it was recorded. A value
  /// whose exact dynamic type is not a known inert one (``memoKinds``) clears the memo for
  /// the rest of the pass before any of its casts run.
  static func serializingDates(
    _ value: Any,
    depth: Int,
    maxDepth: Int,
    state: DatePrepState? = nil,
    _ serialize: (Date) -> String
  ) throws -> Any {
    guard depth <= maxDepth else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
    let kinds = memoKinds
    let rootKind = kinds[ObjectIdentifier(type(of: value))]
    if rootKind == nil {
      state?.invalidate()
      if let date = value as? Date { return serialize(date) }
      guard isList(value) else { return value }
    } else if rootKind == .leaf {
      return value
    }

    let ownsState = state == nil
    let localState = state ?? DatePrepState()
    defer { if ownsState { localState.invalidate() } }
    if rootKind == nil { localState.invalidate() }
    let depthBudget = maxDepth - depth

    let rootFrame: DateFrame
    if rootKind == .foundationArray {
      let rootArray = value as! NSArray  // swiftlint:disable:this force_cast
      let rootID = ObjectIdentifier(rootArray)
      if !localState.cacheDisabled, let cached = localState.clean[rootID] {
        if cached.maxSubtreeDepth > depthBudget {
          throw EncodeError.depthExceeded(maxDepth: maxDepth)
        }
        return value
      }
      rootFrame = DateFrame(
        original: value,
        nsArray: rootArray,
        items: rootArray.map { $0 },
        identity: rootID
      )
    } else {
      rootFrame = referenceFrame(for: value)
    }

    var active = Set<ObjectIdentifier>()
    if let id = rootFrame.identity { active.insert(id) }
    var stack = [rootFrame]

    while true {
      let top = stack.count - 1
      if stack[top].index == stack[top].items.count {
        let done = stack.removeLast()
        if let id = done.identity { active.remove(id) }
        let result: Any = done.changed ? (done.mapped ?? []) : done.original
        if !done.changed, !localState.cacheDisabled, let nsArray = done.nsArray,
          let id = done.identity, done.work >= minCacheSubtreeWork
        {
          localState.clean[id] = CommaCleanEntry(
            container: nsArray,
            maxSubtreeDepth: done.maxSubtreeDepth
          )
        }
        if stack.isEmpty { return result }
        let parent = stack.count - 1
        let childTotal = 1 + done.maxSubtreeDepth
        if childTotal > stack[parent].maxSubtreeDepth {
          stack[parent].maxSubtreeDepth = childTotal
        }
        stack[parent].work += done.work
        if done.changed {
          stack[parent].acceptChanged(result)
        } else {
          stack[parent].acceptUnchanged(result)
        }
        continue
      }

      guard stack.count <= depthBudget else {
        throw EncodeError.depthExceeded(maxDepth: maxDepth)
      }
      let itemIndex = stack[top].index
      let item = stack[top].items[itemIndex]
      stack[top].index = itemIndex + 1

      let child: DateFrame
      switch kinds[ObjectIdentifier(type(of: item))] {
      case .leaf:
        stack[top].work += 1
        stack[top].acceptInertLeaf(item)
        continue

      case .foundationArray:
        let childArray = item as! NSArray  // swiftlint:disable:this force_cast
        let childID = ObjectIdentifier(childArray)
        if !localState.cacheDisabled, let cached = localState.clean[childID] {
          if cached.maxSubtreeDepth > depthBudget - stack.count {
            throw EncodeError.depthExceeded(maxDepth: maxDepth)
          }
          let childTotal = 1 + cached.maxSubtreeDepth
          if childTotal > stack[top].maxSubtreeDepth {
            stack[top].maxSubtreeDepth = childTotal
          }
          stack[top].work += minCacheSubtreeWork
          stack[top].acceptUnchanged(item)
          continue
        }
        child = DateFrame(
          original: item,
          nsArray: childArray,
          items: childArray.map { $0 },
          identity: childID
        )

      case .swiftArray:
        child = referenceFrame(for: item)

      case nil:
        // Unknown value: user or bridged code may run from here on, so stop trusting the memo
        // before the reference casts below.
        localState.invalidate()
        guard isList(item) else {
          stack[top].work += 1
          let mapped = referenceLeaf(item, serialize)
          if !(item is String), mapped is String {
            stack[top].acceptChanged(mapped)
          } else {
            // Record the value now: recomputing it later would repeat observable casts.
            stack[top].materialize()
            stack[top].acceptUnchanged(mapped)
          }
          continue
        }
        child = referenceFrame(for: item)
      }

      // As in the reference walk, the child's elements are read before its cycle check.
      if let id = child.identity {
        if active.contains(id) {
          stack[top].work += 1
          stack[top].acceptChanged("")
          continue
        }
        active.insert(id)
      }
      stack.append(child)
    }
  }

  /// The reference walk's leaf mapping, kept as one `Any`-returning expression so that every
  /// compiler gives the rebuilt list the same element values as the reference (Swift 6.1 boxes
  /// them as `Optional`, newer compilers do not).
  @inline(__always)
  static func referenceLeaf(_ item: Any, _ serialize: (Date) -> String) -> Any {
    (item as? Date).map(serialize) ?? item
  }

  /// The reference walk's frame for a list: a class-backed `NSArray` is snapshotted and keyed
  /// by identity, anything else is bridged to `[Any]`.
  private static func referenceFrame(for list: Any) -> DateFrame {
    if type(of: list) is AnyClass, let array = list as? NSArray {
      return DateFrame(
        original: list,
        nsArray: nil,
        items: array.map { $0 },
        identity: ObjectIdentifier(array)
      )
    }
    return DateFrame(original: list, nsArray: nil, items: list as? [Any] ?? [], identity: nil)
  }

  /// The joined text of a list: elements separated by `,`, nested lists joined the same way,
  /// `nil`/`NSNull` as empty text, and every other element rendered by `describe`.
  static func joined(_ value: Any, describe: (Any) -> String) -> String {
    guard isList(value) else { return isMap(value) ? "[object Object]" : describe(value) }
    let result = fold(
      value,
      checkDepth: { _ in },  // The date pass already validated this path.
      leaf: { item in isMap(item) ? "[object Object]" : describe(item) },
      cycle: "",
      finish: { _, mapped, _ in mapped.map { $0 as? String ?? "" }.joined(separator: ",") }
    )
    return result as? String ?? ""
  }

  // MARK: - traversal

  private struct Frame {
    let original: Any
    let items: [Any]
    let identity: ObjectIdentifier?
    var index = 0
    var mapped: [Any] = []
    var changed = false
  }

  /// Post-order map over nested lists without recursion.
  ///
  /// - Parameters:
  ///   - checkDepth: validates each child before visiting it.
  ///   - leaf: maps a non-list element; a `String` returned for a non-`String` element marks
  ///     the enclosing lists as changed.
  ///   - cycle: the value used for a list that is already being visited.
  ///   - finish: builds a list's result from its original value and mapped elements.
  private static func fold(
    _ root: Any,
    checkDepth: (Int) throws -> Void,
    leaf: (Any) -> Any,
    cycle: Any,
    finish: (_ original: Any, _ mapped: [Any], _ changed: Bool) -> Any
  ) rethrows -> Any {
    var active = Set<ObjectIdentifier>()
    var stack = [frame(for: root)]
    if let id = stack[0].identity { active.insert(id) }

    while true {
      let top = stack.count - 1
      if stack[top].index == stack[top].items.count {
        let done = stack.removeLast()
        if let id = done.identity { active.remove(id) }
        let result = finish(done.original, done.mapped, done.changed)
        if stack.isEmpty { return result }
        // A nested list that was rebuilt changes its parent too.
        let parent = stack.count - 1
        stack[parent].mapped.append(result)
        if done.changed { stack[parent].changed = true }
        continue
      }

      try checkDepth(stack.count)
      let item = stack[top].items[stack[top].index]
      stack[top].index += 1

      if isList(item) {
        let child = frame(for: item)
        if let id = child.identity, active.contains(id) {
          stack[top].mapped.append(cycle)
          stack[top].changed = true
          continue
        }
        if let id = child.identity { active.insert(id) }
        stack.append(child)
        continue
      }

      let mapped = leaf(item)
      if !(item is String), mapped is String { stack[top].changed = true }
      stack[top].mapped.append(mapped)
    }
  }

  private static func frame(for list: Any) -> Frame {
    if type(of: list) is AnyClass, let array = list as? NSArray {
      return Frame(original: list, items: array.map { $0 }, identity: ObjectIdentifier(array))
    }
    return Frame(original: list, items: list as? [Any] ?? [], identity: nil)
  }
}
