// swiftlint:disable file_length
import Foundation

extension Utils {
  @inline(__always)
  private static func foundationContainerID(_ value: Any) -> ObjectIdentifier? {
    guard Swift.type(of: value) is AnyClass else { return nil }
    if let dict = value as? NSDictionary {
      return ObjectIdentifier(dict)
    }
    if let array = value as? NSArray {
      return ObjectIdentifier(array)
    }
    return nil
  }

  /// Compact a nested structure by removing all `Undefined` values.
  /// - Note: `NSNull()` is preserved (represents an explicit `null`).
  /// - If `allowSparseLists` is `false` (default), `Undefined` array holes are removed
  ///   (indexes shift), while explicit `nil` remains as `NSNull()`.
  /// - If `allowSparseLists` is `true`, holes are kept as `NSNull()` (Swift arrays can't be truly sparse).
  @usableFromInline
  static func compact(
    _ root: inout [String: Any?],
    allowSparseLists: Bool = false
  ) -> [String: Any?] {
    final class DictBox {
      var dict: [String: Any?]
      init(_ capacity: Int) {
        self.dict = [:]
        self.dict.reserveCapacity(capacity)
      }
    }
    final class ArrayBox {
      var arr: [Any?]
      init(_ count: Int) { self.arr = Array(repeating: nil, count: count) }
    }

    typealias Assign = (Any?) -> Void
    enum Task {
      case build(node: Any?, assign: Assign)
      case commitDict(DictBox, ObjectIdentifier?, Assign)
      case commitArray(ArrayBox, ObjectIdentifier?, Assign)
    }

    var activeFoundationContainers: Set<ObjectIdentifier> = []
    var result: Any?
    var stack: [Task] = [.build(node: root, assign: { result = $0 })]

    @inline(__always)
    func scheduleEntries(
      _ entries: [(String, Any?)],
      foundationID: ObjectIdentifier?,
      assign: @escaping Assign
    ) {
      let box = DictBox(entries.count)
      stack.append(.commitDict(box, foundationID, assign))
      for (key, child) in entries.reversed() {
        let value = Utils.eraseOptionalLike(child)
        if value is Undefined { continue }
        if value == nil {
          box.dict.updateValue(nil, forKey: key)
          continue
        }
        stack.append(
          .build(
            node: value,
            assign: { value in
              box.dict.updateValue(value, forKey: key)
            }
          )
        )
      }
    }

    @inline(__always)
    func scheduleArray(
      count: Int,
      foundationID: ObjectIdentifier?,
      assign: @escaping Assign,
      visit: (@escaping (_ index: Int, _ child: Any?) -> Void) -> Void
    ) {
      let box = ArrayBox(count)
      stack.append(.commitArray(box, foundationID, assign))

      visit { index, rawElement in
        let element = Utils.eraseOptionalElement(rawElement)
        if element is Undefined {
          if allowSparseLists {
            box.arr[index] = NSNull()
          }
          return
        }
        guard let element else {
          box.arr[index] = NSNull()
          return
        }
        stack.append(
          .build(
            node: element,
            assign: { value in
              box.arr[index] = value
            }
          )
        )
      }
    }

    while let task = stack.popLast() {
      switch task {
      case .build(let rawNode, let assign):
        let node = Utils.eraseOptionalLike(rawNode)
        if node is Undefined {
          assign(nil)
          continue
        }
        guard let node else {
          assign(nil)
          continue
        }

        let foundationID = Utils.foundationContainerID(node)
        if let foundationID {
          guard activeFoundationContainers.insert(foundationID).inserted else {
            assign(NSNull())
            continue
          }
        }

        if Utils.withExactStringifiedEntries(
          node,
          { entries in
            scheduleEntries(entries, foundationID: foundationID, assign: assign)
          }
        ) != nil {
          continue
        }

        if Utils.withExactArrayElements(
          node,
          { count, visit in
            scheduleArray(count: count, foundationID: foundationID, assign: assign, visit: visit)
          }
        ) != nil {
          continue
        }

        assign(node)

      case .commitDict(let box, let foundationID, let assign):
        if let foundationID {
          activeFoundationContainers.remove(foundationID)
        }
        assign(box.dict)

      case .commitArray(let box, let foundationID, let assign):
        if let foundationID {
          activeFoundationContainers.remove(foundationID)
        }
        let array = allowSparseLists ? box.arr.map { $0 ?? NSNull() } : box.arr.compactMap { $0 }
        assign(array)
      }
    }

    root = result as? [String: Any?] ?? [:]
    return root
  }

  /// Remove `Undefined`, coerce optionals to concrete `Any`, keep `NSNull`,
  /// and (optionally) preserve sparse arrays with `NSNull()` placeholders.
  @usableFromInline
  static func compactToAny(
    _ root: [String: Any?],
    allowSparseLists: Bool
  ) -> [String: Any] {
    final class DictBox {
      var dict: [String: Any]
      init(_ capacity: Int) {
        self.dict = [:]
        self.dict.reserveCapacity(capacity)
      }
    }
    final class ArrayBox {
      var arr: [Any?]
      init(_ count: Int) { self.arr = Array(repeating: nil, count: count) }
    }

    typealias Assign = (Any?) -> Void
    enum Task {
      case build(node: Any?, assign: Assign)
      case commitDict(DictBox, ObjectIdentifier?, Assign)
      case commitArray(ArrayBox, ObjectIdentifier?, Assign)
    }

    var activeFoundationContainers: Set<ObjectIdentifier> = []
    var result: Any?
    var stack: [Task] = [.build(node: root, assign: { result = $0 })]

    @inline(__always)
    func scheduleEntries(
      _ entries: [(String, Any?)],
      foundationID: ObjectIdentifier?,
      assign: @escaping Assign
    ) {
      let box = DictBox(entries.count)
      stack.append(.commitDict(box, foundationID, assign))
      for (key, child) in entries.reversed() {
        stack.append(
          .build(
            node: child,
            assign: { value in
              guard let value else { return }
              box.dict[key] = value
            }
          )
        )
      }
    }

    @inline(__always)
    func scheduleArray(
      count: Int,
      foundationID: ObjectIdentifier?,
      assign: @escaping Assign,
      visit: (@escaping (_ index: Int, _ child: Any?) -> Void) -> Void
    ) {
      let box = ArrayBox(count)
      stack.append(.commitArray(box, foundationID, assign))

      visit { index, rawElement in
        let element = Utils.eraseOptionalElement(rawElement)
        if element is Undefined {
          if allowSparseLists {
            box.arr[index] = NSNull()
          }
          return
        }
        guard let element else {
          box.arr[index] = NSNull()
          return
        }
        stack.append(
          .build(
            node: element,
            assign: { value in
              box.arr[index] = value
            }
          )
        )
      }
    }

    while let task = stack.popLast() {
      switch task {
      case .build(let rawNode, let assign):
        let node = Utils.eraseOptionalLike(rawNode)
        if node is Undefined {
          assign(nil)
          continue
        }
        guard let node else {
          assign(NSNull())
          continue
        }

        let foundationID = Utils.foundationContainerID(node)
        if let foundationID {
          guard activeFoundationContainers.insert(foundationID).inserted else {
            assign(NSNull())
            continue
          }
        }

        if Utils.withExactStringifiedEntries(
          node,
          { entries in
            scheduleEntries(entries, foundationID: foundationID, assign: assign)
          }
        ) != nil {
          continue
        }

        if Utils.withExactArrayElements(
          node,
          { count, visit in
            scheduleArray(count: count, foundationID: foundationID, assign: assign, visit: visit)
          }
        ) != nil {
          continue
        }

        assign(node)

      case .commitDict(let box, let foundationID, let assign):
        if let foundationID {
          activeFoundationContainers.remove(foundationID)
        }
        assign(box.dict)

      case .commitArray(let box, let foundationID, let assign):
        if let foundationID {
          activeFoundationContainers.remove(foundationID)
        }
        let array = allowSparseLists ? box.arr.map { $0 ?? NSNull() } : box.arr.compactMap { $0 }
        assign(array)
      }
    }

    return result as? [String: Any] ?? [:]
  }

  // --- Compact only when necessary (avoid deep recursion if no Undefined) ---
  #if QSBENCH_INLINE
    @inline(__always)
  #endif
  internal static func containsUndefined(_ root: Any?) -> Bool {
    var stack: [Any?] = [eraseOptionalLike(root)]
    var visitedFoundationContainers: Set<ObjectIdentifier> = []

    @inline(__always)
    func push(_ child: Any?) {
      stack.append(eraseOptionalLike(child))
    }

    while let node = stack.popLast() {
      let node = eraseOptionalLike(node)
      if node is Undefined { return true }
      guard let node else { continue }

      // Swift value containers cannot form true retain cycles on their own, but Foundation
      // collections can, so only the Foundation branches need identity-based cycle guards.
      switch exactContainer(node) {
      case .stringOptional(let dict):
        stack.reserveCapacity(stack.count + dict.count)
        for child in dict.values { push(child) }
      case .stringAny(let dict):
        stack.reserveCapacity(stack.count + dict.count)
        for child in dict.values { push(child) }
      case .anyHashableOptional(let dict):
        stack.reserveCapacity(stack.count + dict.count)
        for child in dict.values { push(child) }
      case .anyHashableAny(let dict):
        stack.reserveCapacity(stack.count + dict.count)
        for child in dict.values { push(child) }
      case .arrayOptional(let array):
        stack.reserveCapacity(stack.count + array.count)
        for child in array { push(child) }
      case .arrayAny(let array):
        stack.reserveCapacity(stack.count + array.count)
        for child in array { push(child) }
      case .foundationDictionary(let dict):
        guard visitedFoundationContainers.insert(ObjectIdentifier(dict)).inserted else { continue }
        stack.reserveCapacity(stack.count + dict.count)
        for (_, child) in dict { push(child) }
      case .foundationArray(let array):
        guard visitedFoundationContainers.insert(ObjectIdentifier(array)).inserted else { continue }
        stack.reserveCapacity(stack.count + array.count)
        for child in array { push(child) }
      case .genericDictionary(let dict):
        stack.reserveCapacity(stack.count + dict._qsCount)
        dict._qsForEachEntry { _, child in push(child) }
      case .genericArray(let array):
        stack.reserveCapacity(stack.count + array._qsCount)
        array._qsForEachElement { _, child in push(child) }
      case nil:
        break
      }
    }
    return false
  }

  @inline(__always)
  internal static func withExactStringifiedEntries<R>(
    _ value: Any,
    _ body: ([(String, Any?)]) -> R
  ) -> R? {
    // Normalize every dictionary-like input into a single `[(String, Any?)]` view so the
    // traversal/compaction code can apply one collision policy for Swift, generic, and
    // Foundation-backed maps.
    switch exactContainer(value) {
    case .stringOptional(let dict):
      var entries: [(String, Any?)] = []
      entries.reserveCapacity(dict.count)
      for (key, child) in dict {
        entries.append((key, eraseOptionalLike(child)))
      }
      return body(entries)
    case .stringAny(let dict):
      var entries: [(String, Any?)] = []
      entries.reserveCapacity(dict.count)
      for (key, child) in dict {
        entries.append((key, eraseOptionalLike(child)))
      }
      return body(entries)
    case .anyHashableOptional(let dict):
      return body(stringifiedEntriesPreservingStringKeyPrecedence(dict))
    case .anyHashableAny(let dict):
      return body(stringifiedEntriesPreservingStringKeyPrecedence(dict))
    case .foundationDictionary(let dict):
      return body(stringifiedEntriesPreservingStringKeyPrecedence(dict))
    case .genericDictionary(let dict):
      var rawEntries: [(AnyHashable, Any?)] = []
      rawEntries.reserveCapacity(dict._qsCount)
      dict._qsForEachEntry { keyHash, child in
        rawEntries.append((keyHash, child))
      }
      return body(stringifiedEntriesPreservingStringKeyPrecedence(rawEntries))
    case .arrayAny, .arrayOptional, .foundationArray, .genericArray, nil:
      return nil
    }
  }

  @inline(__always)
  internal static func withExactArrayElements<R>(
    _ value: Any,
    _ body: (_ count: Int, _ visit: (@escaping (_ index: Int, _ child: Any?) -> Void) -> Void) -> R
  ) -> R? {
    switch exactContainer(value) {
    case .arrayAny(let array):
      return body(array.count) { visit in
        for (index, element) in array.enumerated() {
          visit(index, eraseOptionalLike(element))
        }
      }
    case .arrayOptional(let array):
      return body(array.count) { visit in
        for (index, element) in array.enumerated() {
          visit(index, eraseOptionalLike(element))
        }
      }
    case .foundationArray(let array):
      return body(array.count) { visit in
        for (index, element) in array.enumerated() {
          visit(index, eraseOptionalLike(element))
        }
      }
    case .genericArray(let array):
      return body(array._qsCount) { visit in
        array._qsForEachElement { index, child in
          visit(index, child)
        }
      }
    case .stringAny, .stringOptional, .anyHashableAny, .anyHashableOptional,
      .foundationDictionary, .genericDictionary, nil:
      return nil
    }
  }
}
