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
  /// Custom Foundation classes can observe the casts and reads made here, so their number and
  /// order are fixed. They are skipped only for types known to run no user code.
  static func serializingDates(
    _ value: Any,
    depth: Int,
    maxDepth: Int,
    memo: inout DateMemo,
    _ serialize: (Date) -> String
  ) throws -> Any {
    guard depth <= maxDepth else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
    let budget = maxDepth - depth
    let rootKind = knownKind(of: value)
    if rootKind == .leaf { return value }
    if rootKind == nil {
      memo.turnOff()
      if let date = value as? Date { return serialize(date) }
      guard isList(value) else { return value }
    }
    if rootKind == .foundationArray, let array = value as? NSArray,
      let height = memo.heightBeforeReading(array)
    {
      guard height <= budget else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
      return value
    }

    var stack = [frame(for: value)]
    stack[0].isRecordable = rootKind == .foundationArray
    var active = Set<ObjectIdentifier>()
    if let id = stack[0].identity { active.insert(id) }

    while true {
      let top = stack.count - 1
      if stack[top].index == stack[top].items.count {
        let done = stack.removeLast()
        if let id = done.identity {
          active.remove(id)
          if done.isRecordable, !done.changed { memo.record(done.original, id, done.work, done.height) }
        }
        let result: Any = done.changed ? done.mapped : done.original
        if stack.isEmpty { return result }
        stack[top - 1].accept(result, changed: done.changed)
        stack[top - 1].include(work: done.work, height: done.height)
        continue
      }

      guard stack.count <= budget else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
      let item = stack[top].items[stack[top].index]
      stack[top].index += 1

      let kind = knownKind(of: item)
      if kind == .leaf {
        stack[top].acceptKnownLeaf(item)
        continue
      }
      if kind == nil {
        memo.turnOff()
        guard isList(item) else {
          let mapped = dateMapped(item, serialize)
          // Always kept, because making it again would repeat the casts.
          stack[top].accept(mapped, changed: !(item is String) && mapped is String, keep: true)
          continue
        }
      }
      if kind == .foundationArray, let array = item as? NSArray,
        !active.contains(ObjectIdentifier(array)), let height = memo.heightBeforeReading(array)
      {
        guard height <= budget - stack.count else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
        stack[top].accept(item, changed: false)
        stack[top].include(work: DateMemo.minWork, height: height)
        continue
      }

      // A list that contains itself is read once more before it is cut off. Its custom class, or
      // its custom elements, can observe that.
      var child = frame(for: item)
      child.isRecordable = kind == .foundationArray
      if let id = child.identity, !active.insert(id).inserted {
        stack[top].accept("", changed: true)
        continue
      }
      stack.append(child)
    }
  }

  /// A non-list element with a date serialized. Known leaves go through this too, because
  /// Swift 6.1 boxes the result as an `Optional`, which a custom encoder can see.
  private static func dateMapped(_ item: Any, _ serialize: (Date) -> String) -> Any {
    (item as? Date).map(serialize) ?? item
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

    // Used by the date pass only. There, `mapped` stays empty while the items are unchanged.

    /// Whether this is a built-in Foundation array, which the memo may record.
    var isRecordable = false
    /// Lists entered plus elements read.
    var work = 1
    /// Non-empty lists on the longest path into this one, itself included.
    var height = 0

    mutating func include(work: Int, height: Int) {
      self.work += work
      self.height = max(self.height, 1 + height)
    }

    mutating func acceptKnownLeaf(_ item: Any) {
      if !mapped.isEmpty { mapped.append(CommaList.dateMapped(item) { _ in "" }) }
      include(work: 1, height: 0)
    }

    /// Takes the value for the item just read. `keep` stores it even if it is unchanged.
    mutating func accept(_ value: Any, changed: Bool, keep: Bool = false) {
      if changed { self.changed = true }
      if mapped.isEmpty {
        guard changed || keep else { return }
        mapped.reserveCapacity(items.count)
        for item in items[..<(index - 1)] {
          mapped.append(CommaList.knownKind(of: item) == .leaf ? CommaList.dateMapped(item) { _ in "" } : item)
        }
      }
      mapped.append(value)
    }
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
