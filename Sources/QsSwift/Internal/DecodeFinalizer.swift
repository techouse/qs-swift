import Foundation

/// Converts the decoder's containers into the plain values `Qs.decode` returns.
///
/// - `DecodeMap` becomes `[String: Any]`; entries holding `Undefined` are dropped.
/// - `DecodeList` becomes `[Any]`. Holes and `Undefined` elements are removed (`qs`'s
///   `compact`), unless `allowSparseLists` is set, in which case they become `NSNull()`.
///
/// The conversion is iterative, and it empties each container once converted, so neither
/// building nor releasing a very deep result recurses.
internal enum DecodeFinalizer {
  static func finalize(_ root: DecodeMap, allowSparseLists: Bool) -> [String: Any] {
    // swiftlint:disable:next force_cast
    (try? convert(root, mode: allowSparseLists ? .sparseAsNull : .compact, listLimit: Int.max)) as! [String: Any]
  }

  static func finalize(
    _ root: DecodeMap,
    allowSparseLists: Bool,
    listLimit: Int
  ) throws -> [String: Any] {
    // swiftlint:disable:next force_cast
    try convert(root, mode: allowSparseLists ? .sparseAsNull : .compact, listLimit: listLimit) as! [String: Any]
  }

  /// Converts one decoded value, keeping holes as `Undefined` placeholders. Used by internal
  /// helpers whose callers inspect a single fragment.
  static func uncompacted(_ value: Any) -> Any {
    // swiftlint:disable:next force_try
    try! convert(value, mode: .holesAsUndefined, listLimit: Int.max)
  }

  enum Mode {
    case compact
    case sparseAsNull
    case holesAsUndefined
  }

  /// Header bytes reserved by Swift's contiguous array storage (`_HeapObject` + `_ArrayBody`).
  internal static var sparseArrayHeaderBytes: UInt64 {
    UInt64(4 * MemoryLayout<Int>.stride)
  }

  /// Largest sparse `[Any]` element count whose contiguous storage (`header + count * stride`)
  /// fits inside `maxByteCount` (defaulting to `Int.max`, which avoids both `UInt` allocation
  /// overflow and signed `Int` byte-distance overflow in Swift's array buffer runtime).
  internal static func maxSparseArrayCount(
    maxByteCount: UInt64 = UInt64(Int.max),
    maxElementCount: UInt64 = UInt64(Int.max),
    headerBytes: UInt64 = sparseArrayHeaderBytes,
    elementStride: UInt64 = UInt64(max(MemoryLayout<Any>.stride, 1))
  ) -> Int64 {
    guard elementStride > 0, maxByteCount >= headerBytes else { return 0 }
    let maxByBytes = (maxByteCount - headerBytes) / elementStride
    return Int64(min(min(maxByBytes, maxElementCount), UInt64(Int64.max)))
  }

  internal static func canRepresentSparseArray(
    length: Int64,
    maxByteCount: UInt64 = UInt64(Int.max),
    maxElementCount: UInt64 = UInt64(Int.max),
    headerBytes: UInt64 = sparseArrayHeaderBytes,
    elementStride: UInt64 = UInt64(max(MemoryLayout<Any>.stride, 1))
  ) -> Bool {
    guard length >= 0 else { return false }
    return length
      <= maxSparseArrayCount(
        maxByteCount: maxByteCount,
        maxElementCount: maxElementCount,
        headerBytes: headerBytes,
        elementStride: elementStride
      )
  }

  static func convert(
    _ value: Any,
    mode: Mode,
    listLimit: Int = Int.max,
    maxSparseCount: Int64 = maxSparseArrayCount()
  ) throws -> Any {
    guard value is DecodeMap || value is DecodeList else { return value }

    var converted: [ObjectIdentifier: Any] = [:]
    // (node, childrenScheduled)
    var stack: [(AnyObject, Bool)] = [(value as AnyObject, false)]

    while let (node, expanded) = stack.popLast() {
      let id = ObjectIdentifier(node)
      if converted[id] != nil { continue }

      if !expanded {
        stack.append((node, true))
        forEachChildContainer(of: node) { child in
          if converted[ObjectIdentifier(child)] == nil {
            stack.append((child, false))
          }
        }
        continue
      }

      @inline(__always)
      func resolve(_ child: Any) -> Any {
        if child is DecodeMap || child is DecodeList {
          // swiftlint:disable:next force_unwrapping
          return converted[ObjectIdentifier(child as AnyObject)]!
        }
        return child
      }

      if let map = node as? DecodeMap {
        var dict: [String: Any] = [:]
        dict.reserveCapacity(map.count)
        for (key, child) in map.entries where !(child is Undefined) {
          dict[key] = resolve(child)
        }
        converted[id] = dict
        map.removeAll()
      } else if let list = node as? DecodeList {
        var array: [Any] = []
        switch mode {
        case .compact:
          array.reserveCapacity(list.count)
          for index in list.presentIndices {
            // swiftlint:disable:next force_unwrapping
            let child = list[index]!
            if child is Undefined { continue }
            array.append(resolve(child))
          }
        case .sparseAsNull, .holesAsUndefined:
          guard
            list.length >= 0,
            list.length <= maxSparseCount,
            let denseLength = Int(exactly: list.length)
          else {
            throw DecodeError.listLimitExceeded(limit: listLimit)
          }
          let hole: Any = mode == .sparseAsNull ? NSNull() : Undefined.instance
          array.reserveCapacity(denseLength)
          for index in 0..<list.length {
            guard let child = list[index] else {
              array.append(hole)
              continue
            }
            array.append(child is Undefined ? hole : resolve(child))
          }
        }
        converted[id] = array
        list.removeAll()
      }
    }

    // swiftlint:disable:next force_unwrapping
    return converted[ObjectIdentifier(value as AnyObject)]!
  }

  @inline(__always)
  private static func forEachChildContainer(of node: AnyObject, _ body: (AnyObject) -> Void) {
    if let map = node as? DecodeMap {
      for child in map.entries.values where child is DecodeMap || child is DecodeList {
        body(child as AnyObject)
      }
    } else if let list = node as? DecodeList {
      for child in list.elements.values where child is DecodeMap || child is DecodeList {
        body(child as AnyObject)
      }
    }
  }

  /// Empties every container reachable from `value` without recursing, so a partially built
  /// result (for example after a limit error) can be released safely at any depth.
  static func dismantle(_ value: Any?) {
    guard let value, value is DecodeMap || value is DecodeList else { return }
    var stack: [AnyObject] = [value as AnyObject]
    while let node = stack.popLast() {
      forEachChildContainer(of: node) { stack.append($0) }
      if let map = node as? DecodeMap {
        map.removeAll()
      } else if let list = node as? DecodeList {
        list.removeAll()
      }
    }
  }
}
