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
@usableFromInline
internal enum DecodeInput {
  static func value(from raw: Any?) -> Any {
    var cutCycle = false
    return value(from: raw, cutCycle: &cutCycle)
  }

  /// Stringifies a custom decoder result for `.key` without crashing on self-referential
  /// Foundation containers. Plain values and non-cyclic containers describe themselves directly;
  /// cyclic containers describe their cycle-cut copy (`NSNull` at the back-reference).
  @usableFromInline
  internal static func keyText(from raw: Any) -> String {
    if Swift.type(of: raw) == String.self, let string = raw as? String { return string }
    if Utils.isPlainValue(raw) { return String(describing: raw) }
    guard containsCycle(in: raw) else {
      return String(describing: raw)
    }
    var cutCycle = false
    let converted = value(from: raw, cutCycle: &cutCycle)
    if cutCycle {
      return String(describing: DecodeFinalizer.uncompacted(converted))
    }
    DecodeFinalizer.dismantle(converted)
    return String(describing: raw)
  }

  /// `value(from:)` for a decoder result whose numeric entities are interpreted next, in its text
  /// (qs calls `String(value)`). A container becomes the text of the caller's own container, since
  /// a `DecodeMap` or `DecodeList` would only give its type name. A list stays a list, and its
  /// elements become text one by one, unless it is itself an element of a comma list.
  static func textValue(from raw: Any?, isListElement: Bool) -> Any {
    var cutCycle = false
    let converted = value(from: raw, cutCycle: &cutCycle)

    // The description of a container that contains itself never ends, so describe the cut copy.
    func text(_ container: Any, original: Any?) -> String {
      guard !cutCycle, let original else {
        return String(describing: DecodeFinalizer.uncompacted(container))
      }
      return String(describing: original)
    }

    guard DecodeValue.isContainer(converted) else { return converted }
    let original = Utils.eraseOptionalLike(raw)
    guard !isListElement, let list = converted as? DecodeList, let original else {
      return text(converted, original: original)
    }
    _ = Utils.withExactArrayElements(original) { _, visit in
      visit { index, child in
        guard let element = list[Int64(index)], DecodeValue.isContainer(element) else { return }
        list.set(text(element, original: child), at: Int64(index))
      }
    }
    return list
  }

  private static func value(from raw: Any?, cutCycle: inout Bool) -> Any {
    guard let erased = Utils.eraseOptionalLike(raw) else { return NSNull() }
    if erased is DecodeList || erased is DecodeMap { return erased }

    var root: Any = erased
    var pending: [Task] = []
    var active: Set<ObjectIdentifier> = []

    if let container = makeContainer(erased, active: active, pending: &pending, cutCycle: &cutCycle) {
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
          map.set(convert(child, active: active, pending: &pending, cutCycle: &cutCycle), for: key)
        }
      case .fillList(let list, let elements, let id):
        if let id {
          active.insert(id)
          pending.append(.exit(id))
        }
        for child in elements {
          list.append(convert(child, active: active, pending: &pending, cutCycle: &cutCycle))
        }
      }
    }

    return root
  }

  private enum CycleStep {
    case visit(Any)
    case exit(ObjectIdentifier)
  }

  /// Iterative, read-only cycle-presence check over container identities and child values.
  /// Never stringifies dictionary keys and allocates no temporary `DecodeMap`/`DecodeList` nodes.
  private static func containsCycle(in raw: Any) -> Bool {
    var stack: [CycleStep] = [.visit(raw)]
    var active: Set<ObjectIdentifier> = []
    var cleared: Set<ObjectIdentifier> = []

    @inline(__always)
    func pushChild(_ child: Any?) {
      guard let unwrapped = Utils.eraseOptionalLike(child) else { return }
      if Utils.isPlainValue(unwrapped) { return }
      stack.append(.visit(unwrapped))
    }

    while let step = stack.popLast() {
      switch step {
      case .exit(let id):
        active.remove(id)
        cleared.insert(id)

      case .visit(let current):
        guard let unwrapped = Utils.eraseOptionalLike(current) else { continue }
        if Utils.isPlainValue(unwrapped) { continue }
        if unwrapped is DecodeList || unwrapped is DecodeMap { continue }

        if let id = foundationContainerID(unwrapped) {
          if active.contains(id) { return true }
          if cleared.contains(id) { continue }
          active.insert(id)
          stack.append(.exit(id))
        }

        Utils.forEachExactContainerChildValue(unwrapped, pushChild)
      }
    }

    return false
  }

  private enum Task {
    case fillMap(DecodeMap, [(String, Any?)], ObjectIdentifier?)
    case fillList(DecodeList, [Any?], ObjectIdentifier?)
    case exit(ObjectIdentifier)
  }

  @inline(__always)
  private static func convert(
    _ raw: Any?,
    active: Set<ObjectIdentifier>,
    pending: inout [Task],
    cutCycle: inout Bool
  ) -> Any {
    guard let value = Utils.eraseOptionalLike(raw) else { return NSNull() }
    if value is DecodeList || value is DecodeMap { return value }
    return makeContainer(value, active: active, pending: &pending, cutCycle: &cutCycle) ?? value
  }

  /// Creates an empty container for a dictionary- or array-like `value` and schedules it to be
  /// filled; returns `nil` for scalars.
  private static func makeContainer(
    _ value: Any,
    active: Set<ObjectIdentifier>,
    pending: inout [Task],
    cutCycle: inout Bool
  ) -> Any? {
    let id = foundationContainerID(value)
    if let id, active.contains(id) {
      cutCycle = true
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
