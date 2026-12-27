// swiftlint:disable file_length
import Foundation
import OrderedCollections

/// A helper object for encoding data into a query string format.
internal enum Encoder {
  // MARK: - Encode

  @usableFromInline
  static func encode(
    data: Any?,
    undefined: Bool,
    sideChannel: NSMapTable<AnyObject, AnyObject>,
    prefix: String? = nil,
    generateArrayPrefix: ListFormatGenerator? = nil,
    listFormat: ListFormat = .indices,
    commaRoundTrip: Bool = false,
    commaCompactNulls: Bool = false,
    allowEmptyLists: Bool = false,
    strictNullHandling: Bool = false,
    skipNulls: Bool = false,
    encodeDotInKeys: Bool = false,
    encoder: ValueEncoder? = nil,
    serializeDate: DateSerializer? = nil,
    sort: Sorter? = nil,
    filter: Filter? = nil,
    allowDots: Bool = false,
    format: Format = .rfc3986,
    formatter: Formatter? = nil,
    encodeValuesOnly: Bool = false,
    charset: String.Encoding = .utf8,
    addQueryPrefix: Bool = false,
    depth: Int = 0,
    maxDepth: Int = .max
  ) throws -> Any {
    // Kept for API compatibility: passed from Qs+Encode and direct tests that still exercise this signature.
    // Preserve until those call sites and iterative path-tracking expectations are updated in one refactor.
    _ = sideChannel

    let effectiveGenerator = generateArrayPrefix ?? listFormat.generator
    let rootConfig = EncodeConfig(
      generateArrayPrefix: effectiveGenerator,
      listFormat: listFormat,
      hasCustomGenerator: generateArrayPrefix != nil,
      commaRoundTrip: commaRoundTrip,
      commaCompactNulls: commaCompactNulls,
      allowEmptyLists: allowEmptyLists,
      strictNullHandling: strictNullHandling,
      skipNulls: skipNulls,
      encodeDotInKeys: encodeDotInKeys,
      encoder: encoder,
      serializeDate: serializeDate,
      sort: sort,
      filter: filter,
      allowDots: allowDots,
      format: format,
      formatter: formatter ?? format.formatter,
      encodeValuesOnly: encodeValuesOnly,
      charset: charset,
      maxDepth: maxDepth
    )

    let rootPrefix = prefix ?? (addQueryPrefix ? "?" : "")
    let rootIsContainer = isContainer(data)

    if maxDepth == .max,
      let fast = try encodeLinearChainIfEligible(
        data: data,
        undefined: undefined,
        prefix: rootPrefix,
        config: rootConfig
      )
    {
      return rootIsContainer ? [fast] : fast
    }

    var stack: [EncodeFrame] = [
      EncodeFrame(
        object: data,
        undefined: undefined,
        path: KeyPathNode.fromMaterialized(rootPrefix),
        config: rootConfig,
        depth: depth
      )
    ]

    var activeContainers = Set<ObjectIdentifier>()
    var lastResult: Any?
    var lastBracketKey: String?
    var lastBracketSegment = ""
    var lastDotKey: String?
    var lastDotSegment = ""

    @inline(__always)
    func bracketSegment(for encodedKey: String) -> String {
      // By bytes: `==` also accepts a canonically equivalent key, which is spelled differently.
      if let lastBracketKey, lastBracketKey.utf8.elementsEqual(encodedKey.utf8) {
        return lastBracketSegment
      }
      let segment = "[\(encodedKey)]"
      lastBracketKey = encodedKey
      lastBracketSegment = segment
      return segment
    }

    @inline(__always)
    func dotSegment(for encodedKey: String) -> String {
      if let lastDotKey, lastDotKey.utf8.elementsEqual(encodedKey.utf8) {
        return lastDotSegment
      }
      let segment = ".\(encodedKey)"
      lastDotKey = encodedKey
      lastDotSegment = segment
      return segment
    }

    func finishFrame(_ result: Any) {
      let completed = stack.removeLast()
      if let tracked = completed.trackedContainerID {
        activeContainers.remove(tracked)
      }
      lastResult = result
    }

    while let frame = stack.last {
      let config = frame.config

      switch frame.phase {
      case .start:
        if config.maxDepth != .max && frame.depth - depth > config.maxDepth {
          throw EncodeError.depthExceeded(maxDepth: config.maxDepth)
        }

        var obj = frame.object
        var pathText: String?

        func materializedPath() -> String {
          if let pathText {
            return pathText
          }
          let value = frame.path.materialize()
          pathText = value
          return value
        }

        if let containerID = containerIdentity(obj) {
          if activeContainers.contains(containerID) {
            throw EncodeError.cyclicObject
          }
          activeContainers.insert(containerID)
          frame.trackedContainerID = containerID
        }

        if let functionFilter = config.filter as? FunctionFilter {
          let transformed = functionFilter.function(materializedPath(), obj)
          // Intentional: filters may edit existing containers, but must not promote a primitive into a container.
          if isContainer(obj) {
            obj = transformed
          } else if transformed == nil || !isContainer(transformed) {
            obj = transformed
          }
        }

        if let date = obj as? Date {
          obj = config.serializeDate?(date) ?? iso8601().string(from: date)
        } else if config.isCommaListFormat, let iterable = obj as? [Any] {
          // Dates inside nested lists are serialized too (qs `serializeJoinedDates`).
          // The elements share one memo, whatever type `obj` has: `iterable` is already a copy,
          // so user code can only run inside `serializingDates`, which turns the memo off first.
          var memo = CommaList.DateMemo()
          obj = try iterable.map { element -> Any in
            try CommaList.serializingDates(
              element,
              depth: frame.depth - depth + 1,
              maxDepth: config.maxDepth,
              memo: &memo
            ) { date in
              config.serializeDate?(date) ?? iso8601().string(from: date)
            }
          }
        }

        if !frame.undefined && obj == nil {
          if config.strictNullHandling {
            if let enc = config.encoder, !config.encodeValuesOnly {
              finishFrame(
                config.formatter.apply(
                  enc(materializedPath(), nil, nil)
                )
              )
            } else {
              finishFrame(materializedPath())
            }
            continue
          }
          obj = ""
        }

        if config.skipNulls, obj is NSNull {
          finishFrame([Any]())
          continue
        }

        if obj is NSNull {
          if config.strictNullHandling {
            if let enc = config.encoder, !config.encodeValuesOnly {
              finishFrame(config.formatter.apply(enc(materializedPath(), nil, nil)))
            } else {
              finishFrame(config.formatter.apply(materializedPath()))
            }
          } else if let enc = config.encoder {
            let keyPart = config.encodeValuesOnly ? materializedPath() : enc(materializedPath(), nil, nil)
            let valPart = enc("", nil, nil)
            finishFrame("\(config.formatter.apply(keyPart))=\(config.formatter.apply(valPart))")
          } else {
            finishFrame("\(config.formatter.apply(materializedPath()))=")
          }
          continue
        }

        let normalizedScalar: Any? = {
          guard let some = obj else { return nil }
          return unwrapOptional(some) ?? some
        }()

        // An empty string, including a joined comma value, is present. Handle
        // nulls above so skipNulls cannot discard a real string.
        if normalizedScalar is String || Utils.isNonNullishPrimitive(normalizedScalar, skipNulls: config.skipNulls)
          || normalizedScalar is Data
        {
          if let enc = config.encoder {
            let keyPart = config.encodeValuesOnly ? materializedPath() : enc(materializedPath(), nil, nil)
            let valPart: String
            if let encoded = config.commaEncodedValue,
              let stringValue = normalizedScalar as? String,
              stringValue.utf8.elementsEqual(encoded.utf8)
            {
              valPart = encoded
            } else {
              valPart = enc(normalizedScalar, nil, nil)
            }
            finishFrame("\(config.formatter.apply(keyPart))=\(config.formatter.apply(valPart))")
          } else {
            finishFrame(
              "\(config.formatter.apply(materializedPath()))=\(config.formatter.apply(describe(normalizedScalar, charset: config.charset)))"
            )
          }
          continue
        }

        if frame.undefined {
          finishFrame([Any]())
          continue
        }

        var seqList = arrayize(obj)
        var commaEffectiveLength: Int?
        var nextKeyState: EncodeKeyState

        if config.isCommaListFormat, var elements = seqList {
          if config.commaCompactNulls {
            elements = elements.compactMap { element in
              if element is NSNull {
                return nil
              }
              if isOptional(element) {
                guard let unwrapped = unwrapOptional(element) else {
                  return nil
                }
                if unwrapped is NSNull {
                  return nil
                }
                return unwrapped
              }
              return element
            }
            seqList = elements
            obj = elements
          }

          commaEffectiveLength = elements.count

          // Each element is encoded on its own and joined with a literal `,`, so a `,` inside
          // an element is percent-encoded and the list round-trips (qs 6.17.2). The encoder
          // sees the element itself, not its text; a nested list is joined like JS `join`.
          if elements.isEmpty {
            nextKeyState = .single(["value": Undefined.instance])
          } else if elements.count == 1, isNullish(elements[0]) {
            nextKeyState = .single(["value": NSNull()])
          } else {
            let joined =
              elements.map { element -> String in
                // The usual elements need none of the casts below.
                if Utils.isSwiftScalar(element) {
                  if let enc = config.encoder { return enc(element, nil, nil) }
                  return element as? String ?? JsNumber.describe(element)
                }
                if isNullish(element) { return "" }
                let value = unwrapOptional(element) ?? element
                if let enc = config.encoder { return enc(value, nil, nil) }
                return CommaList.joined(value) { describeForComma($0, charset: config.charset) }
              }
              .joined(separator: ",")
            nextKeyState = .single(["value": joined])
          }
        } else if let iterableFilter = config.filter as? IterableFilter {
          // The filter names the keys, so they must be readable before any is looked up.
          if seqList == nil, let value = obj, let ordered = Utils.otherOrderedDictionary(value) {
            obj = ordered
          }
          nextKeyState = keyState(from: filterIterableKeys(iterableFilter.iterable))
        } else {
          if seqList == nil,
            let od = obj as? OrderedDictionary<AnyHashable, Any>,
            od.keys.contains(where: { $0 != $0 }),
            let ordered = Utils.otherOrderedDictionary(od)
          {
            obj = ordered
          }
          nextKeyState = objectKeyState(for: obj, seqList: seqList, config: config, depth: frame.depth)
          // No keys: perhaps an `OrderedDictionary` with other key or value types. It is read
          // through one form. Asking here costs non-empty plain dictionaries nothing.
          if case .none = nextKeyState, seqList == nil, let value = obj,
            let ordered = Utils.otherOrderedDictionary(value)
          {
            obj = ordered
            nextKeyState = objectKeyState(for: obj, seqList: nil, config: config, depth: frame.depth)
          }
        }

        // Each key segment encodes its own literal dots (the top-level key in `Qs.encode`,
        // nested keys below), so the structural `.` separators in the inherited path stay
        // plain (qs 6.17.1).
        let pathForChildren = frame.path
        let shouldAppendRoundTripMarker =
          config.isCommaListFormat
          && config.commaRoundTrip
          && seqList != nil
          && (commaEffectiveLength ?? seqList?.count) == 1
        let adjustedPath = shouldAppendRoundTripMarker ? pathForChildren.append("[]") : pathForChildren

        if config.allowEmptyLists, let seqList, seqList.isEmpty {
          // The key is encoded and formatted like any other key; the `[]` marker is not
          // (qs 6.17.1, #561).
          let path = adjustedPath.materialize()
          let keyPart: String
          if let enc = config.encoder, !config.encodeValuesOnly {
            keyPart = enc(path, nil, nil)
          } else {
            keyPart = path
          }
          finishFrame(config.formatter.apply(keyPart) + "[]")
          continue
        }

        frame.object = obj
        frame.keyState = nextKeyState
        frame.index = 0
        frame.seqList = seqList
        frame.commaEffectiveLength = commaEffectiveLength
        frame.adjustedPath = adjustedPath
        frame.phase = .iterate

      case .iterate:
        let key: Any
        switch frame.keyState {
        case .none:
          finishFrame(frame.values.asArray())
          continue
        case .single(let only):
          if frame.index > 0 {
            finishFrame(frame.values.asArray())
            continue
          }
          key = only
          frame.index = 1
        case .many(let keys):
          if frame.index >= keys.count {
            finishFrame(frame.values.asArray())
            continue
          }
          key = keys[frame.index]
          frame.index += 1
        }

        let value: Any?
        let valueUndefined: Bool

        if let keyDict = key as? [String: Any], let keyValue = keyDict["value"], !(keyValue is Undefined) {
          value = keyValue
          valueUndefined = false
        } else {
          (value, valueUndefined) = resolveValue(from: frame.object, seqList: frame.seqList, key: key)
        }

        if config.skipNulls && (value == nil || value is NSNull) {
          continue
        }

        let rawKey: String
        if let stringKey = key as? String {
          rawKey = stringKey
        } else if let number = JsNumber.string(for: key) {
          // Before the Int cast, which an integral floating-point NSNumber would also pass.
          rawKey = number
        } else if type(of: key) == AnyHashable.self,
          frame.object is OrderedDictionary<AnyHashable, Any>
        {
          // Before the Int cast, which would turn a `Bool` inside an `AnyHashable` into a number.
          rawKey = JsNumber.describe(key)
        } else if let intKey = key as? Int {
          rawKey = String(intKey)
        } else {
          rawKey = JsNumber.describe(key)
        }
        let encodedKey: String = {
          if config.allowDots && config.encodeDotInKeys {
            return rawKey.replacingLiteral(".", with: "%2E")
          }
          return rawKey
        }()

        let isCommaSentinel = (key as? [String: Any])?.keys.contains("value") == true
        guard let adjustedPath = frame.adjustedPath else {
          preconditionFailure(
            "Invariant violation: EncodeFrame.adjustedPath must be set before .iterate phase"
          )
        }

        let childPath: KeyPathNode
        if isCommaSentinel && config.isCommaListFormat {
          childPath = adjustedPath
        } else if frame.seqList != nil {
          if !config.hasCustomGenerator {
            switch config.listFormat {
            case .indices:
              childPath = adjustedPath.append(bracketSegment(for: encodedKey))
            case .brackets:
              childPath = adjustedPath.append("[]")
            case .repeatKey, .comma:
              childPath = adjustedPath
            }
          } else {
            childPath = KeyPathNode.fromMaterialized(
              config.generateArrayPrefix(adjustedPath.materialize(), encodedKey)
            )
          }
        } else if config.allowDots {
          childPath = adjustedPath.append(dotSegment(for: encodedKey))
        } else {
          childPath = adjustedPath.append(bracketSegment(for: encodedKey))
        }

        // A joined comma value is already encoded: with `encodeValuesOnly` nothing is encoded
        // again; otherwise only the key is, unless a filter replaces the value.
        let joinedComma = isCommaSentinel && config.isCommaListFormat && frame.seqList != nil
        var childConfig = config.withEncoder(joinedComma && config.encodeValuesOnly ? nil : config.encoder)
        if joinedComma, config.encoder != nil, !config.encodeValuesOnly {
          childConfig.commaEncodedValue = value as? String
        }

        frame.phase = .awaitChild
        stack.append(
          EncodeFrame(
            object: value,
            undefined: valueUndefined,
            path: childPath,
            config: childConfig,
            depth: frame.depth + 1
          )
        )

      case .awaitChild:
        if case .single = frame.keyState {
          if let encodedList = lastResult as? [Any] {
            finishFrame(encodedList)
          } else if let encoded = lastResult {
            finishFrame([encoded])
          } else {
            finishFrame([Any]())
          }
          continue
        }

        if let encodedList = lastResult as? [Any] {
          frame.values.append(contentsOf: encodedList)
        } else if let encoded = lastResult {
          frame.values.append(encoded)
        }
        frame.phase = .iterate
      }
    }

    return lastResult ?? [Any]()
  }

  /// Converts a value to an array if it is an array-like type.
  @inline(__always)
  private static func arrayize(_ value: Any?) -> [Any]? {
    if let array = value as? [Any] { return array }
    if let nsArray = value as? NSArray { return nsArray.map { $0 } }
    return nil
  }

  /// Describes a value for comma-separated encoding, handling nil and optional values.
  /// `nil`, a boxed `nil` or `NSNull`.
  @inline(__always)
  private static func isNullish(_ any: Any?) -> Bool {
    guard let any else { return true }
    if any is NSNull { return true }
    guard isOptional(any) else { return false }
    let unwrapped = unwrapOptional(any)
    return unwrapped == nil || unwrapped is NSNull
  }

  @inline(__always)
  private static func describeForComma(_ any: Any?, charset: String.Encoding) -> String {
    guard let any = any else { return "" }
    if any is NSNull { return "" }
    if isOptional(any), unwrapOptional(any) == nil { return "" }
    let materialized = unwrapOptional(any) ?? any
    if materialized is NSNull { return "" }
    if let data = materialized as? Data {
      return Utils.text(of: data, charset: charset)
    }
    return JsNumber.describe(materialized)
  }

  @inline(__always)
  private static func containerIdentity(_ value: Any?) -> ObjectIdentifier? {
    guard let value else { return nil }
    // Swift value containers bridge through transient Foundation wrappers whose
    // object identity is not stable. Track only class-backed containers.
    guard type(of: value) is AnyClass else { return nil }

    if let list = value as? NSArray {
      return ObjectIdentifier(list)
    }
    if let dict = value as? NSDictionary {
      return ObjectIdentifier(dict)
    }
    return nil
  }
}
