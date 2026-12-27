import Foundation
import OrderedCollections

// Marker used for cheap optional detection in the flat finalize hot path.
// This avoids `Mirror(reflecting:)` while still catching `Optional<Wrapped>` values behind `Any`.
private protocol _DecodeAnyOptional {}

extension Optional: _DecodeAnyOptional {}

extension Qs {
  /// A conservative threshold for scheduling the destruction of temporary deep graphs
  /// on the main thread (see `_decodeSyncCore` and `Utils.dropOnMainThread`).
  ///
  /// Rationale: some Apple Swift runtimes can recurse deeply while tearing down
  /// long single-key chains (e.g. `["p": ["p": ...]]`) which risks a `EXC_BAD_ACCESS`
  /// in a background thread. Handing the *final release* to the main thread avoids
  /// that destructor recursion in practice.
  internal static let MAIN_DROP_THRESHOLD = 1_200

  // MARK: - Public API (Sync)

  /// Decode a query `String` or a dictionary-like value into a `[String: Any]`.
  ///
  /// - Parameters:
  ///   - input: A query string, or a dictionary-shaped value (`[String: Any]`, `[String: Any?]`,
  ///            or `[AnyHashable: Any]`). Non-string keys are stringified.
  ///   - options: Decoder settings (limits, charset, list parsing rules, etc).
  ///
  /// - Returns: A plain `[String: Any]` (an unordered Swift dictionary; use `OrderedDictionary`
  ///   inputs with `Qs.encode` when output key order matters).
  ///
  /// - Throws:
  ///   - An `NSError(domain: DecodeError.errorDomain)` if `input` has an unsupported type.
  ///   - `DecodeError` on limit/depth violations when `strictDepth` / `throwOnLimitExceeded`
  ///     are enabled.
  ///
  /// - Performance:
  ///   - Uses an iterative “bridge to Any” to avoid deep recursion when materializing the result.
  ///   - For extremely deep graphs, `_decodeSyncCore` may schedule the destruction of a temporary
  ///     graph on the main thread as a safety valve (see notes in that method).
  public static func decode(
    _ input: Any?,
    options: DecodeOptions = .init()
  ) throws -> [String: Any] {
    try _decodeSyncCore(input, options: options)
  }

  // MARK: - Public API (Async)

  /// Asynchronous decode that runs the heavy work on a background queue and returns
  /// a `DecodedMap` wrapper (so the result is Sendable).
  ///
  /// Use this when decoding may be costly (large query strings, very deep nesting)
  /// and you don’t want to block the caller’s executor.
  ///
  /// - Parameters:
  ///   - input: Same as `decode(_:options:)`.
  ///   - options: Same as `decode(_:options:)`.
  ///   - qos: Dispatch QoS for the background work (defaults to `.userInitiated`).
  ///
  /// - Returns: A `DecodedMap` (Sendable wrapper around `[String: Any]`).
  ///
  /// - Threading:
  ///   - Work is dispatched to a global `DispatchQueue` with the given QoS.
  ///   - The continuation resumes on *that* queue; choose `decodeAsyncOnMain` if you need
  ///     the returned dictionary on the main actor.
  ///
  /// - Note:
  ///   We box the non-Sendable arguments (`Any?`, `DecodeOptions`) with `_UnsafeSendable`
  ///   to satisfy strict concurrency checks; the decode work itself is isolated to the
  ///   background queue.
  nonisolated public static func decodeAsync(
    _ input: Any?,
    options: DecodeOptions = .init(),
    qos: DispatchQoS.QoSClass = .userInitiated
  ) async throws -> DecodedMap {
    try await withCheckedThrowingContinuation { cont in
      let inputBox = _UnsafeSendable(input)
      let optionsBox = _UnsafeSendable(options)

      DispatchQueue.global(qos: qos)
        .async {
          do {
            let dict = try _decodeSyncCore(inputBox.value, options: optionsBox.value)
            cont.resume(returning: DecodedMap(dict))
          } catch {
            cont.resume(throwing: error)
          }
        }
    }
  }

  /// Internal async helper that accepts *boxed* arguments.
  ///
  /// This exists so `decodeAsyncOnMain` can box on the main actor and hand the safe,
  /// boxed payload across threads without tripping strict concurrency checks.
  nonisolated internal static func decodeAsyncBoxed(
    _ input: _UnsafeSendable<Any?>,
    options: _UnsafeSendable<DecodeOptions>,
    qos: _UnsafeSendable<DispatchQoS.QoSClass> = _UnsafeSendable(.userInitiated)
  ) async throws -> DecodedMap {
    try await withCheckedThrowingContinuation { cont in
      DispatchQueue.global(qos: qos.value)
        .async {
          do {
            let dict = try _decodeSyncCore(input.value, options: options.value)
            cont.resume(returning: DecodedMap(dict))
          } catch {
            cont.resume(throwing: error)
          }
        }
    }
  }

  // MARK: - Core implementation

  /// Shared synchronous implementation used by both sync and async front-doors.
  ///
  /// Pipeline:
  /// 1. Validate input type (string or dictionary-like).
  /// 2. Parse into an ordered key/value view (`OrderedDictionary`) honoring delimiter,
  ///    charset, sentinel, parameter limits, and `allowDots`/`decodeDotInKeys`.
  /// 3. Merge parsed key paths into a single `[String: Any]` while preserving insertion order
  ///    semantics, respecting list format and duplicate handling.
  /// 4. Compact only when an `Undefined` is present (to avoid unnecessary work).
  /// 5. Perform an *iterative* deep bridge of `[String: Any?]` → `[String: Any]` to avoid recursion.
  /// 6. If the temporary optional graph is *very* deep (heuristically), schedule its destruction
  ///    on the main thread (`Utils.dropOnMainThread`) to sidestep destructor recursion in libswift.
  ///
  /// - Parameters:
  ///   - input: See `decode`.
  ///   - options: See `decode`.
  ///
  /// - Returns: A fully bridged `[String: Any]` ready for use by callers.
  ///
  /// - Throws: Same errors as `decode`.
  ///
  /// - Safety valve:
  ///   The “main-thread drop” is only about where ARC performs the *final release* of the temporary
  ///   intermediate graph (`[String: Any?]`). The returned value is fully bridged and independent.
  @usableFromInline
  internal static func _decodeSyncCore(
    _ input: Any?,
    options: DecodeOptions = .init()
  ) throws -> [String: Any] {
    try options.validate()

    // Type check (match Kotlin behavior)
    guard
      input == nil
        || input is String
        || input is [String: Any]
        || input is [String: Any?]
        || input is [AnyHashable: Any]
    else {
      throw NSError(
        domain: DecodeError.errorDomain,
        code: 1,  // preserve legacy code for unsupported type
        userInfo: [
          NSLocalizedDescriptionKey: "The input must be a String or a Map<String, Any?>"
        ]
      )
    }

    // Early outs for empty
    if input == nil { return [:] }
    if let string = input as? String, string.isEmpty { return [:] }
    if let mapAnyHashable = input as? [AnyHashable: Any], mapAnyHashable.isEmpty { return [:] }
    if let mapStringAny = input as? [String: Any], mapStringAny.isEmpty { return [:] }
    if let mapStringOptionalAny = input as? [String: Any?], mapStringOptionalAny.isEmpty { return [:] }

    if let string = input as? String,
      let fastFlat = try QsSwift.Decoder.decodeFlatQueryStringFast(string, options: options)
    {
      return finalizeFlatDecodedObject(fastFlat, options: options, dropDepth: options.depth)
    }

    // Build an ordered key/value view of the input. Values are the decoder's own containers
    // (`DecodeList` / `DecodeMap`) or scalars; see `DecodeInput`.
    let tmp: OrderedDictionary<String, Any> = try {
      switch input {
      case let string as String:
        return try QsSwift.Decoder.parseQueryStringNodes(string, options: options)

      case let mapStringOptionalAny as [String: Any?]:
        return OrderedDictionary(
          uniqueKeysWithValues: mapStringOptionalAny.map { ($0.key, DecodeInput.value(from: $0.value)) }
        )

      case let mapStringAny as [String: Any]:
        return OrderedDictionary(
          uniqueKeysWithValues: mapStringAny.map { ($0.key, DecodeInput.value(from: $0.value)) }
        )

      case let mapAnyHashable as [AnyHashable: Any]:
        // Deterministic collision policy:
        // If distinct AnyHashable keys stringify to the same String,
        // prefer values coming from String keys over non-String keys.
        var od: OrderedDictionary<String, Any> = [:]
        var rank: [String: Int] = [:]  // higher rank wins: String=2, non-String=1

        for (key, value) in mapAnyHashable {
          let stringKey = String(describing: key)
          let keyTypeRank = (key is String) ? 2 : 1
          if let old = rank[stringKey] {
            if keyTypeRank >= old {  // String beats non-String; ties keep later value
              od[stringKey] = value
              rank[stringKey] = keyTypeRank
            }
          } else {
            od[stringKey] = value
            rank[stringKey] = keyTypeRank
          }
        }
        return od.mapValues { DecodeInput.value(from: $0) }

      default:
        return [:]
      }
    }()

    let decodeFromString = (input is String)
    let structuredScan: StructuredKeyScan = {
      guard decodeFromString else { return .empty }
      return QsSwift.Decoder.scanStructuredKeys(tmp, options: options)
    }()

    let root = DecodeMap(minimumCapacity: tmp.count)
    // Releases a partially merged graph iteratively if a limit error unwinds us.
    defer {
      DecodeFinalizer.dismantle(root)
      for value in tmp.values { DecodeFinalizer.dismantle(value) }
    }

    func processEntry(_ key: String, _ value: Any) throws {
      if key.isEmpty { return }

      // A key without structure is stored as-is (merged with an earlier value under the
      // same name), exactly as parsing it into `{key: value}` and merging would.
      if decodeFromString
        && !structuredScan.containsStructuredKey(key)
        && !structuredScan.containsStructuredRoot(key)
      {
        if let existing = root[key] {
          root.set(try DecodeMerge.merge(existing, value, options: options), for: key)
        } else {
          root.set(value, for: key)
        }
        return
      }

      guard
        let parsed = try QsSwift.Decoder.parseKeysNode(
          givenKey: key,
          value: value,
          options: options,
          valuesParsed: decodeFromString
        )
      else { return }

      // Merging a fragment into a map always merges in place.
      _ = try DecodeMerge.merge(root, parsed, options: options)
    }

    // JavaScript enumerates canonical array-index keys (`0 ..< 2^32 - 1`) in ascending numeric
    // order before all other keys, matching `Object.keys(tempObj)` in Node `qs` and
    // `DecodeMap.orderedKeys`. Keep the common non-indexed path allocation-free.
    var indexedKeys: [(Int64, String)] = []
    for key in tmp.keys {
      if let index = DecodeKeys.arrayIndex(key) {
        indexedKeys.append((index, key))
      }
    }
    if indexedKeys.isEmpty {
      for (key, value) in tmp {
        try processEntry(key, value)
      }
    } else {
      if indexedKeys.count > 1 {
        indexedKeys.sort { $0.0 < $1.0 }
      }
      for (_, key) in indexedKeys {
        if let value = tmp[key] {
          try processEntry(key, value)
        }
      }
      for (key, value) in tmp where DecodeKeys.arrayIndex(key) == nil {
        try processEntry(key, value)
      }
    }

    return try DecodeFinalizer.finalize(
      root,
      allowSparseLists: options.allowSparseLists,
      listLimit: options.listLimit
    )
  }

  @usableFromInline
  internal static func finalizeFlatDecodedObject(
    _ object: [String: Any],
    options: DecodeOptions,
    dropDepth: Int
  ) -> [String: Any] {
    if canSkipFinalizeForFlatObject(object) {
      return object
    }
    return finalizeDecodedObject(object, options: options, dropDepth: dropDepth)
  }

  @inline(__always)
  private static func canSkipFinalizeForFlatObject(_ object: [String: Any]) -> Bool {
    if object.isEmpty { return true }

    var stack: [Any] = []
    stack.reserveCapacity(object.count)
    stack.append(contentsOf: object.values)

    while let node = stack.popLast() {
      if node is Undefined || node is _DecodeAnyOptional { return false }

      if let arr = node as? [Any] {
        stack.append(contentsOf: arr)
        continue
      }

      if let dict = node as? [String: Any] {
        stack.append(contentsOf: dict.values)
        continue
      }

      if node is [AnyHashable: Any] { return false }
      if node is [AnyHashable: Any?] { return false }
    }

    return true
  }

  @usableFromInline
  internal static func finalizeDecodedObject(
    _ object: [String: Any],
    options: DecodeOptions,
    dropDepth: Int
  ) -> [String: Any] {
    // Work on optionals for Utils.compact
    var tmpOpt: [String: Any?] = object.mapValues { $0 }

    // Only compact if we actually saw Undefined anywhere
    let compactedOpt: [String: Any?] = {
      if Utils.containsUndefined(tmpOpt) {
        return Utils.compact(&tmpOpt, allowSparseLists: options.allowSparseLists)
      } else {
        return tmpOpt
      }
    }()

    // Iterative deep-bridge to avoid recursion in Swift runtime
    let bridgedAny = Utils.deepBridgeToAnyIterative(compactedOpt)
    guard let bridged = bridgedAny as? [String: Any] else {
      assertionFailure("Bridge did not return [String: Any], got \(type(of: bridgedAny))")
      return [:]
    }

    // Heuristic: schedule temp graph drop on main to avoid deep destructor recursion
    if dropDepth >= MAIN_DROP_THRESHOLD
      || Utils.needsMainDrop(compactedOpt, threshold: MAIN_DROP_THRESHOLD)
    {
      Utils.dropOnMainThread(compactedOpt)
    }

    return bridged
  }
}
