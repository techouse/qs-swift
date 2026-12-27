// swiftlint:disable file_length
import Foundation
import OrderedCollections

// Cheap protocol-based optional erasure used throughout decode hot paths.
// This lets us unwrap Optional values hidden behind `Any` without paying for Mirror.
private protocol QsOptionalValue {
  var _qsWrappedAny: Any? { get }
}

extension Optional: QsOptionalValue {
  fileprivate var _qsWrappedAny: Any? {
    switch self {
    case .some(let wrapped):
      return wrapped
    case .none:
      return nil
    }
  }
}

// Type-erased traversal hooks for generic Array/Dictionary/OrderedDictionary/Set values.
// These preserve support for typed Swift containers like `[Int: String]` without falling
// back to the broad runtime casts that became unsafe on Swift 6.3 for deep graphs.
internal protocol QsErasedDictionaryContainer {
  var _qsCount: Int { get }
  func _qsForEachEntry(_ body: (AnyHashable, Any?) -> Void)
  func _qsForEachRawEntry(_ body: (Any, Any) -> Void)
  func _qsFirstEntry() -> (key: AnyHashable, value: Any?)?
}

// Tells an `OrderedDictionary` apart from the other type-erased dictionaries.
private protocol QsErasedOrderedDictionaryContainer: QsErasedDictionaryContainer {
  /// The entries as they are stored. A present value is not put into a new `Optional`, which a
  /// filter could see, and an `Optional` that the caller stored stays one.
  func _qsForEachStoredEntry(_ body: (AnyHashable, Any) -> Void)
}

internal protocol QsErasedArrayContainer {
  var _qsCount: Int { get }
  func _qsForEachElement(_ body: (Int, Any?) -> Void)
  func _qsForEachRawElement(_ body: (Any) -> Void)
}

private protocol QsErasedSetContainer {
  var _qsCount: Int { get }
  func _qsForEachRawElement(_ body: (Any) -> Void)
}

extension Dictionary: QsErasedDictionaryContainer where Key: Hashable {
  internal var _qsCount: Int { count }

  internal func _qsForEachEntry(_ body: (AnyHashable, Any?) -> Void) {
    for (key, value) in self {
      body(AnyHashable(key), Utils.eraseOptionalLike(value))
    }
  }

  internal func _qsForEachRawEntry(_ body: (Any, Any) -> Void) {
    for (key, value) in self {
      body(key, value)
    }
  }

  internal func _qsFirstEntry() -> (key: AnyHashable, value: Any?)? {
    for (key, value) in self {
      return (AnyHashable(key), Utils.eraseOptionalLike(value))
    }
    return nil
  }
}

extension OrderedDictionary: QsErasedDictionaryContainer where Key: Hashable {
  internal var _qsCount: Int { count }

  internal func _qsForEachEntry(_ body: (AnyHashable, Any?) -> Void) {
    for (key, value) in self {
      body(AnyHashable(key), Utils.eraseOptionalLike(value))
    }
  }

  internal func _qsForEachRawEntry(_ body: (Any, Any) -> Void) {
    for (key, value) in self {
      body(key, value)
    }
  }

  internal func _qsFirstEntry() -> (key: AnyHashable, value: Any?)? {
    for (key, value) in self {
      return (AnyHashable(key), Utils.eraseOptionalLike(value))
    }
    return nil
  }
}

extension OrderedDictionary: QsErasedOrderedDictionaryContainer where Key: Hashable {
  fileprivate func _qsForEachStoredEntry(_ body: (AnyHashable, Any) -> Void) {
    for (key, value) in self {
      body(AnyHashable(key), value)
    }
  }
}

extension Array: QsErasedArrayContainer {
  internal var _qsCount: Int { count }

  internal func _qsForEachElement(_ body: (Int, Any?) -> Void) {
    for (index, value) in enumerated() {
      body(index, Utils.eraseOptionalLike(value))
    }
  }

  internal func _qsForEachRawElement(_ body: (Any) -> Void) {
    for value in self {
      body(value)
    }
  }
}

extension Set: QsErasedSetContainer {
  fileprivate var _qsCount: Int { count }

  fileprivate func _qsForEachRawElement(_ body: (Any) -> Void) {
    for value in self {
      body(value)
    }
  }
}

/// A collection of utility methods used by the library.
internal enum Utils {
  private final class GenericContainerTypeNameCache: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [ObjectIdentifier: Bool] = [:]

    @inline(__always)
    func value(for key: ObjectIdentifier) -> Bool? {
      lock.lock()
      defer { lock.unlock() }
      return storage[key]
    }

    @inline(__always)
    func set(_ value: Bool, for key: ObjectIdentifier) {
      lock.lock()
      defer { lock.unlock() }
      storage[key] = value
    }
  }

  private static let genericContainerTypeNameCache = GenericContainerTypeNameCache()

  // MARK: - Non-nullish Primitive Check

  /// Checks if a value is a non-nullish primitive type. A non-nullish primitive is defined as a
  /// String, Number, Bool, enum, Date, or URL.
  /// When `skipNulls == true`, empty `String` and empty `URL`/`NSURL` absolute-string values
  /// are treated as null/ignored (this function returns `false` for them).
  /// When `skipNulls == false`, those empty string/URL values are considered present
  /// (this function returns `true` for them).
  ///
  /// - Parameters:
  ///   - value: The value to check.
  ///   - skipNulls: Controls empty string/URL handling (`true` => return `false`, `false` => return `true`).
  /// - Returns: True if the value is a non-nullish primitive, false otherwise.
  @usableFromInline
  static func isNonNullishPrimitive(_ value: Any?, skipNulls: Bool = false) -> Bool {
    guard let value else { return false }

    if let string = value as? String {
      return skipNulls ? !string.isEmpty : true
    }
    if value is Bool
      || value is Int || value is Int8 || value is Int16 || value is Int32 || value is Int64
      || value is UInt || value is UInt8 || value is UInt16 || value is UInt32 || value is UInt64
      || value is Float || value is Double
      || value is Decimal
      || value is Date
    {
      return true
    }
    #if os(macOS) && arch(arm64)
      if #available(macOS 11, *) {
        if value is Float16 { return true }
      }
    #elseif os(iOS) && !targetEnvironment(macCatalyst)
      if #available(iOS 14, *) {
        if value is Float16 { return true }
      }
    #elseif os(tvOS)
      if #available(tvOS 14, *) {
        if value is Float16 { return true }
      }
    #elseif os(watchOS)
      if #available(watchOS 7, *) {
        if value is Float16 { return true }
      }
    #endif
    if let url = value as? URL {
      return skipNulls ? !url.absoluteString.isEmpty : true
    }

    if value is Undefined {
      return false
    }

    // For class-backed values, class casts are safe and avoid reflective type-name allocation.
    if Swift.type(of: value) is AnyClass {
      let object = value as AnyObject
      if object is NSDictionary || object is NSArray { return false }
      if object is NSNumber || object is NSDate { return true }
      if let nsURL = object as? NSURL {
        let urlString = nsURL.absoluteString ?? ""
        return skipNulls ? !urlString.isEmpty : true
      }
      // Foundation containers hand back a boxed Swift value, which `type(of:)` sees as a class.
      return !isOrderedDictionary(value)
    }

    // Fast path for common native container shapes used by the encoder.
    if value is [Any]
      || value is [Any?]
      || value is [String: Any]
      || value is [AnyHashable: Any]
      || value is OrderedDictionary<String, Any>
      || value is OrderedDictionary<AnyHashable, Any>
    {
      return false
    }

    // Fallback for uncommon generic container payloads without eager value bridging.
    if isGenericContainerTypeByName(value) {
      return false
    }

    // An `AnyHashable` hides the type of what it holds from the check above.
    return !(Swift.type(of: value) == AnyHashable.self && isOrderedDictionary(value))
  }

  @inline(__always)
  private static func isGenericContainerTypeByName(_ value: Any) -> Bool {
    let runtimeType = Swift.type(of: value)
    let cacheKey = ObjectIdentifier(runtimeType)

    if let cached = genericContainerTypeNameCache.value(for: cacheKey) {
      return cached
    }

    let typeName = String(reflecting: runtimeType)
    let isGenericContainerType: Bool = {
      guard let genericStart = typeName.firstIndex(of: "<") else { return false }
      let qualifiedTypeName = typeName[..<genericStart]
      let typeBaseName: Substring
      if let lastDot = qualifiedTypeName.lastIndex(of: ".") {
        typeBaseName = qualifiedTypeName[qualifiedTypeName.index(after: lastDot)...]
      } else {
        typeBaseName = qualifiedTypeName
      }

      return typeBaseName == "Dictionary"
        || typeBaseName == "OrderedDictionary"
        || typeBaseName == "Array"
    }()

    genericContainerTypeNameCache.set(isGenericContainerType, for: cacheKey)
    return isGenericContainerType
  }

  @inline(__always)
  static func eraseOptionalLike<T>(_ value: T) -> Any? {
    var current: Any? = value
    while let wrapped = current, let optional = wrapped as? QsOptionalValue {
      current = optional._qsWrappedAny
    }
    return current
  }

  @inline(__always)
  static func eraseOptionalElement(_ value: Any?) -> Any? {
    guard let value else { return nil }
    return eraseOptionalLike(value)
  }

  internal enum SwiftContainerSnapshot {
    case dictionary([(Any, Any)])
    case sequence([Any])
  }

  /// Visits raw keys and values/elements of a Swift container (`Dictionary`, `OrderedDictionary`,
  /// `Array`, `Set`) without formatting keys or converting generic keys to `AnyHashable`.
  /// Callers must handle Foundation container classes before invoking this helper.
  @inline(__always)
  internal static func visitSwiftContainerChildren(
    _ value: Any,
    _ visit: (Any) -> Void
  ) {
    let valueType = Swift.type(of: value)

    @inline(__always)
    func exactCast<T>(_ type: T.Type) -> T? {
      guard valueType == type else { return nil }
      return value as? T
    }

    if let dict = exactCast([String: Any].self) {
      for child in dict.values { visit(child) }
      return
    }
    if let dict = exactCast([String: Any?].self) {
      for child in dict.values {
        if let child { visit(child) }
      }
      return
    }
    if let dict = exactCast([AnyHashable: Any].self) {
      for (key, child) in dict {
        visit(key)
        visit(child)
      }
      return
    }
    if let dict = exactCast([AnyHashable: Any?].self) {
      for (key, child) in dict {
        visit(key)
        if let child { visit(child) }
      }
      return
    }
    if let array = exactCast([Any].self) {
      for child in array { visit(child) }
      return
    }
    if let array = exactCast([Any?].self) {
      for child in array {
        if let child { visit(child) }
      }
      return
    }
    if let dict = value as? any QsErasedDictionaryContainer {
      dict._qsForEachRawEntry { key, child in
        visit(key)
        visit(child)
      }
      return
    }
    if let array = value as? any QsErasedArrayContainer {
      array._qsForEachRawElement(visit)
      return
    }
    if let set = value as? any QsErasedSetContainer {
      set._qsForEachRawElement(visit)
    }
  }

  /// Snapshots raw keys/values or elements of a Swift container (`Dictionary`, `OrderedDictionary`,
  /// `Array`, `Set`) without formatting keys or converting generic keys to `AnyHashable`.
  /// Callers must handle Foundation container classes before invoking this helper.
  @inline(__always)
  internal static func swiftContainerSnapshot(_ value: Any) -> SwiftContainerSnapshot? {
    let valueType = Swift.type(of: value)

    @inline(__always)
    func exactCast<T>(_ type: T.Type) -> T? {
      guard valueType == type else { return nil }
      return value as? T
    }

    if let dict = exactCast([String: Any].self) {
      var entries: [(Any, Any)] = []
      entries.reserveCapacity(dict.count)
      for (key, child) in dict { entries.append((key, child)) }
      return .dictionary(entries)
    }
    if let dict = exactCast([String: Any?].self) {
      var entries: [(Any, Any)] = []
      entries.reserveCapacity(dict.count)
      for (key, child) in dict { entries.append((key, child as Any)) }
      return .dictionary(entries)
    }
    if let dict = exactCast([AnyHashable: Any].self) {
      var entries: [(Any, Any)] = []
      entries.reserveCapacity(dict.count)
      for (key, child) in dict { entries.append((key, child)) }
      return .dictionary(entries)
    }
    if let dict = exactCast([AnyHashable: Any?].self) {
      var entries: [(Any, Any)] = []
      entries.reserveCapacity(dict.count)
      for (key, child) in dict { entries.append((key, child as Any)) }
      return .dictionary(entries)
    }
    if let array = exactCast([Any].self) {
      return .sequence(array)
    }
    if let array = exactCast([Any?].self) {
      return .sequence(array.map { $0 as Any })
    }
    if let dict = value as? any QsErasedDictionaryContainer {
      var entries: [(Any, Any)] = []
      entries.reserveCapacity(dict._qsCount)
      dict._qsForEachRawEntry { key, child in entries.append((key, child)) }
      return .dictionary(entries)
    }
    if let array = value as? any QsErasedArrayContainer {
      var elements: [Any] = []
      elements.reserveCapacity(array._qsCount)
      array._qsForEachRawElement { elements.append($0) }
      return .sequence(elements)
    }
    if let set = value as? any QsErasedSetContainer {
      var elements: [Any] = []
      elements.reserveCapacity(set._qsCount)
      set._qsForEachRawElement { elements.append($0) }
      return .sequence(elements)
    }
    return nil
  }

  // MARK: - Ordered dictionaries

  private static let plainTypes: Set<ObjectIdentifier> = {
    let types: [Any.Type] = [
      String.self, Int.self, Double.self, Bool.self, NSNull.self, Date.self, URL.self,
      Float.self, Decimal.self, Int8.self, Int16.self, Int32.self, Int64.self,
      UInt.self, UInt8.self, UInt16.self, UInt32.self, UInt64.self,
    ]
    return Set(types.map { ObjectIdentifier($0) })
  }()

  /// Whether `value` is a Swift `String`, `Int`, `Double` or `Bool`, the usual list elements. None
  /// is null, optional or a container, and comparing types tells that without a cast.
  @inline(__always)
  static func isSwiftScalar(_ value: Any) -> Bool {
    let type = Swift.type(of: value)
    return type == String.self || type == Int.self || type == Double.self || type == Bool.self
  }

  /// Whether `value` is a plain value, so that no container check is needed. Its type tells that
  /// far more cheaply than a cast.
  @inline(__always)
  static func isPlainValue(_ value: Any) -> Bool {
    let type = Swift.type(of: value)
    if plainTypes.contains(ObjectIdentifier(type)) { return true }
    // Strings and numbers out of a Foundation container.
    return type is AnyClass && (value is String || value is NSNumber)
  }

  /// Whether `value` is an `OrderedDictionary`, whatever its key and value types are.
  @inline(__always)
  static func isOrderedDictionary(_ value: Any) -> Bool {
    value is any QsErasedOrderedDictionaryContainer
  }

  /// The entries of an `OrderedDictionary` other than `OrderedDictionary<String, Any>`, in its
  /// order and under its own keys, so that keys with the same text stay apart. `nil` for
  /// anything else.
  static func otherOrderedDictionary(_ value: Any) -> OrderedDictionary<AnyHashable, Any>? {
    // Comparing types costs far less than the cast, so the common empty dictionary stops here.
    let type = Swift.type(of: value)
    guard type != [String: Any].self, type != OrderedDictionary<String, Any>.self,
      let dict = value as? any QsErasedOrderedDictionaryContainer
    else { return nil }
    var out = OrderedDictionary<AnyHashable, Any>(minimumCapacity: dict._qsCount)
    dict._qsForEachStoredEntry { key, value in
      // A `NaN` key does not equal itself and could not be looked up again, so it becomes text.
      out.updateValue(value, forKey: key == key ? key : JsNumber.describe(key))
    }
    return out
  }

  // MARK: - Is Empty Check

  /// Checks if a value is empty. A value is considered empty if it is nil, Undefined, an empty
  /// String, an empty Array, or an empty Dictionary.
  ///
  /// - Parameter value: The value to check.
  /// - Returns: True if the value is empty, false otherwise.
  @usableFromInline
  static func isEmpty(_ value: Any?) -> Bool {
    switch value {
    case nil, is Undefined:
      return true
    case let string as String:
      return string.isEmpty
    case let array as [Any]:
      return array.isEmpty
    case let od as OrderedDictionary<String, Any>:
      return od.isEmpty
    case let od as OrderedDictionary<AnyHashable, Any>:
      return od.isEmpty
    case let dict as [AnyHashable: Any]:
      return dict.isEmpty
    default:
      return false
    }
  }

}
