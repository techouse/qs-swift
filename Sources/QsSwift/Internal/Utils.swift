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
private protocol QsErasedDictionaryContainer {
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

private protocol QsErasedArrayContainer {
  var _qsCount: Int { get }
  func _qsForEachElement(_ body: (Int, Any?) -> Void)
  func _qsForEachRawElement(_ body: (Any) -> Void)
}

private protocol QsErasedSetContainer {
  var _qsCount: Int { get }
  func _qsForEachRawElement(_ body: (Any) -> Void)
}

extension Dictionary: QsErasedDictionaryContainer where Key: Hashable {
  fileprivate var _qsCount: Int { count }

  fileprivate func _qsForEachEntry(_ body: (AnyHashable, Any?) -> Void) {
    for (key, value) in self {
      body(AnyHashable(key), Utils.eraseOptionalLike(value))
    }
  }

  fileprivate func _qsForEachRawEntry(_ body: (Any, Any) -> Void) {
    for (key, value) in self {
      body(key, value)
    }
  }

  fileprivate func _qsFirstEntry() -> (key: AnyHashable, value: Any?)? {
    for (key, value) in self {
      return (AnyHashable(key), Utils.eraseOptionalLike(value))
    }
    return nil
  }
}

extension OrderedDictionary: QsErasedDictionaryContainer where Key: Hashable {
  fileprivate var _qsCount: Int { count }

  fileprivate func _qsForEachEntry(_ body: (AnyHashable, Any?) -> Void) {
    for (key, value) in self {
      body(AnyHashable(key), Utils.eraseOptionalLike(value))
    }
  }

  fileprivate func _qsForEachRawEntry(_ body: (Any, Any) -> Void) {
    for (key, value) in self {
      body(key, value)
    }
  }

  fileprivate func _qsFirstEntry() -> (key: AnyHashable, value: Any?)? {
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
  fileprivate var _qsCount: Int { count }

  fileprivate func _qsForEachElement(_ body: (Int, Any?) -> Void) {
    for (index, value) in enumerated() {
      body(index, Utils.eraseOptionalLike(value))
    }
  }

  fileprivate func _qsForEachRawElement(_ body: (Any) -> Void) {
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

  // Avoid downcasting between `[String: Any]` and `[String: Any?]` (and the array/hashable
  // equivalents) while traversing deep graphs. Swift 6.3 can recursively walk the entire
  // subtree for those conversions, which overflows worker-thread stacks on long chains.
  private enum ExactContainer {
    case stringAny([String: Any])
    case stringOptional([String: Any?])
    case anyHashableAny([AnyHashable: Any])
    case anyHashableOptional([AnyHashable: Any?])
    case arrayAny([Any])
    case arrayOptional([Any?])
    case foundationDictionary(NSDictionary)
    case foundationArray(NSArray)
    case genericDictionary(any QsErasedDictionaryContainer)
    case genericArray(any QsErasedArrayContainer)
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

  // Tracks stringified dictionary entries while resolving collisions such as `1` vs `"1"`.
  // We keep the first stable insertion slot for a logical key, but allow a higher-ranked
  // string key to replace the value later.
  private struct EntryMergeState {
    var entries: [(String, Any?)] = []
    var indexByKey: [String: Int] = [:]
    var ranksByKey: [String: Int] = [:]

    init(capacity: Int) {
      entries.reserveCapacity(capacity)
      indexByKey.reserveCapacity(capacity)
      ranksByKey.reserveCapacity(capacity)
    }
  }

  private struct SingleLogicalEntry {
    let value: Any?
  }

  @inline(__always)
  private static func mergeStringifiedEntry(
    _ keyString: String,
    rank: Int,
    value: Any?,
    state: inout EntryMergeState
  ) {
    // Higher rank means "more string-like". This preserves the public collision policy
    // where real string keys win over non-string keys with the same textual form.
    if let existingIndex = state.indexByKey[keyString] {
      guard let existingRank = state.ranksByKey[keyString], rank >= existingRank else { return }
      state.entries[existingIndex] = (keyString, value)
      state.ranksByKey[keyString] = rank
      return
    }

    state.indexByKey[keyString] = state.entries.count
    state.ranksByKey[keyString] = rank
    state.entries.append((keyString, value))
  }

  @inline(__always)
  internal static func stringifiedEntriesPreservingStringKeyPrecedence<Value>(
    _ dict: [AnyHashable: Value]
  ) -> [(String, Any?)] {
    var state = EntryMergeState(capacity: dict.count)

    for (keyHash, child) in dict {
      if Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: keyHash),
        rank: keyHash.base is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
    }

    return state.entries
  }

  @inline(__always)
  internal static func stringifiedEntriesPreservingStringKeyPrecedence(
    _ entriesByKey: [(AnyHashable, Any?)]
  ) -> [(String, Any?)] {
    var state = EntryMergeState(capacity: entriesByKey.count)

    for (keyHash, child) in entriesByKey {
      if Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: keyHash),
        rank: keyHash.base is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
    }

    return state.entries
  }

  @inline(__always)
  internal static func stringifiedEntriesPreservingStringKeyPrecedence(
    _ dict: NSDictionary
  ) -> [(String, Any?)] {
    var state = EntryMergeState(capacity: dict.count)

    for (rawKey, child) in dict {
      if let keyHash = rawKey as? AnyHashable, Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: rawKey),
        rank: rawKey is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
    }

    return state.entries
  }

  @inline(__always)
  private static func singleValueIfSingleLogicalEntry<Value>(
    _ dict: [String: Value]
  ) -> SingleLogicalEntry? {
    guard dict.count == 1, let entry = dict.first else { return nil }
    return SingleLogicalEntry(value: eraseOptionalLike(entry.value))
  }

  @inline(__always)
  private static func singleValueIfSingleLogicalEntry<Value>(
    _ dict: [AnyHashable: Value]
  ) -> SingleLogicalEntry? {
    var state = EntryMergeState(capacity: min(dict.count, 2))

    for (keyHash, child) in dict {
      if Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: keyHash),
        rank: keyHash.base is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
      if state.entries.count > 1 { return nil }
    }

    guard state.entries.count == 1 else { return nil }
    return SingleLogicalEntry(value: state.entries[0].1)
  }

  @inline(__always)
  private static func singleValueIfSingleLogicalEntry(
    _ dict: NSDictionary
  ) -> SingleLogicalEntry? {
    var state = EntryMergeState(capacity: min(dict.count, 2))

    for (rawKey, child) in dict {
      if let keyHash = rawKey as? AnyHashable, Utils.isOverflowKey(keyHash) { continue }
      mergeStringifiedEntry(
        String(describing: rawKey),
        rank: rawKey is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
      if state.entries.count > 1 { return nil }
    }

    guard state.entries.count == 1 else { return nil }
    return SingleLogicalEntry(value: state.entries[0].1)
  }

  @inline(__always)
  private static func singleValueIfSingleLogicalEntry(
    _ dict: any QsErasedDictionaryContainer
  ) -> SingleLogicalEntry? {
    var state = EntryMergeState(capacity: min(dict._qsCount, 2))

    dict._qsForEachEntry { keyHash, child in
      guard state.entries.count <= 1 else { return }
      if Utils.isOverflowKey(keyHash) { return }
      mergeStringifiedEntry(
        String(describing: keyHash),
        rank: keyHash.base is String ? 2 : 1,
        value: eraseOptionalLike(child),
        state: &state
      )
    }

    guard state.entries.count == 1 else { return nil }
    return SingleLogicalEntry(value: state.entries[0].1)
  }

  @inline(__always)
  private static func exactContainer(_ value: Any) -> ExactContainer? {
    let valueType = Swift.type(of: value)

    @inline(__always)
    func exactCast<T>(_ type: T.Type) -> T? {
      // `value as? T` alone is too permissive here: it can trigger recursive bridging
      // between container shapes such as `[String: Any]` and `[String: Any?]`.
      // Matching the runtime type first keeps traversal classification exact.
      guard valueType == type else { return nil }
      guard let typed = value as? T else {
        assertionFailure("Exact cast failed for runtime type \(valueType)")
        return nil
      }
      return typed
    }

    if let dict = exactCast([String: Any].self) {
      return .stringAny(dict)
    }
    if let dict = exactCast([String: Any?].self) {
      return .stringOptional(dict)
    }
    if let dict = exactCast([AnyHashable: Any].self) {
      return .anyHashableAny(dict)
    }
    if let dict = exactCast([AnyHashable: Any?].self) {
      return .anyHashableOptional(dict)
    }
    if let array = exactCast([Any].self) {
      return .arrayAny(array)
    }
    if let array = exactCast([Any?].self) {
      return .arrayOptional(array)
    }
    if valueType is AnyClass, let dict = value as? NSDictionary {
      return .foundationDictionary(dict)
    }
    if valueType is AnyClass, let array = value as? NSArray {
      return .foundationArray(array)
    }
    if let dict = value as? any QsErasedDictionaryContainer {
      return .genericDictionary(dict)
    }
    if let array = value as? any QsErasedArrayContainer {
      return .genericArray(array)
    }

    return nil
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

  // MARK: - Deep bridge to Any WITHOUT recursion

  @inline(never)
  internal static func deepBridgeToAnyIterative(_ root: Any?) -> Any {
    final class DictBox {
      var dict: [String: Any]
      init(_ capacity: Int) {
        self.dict = [:]
        self.dict.reserveCapacity(capacity)
      }
    }
    final class ArrayBox {
      var arr: [Any]
      init(_ count: Int) { self.arr = Array(repeating: NSNull(), count: count) }
    }

    typealias Assign = (Any) -> Void
    enum Task {
      case build(node: Any?, assign: Assign)
      case commitDict(DictBox, ObjectIdentifier?, Assign)
      case commitArray(ArrayBox, ObjectIdentifier?, Assign)
    }

    var result: Any = NSNull()
    var stack: [Task] = [.build(node: root, assign: { result = $0 })]
    var activeFoundationContainers: Set<ObjectIdentifier> = []
    var completedFoundationContainers: [ObjectIdentifier: Any] = [:]

    @inline(__always)
    func scheduleDictionaryEntries(
      _ entries: [(String, Any?)],
      assign: @escaping Assign,
      foundationID: ObjectIdentifier? = nil
    ) {
      let box = DictBox(entries.count)
      stack.append(.commitDict(box, foundationID, assign))
      // The traversal stack is LIFO, so we enqueue children in reverse to preserve the
      // original logical insertion order in the final dictionary.
      for (key, child) in entries.reversed() {
        stack.append(.build(node: Utils.eraseOptionalLike(child), assign: { value in box.dict[key] = value }))
      }
    }

    @inline(__always)
    func scheduleStringDictionary<Value>(
      _ dict: [String: Value],
      assign: @escaping Assign
    ) {
      var entries: [(String, Any?)] = []
      entries.reserveCapacity(dict.count)
      for (key, child) in dict {
        entries.append((key, Utils.eraseOptionalLike(child)))
      }
      scheduleDictionaryEntries(entries, assign: assign)
    }

    @inline(__always)
    func scheduleAnyHashableDictionary<Value>(
      _ dict: [AnyHashable: Value],
      assign: @escaping Assign
    ) {
      scheduleDictionaryEntries(
        Utils.stringifiedEntriesPreservingStringKeyPrecedence(dict),
        assign: assign
      )
    }

    @inline(__always)
    func scheduleFoundationDictionary(
      _ dict: NSDictionary,
      assign: @escaping Assign
    ) {
      let foundationID = ObjectIdentifier(dict)
      // Foundation containers can be self-referential. While a node is actively being built,
      // a recursive reference collapses to `NSNull()`. Once completed, sibling references
      // can reuse the cached bridged value instead of rebuilding the subtree.
      if let cached = completedFoundationContainers[foundationID] {
        assign(cached)
        return
      }
      guard activeFoundationContainers.insert(foundationID).inserted else {
        assign(NSNull())
        return
      }

      scheduleDictionaryEntries(
        Utils.stringifiedEntriesPreservingStringKeyPrecedence(dict),
        assign: assign,
        foundationID: foundationID
      )
    }

    @inline(__always)
    func scheduleFoundationArray(
      _ array: NSArray,
      assign: @escaping Assign
    ) {
      let foundationID = ObjectIdentifier(array)
      if let cached = completedFoundationContainers[foundationID] {
        assign(cached)
        return
      }
      guard activeFoundationContainers.insert(foundationID).inserted else {
        assign(NSNull())
        return
      }

      let box = ArrayBox(array.count)
      stack.append(.commitArray(box, foundationID, assign))
      for (index, child) in array.enumerated() {
        stack.append(.build(node: Utils.eraseOptionalLike(child), assign: { value in box.arr[index] = value }))
      }
    }

    while let task = stack.popLast() {
      switch task {
      case .build(let node, let assign):
        guard let node = Utils.eraseOptionalLike(node) else {
          assign(NSNull())
          continue
        }

        switch exactContainer(node) {
        case .stringOptional(let dict):
          scheduleStringDictionary(dict, assign: assign)
          continue
        case .stringAny(let dict):
          scheduleStringDictionary(dict, assign: assign)
          continue
        case .anyHashableOptional(let dictAHOpt):
          scheduleAnyHashableDictionary(dictAHOpt, assign: assign)
          continue
        case .anyHashableAny(let dictAH):
          scheduleAnyHashableDictionary(dictAH, assign: assign)
          continue
        case .arrayAny(let arr):
          let box = ArrayBox(arr.count)
          stack.append(.commitArray(box, nil, assign))
          for (index, child) in arr.enumerated() {
            stack.append(
              .build(node: Utils.eraseOptionalLike(child), assign: { value in box.arr[index] = value })
            )
          }
          continue
        case .arrayOptional(let arrOpt):
          let box = ArrayBox(arrOpt.count)
          stack.append(.commitArray(box, nil, assign))
          for (index, child) in arrOpt.enumerated() {
            stack.append(
              .build(node: Utils.eraseOptionalLike(child), assign: { value in box.arr[index] = value })
            )
          }
          continue
        case .foundationDictionary(let dict):
          scheduleFoundationDictionary(dict, assign: assign)
          continue
        case .foundationArray(let array):
          scheduleFoundationArray(array, assign: assign)
          continue
        case .genericDictionary(let dict):
          var rawEntries: [(AnyHashable, Any?)] = []
          rawEntries.reserveCapacity(dict._qsCount)
          dict._qsForEachEntry { keyHash, child in
            rawEntries.append((keyHash, child))
          }
          scheduleDictionaryEntries(
            Utils.stringifiedEntriesPreservingStringKeyPrecedence(rawEntries),
            assign: assign
          )
          continue
        case .genericArray(let array):
          let box = ArrayBox(array._qsCount)
          stack.append(.commitArray(box, nil, assign))
          array._qsForEachElement { index, child in
            stack.append(.build(node: child, assign: { value in box.arr[index] = value }))
          }
          continue
        case nil:
          break
        }

        assign(node)

      case .commitDict(let box, let foundationID, let assign):
        if let foundationID {
          activeFoundationContainers.remove(foundationID)
          completedFoundationContainers[foundationID] = box.dict
        }
        assign(box.dict)

      case .commitArray(let box, let foundationID, let assign):
        if let foundationID {
          activeFoundationContainers.remove(foundationID)
          completedFoundationContainers[foundationID] = box.arr
        }
        assign(box.arr)
      }
    }

    return result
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

  // MARK: - Main-thread teardown & depth heuristics

  /// Very fast estimator for single-key-chain depth; caps work.
  @inline(__always)
  internal static func estimateSingleKeyChainDepth(_ value: Any?, cap: Int = 20_000) -> Int {
    var depth = 0
    var current = eraseOptionalLike(value)
    while depth < cap {
      guard let currentValue = eraseOptionalLike(current) else { return depth }

      // Follow only the logically single child after overflow-bookkeeping keys and
      // string/non-string key collisions have been normalized away.
      switch exactContainer(currentValue) {
      case .stringOptional(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .stringAny(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .anyHashableOptional(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .anyHashableAny(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .foundationDictionary(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .genericDictionary(let dict):
        guard let next = singleValueIfSingleLogicalEntry(dict) else { return depth }
        current = eraseOptionalLike(next.value)
      case .arrayAny, .arrayOptional, .foundationArray, .genericArray, nil:
        return depth
      }
      depth += 1
    }
    return depth
  }

  /// Decide if we should drop on main based on a quick scan of top-level values.
  /// This is cheap and catches the pathological "p→p→p..." shape.
  internal static func needsMainDrop(_ root: [String: Any?], threshold: Int) -> Bool {
    // fast exit for small graphs
    if threshold <= 0 { return false }
    for value in root.values where estimateSingleKeyChainDepth(value, cap: threshold + 1) >= threshold {
      return true
    }
    return false
  }

  /// Drop an object on the main thread, retaining it until the async block runs.
  /// This is useful for cleaning up resources that should be released on the main thread.
  @inline(__always)
  internal static func dropOnMainThread(_ obj: AnyObject?) {
    guard let obj else { return }
    let token = _RetainedToken(raw: Unmanaged.passRetained(obj))
    DispatchQueue.main.async { token.raw.release() }
  }

  // Keep the existing Any? convenience that forwards:
  @inline(__always)
  internal static func dropOnMainThread(_ payload: Any?) {
    dropOnMainThread(payload as AnyObject?)
  }
}

// A tiny wrapper so we can capture the retained token in a @Sendable closure.
private struct _RetainedToken: @unchecked Sendable {
  let raw: Unmanaged<AnyObject>
}

// A simple box to hold a payload for deferred execution on the main thread.
private final class _DropBox: @unchecked Sendable {
  var payload: Any?
  init(_ payload: Any?) { self.payload = payload }
  deinit { payload = nil }
}
