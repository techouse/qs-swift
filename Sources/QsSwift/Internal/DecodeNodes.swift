import Foundation
import OrderedCollections

// MARK: - Decode containers

/// A list under construction while decoding.
///
/// `qs` builds its result out of mutable JavaScript arrays and objects, and several rules
/// depend on that: a list can have holes (`a[3]=x` puts one element at index 3), merging
/// appends to a list in place, and `qs` remembers per container whether it overflowed
/// `listLimit` or was produced by a `strictMerge` conflict. Swift's value-typed `[Any]`
/// can do none of that cheaply, so the decoder assembles its result from these reference
/// types and converts them to plain `[String: Any]` / `[Any]` values once, at the end
/// (see `DecodeFinalizer`).
///
/// Elements are stored by index, so a sparse list costs only the elements it holds.
@usableFromInline
internal final class DecodeList {
  /// Present elements, by index. An index with no entry is a hole.
  private(set) var elements: [Int: Any]
  /// One past the highest index ever written (JavaScript `length`).
  private(set) var length: Int
  /// Set when this list is the pair a `strictMerge` conflict produced: the index of the last
  /// conflicting value, so further conflicts at the same path append instead of nesting.
  var conflictMaxIndex: Int?

  @usableFromInline
  init() {
    elements = [:]
    length = 0
  }

  /// A dense list holding `values` at indices `0..<values.count`.
  init<S: Sequence>(_ values: S) where S.Element == Any {
    var storage: [Int: Any] = [:]
    var index = 0
    for value in values {
      storage[index] = value
      index += 1
    }
    elements = storage
    length = index
  }

  /// A list that only holds `value` at `index` (`a[index]=value`).
  init(index: Int, value: Any) {
    elements = [index: value]
    length = index + 1
  }

  /// Number of present elements; holes are not counted.
  var count: Int { elements.count }

  @inline(__always)
  func has(_ index: Int) -> Bool { elements[index] != nil }

  @inline(__always)
  subscript(index: Int) -> Any? {
    elements[index]
  }

  /// Stores `value` at `index`, growing `length` if needed.
  @inline(__always)
  func set(_ value: Any, at index: Int) {
    elements[index] = value
    if index >= length { length = index + 1 }
  }

  /// Appends after the last index (JavaScript `arr[arr.length] = value`).
  @inline(__always)
  func append(_ value: Any) {
    elements[length] = value
    length += 1
  }

  /// Appends every slot of `other`, keeping its holes (JavaScript `concat`).
  func appendSpreading(_ other: DecodeList) {
    let offset = length
    for (index, value) in other.elements {
      elements[offset + index] = value
    }
    length = offset + other.length
  }

  /// Indices of present elements in ascending order (the order JavaScript visits them).
  var presentIndices: [Int] {
    if elements.count == length {
      return Array(0..<length)
    }
    return elements.keys.sorted()
  }

  /// Drops every element, so releasing a deep graph never recurses.
  func removeAll() {
    elements = [:]
    length = 0
  }
}

/// A map under construction while decoding (a JavaScript plain object).
///
/// Keys are strings, as in JavaScript. `overflowMaxIndex` is set when the map stands in for
/// a list that grew past `listLimit`; it records the highest numeric index so later values
/// can be appended after it.
@usableFromInline
internal final class DecodeMap {
  private(set) var entries: OrderedDictionary<String, Any>
  /// Number of keys that are canonical array indices (they sort first in JavaScript).
  private var indexKeyCount: Int = 0
  /// Highest numeric index when this map is an overflowed list; `nil` otherwise.
  var overflowMaxIndex: Int?
  /// Set on an overflowed map that holds a named key, or that went through a key-by-key merge:
  /// it is a map past `listLimit`, no longer a stand-in for a list (qs 6.17.2).
  var isNamedOverflow = false
  /// Highest numeric index when this map came from a `strictMerge` conflict pair; `nil`
  /// otherwise. A further conflict at the same path is appended after it.
  var conflictMaxIndex: Int?

  @usableFromInline
  init() {
    entries = [:]
  }

  init(minimumCapacity: Int) {
    entries = [:]
    entries.reserveCapacity(minimumCapacity)
  }

  var isOverflow: Bool { overflowMaxIndex != nil }

  /// `qs`'s `maxNumericIndex(obj, min)`: the highest numeric key held, but at least `minimum`.
  func maxNumericIndex(atLeast minimum: Int) -> Int {
    var result = minimum
    for key in entries.keys {
      if let index = DecodeKeys.numericIndex(key), index > result { result = index }
    }
    return result
  }

  var count: Int { entries.count }

  @inline(__always)
  func has(_ key: String) -> Bool { entries[key] != nil }

  @inline(__always)
  subscript(key: String) -> Any? {
    entries[key]
  }

  @inline(__always)
  func set(_ value: Any, for key: String) {
    if entries.updateValue(value, forKey: key) == nil, DecodeKeys.isArrayIndex(key) {
      indexKeyCount += 1
    }
  }

  @inline(__always)
  func set(_ value: Any, at index: Int) {
    let key = String(index)
    if entries.updateValue(value, forKey: key) == nil, index <= DecodeKeys.maximumArrayIndex {
      indexKeyCount += 1
    }
  }

  /// Keys in JavaScript property order: array indices ascending, then the other keys in
  /// insertion order. `qs` relies on this order whenever it walks an object.
  var orderedKeys: [String] {
    if indexKeyCount == 0 { return Array(entries.keys) }
    var indices: [(Int, String)] = []
    indices.reserveCapacity(indexKeyCount)
    var names: [String] = []
    names.reserveCapacity(entries.count - indexKeyCount)
    for key in entries.keys {
      if let index = DecodeKeys.arrayIndex(key) {
        indices.append((index, key))
      } else {
        names.append(key)
      }
    }
    indices.sort { $0.0 < $1.0 }
    return indices.map(\.1) + names
  }

  /// Drops every entry, so releasing a deep graph never recurses.
  func removeAll() {
    entries = [:]
    indexKeyCount = 0
  }
}

// MARK: - Keys

internal enum DecodeKeys {
  /// JavaScript array indices are `0 ..< 2^32 - 1`; only those keys sort numerically.
  static let maximumArrayIndex = 4_294_967_294

  /// The index for a canonical array-index key (`"0"`, `"17"`, not `"01"` or `"-1"`).
  @inline(__always)
  static func arrayIndex(_ key: String) -> Int? {
    guard let first = key.utf8.first, first >= 0x30, first <= 0x39 else { return nil }
    guard let index = Int(key), index <= maximumArrayIndex, String(index) == key else {
      return nil
    }
    return index
  }

  @inline(__always)
  static func isArrayIndex(_ key: String) -> Bool { arrayIndex(key) != nil }

  /// `String(parseInt(key, 10)) === key` for a non-negative key, as `qs` tests overflow keys.
  @inline(__always)
  static func numericIndex(_ key: String) -> Int? {
    guard let first = key.utf8.first, first >= 0x30, first <= 0x39 else { return nil }
    guard let index = Int(key), String(index) == key else { return nil }
    return index
  }
}

// MARK: - Value classification

internal enum DecodeValue {
  @inline(__always)
  static func isContainer(_ value: Any) -> Bool {
    value is DecodeList || value is DecodeMap
  }

  /// A JavaScript primitive: a string, number, boolean, `null` or `undefined`.
  static func isPrimitive(_ value: Any) -> Bool {
    switch value {
    case is Undefined, is NSNull, is String, is Substring, is Character, is NSString, is Bool,
      is NSNumber, is any BinaryInteger, is any BinaryFloatingPoint:
      return true
    default:
      return false
    }
  }

  /// JavaScript `value && typeof value === 'object'`: a decode container or an opaque value.
  @inline(__always)
  static func isObjectLike(_ value: Any) -> Bool {
    isContainer(value) || !isPrimitive(value)
  }

  /// A value `qs` neither merges into nor reads keys from, although it is an object: a `Date`,
  /// `Data`, `URL` or any other non-primitive that is not a decode container (qs 6.17.2).
  @inline(__always)
  static func isOpaque(_ value: Any) -> Bool {
    !isContainer(value) && !isPrimitive(value)
  }

  /// Whether `value` came from a `strictMerge` conflict.
  @inline(__always)
  static func isConflict(_ value: Any) -> Bool {
    (value as? DecodeMap)?.conflictMaxIndex != nil || (value as? DecodeList)?.conflictMaxIndex != nil
  }

  /// JavaScript falsiness for values that reach `merge` (`undefined`, `null`, `''`, `false`,
  /// `0`, `NaN`).
  static func isFalsy(_ value: Any) -> Bool {
    if value is Undefined || value is NSNull { return true }
    if let string = value as? String { return string.isEmpty }
    if let bool = value as? Bool { return !bool }
    if let int = value as? Int { return int == 0 }
    if let double = value as? Double { return double == 0 || double.isNaN }
    if let number = value as? NSNumber {
      let double = number.doubleValue
      return double == 0 || double.isNaN
    }
    return false
  }
}
