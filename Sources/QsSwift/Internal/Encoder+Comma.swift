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
  /// Check class-backed `NSArray` before `is [Any]` so Foundation instances avoid unnecessary
  /// Swift array bridging on type tests (especially on Linux `corelibs-foundation`).
  @inline(__always)
  static func isList(_ value: Any) -> Bool {
    if type(of: value) is AnyClass, value is NSArray { return true }
    return value is [Any] || value is NSArray
  }

  /// In comma mode a dictionary occupies one slot. Its keys are not serialized as subfields.
  static func isMap(_ value: Any) -> Bool {
    value is [AnyHashable: Any] || value is OrderedDictionary<String, Any>
      || value is OrderedDictionary<AnyHashable, Any>
  }

  /// `value` with every `Date` serialized, also inside nested lists. A list without dates
  /// is returned unchanged (same type and identity), like `qs`'s `serializeJoinedDates`.
  static func serializingDates(
    _ value: Any,
    depth: Int,
    maxDepth: Int,
    state: DatePrepState? = nil,
    _ serialize: (Date) -> String
  ) throws -> Any {
    guard depth <= maxDepth else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
    guard let unwrapped = unwrapOptional(value) else { return value }
    if type(of: unwrapped) == Date.self, let date = unwrapped as? Date {
      state?.invalidate()
      return serialize(date)
    }
    if type(of: unwrapped) is AnyClass, unwrapped is NSDate {
      state?.invalidate()
      if let date = unwrapped as? Date {
        return serialize(date)
      }
      return value
    }
    guard isList(unwrapped) else { return value }

    let ownsState = state == nil
    let localState = state ?? DatePrepState()
    defer { if ownsState { localState.invalidate() } }
    let depthBudget = maxDepth - depth

    // Check class-backed Foundation identity BEFORE materializing elements.
    if !localState.cacheDisabled, type(of: unwrapped) is AnyClass,
      let rootArray = unwrapped as? NSArray,
      let cached = localState.clean[ObjectIdentifier(rootArray)]
    {
      if cached.maxSubtreeDepth > 0, cached.maxSubtreeDepth > depthBudget {
        throw EncodeError.depthExceeded(maxDepth: maxDepth)
      }
      return value
    }

    var active = Set<ObjectIdentifier>()
    let rootFrame: DateFrame
    if type(of: unwrapped) is AnyClass, let rootArray = unwrapped as? NSArray {
      let trusted = !localState.cacheDisabled && isTrustedFoundationArray(rootArray)
      if !localState.cacheDisabled && !trusted { localState.invalidate() }
      let rootID = ObjectIdentifier(rootArray)
      active.insert(rootID)
      rootFrame = DateFrame(
        original: value,
        nsArray: rootArray,
        items: rootArray.map { $0 },
        identity: rootID,
        cacheable: trusted
      )
    } else {
      rootFrame = DateFrame(
        original: value,
        nsArray: nil,
        items: unwrapped as? [Any] ?? [],
        identity: nil,
        cacheable: false
      )
    }

    var stack = [rootFrame]

    while true {
      let top = stack.count - 1
      if stack[top].index == stack[top].items.count {
        let done = stack.removeLast()
        if let id = done.identity { active.remove(id) }
        let result: Any = done.changed ? (done.mapped ?? []) : done.original
        if !done.changed, done.cacheable, !localState.cacheDisabled,
          let id = done.identity, let nsArray = done.nsArray,
          done.work >= minCacheSubtreeWork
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
          if !done.cacheable { stack[parent].cacheable = false }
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

      guard let unwrappedItem = unwrapOptional(item) else {
        stack[top].work += 1
        stack[top].acceptUnchanged(item)
        continue
      }

      if isList(unwrappedItem) {
        if type(of: unwrappedItem) is AnyClass, let childArray = unwrappedItem as? NSArray {
          let childID = ObjectIdentifier(childArray)
          if active.contains(childID) {
            stack[top].work += 1
            stack[top].acceptChanged("")
            continue
          }
          if !localState.cacheDisabled, let cached = localState.clean[childID] {
            let remaining = depthBudget - stack.count
            if cached.maxSubtreeDepth > 0, cached.maxSubtreeDepth > remaining {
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
          let childTrusted = !localState.cacheDisabled && isTrustedFoundationArray(childArray)
          if !childTrusted {
            if !localState.cacheDisabled { localState.invalidate() }
            stack[top].cacheable = false
          }
          active.insert(childID)
          stack.append(
            DateFrame(
              original: item,
              nsArray: childArray,
              items: childArray.map { $0 },
              identity: childID,
              cacheable: childTrusted
            )
          )
          continue
        }

        stack[top].cacheable = false
        let childItems: [Any]
        if let arr = unwrappedItem as? [Any] {
          childItems = arr
        } else if let nsArr = unwrappedItem as? NSArray {
          if !localState.cacheDisabled { localState.invalidate() }
          childItems = nsArr.map { $0 }
        } else {
          childItems = []
        }
        stack.append(
          DateFrame(
            original: item,
            nsArray: nil,
            items: childItems,
            identity: nil,
            cacheable: false
          )
        )
        continue
      }

      stack[top].work += 1
      if type(of: unwrappedItem) == Date.self, let date = unwrappedItem as? Date {
        if !localState.cacheDisabled { localState.invalidate() }
        stack[top].acceptChanged(serialize(date))
      } else if type(of: unwrappedItem) is AnyClass, unwrappedItem is NSDate {
        if !localState.cacheDisabled { localState.invalidate() }
        if let date = unwrappedItem as? Date {
          stack[top].acceptChanged(serialize(date))
        } else {
          stack[top].cacheable = false
          stack[top].acceptUnchanged(item)
        }
      } else {
        if stack[top].cacheable && !isInertScalar(unwrappedItem) { stack[top].cacheable = false }
        stack[top].acceptUnchanged(item)
      }
    }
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
