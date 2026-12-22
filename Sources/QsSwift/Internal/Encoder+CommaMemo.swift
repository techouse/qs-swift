import Foundation

/// Strong-referenced cache entry for a clean built-in Foundation array.
internal struct CommaCleanEntry {
  let container: NSArray
  let maxSubtreeDepth: Int
}

extension CommaList {
  /// Minimum traversed work before caching a clean Foundation array identity.
  static let minCacheSubtreeWork = 16

  /// How the COMMA date preparation may treat a value of a known exact dynamic type.
  internal enum MemoKind {
    /// A scalar whose reference casts (`as? Date`, `is String`, `isList`) run no user code.
    case leaf
    /// A native Swift `[Any]` or `[String]`: walked as in the reference, never memoised.
    case swiftArray
    /// A built-in Foundation array class (never a subclass): its identity may be memoised.
    case foundationArray
  }

  /// Exact dynamic types, keyed by metatype identity, that run no user code under the reference
  /// walk's casts. Foundation entries are the runtime classes of sampled built-in instances, so
  /// custom subclasses, Swift bridge wrappers such as `__SwiftDeferredNSArray`, `Optional`
  /// boxes and every other type stay unknown. No cast is used to classify a value.
  static let memoKinds: [ObjectIdentifier: MemoKind] = {
    var kinds: [ObjectIdentifier: MemoKind] = [:]
    func add(_ type: Any.Type, _ kind: MemoKind) {
      let id = ObjectIdentifier(type)
      if kinds[id] == nil { kinds[id] = kind }
    }
    for type in [String.self, Int.self, Double.self, Bool.self] as [Any.Type] { add(type, .leaf) }
    add([Any].self, .swiftArray)
    add([String].self, .swiftArray)
    let longText = String(repeating: "x", count: 64)
    let leaves: [Any] = [
      NSString(string: "a"), NSString(string: longText), NSString(string: "\u{e9}\u{1F600}"),
      NSMutableString(string: "a"),
      String("a") as NSString, longText as NSString, "\u{e9}\u{1F600}" as NSString,
      NSNumber(value: 1), NSNumber(value: Int64.max), NSNumber(value: 1.5), NSNumber(value: true),
      1 as NSNumber, Int64.max as NSNumber, 1.5 as NSNumber, true as NSNumber,
      NSNull(),
    ]
    for leaf in leaves { add(type(of: leaf), .leaf) }
    let s1 = NSString(string: "a")
    let s2 = NSString(string: "b")
    let arrays: [Any] = [
      NSArray(), NSArray(object: s1), NSArray(array: [s1, s2]),
      NSMutableArray(), NSMutableArray(array: [s1, s2]),
    ]
    for array in arrays { add(type(of: array), .foundationArray) }
    return kinds
  }()

  /// Per-pass identity cache of finished, acyclic, unchanged built-in Foundation arrays together
  /// with their maximum non-empty subtree depth. Once any unknown value is met the cache is
  /// cleared and stays off for the rest of the pass.
  internal final class DatePrepState {
    var clean: [ObjectIdentifier: CommaCleanEntry] = [:]
    var cacheDisabled = false

    func invalidate() {
      cacheDisabled = true
      if !clean.isEmpty { clean.removeAll(keepingCapacity: false) }
    }
  }

  /// Frame state for iterative `CommaList.serializingDates` traversal.
  internal struct DateFrame {
    let original: Any
    /// The array itself when it is a built-in Foundation array that may be memoised.
    let nsArray: NSArray?
    let items: [Any]
    let identity: ObjectIdentifier?
    var index = 0
    var acceptedCount = 0
    var mapped: [Any]?
    var changed = false
    var work = 1
    var maxSubtreeDepth: Int

    init(original: Any, nsArray: NSArray?, items: [Any], identity: ObjectIdentifier?) {
      self.original = original
      self.nsArray = nsArray
      self.items = items
      self.identity = identity
      self.maxSubtreeDepth = items.isEmpty ? 0 : 1
    }

    /// Starts the rebuilt list from the elements accepted so far. Every one of them is either
    /// a list, whose reference value is itself, or an inert leaf, whose reference value is
    /// recomputed here without running user code: an unknown leaf materializes on acceptance.
    mutating func materialize() {
      guard mapped == nil else { return }
      var out: [Any] = []
      out.reserveCapacity(items.count)
      let kinds = CommaList.memoKinds
      for item in items[..<acceptedCount] {
        if kinds[ObjectIdentifier(type(of: item))] == .leaf {
          out.append(CommaList.referenceLeaf(item) { _ in "" })
        } else {
          out.append(item)
        }
      }
      mapped = out
    }

    mutating func acceptInertLeaf(_ item: Any) {
      if mapped != nil { mapped?.append(CommaList.referenceLeaf(item) { _ in "" }) }
      acceptedCount += 1
    }

    mutating func acceptUnchanged(_ item: Any) {
      mapped?.append(item)
      acceptedCount += 1
    }

    mutating func acceptChanged(_ item: Any) {
      materialize()
      mapped?.append(item)
      changed = true
      acceptedCount += 1
    }
  }

  /// Whether `value` is safe to share a `DatePrepState` across its top-level elements.
  @inline(__always)
  static func isTrustedTopLevelSequence(_ value: Any?) -> Bool {
    guard let value else { return false }
    if type(of: value) is AnyClass {
      return memoKinds[ObjectIdentifier(type(of: value))] == .foundationArray
    }
    return value is [Any]
  }
}
