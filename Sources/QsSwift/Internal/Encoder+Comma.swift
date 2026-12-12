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
  static func serializingDates(
    _ value: Any,
    depth: Int,
    maxDepth: Int,
    _ serialize: (Date) -> String
  ) throws -> Any {
    guard depth <= maxDepth else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
    if let date = value as? Date { return serialize(date) }
    guard isList(value) else { return value }
    return try fold(
      value,
      checkDepth: { nested in
        guard nested <= maxDepth - depth else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
      },
      leaf: { item in (item as? Date).map(serialize) ?? item },
      cycle: "",
      finish: { original, mapped, changed in changed ? mapped : original }
    )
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
