import Foundation

extension DecodeInput {
  /// Stringifies a custom decoder result for `.key` without crashing on self-referential
  /// Foundation containers (in keys, values, sets, or wrappers). Plain values and non-cyclic
  /// containers describe themselves directly; cyclic or uninspectable containers are formatted
  /// iteratively with `<null>` at back-references.
  @usableFromInline
  internal static func keyText(from raw: Any) -> String {
    if Swift.type(of: raw) == String.self, let string = raw as? String { return string }
    if Utils.isPlainValue(raw) { return String(describing: raw) }
    switch inspectKeyGraph(in: raw) {
    case .acyclic:
      return String(describing: raw)
    case .cyclicOrUnsupported:
      return cutKeyText(from: raw)
    }
  }

  private enum KeyGraphInspection {
    case acyclic
    case cyclicOrUnsupported
  }

  private enum CycleStep {
    case visit(Any)
    case exit(ObjectIdentifier)
  }

  private enum FoundationKeyEntries {
    case dictionary([(Any, Any)])
    case sequence([Any])
    case unsupported
  }

  private enum FormatStep {
    case value(Any, quotedIfString: Bool)
    case literal(String)
    case exit(ObjectIdentifier)
  }

  @inline(__always)
  private static func unwrapKeyWrappers(_ raw: Any?) -> Any? {
    var current = raw
    while let value = current {
      guard let erased = Utils.eraseOptionalLike(value) else { return nil }
      if Swift.type(of: erased) == AnyHashable.self, let anyHashable = erased as? AnyHashable {
        current = anyHashable.base
        continue
      }
      return erased
    }
    return nil
  }

  @inline(__always)
  private static func foundationKeyContainer(_ value: Any) -> AnyObject? {
    guard Swift.type(of: value) is AnyClass else { return nil }
    if let dict = value as? NSDictionary { return dict }
    if let array = value as? NSArray { return array }
    if let set = value as? NSSet { return set }
    if let orderedSet = value as? NSOrderedSet { return orderedSet }
    return nil
  }

  #if !canImport(ObjectiveC)
    @inline(__always)
    private static func unboxLinuxFoundationStorageObject(_ obj: AnyObject) -> Any {
      if obj is NSDictionary || obj is NSArray || obj is NSSet || obj is NSOrderedSet {
        return obj
      }
      if obj is NSString || obj is NSNumber || obj is NSNull || obj is NSDate || obj is NSURL
        || obj is NSData
      {
        return obj
      }
      // Unbox `__SwiftValue` (e.g. `OrderedDictionary`, `Set`, `AnyHashable`, custom structs)
      // without invoking recursive Foundation collection bridging or parent dictionary key hashing.
      return NSArray(object: obj).object(at: 0)
    }
  #endif

  /// Reads raw entries/elements of a Foundation container for `keyText` cycle inspection and
  /// cutting. On non-Darwin (`swift-corelibs-foundation`), validates `customMirror` layout before
  /// trusting it and fails closed to `.unsupported` rather than triggering recursive bridging.
  private static func readFoundationKeyEntries(_ container: AnyObject) -> FoundationKeyEntries {
    #if canImport(ObjectiveC)
      if let dict = container as? NSDictionary {
        var entries: [(Any, Any)] = []
        entries.reserveCapacity(dict.count)
        for (rawKey, rawValue) in dict {
          entries.append((rawKey, rawValue))
        }
        return .dictionary(entries)
      }
      if let array = container as? NSArray {
        var elements: [Any] = []
        elements.reserveCapacity(array.count)
        for index in 0..<array.count {
          elements.append(array.object(at: index))
        }
        return .sequence(elements)
      }
      if let set = container as? NSSet {
        var elements: [Any] = []
        elements.reserveCapacity(set.count)
        for element in set {
          elements.append(element)
        }
        return .sequence(elements)
      }
      if let orderedSet = container as? NSOrderedSet {
        var elements: [Any] = []
        elements.reserveCapacity(orderedSet.count)
        for index in 0..<orderedSet.count {
          elements.append(orderedSet.object(at: index))
        }
        return .sequence(elements)
      }
      return .unsupported
    #else
      let containerType: AnyClass = Swift.type(of: container)
      if let dict = container as? NSDictionary {
        if containerType === NSDictionary.self || containerType === NSMutableDictionary.self {
          let count = dict.count
          if count == 0 { return .dictionary([]) }
          let children = dict.customMirror.children
          guard children.count == count else { return .unsupported }
          var entries: [(Any, Any)] = []
          entries.reserveCapacity(count)
          for child in children {
            guard Swift.type(of: child.value) == (key: NSObject, value: AnyObject).self,
              let pair = child.value as? (key: NSObject, value: AnyObject)
            else {
              return .unsupported
            }
            entries.append((
              unboxLinuxFoundationStorageObject(pair.key),
              unboxLinuxFoundationStorageObject(pair.value)
            ))
          }
          guard entries.count == count else { return .unsupported }
          return .dictionary(entries)
        }
        var entries: [(Any, Any)] = []
        entries.reserveCapacity(dict.count)
        for (rawKey, rawValue) in dict {
          entries.append((rawKey, rawValue))
        }
        return .dictionary(entries)
      }
      if let array = container as? NSArray {
        if containerType === NSArray.self || containerType === NSMutableArray.self {
          let count = array.count
          if count == 0 { return .sequence([]) }
          let children = array.customMirror.children
          guard children.count == count else { return .unsupported }
          var elements: [Any] = []
          elements.reserveCapacity(count)
          for child in children {
            guard Swift.type(of: child.value) is AnyClass else { return .unsupported }
            elements.append(unboxLinuxFoundationStorageObject(child.value as AnyObject))
          }
          guard elements.count == count else { return .unsupported }
          return .sequence(elements)
        }
        var elements: [Any] = []
        elements.reserveCapacity(array.count)
        for index in 0..<array.count {
          elements.append(array.object(at: index))
        }
        return .sequence(elements)
      }
      if let set = container as? NSSet {
        if containerType === NSSet.self || containerType === NSMutableSet.self
          || containerType === NSCountedSet.self
        {
          let count = set.count
          if count == 0 { return .sequence([]) }
          let children = set.customMirror.children
          guard children.count == count else { return .unsupported }
          var elements: [Any] = []
          elements.reserveCapacity(count)
          for child in children {
            guard Swift.type(of: child.value) is AnyClass else { return .unsupported }
            elements.append(unboxLinuxFoundationStorageObject(child.value as AnyObject))
          }
          guard elements.count == count else { return .unsupported }
          return .sequence(elements)
        }
        var elements: [Any] = []
        elements.reserveCapacity(set.count)
        let enumerator = set.objectEnumerator()
        while let element = enumerator.nextObject() {
          elements.append(element)
        }
        return .sequence(elements)
      }
      if let orderedSet = container as? NSOrderedSet {
        let count = orderedSet.count
        if count == 0 { return .sequence([]) }
        if containerType === NSOrderedSet.self || containerType === NSMutableOrderedSet.self {
          // swift-corelibs-foundation's NSOrderedSet element accessors (object(at:), array,
          // customMirror) all bridge `_orderedStorage` recursively; fail closed to a finite fallback.
          return .unsupported
        }
        var elements: [Any] = []
        elements.reserveCapacity(count)
        for index in 0..<count {
          elements.append(orderedSet.object(at: index))
        }
        return .sequence(elements)
      }
      return .unsupported
    #endif
  }

  /// Iterative, read-only cycle-presence check over Foundation container identities, Swift
  /// containers (both keys and values, arrays, sets), and wrappers (`Optional`, `AnyHashable`).
  /// Never formats dictionary keys and allocates no temporary `DecodeMap`/`DecodeList` nodes.
  private static func inspectKeyGraph(in raw: Any) -> KeyGraphInspection {
    var stack: [CycleStep] = [.visit(raw)]
    var active: Set<ObjectIdentifier> = []
    var cleared: Set<ObjectIdentifier> = []

    @inline(__always)
    func pushChild(_ child: Any) {
      if Utils.isPlainValue(child) { return }
      stack.append(.visit(child))
    }

    while let step = stack.popLast() {
      switch step {
      case .exit(let id):
        active.remove(id)
        cleared.insert(id)

      case .visit(let current):
        guard let unwrapped = unwrapKeyWrappers(current) else { continue }
        if Utils.isPlainValue(unwrapped) { continue }
        if unwrapped is DecodeList || unwrapped is DecodeMap { continue }

        if let container = foundationKeyContainer(unwrapped) {
          let id = ObjectIdentifier(container)
          if active.contains(id) { return .cyclicOrUnsupported }
          if cleared.contains(id) { continue }
          switch readFoundationKeyEntries(container) {
          case .unsupported:
            return .cyclicOrUnsupported
          case .dictionary(let entries):
            active.insert(id)
            stack.append(.exit(id))
            for (key, child) in entries {
              pushChild(key)
              pushChild(child)
            }
          case .sequence(let elements):
            active.insert(id)
            stack.append(.exit(id))
            for element in elements {
              pushChild(element)
            }
          }
          continue
        }

        Utils.visitSwiftContainerChildren(unwrapped, pushChild)
      }
    }

    return .acyclic
  }

  private static func unsupportedKeyContainerText(_ container: AnyObject) -> String {
    if let orderedSet = container as? NSOrderedSet {
      return "<\(Swift.type(of: container)) count=\(orderedSet.count)>"
    }
    return "<\(Swift.type(of: container))>"
  }

  /// Formats a cyclic or uninspectable key-decoder result iteratively without ever calling
  /// `String(describing:)` or `AnyHashable(...)` on an uncut cyclic container, key, or wrapper.
  /// Back-references are emitted as `<null>` (`String(describing: NSNull())`).
  private static func cutKeyText(from raw: Any) -> String {
    let nullText = String(describing: NSNull())
    var out = ""
    var stack: [FormatStep] = [.value(raw, quotedIfString: false)]
    var active: Set<ObjectIdentifier> = []

    func pushDictionary(_ entries: [(Any, Any)], exitID: ObjectIdentifier?) {
      if entries.isEmpty {
        out.append("[:]")
        return
      }
      if let exitID {
        active.insert(exitID)
        stack.append(.exit(exitID))
      }
      stack.append(.literal("]"))
      for index in stride(from: entries.count - 1, through: 0, by: -1) {
        stack.append(.value(entries[index].1, quotedIfString: true))
        stack.append(.literal(": "))
        stack.append(.value(entries[index].0, quotedIfString: true))
        if index > 0 {
          stack.append(.literal(", "))
        }
      }
      stack.append(.literal("["))
    }

    func pushSequence(_ elements: [Any], exitID: ObjectIdentifier?) {
      if elements.isEmpty {
        out.append("[]")
        return
      }
      if let exitID {
        active.insert(exitID)
        stack.append(.exit(exitID))
      }
      stack.append(.literal("]"))
      for index in stride(from: elements.count - 1, through: 0, by: -1) {
        stack.append(.value(elements[index], quotedIfString: true))
        if index > 0 {
          stack.append(.literal(", "))
        }
      }
      stack.append(.literal("["))
    }

    while let step = stack.popLast() {
      switch step {
      case .literal(let text):
        out.append(text)

      case .exit(let id):
        active.remove(id)

      case .value(let node, let quotedIfString):
        guard let unwrapped = unwrapKeyWrappers(node) else {
          out.append("nil")
          continue
        }

        if let container = foundationKeyContainer(unwrapped) {
          let id = ObjectIdentifier(container)
          if active.contains(id) {
            out.append(nullText)
            continue
          }
          switch readFoundationKeyEntries(container) {
          case .unsupported:
            out.append(unsupportedKeyContainerText(container))
          case .dictionary(let entries):
            pushDictionary(entries, exitID: id)
          case .sequence(let elements):
            pushSequence(elements, exitID: id)
          }
          continue
        }

        if let snapshot = Utils.swiftContainerSnapshot(unwrapped) {
          switch snapshot {
          case .dictionary(let entries):
            pushDictionary(entries, exitID: nil)
          case .sequence(let elements):
            pushSequence(elements, exitID: nil)
          }
          continue
        }

        if quotedIfString {
          if Swift.type(of: node) == String.self, let string = node as? String {
            out.append(String(reflecting: string))
          } else if Swift.type(of: node) is AnyClass, let nsString = node as? NSString {
            out.append(String(reflecting: nsString as String))
          } else {
            out.append(String(describing: node))
          }
        } else {
          out.append(String(describing: node))
        }
      }
    }

    return out
  }
}
