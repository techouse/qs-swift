import Foundation

/// Converts caller-supplied values (object input, custom decoder results) into the decoder's
/// own containers before they are merged.
///
/// Every dictionary-like value (Swift, generic, or Foundation) becomes a `DecodeMap` and every
/// array-like value a `DecodeList`, so merging never mutates or aliases the caller's data.
/// Other values (strings, numbers, dates, sets, …) are scalars and are kept as they are.
/// `nil` becomes `NSNull`, and `Undefined` stays `Undefined`.
///
/// A Foundation container that contains itself (directly or through descendants) is cut at the
/// back-reference, which becomes `NSNull`, so the decoded result is always a finite tree.
internal enum DecodeInput {
  static func value(from raw: Any?) -> Any {
    guard let erased = Utils.eraseOptionalLike(raw) else { return NSNull() }
    if erased is DecodeList || erased is DecodeMap { return erased }

    var root: Any = erased
    var pending: [Task] = []
    var active: Set<ObjectIdentifier> = []

    if let container = makeContainer(erased, active: active, pending: &pending) {
      root = container
    }

    while let task = pending.popLast() {
      switch task {
      case .exit(let id):
        active.remove(id)
      case .fillMap(let map, let entries, let id):
        if let id {
          active.insert(id)
          pending.append(.exit(id))
        }
        for (key, child) in entries {
          map.set(convert(child, active: active, pending: &pending), for: key)
        }
      case .fillList(let list, let elements, let id):
        if let id {
          active.insert(id)
          pending.append(.exit(id))
        }
        for child in elements {
          list.append(convert(child, active: active, pending: &pending))
        }
      }
    }

    return root
  }

  private enum Task {
    case fillMap(DecodeMap, [(String, Any?)], ObjectIdentifier?)
    case fillList(DecodeList, [Any?], ObjectIdentifier?)
    case exit(ObjectIdentifier)
  }

  @inline(__always)
  private static func convert(_ raw: Any?, active: Set<ObjectIdentifier>, pending: inout [Task]) -> Any {
    guard let value = Utils.eraseOptionalLike(raw) else { return NSNull() }
    if value is DecodeList || value is DecodeMap { return value }
    return makeContainer(value, active: active, pending: &pending) ?? value
  }

  /// Creates an empty container for a dictionary- or array-like `value` and schedules it to be
  /// filled; returns `nil` for scalars.
  private static func makeContainer(
    _ value: Any,
    active: Set<ObjectIdentifier>,
    pending: inout [Task]
  ) -> Any? {
    let id = foundationContainerID(value)
    if let id, active.contains(id) {
      return NSNull()
    }

    if let map = Utils.withExactStringifiedEntries(
      value,
      { entries -> DecodeMap in
        let map = DecodeMap(minimumCapacity: entries.count)
        pending.append(.fillMap(map, entries, id))
        return map
      }
    ) {
      return map
    }

    if let list = Utils.withExactArrayElements(
      value,
      { count, visit -> DecodeList in
        var elements: [Any?] = []
        elements.reserveCapacity(count)
        visit { _, child in elements.append(child) }
        let list = DecodeList()
        pending.append(.fillList(list, elements, id))
        return list
      }
    ) {
      return list
    }

    return nil
  }

  @inline(__always)
  private static func foundationContainerID(_ value: Any) -> ObjectIdentifier? {
    guard Swift.type(of: value) is AnyClass else { return nil }
    if let dict = value as? NSDictionary { return ObjectIdentifier(dict) }
    if let array = value as? NSArray { return ObjectIdentifier(array) }
    return nil
  }
}
