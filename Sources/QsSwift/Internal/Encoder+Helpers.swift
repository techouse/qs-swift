// swiftlint:disable file_length
import Foundation
import OrderedCollections

private protocol _AnyOptional {
  var _wrappedAny: Any? { get }
}

extension Optional: _AnyOptional {
  fileprivate var _wrappedAny: Any? {
    switch self {
    case .some(let wrapped):
      return wrapped
    case .none:
      return nil
    }
  }
}

extension QsSwift.Encoder {
  // MARK: - Helpers

  internal static func encodeLinearChainIfEligible(
    data: Any?,
    undefined: Bool,
    prefix: String,
    config: EncodeConfig
  ) throws -> String? {
    guard !undefined else { return nil }
    guard config.encoder == nil else { return nil }
    guard config.sort == nil else { return nil }
    guard config.filter == nil else { return nil }
    guard !config.allowDots, !config.encodeDotInKeys else { return nil }
    guard !config.isCommaListFormat else { return nil }
    guard !config.commaRoundTrip, !config.commaCompactNulls else { return nil }
    guard !config.allowEmptyLists else { return nil }
    guard !config.strictNullHandling else { return nil }
    guard !config.skipNulls else { return nil }
    guard !config.encodeValuesOnly else { return nil }
    guard !config.hasCustomGenerator else { return nil }
    guard config.listFormat == .indices else { return nil }

    var current: Any? = data
    var chainKeys: [String] = []
    chainKeys.reserveCapacity(16)
    var suffixReserve = 0
    var seen = Set<ObjectIdentifier>()

    @inline(__always)
    func materializePath() -> String {
      var path = String()
      path.reserveCapacity(prefix.count + suffixReserve)
      path.append(prefix)
      for key in chainKeys {
        path.append("[")
        path.append(key)
        path.append("]")
      }
      return path
    }

    while true {
      if current == nil {
        let path = materializePath()
        return "\(config.formatter.apply(path))="
      }

      if let date = current as? Date {
        current = config.serializeDate?(date) ?? iso8601().string(from: date)
        continue
      }

      let isClassObject: Bool
      if let object = current, type(of: object) is AnyClass {
        isClassObject = true
        if object is NSNull {
          let path = materializePath()
          return "\(config.formatter.apply(path))="
        }

        if let dict = object as? NSDictionary {
          var cursor = dict
          while true {
            let id = ObjectIdentifier(cursor)
            if seen.contains(id) {
              throw EncodeError.cyclicObject
            }
            seen.insert(id)

            guard cursor.count == 1 else { return nil }
            let enumerator = cursor.keyEnumerator()
            guard let keyObject = enumerator.nextObject() else { return nil }
            let key = JsNumber.describe(keyObject)
            chainKeys.append(key)
            suffixReserve += key.count + 2

            let next = cursor.object(forKey: keyObject)
            if let nextDict = next as? NSDictionary {
              cursor = nextDict
              continue
            }

            current = next
            break
          }
          continue
        }
      } else {
        isClassObject = false
      }

      if !isClassObject {
        if let map = current as? [String: Any] {
          var cursor = map
          while true {
            guard cursor.count == 1, let (key, next) = cursor.first else { return nil }
            chainKeys.append(key)
            suffixReserve += key.count + 2

            if let nextMap = next as? [String: Any] {
              cursor = nextMap
              continue
            }

            current = next
            break
          }
          continue
        }

        if let ordered = current as? OrderedDictionary<String, Any> {
          var cursor = ordered
          while true {
            guard cursor.count == 1, let key = cursor.keys.first, let next = cursor[key] else {
              return nil
            }
            chainKeys.append(key)
            suffixReserve += key.count + 2

            if let nextOrdered = next as? OrderedDictionary<String, Any> {
              cursor = nextOrdered
              continue
            }

            current = next
            break
          }
          continue
        }
      }

      let normalizedScalar: Any? = {
        guard let some = current else { return nil }
        return unwrapOptional(some) ?? some
      }()

      if Utils.isNonNullishPrimitive(normalizedScalar) || normalizedScalar is Data {
        let path = materializePath()
        return
          "\(config.formatter.apply(path))=\(config.formatter.apply(describe(normalizedScalar, charset: config.charset)))"
      }

      return nil
    }
  }

  @inline(__always)
  internal static func keyState(from keys: [Any]) -> EncodeKeyState {
    switch keys.count {
    case 0:
      return .none
    case 1:
      return .single(keys[0])
    default:
      return .many(keys)
    }
  }

  internal static func filterIterableKeys(_ keys: [Any]) -> [Any] {
    keys.compactMap { key in
      if key is NSNull || key is Undefined { return nil }
      if isOptional(key) {
        guard let unwrapped = unwrapOptional(key) else { return nil }
        return (unwrapped is NSNull || unwrapped is Undefined) ? nil : unwrapped
      }
      return key
    }
  }

  internal static func resolveValue(from object: Any?, seqList: [Any]?, key: Any) -> (Any?, Bool) {
    if let seqList {
      guard let idx = key as? Int, idx >= 0, idx < seqList.count else {
        return (nil, true)
      }
      // An `[Any?]` cast to `[Any]` boxes `nil`; unbox it so it is null, not the text "nil".
      return (unwrapOptional(seqList[idx]), false)
    }

    switch object {
    case let od as OrderedDictionary<String, Any>:
      guard let keyString = key as? String else {
        return (nil, true)
      }
      guard let raw = od[keyString] else {
        return (nil, true)
      }
      // A `[String: Any?]` cast to `[String: Any]` boxes `nil`; unbox it to null.
      return (unwrapOptional(raw), false)

    case let dict as [String: Any]:
      guard let keyString = key as? String else {
        return (nil, true)
      }
      guard let raw = dict[keyString] else {
        return (nil, true)
      }
      return (unwrapOptional(raw), false)

    case let od as OrderedDictionary<AnyHashable, Any>:
      guard let hashable = key as? AnyHashable, let raw = od[hashable] else {
        return (nil, true)
      }
      return (unwrapOptional(raw), false)

    case let nd as NSDictionary:
      let value = nd[key]
      return (value, value == nil)

    default:
      return (nil, true)
    }
  }

  internal static func objectKeyState(
    for object: Any?,
    seqList: [Any]?,
    config: EncodeConfig,
    depth: Int
  ) -> EncodeKeyState {
    if let seqList {
      switch seqList.count {
      case 0:
        return .none
      case 1:
        return .single(0)
      default:
        if let sort = config.sort {
          let sortedIndices = (0..<seqList.count)
            .sorted { first, second in
              sort(String(first), String(second)) < 0
            }
          return .many(sortedIndices)
        }
        return .many(Array(0..<seqList.count))
      }
    }

    switch object {
    case let od as OrderedDictionary<String, Any>:
      switch od.count {
      case 0:
        return .none
      case 1:
        guard let firstKey = od.keys.first else { return .none }
        return .single(firstKey)
      default:
        var result = Array(od.keys)
        if config.sort == nil, depth > 0 {
          result = partitionPrimitiveKeysFirst(result, sortGroups: config.encoder != nil) { key in
            isContainer(od[key])
          }
        }

        if let sort = config.sort {
          result = result.sorted { first, second in sort(first, second) < 0 }
        }

        return .many(result.map { $0 })
      }

    case let dict as [String: Any]:
      switch dict.count {
      case 0:
        return .none
      case 1:
        guard let firstKey = dict.keys.first else { return .none }
        return .single(firstKey)
      default:
        var result: [String] = []
        result.reserveCapacity(dict.count)
        for (key, _) in dict {
          result.append(key)
        }

        if config.sort == nil, depth > 0, config.encoder != nil {
          result = partitionPrimitiveKeysFirst(result) { key in
            isContainer(dict[key])
          }
        }

        if let sort = config.sort {
          result = result.sorted { first, second in sort(first, second) < 0 }
        }

        return .many(result.map { $0 })
      }

    case let od as OrderedDictionary<AnyHashable, Any>:
      var keys = Array(od.keys)
      if config.sort == nil, depth > 0 {
        keys = partitionPrimitiveKeysFirst(keys, sortGroups: config.encoder != nil) { key in
          isContainer(od[key])
        }
      }

      // Sorters see the key itself, as for a plain dictionary. The lookup needs the
      // `AnyHashable`: an `Optional` key does not survive a trip through its `base`.
      if let sort = config.sort {
        keys.sort { first, second in sort(first.base, second.base) < 0 }
      }

      return keyState(from: keys)

    case let nd as NSDictionary:
      switch nd.count {
      case 0:
        return .none
      case 1:
        guard let key = nd.allKeys.first else { return .none }
        return .single(key)
      default:
        var result: [Any] = []
        result.reserveCapacity(nd.count)
        nd.forEach { key, _ in result.append(key) }

        if config.sort == nil, depth > 0 {
          if config.encoder != nil {
            result = partitionPrimitiveKeysFirst(result) { key in
              isContainer(nd[key])
            }
          } else {
            result.sort { String(describing: $0) < String(describing: $1) }
          }
        }

        if let sort = config.sort {
          result = result.sorted { first, second in sort(first, second) < 0 }
        }

        return keyState(from: result)
      }

    default:
      return .none
    }
  }

  private static func partitionPrimitiveKeysFirst<T>(
    _ keys: [T],
    sortGroups: Bool = true,
    isContainer: (T) -> Bool
  ) -> [T] {
    var primitive: [T] = []
    var containers: [T] = []
    primitive.reserveCapacity(keys.count)

    for key in keys {
      if isContainer(key) {
        containers.append(key)
      } else {
        primitive.append(key)
      }
    }

    if sortGroups {
      primitive.sort { String(describing: $0) < String(describing: $1) }
      containers.sort { String(describing: $0) < String(describing: $1) }
    }

    return primitive + containers
  }

  /// Unwraps an optional value, returning nil if the value is nil or an empty optional.
  @inline(__always)
  internal static func unwrapOptional(_ any: Any) -> Any? {
    if let optional = any as? _AnyOptional {
      return optional._wrappedAny
    }
    return any
  }

  /// Describes the value for encoding, handling nil and optional values.
  @inline(__always)
  internal static func describe(_ any: Any?, charset: String.Encoding) -> String {
    guard let any = any else { return "" }
    if isOptional(any), unwrapOptional(any) == nil { return "" }
    let materialized = unwrapOptional(any) ?? any
    if let data = materialized as? Data {
      return Utils.text(of: data, charset: charset)
    }
    return JsNumber.describe(materialized)
  }

  /// Checks if the value is a container (array, dictionary, etc.).
  @inline(__always)
  internal static func isContainer(_ value: Any?) -> Bool {
    if let value, Utils.isPlainValue(value) { return false }
    if value is [Any] || value is NSArray { return true }
    if value is [String: Any] || value is NSDictionary { return true }
    if let value, Utils.isOrderedDictionary(value) { return true }
    return false
  }

  @inline(__always)
  internal static func isOptional(_ value: Any) -> Bool {
    value is _AnyOptional
  }

  @inline(__always)
  internal static func iso8601() -> ISO8601DateFormatter {
    let key = "QsSwift.Encoder.iso8601"
    let dict = Thread.current.threadDictionary
    if let formatter = dict[key] as? ISO8601DateFormatter { return formatter }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    dict[key] = formatter
    return formatter
  }
}
