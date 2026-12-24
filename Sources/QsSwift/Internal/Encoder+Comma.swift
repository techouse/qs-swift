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
    if Utils.isPlainValue(value) { return false }  // The common elements, ruled out cheaply.
    return value is [AnyHashable: Any] || Utils.isOrderedDictionary(value)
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
    }
    let rootArray = rootKind == .foundationArray ? value as? NSArray : nil
    if let array = rootArray, let height = memo.heightBeforeReading(array) {
      guard height <= budget else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
      return value
    }
    // Done for a built-in array too. The cast copies it, and Foundation may then share its
    // storage. If its class is replaced later, that decides which calls the next cast makes.
    if rootKind != .swiftArray, !isList(value) { return value }

    var stack = [frame(for: value, rootArray)]
    var active = Set<ObjectIdentifier>()
    if let array = stack[0].array { active.insert(ObjectIdentifier(array)) }

    while true {
      let top = stack.count - 1
      if stack[top].index == stack[top].items.count {
        var done = stack.removeLast()
        if let array = done.array {
          active.remove(ObjectIdentifier(array))
          // This is a built-in array, or the memo is off: a custom list has turned it off.
          if !done.changed, memo.record(array, done.work, done.height) { done.work = 1 }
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
      if kind == nil { memo.turnOff() }
      let array = kind == .foundationArray ? item as? NSArray : nil
      if let array, !active.contains(ObjectIdentifier(array)),
        let height = memo.heightBeforeReading(array)
      {
        guard height <= budget - stack.count else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
        stack[top].accept(item, changed: false)
        stack[top].include(work: 1, height: height)
        continue
      }
      if kind != .swiftArray, !isList(item) {
        let mapped = dateMapped(item, serialize)
        // Kept even if unchanged. Otherwise a later change in this list would store the plain
        // item instead, which differs where the compiler boxes `mapped` (see `dateMapped`).
        stack[top].accept(mapped, changed: !(item is String) && mapped is String, keep: true)
        continue
      }

      // A list that contains itself is read once more before it is cut off. Its custom class, or
      // its custom elements, can observe that.
      let child = frame(for: item, array)
      if let array = child.array, !active.insert(ObjectIdentifier(array)).inserted {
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
    /// `original` if it is an `NSArray`, which can contain itself.
    let array: NSArray?
    var index = 0
    var mapped: [Any] = []
    var changed = false

    // Used by the date pass only. There, `mapped` stays empty until a value has changed or has
    // to be kept.

    /// The steps to walk this list again: lists entered plus elements read. A recorded list
    /// inside it counts as one.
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
    if let array = stack[0].array { active.insert(ObjectIdentifier(array)) }

    while true {
      let top = stack.count - 1
      if stack[top].index == stack[top].items.count {
        let done = stack.removeLast()
        if let array = done.array { active.remove(ObjectIdentifier(array)) }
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
        if let array = child.array, !active.insert(ObjectIdentifier(array)).inserted {
          stack[top].mapped.append(cycle)
          stack[top].changed = true
          continue
        }
        stack.append(child)
        continue
      }

      let mapped = leaf(item)
      if !(item is String), mapped is String { stack[top].changed = true }
      stack[top].mapped.append(mapped)
    }
  }

  /// `known` is `list` if that is already known to be a built-in array.
  private static func frame(for list: Any, _ known: NSArray? = nil) -> Frame {
    if let array = known ?? (type(of: list) is AnyClass ? list as? NSArray : nil) {
      return Frame(original: list, items: array.map { $0 }, array: array)
    }
    return Frame(original: list, items: list as? [Any] ?? [], array: nil)
  }
}
