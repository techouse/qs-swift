import Foundation

/// Strong-referenced cache entry for a clean trusted Foundation array.
internal struct CommaCleanEntry {
  let container: NSArray
  let maxSubtreeDepth: Int
}

/// Zero-bridging unwrapper for boxed `Optional<T>` values stored inside `Any`.
internal protocol OptionalUnwrappable {
  var unwrappedAny: Any? { get }
}

extension Optional: OptionalUnwrappable {
  var unwrappedAny: Any? { self }
}

extension CommaList {
  /// Minimum traversed work before caching a clean trusted Foundation array identity.
  static let minCacheSubtreeWork = 16

  #if !os(Linux)
    /// Runtime class identities of trusted concrete Foundation array cluster members on Darwin.
    /// Excludes custom `NSArray`/`NSMutableArray` subclasses and `Swift.__SwiftDeferredNSArray`.
    private static let trustedFoundationArrayClasses: Set<ObjectIdentifier> = {
      let s1 = "a" as NSString
      let s2 = "b" as NSString
      let samples: [NSArray] = [
        NSArray(),
        NSArray(object: s1),
        NSArray(array: [s1, s2]),
        NSMutableArray(),
        NSMutableArray(array: [s1, s2]),
      ]
      return Set(samples.compactMap { object_getClass($0).map(ObjectIdentifier.init) })
    }()
  #endif

  /// Per-pass identity cache of finished, acyclic, unchanged, callback-free trusted Foundation
  /// arrays together with their maximum non-empty subtree depth.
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
    let nsArray: NSArray?
    let items: [Any]
    let identity: ObjectIdentifier?
    var index = 0
    var acceptedCount = 0
    var mapped: [Any]?
    var changed = false
    var cacheable: Bool
    var work = 1
    var maxSubtreeDepth: Int

    init(
      original: Any,
      nsArray: NSArray?,
      items: [Any],
      identity: ObjectIdentifier?,
      cacheable: Bool
    ) {
      self.original = original
      self.nsArray = nsArray
      self.items = items
      self.identity = identity
      self.cacheable = cacheable
      self.maxSubtreeDepth = items.isEmpty ? 0 : 1
    }

    mutating func acceptUnchanged(_ item: Any) {
      mapped?.append(item)
      acceptedCount += 1
    }

    mutating func acceptChanged(_ item: Any) {
      if mapped == nil {
        var out: [Any] = []
        out.reserveCapacity(items.count)
        if acceptedCount > 0 { out.append(contentsOf: items[..<acceptedCount]) }
        mapped = out
      }
      mapped?.append(item)
      changed = true
      cacheable = false
      acceptedCount += 1
    }
  }

  /// Whether `value` is a trusted built-in Foundation array class (never a custom subclass or
  /// deferred Swift bridge wrapper).
  @inline(__always)
  static func isTrustedFoundationArray(_ array: NSArray) -> Bool {
    #if os(Linux)
      let arrayType = type(of: array)
      return arrayType === NSArray.self || arrayType === NSMutableArray.self
    #else
      guard let cls = object_getClass(array) else { return false }
      return trustedFoundationArrayClasses.contains(ObjectIdentifier(cls))
    #endif
  }

  /// Whether `value` is safe to share a `DatePrepState` across its top-level elements.
  @inline(__always)
  static func isTrustedTopLevelSequence(_ value: Any?) -> Bool {
    guard let value else { return false }
    if type(of: value) is AnyClass {
      guard let array = value as? NSArray else { return false }
      return isTrustedFoundationArray(array)
    }
    return value is [Any]
  }

  @inline(__always)
  static func isInertScalar(_ value: Any) -> Bool {
    value is String || value is NSString || value is Int || value is Double || value is Float
      || value is Bool || value is NSNumber || value is NSNull || value is Data || value is NSData
  }

  @inline(__always)
  static func unwrapOptional(_ value: Any) -> Any? {
    var current = value
    while let opt = current as? OptionalUnwrappable {
      guard let inner = opt.unwrappedAny else { return nil }
      current = inner
    }
    return current
  }
}
