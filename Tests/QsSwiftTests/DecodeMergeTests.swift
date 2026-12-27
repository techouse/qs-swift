import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Regression tests for the decoder's merge engine (`DecodeMerge` on `DecodeList` / `DecodeMap`).
struct DecodeMergeTests {
  /// Scoped synchronous holder isolating non-`Sendable` test fixtures captured by `@Sendable`
  /// decoder closures inside single-threaded tests (avoids Swift 5.10 strict-concurrency warnings).
  private struct UncheckedTestBox<Value>: @unchecked Sendable {
    let value: Value
  }

  @Test("decode - object input containing itself is cut at the back-reference")
  func cyclicFoundationInputIsCut() throws {
    // Accessor-backed cycle: runs on every platform.
    try assertCyclicInputIsCut(SelfReferencingDictionary.make(["name": "x"]))

    #if !os(Linux)
      // A stored cycle cannot be read on Linux: corelibs-foundation bridges the value it reads
      // and recurses into the same container (see SelfReferencingFoundation.swift).
      let cyclic = NSMutableDictionary()
      cyclic["name"] = "x"
      cyclic["self"] = cyclic
      defer { cyclic.removeAllObjects() }
      try assertCyclicInputIsCut(cyclic)
    #endif
  }

  private func assertCyclicInputIsCut(_ cyclic: NSDictionary) throws {
    #expect((cyclic.object(forKey: "self") as AnyObject?) === cyclic)
    let decoded = try Qs.decode(["a": cyclic, "a[extra]": "y"])
    let a = try #require(decoded["a"] as? [String: Any])
    #expect(a["name"] as? String == "x")
    #expect(a["self"] is NSNull)
    #expect(a["extra"] as? String == "y")
  }

  @Test("decode - an undefined decoder result is no value to merge")
  func undefinedDecoderResultIsNoValue() throws {
    // qs 6.17.2 `utils.merge`: `undefined` leaves the target as it is, while an `undefined`
    // target is a value that `compact` removes after the merge. Expected values from Node qs 6.17.2.
    let options = DecodeOptions(decoder: { value, charset, kind in
      if kind == .value, value == "U" { return Undefined.instance }
      return Utils.decode(value, charset: charset ?? .utf8)
    })
    #expect(deepEqual(try Qs.decode("a=x&[a]=U", options: options), ["a": "x"]))
    #expect(deepEqual(try Qs.decode("a[b]=x&a.b=U", options: options.copy(allowDots: true)), ["a": ["b": "x"]]))
    #expect(deepEqual(try Qs.decode("[a]=U&a=x", options: options), ["a": ["x"]]))
  }

  @Test("decode - an opaque value at a taken list index merges with the value there")
  func opaqueValueAtTakenListIndex() throws {
    // A Date is a value, not a container, so the pair at index 0 is collected into a list
    // instead of the opaque value being merged into (or appended after) the other one.
    // Expected values from Node qs 6.17.2 with a decoder returning `Date` objects.
    let first = Date(timeIntervalSince1970: 0)
    let second = Date(timeIntervalSince1970: 86_400)
    let options = DecodeOptions(decoder: { value, charset, kind in
      if kind == .value, value == "D1" { return first }
      if kind == .value, value == "D2" { return second }
      return Utils.decode(value, charset: charset ?? .utf8)
    })

    let mapThenDate = try #require(try Qs.decode("a[0][b]=1&a[0]=D1", options: options)["a"] as? [Any])
    #expect(mapThenDate.count == 1)
    let mapThenDatePair = try #require(mapThenDate.first as? [Any])
    #expect(mapThenDatePair.count == 2)
    #expect(deepEqual(mapThenDatePair[0], ["b": "1"]))
    #expect(mapThenDatePair[1] as? Date == first)

    let dateThenMap = try #require(try Qs.decode("a[0]=D1&a[0][b]=1", options: options)["a"] as? [Any])
    #expect(dateThenMap.count == 1)
    let dateThenMapPair = try #require(dateThenMap.first as? [Any])
    #expect(dateThenMapPair.count == 2)
    #expect(dateThenMapPair[0] as? Date == first)
    #expect(deepEqual(dateThenMapPair[1], ["b": "1"]))

    let twoDates = try #require(try Qs.decode("a[0]=D1&[a][0]=D2", options: options)["a"] as? [Any])
    #expect(twoDates.count == 1)
    #expect(twoDates.first as? [Date] == [first, second])
  }

  @Test("decode - object input is not mutated by merging")
  func objectInputIsNotMutated() throws {
    let list = NSMutableArray(array: ["b"])
    let nested = NSMutableDictionary(dictionary: ["c": "d"])
    let decoded = try Qs.decode(["a": list, "a[]": "x", "m": nested, "m[e]": "f"])

    // `[String: Any]` input is unordered, so either key may be merged first.
    #expect((decoded["a"] as? [String]).map(Set.init) == ["b", "x"])
    let m = try #require(decoded["m"] as? [String: Any])
    #expect(m["c"] as? String == "d")
    #expect(m["e"] as? String == "f")

    #expect(list.count == 1)
    #expect(list[0] as? String == "b")
    #expect(nested.count == 1)
    #expect(nested["e"] == nil)
  }

  @Test("decode - merging two deep key paths on a worker thread does not overflow its stack")
  func deepSharedPathOnWorkerThread() async throws {
    let depth = Qs.MAIN_DROP_THRESHOLD
    let path = String(repeating: "[p]", count: depth)
    let query = "root\(path)[left]=1&root\(path)[right]=2"

    let decoded = try await withCheckedThrowingContinuation { continuation in
      let thread = Thread {
        do {
          let value = try Qs.decode(query, options: .init(depth: depth + 2))
          continuation.resume(returning: DecodedMap(value))
        } catch {
          continuation.resume(throwing: error)
        }
      }
      thread.stackSize = 512 * 1024
      thread.start()
    }

    var node: Any? = decoded.value["root"]
    for _ in 0..<depth {
      node = (node as? [String: Any])?["p"]
    }
    let leaf = try #require(node as? [String: Any])
    #expect(leaf["left"] as? String == "1")
    #expect(leaf["right"] as? String == "2")
  }

  @Test("decode - an overflowed list seeds its next index from the keys the target already holds")
  func overflowAppendFollowsHighestIndex() throws {
    // The comma-free duplicates overflow at listLimit 1 ({0: v5, 1: v7}) and merge into the
    // earlier "a[2]" map; qs 6.17.1 continues after index 2, so "[a]x" (stored as "a") lands
    // at 3 and v1 survives. (qs 6.16.0 reused index 2 and dropped v1.)
    let decoded = try Qs.decode(
      "a[2]=v1&a=v5&a=v7&[a]x=v9",
      options: .init(listLimit: 1, parseLists: false)
    )
    let a = try #require(decoded["a"] as? [String: Any])
    #expect(a.count == 4)
    #expect(a["0"] as? String == "v5")
    #expect(a["1"] as? String == "v7")
    #expect(a["2"] as? String == "v1")
    #expect(a["3"] as? String == "v9")
  }

  @Test("decode - a cyclic container returned by a custom key decoder is cut instead of crashing")
  func cyclicContainerFromKeyDecoderIsCut() throws {
    // Accessor-backed cycles run on every platform (including Linux).
    try assertCyclicKeyDecoderTerminates(
      SelfReferencingDictionary.make(["name": "x"]),
      expecting: ["name", "\(NSNull())"]
    )
    try assertCyclicKeyDecoderTerminates(
      SelfReferencingArray.make(["item"]),
      expecting: ["item", "\(NSNull())"]
    )

    // Non-cyclic Foundation containers keep their exact original description.
    let expectedPlainDict = String(describing: NSDictionary(dictionary: ["k": "v"]))
    let plainDictOpts = DecodeOptions(decoder: { str, _, kind in
      if kind == .key { return NSDictionary(dictionary: ["k": "v"]) }
      return str
    })
    #expect(plainDictOpts.decodeKey("a") == expectedPlainDict)

    let expectedPlainArray = String(describing: NSArray(array: ["one", "two"]))
    let plainArrayOpts = DecodeOptions(decoder: { str, _, kind in
      if kind == .key { return NSArray(array: ["one", "two"]) }
      return str
    })
    #expect(plainArrayOpts.decodeKey("a") == expectedPlainArray)

    // Stored Foundation cycles run on both Apple platforms and Linux.
    let cyclicDict = NSMutableDictionary()
    cyclicDict["self"] = cyclicDict
    defer { cyclicDict.removeAllObjects() }
    try assertCyclicKeyDecoderTerminates(cyclicDict, expecting: ["self", "\(NSNull())"])

    // Boxed optional wrapping a cyclic Foundation container is also cut instead of crashing.
    try assertCyclicKeyDecoderTerminates(
      Optional<NSMutableDictionary>.some(cyclicDict) as Any,
      expecting: ["self", "\(NSNull())"]
    )

    let cyclicArray = NSMutableArray()
    cyclicArray.add(cyclicArray)
    defer { cyclicArray.removeAllObjects() }
    try assertCyclicKeyDecoderTerminates(cyclicArray, expecting: ["\(NSNull())"])

    let mutualDict = NSMutableDictionary()
    let mutualArray = NSMutableArray()
    mutualDict["arr"] = mutualArray
    mutualArray.add(mutualDict)
    defer {
      mutualDict.removeAllObjects()
      mutualArray.removeAllObjects()
    }
    try assertCyclicKeyDecoderTerminates(mutualDict, expecting: ["arr", "\(NSNull())"])

    // Legacy decoder also goes through decodeKey and must not crash on cyclic containers.
    let legacyCycleBox = UncheckedTestBox(value: cyclicDict)
    let legacyOpts = DecodeOptions(legacyDecoder: { _, _ in legacyCycleBox.value })
    let legacyKey = try #require(legacyOpts.decodeKey("a"))
    #expect(legacyKey.contains("\(NSNull())"))
    let legacyDecoded = try Qs.decode("a=1", options: legacyOpts)
    #expect(legacyDecoded.count == 1)
  }

  private func assertCyclicKeyDecoderTerminates(
    _ container: Any,
    expecting fragments: [String]
  ) throws {
    let cycleBox = UncheckedTestBox(value: container)
    let configs: [DecodeOptions] = [
      DecodeOptions(decoder: { str, charset, kind in
        if kind == .key { return cycleBox.value }
        return Utils.decode(str, charset: charset ?? .utf8)
      }),
      DecodeOptions(
        decoder: { str, charset, kind in
          if kind == .key { return cycleBox.value }
          return Utils.decode(str, charset: charset ?? .isoLatin1)
        },
        charset: .isoLatin1,
        interpretNumericEntities: true
      ),
    ]

    for options in configs {
      let keyText = try #require(options.decodeKey("a"))
      for fragment in fragments {
        #expect(keyText.contains(fragment), "keyText=\(keyText) missing \(fragment)")
      }

      let decoded = try Qs.decode("a=%26%2365%3B", options: options)
      #expect(!decoded.isEmpty)
      let expectedLeaf = options.interpretNumericEntities ? "A" : "&#65;"
      var cursor: Any? = decoded.values.first
      while let nested = cursor as? [String: Any] {
        cursor = nested.values.first
      }
      #expect(cursor as? String == expectedLeaf)
    }
  }

  @Test("decode - boxed optionals and NSString returned by key decoders keep String(describing:) semantics")
  func boxedOptionalAndNSStringKeyDecoderSemantics() throws {
    let boxedEmpty: Any = Optional<String>.some("") as Any
    let boxedNonEmpty: Any = Optional<String>.some("abc") as Any
    let doublyWrapped: Any = Optional<Optional<String>>.some(.some("hi")) as Any
    let boxedNone: Any = Optional<String>.none as Any

    let expectedBoxedEmpty = String(describing: boxedEmpty)
    let expectedBoxedNonEmpty = String(describing: boxedNonEmpty)
    let expectedDoublyWrapped = String(describing: doublyWrapped)
    let expectedBoxedNone = String(describing: boxedNone)
    let expectedBoxedNSString = String(
      describing: Optional<NSString>.some(NSString(string: "abc")) as Any
    )
    let expectedPlainNSString = String(describing: NSString(string: "abc") as Any)

    #expect(expectedBoxedEmpty == "Optional(\"\")")
    #expect(expectedBoxedNonEmpty == "Optional(\"abc\")")
    #expect(expectedDoublyWrapped == "Optional(Optional(\"hi\"))")
    #expect(expectedBoxedNone == "nil")

    // ScalarDecoder (decoder:)
    let boxedEmptyOpts = DecodeOptions(decoder: { token, _, kind in
      if kind == .key { return Optional<String>.some("") as Any }
      return token
    })
    #expect(boxedEmptyOpts.decodeKey("a") == expectedBoxedEmpty)
    let endToEnd = try Qs.decode("a=1&b=2", options: boxedEmptyOpts)
    #expect(endToEnd[expectedBoxedEmpty] as? [String] == ["1", "2"])

    let boxedNonEmptyOpts = DecodeOptions(decoder: { _, _, _ in
      Optional<String>.some("abc") as Any
    })
    #expect(boxedNonEmptyOpts.decodeKey("a") == expectedBoxedNonEmpty)

    let doublyWrappedOpts = DecodeOptions(decoder: { _, _, _ in
      Optional<Optional<String>>.some(.some("hi")) as Any
    })
    #expect(doublyWrappedOpts.decodeKey("a") == expectedDoublyWrapped)

    let boxedNSStringOpts = DecodeOptions(decoder: { _, _, _ in
      Optional<NSString>.some(NSString(string: "abc")) as Any
    })
    #expect(boxedNSStringOpts.decodeKey("a") == expectedBoxedNSString)

    let plainNSStringOpts = DecodeOptions(decoder: { _, _, _ in
      NSString(string: "abc")
    })
    #expect(plainNSStringOpts.decodeKey("a") == expectedPlainNSString)

    let boxedNoneOpts = DecodeOptions(decoder: { _, _, _ in
      Optional<String>.none as Any
    })
    #expect(boxedNoneOpts.decodeKey("a") == expectedBoxedNone)

    let actualNilOpts = DecodeOptions(decoder: { _, _, _ in nil })
    #expect(actualNilOpts.decodeKey("a") == nil)

    // LegacyDecoder (legacyDecoder:) — inferred closure type, no deprecated typealias.
    let legacyBoxedEmptyOpts = DecodeOptions(legacyDecoder: { _, _ in
      Optional<String>.some("") as Any
    })
    #expect(legacyBoxedEmptyOpts.decodeKey("a") == expectedBoxedEmpty)
    let legacyEndToEnd = try Qs.decode("a=1&b=2", options: legacyBoxedEmptyOpts)
    #expect(legacyEndToEnd[expectedBoxedEmpty] as? [String] == ["1", "2"])

    let legacyBoxedNonEmptyOpts = DecodeOptions(legacyDecoder: { _, _ in
      Optional<String>.some("abc") as Any
    })
    #expect(legacyBoxedNonEmptyOpts.decodeKey("a") == expectedBoxedNonEmpty)

    let legacyDoublyWrappedOpts = DecodeOptions(legacyDecoder: { _, _ in
      Optional<Optional<String>>.some(.some("hi")) as Any
    })
    #expect(legacyDoublyWrappedOpts.decodeKey("a") == expectedDoublyWrapped)

    let legacyBoxedNSStringOpts = DecodeOptions(legacyDecoder: { _, _ in
      Optional<NSString>.some(NSString(string: "abc")) as Any
    })
    #expect(legacyBoxedNSStringOpts.decodeKey("a") == expectedBoxedNSString)

    let legacyPlainNSStringOpts = DecodeOptions(legacyDecoder: { _, _ in
      NSString(string: "abc")
    })
    #expect(legacyPlainNSStringOpts.decodeKey("a") == expectedPlainNSString)
  }

  @Test("decode - non-cyclic custom dictionary key description is invoked only once")
  func nonCyclicCustomDictionaryKeyDescribedOnce() {
    final class CountingKey: Hashable, CustomStringConvertible, @unchecked Sendable {
      static func == (lhs: CountingKey, rhs: CountingKey) -> Bool { lhs === rhs }
      func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
      private(set) var calls = 0
      var description: String {
        calls += 1
        return "k\(calls)"
      }
    }

    let key = CountingKey()
    let options = DecodeOptions(decoder: { _, _, _ in [key: 1] })
    #expect(options.decodeKey("x") == "[k1: 1]")
    #expect(key.calls == 1)

    let anyHashableKey = CountingKey()
    let anyHashableOptions = DecodeOptions(decoder: { _, _, _ in
      [AnyHashable(anyHashableKey): 1] as [AnyHashable: Any]
    })
    #expect(anyHashableOptions.decodeKey("x") == "[AnyHashable(k1): 1]")
    #expect(anyHashableKey.calls == 1)

    let orderedKey = CountingKey()
    let orderedOptions = DecodeOptions(decoder: { _, _, _ in
      OrderedDictionary<CountingKey, Int>(uniqueKeysWithValues: [(orderedKey, 1)])
    })
    #expect(orderedOptions.decodeKey("x") == "[k1: 1]")
    #expect(orderedKey.calls == 1)
  }

  @Test("decode - shared non-cyclic Foundation DAG is not treated as a cycle by decodeKey")
  func sharedNonCyclicFoundationDAGNotCut() {
    let options = DecodeOptions(decoder: { _, _, _ in
      let leaf = NSMutableDictionary(dictionary: ["x": "1"])
      return [leaf, leaf] as [Any]
    })
    let leaf = NSMutableDictionary(dictionary: ["x": "1"])
    let expected = String(describing: [leaf, leaf] as [Any])
    let actual = options.decodeKey("k")
    #expect(actual == expected)
    #expect(actual?.contains("\(NSNull())") == false)
  }

  @Test("decode - cyclic dictionary keys, sets, and wrappers are cut without crashing")
  func cyclicKeysSetsAndWrappersFromKeyDecoderAreCut() throws {
    let cyclicArray = NSMutableArray()
    cyclicArray.add(cyclicArray)
    let cyclicDict = NSMutableDictionary()
    cyclicDict["self"] = cyclicDict
    let foundationArrayKey = NSMutableDictionary()
    foundationArrayKey.setObject(1, forKey: cyclicArray)
    let foundationDictKey = NSMutableDictionary()
    foundationDictKey.setObject(1, forKey: cyclicDict)
    let nestedSet = NSMutableDictionary()
    nestedSet["s"] = NSSet(object: cyclicArray)
    defer {
      nestedSet.removeAllObjects()
      foundationDictKey.removeAllObjects()
      foundationArrayKey.removeAllObjects()
      cyclicDict.removeAllObjects()
      cyclicArray.removeAllObjects()
    }

    let cases: [(String, Any, [String])] = [
      ("keyA", [cyclicArray: 1], ["\(NSNull())", "1"]),
      ("keyD", [cyclicDict: 1], ["self", "\(NSNull())", "1"]),
      ("ordered", OrderedDictionary(uniqueKeysWithValues: [(cyclicArray, 1)]), ["\(NSNull())", "1"]),
      ("foundationA", foundationArrayKey, ["\(NSNull())", "1"]),
      ("foundationD", foundationDictKey, ["self", "\(NSNull())", "1"]),
      ("both", [cyclicArray: cyclicDict], ["self", "\(NSNull())"]),
      ("set", NSSet(object: cyclicArray), ["\(NSNull())"]),
      ("swiftSet", Set([cyclicArray]), ["\(NSNull())"]),
      ("nestedSet", nestedSet, ["s", "\(NSNull())"]),
    ]

    for (_, fixture, fragments) in cases {
      try assertCyclicKeyDecoderTerminates(fixture, expecting: fragments)
    }

    // Legacy decoder with a cyclic dictionary key also terminates safely.
    let legacyKeyBox = UncheckedTestBox(value: [cyclicArray: 1])
    let legacyOpts = DecodeOptions(legacyDecoder: { _, _ in legacyKeyBox.value })
    let legacyKey = try #require(legacyOpts.decodeKey("a"))
    #expect(legacyKey.contains("\(NSNull())"))
    #expect(try Qs.decode("a=1", options: legacyOpts).count == 1)

    #if canImport(ObjectiveC)
      // Darwin supports direct construction and inspection of NSOrderedSet containing a cycle,
      // including wrapped inside AnyHashable (which does not bridge NSOrderedSet).
      let cyclicOrderedSet = NSOrderedSet(object: cyclicDict)
      try assertCyclicKeyDecoderTerminates(cyclicOrderedSet, expecting: ["self", "\(NSNull())"])
      try assertCyclicKeyDecoderTerminates(
        AnyHashable(cyclicOrderedSet),
        expecting: ["self", "\(NSNull())"]
      )
      try assertCyclicKeyDecoderTerminates(
        [AnyHashable(cyclicOrderedSet): 1] as [AnyHashable: Any],
        expecting: ["self", "\(NSNull())", "1"]
      )
      try assertCyclicKeyDecoderTerminates(
        ["a": AnyHashable(cyclicOrderedSet)],
        expecting: ["a", "self", "\(NSNull())"]
      )
    #else
      // Linux constructs AnyHashable around stored Foundation cycles without trapping.
      try assertCyclicKeyDecoderTerminates(AnyHashable(cyclicDict), expecting: ["self", "\(NSNull())"])
      try assertCyclicKeyDecoderTerminates(
        [AnyHashable(cyclicArray): 1] as [AnyHashable: Any],
        expecting: ["\(NSNull())", "1"]
      )
      try assertCyclicKeyDecoderTerminates(
        ["a": AnyHashable(cyclicArray)],
        expecting: ["a", "\(NSNull())"]
      )
    #endif

    // Mutated NSOrderedSet member stress case: cut on Darwin, fail-closed finite placeholder on Linux.
    let mutElem = NSMutableArray(array: [NSNull()])
    let mutatedOrderedSet = NSOrderedSet(object: mutElem)
    mutElem.replaceObject(at: 0, with: mutElem)
    defer { mutElem.removeAllObjects() }
    let orderedSetBox = UncheckedTestBox(value: mutatedOrderedSet)
    let orderedSetOpts = DecodeOptions(decoder: { _, _, _ in orderedSetBox.value })
    let orderedSetKey = try #require(orderedSetOpts.decodeKey("k"))
    #expect(!orderedSetKey.isEmpty)
    #if canImport(ObjectiveC)
      #expect(orderedSetKey.contains("\(NSNull())"))
    #else
      #expect(orderedSetKey.contains("NSOrderedSet"))
    #endif
  }

  @Test("decode - NSCountedSet holding cyclic and acyclic containers terminates safely in decodeKey")
  func countedSetFromKeyDecoderIsCut() throws {
    let cyclicArray = NSMutableArray()
    cyclicArray.add(cyclicArray)
    let countedSet = NSCountedSet()
    countedSet.add(cyclicArray)
    defer {
      countedSet.removeAllObjects()
      cyclicArray.removeAllObjects()
    }

    // Direct, nested-value, and formatting-isolated (`[countedSet, cyclicArray]`) orders.
    try assertCyclicKeyDecoderTerminates(countedSet, expecting: ["\(NSNull())"])
    try assertCyclicKeyDecoderTerminates(["s": countedSet], expecting: ["s", "\(NSNull())"])
    try assertCyclicKeyDecoderTerminates([countedSet, cyclicArray] as [Any], expecting: ["\(NSNull())"])

    // Legacy decoder returning NSCountedSet with a cyclic member.
    let legacyBox = UncheckedTestBox(value: countedSet)
    let legacyOpts = DecodeOptions(legacyDecoder: { _, _ in legacyBox.value })
    let legacyKey = try #require(legacyOpts.decodeKey("x"))
    #expect(legacyKey.contains("\(NSNull())"))
    #expect(try Qs.decode("a=1", options: legacyOpts).count == 1)

    // Repeated non-cyclic membership alongside a cyclic member.
    let mixedCountedSet = NSCountedSet()
    mixedCountedSet.add("tag")
    mixedCountedSet.add("tag")
    mixedCountedSet.add(cyclicArray)
    defer { mixedCountedSet.removeAllObjects() }
    try assertCyclicKeyDecoderTerminates(mixedCountedSet, expecting: ["tag", "\(NSNull())"])

    // Repeated membership of an array mutated into a cycle after insertion.
    let repeatedCyclic = NSMutableArray()
    let repeatedCountedSet = NSCountedSet()
    repeatedCountedSet.add(repeatedCyclic)
    repeatedCountedSet.add(repeatedCyclic)
    repeatedCyclic.add(repeatedCyclic)
    defer {
      repeatedCountedSet.removeAllObjects()
      repeatedCyclic.removeAllObjects()
    }
    try assertCyclicKeyDecoderTerminates(repeatedCountedSet, expecting: ["\(NSNull())"])

    // Acyclic NSCountedSet control keeps its exact original description.
    let expectedAcyclic = String(describing: NSCountedSet(array: ["one", "one"]))
    let acyclicOpts = DecodeOptions(decoder: { str, _, kind in
      if kind == .key { return NSCountedSet(array: ["one", "one"]) }
      return str
    })
    #expect(acyclicOpts.decodeKey("x") == expectedAcyclic)
  }

  @Test("decode - nested Foundation dictionary non-string keys and mutable sets keep native Linux bridging")
  func nestedFoundationDictionaryKeysAndSetsPreserveBridging() throws {
    let inner = NSMutableDictionary()
    inner[NSNumber(value: true)] = "boolean"
    inner["1"] = "string"
    let parentArray = NSMutableArray()
    parentArray.add(inner)
    let parentDict = NSMutableDictionary()
    parentDict["inner"] = inner

    let fromArray = try Qs.decode(["root": parentArray] as [String: Any])
    let fromDict = try Qs.decode(["root": parentDict] as [String: Any])

    let arrayList = try #require(fromArray["root"] as? [Any])
    let arrayInner = try #require(arrayList.first as? [String: Any])
    let dictOuter = try #require(fromDict["root"] as? [String: Any])
    let dictInner = try #require(dictOuter["inner"] as? [String: Any])

    #if !canImport(ObjectiveC)
      // Linux bridges nested Foundation collections normally: Bool key becomes "true", keeping both entries.
      #expect(arrayInner["true"] as? String == "boolean")
      #expect(arrayInner["1"] as? String == "string")
      #expect(arrayInner.count == 2)
      #expect(dictInner["true"] as? String == "boolean")
      #expect(dictInner["1"] as? String == "string")
      #expect(dictInner.count == 2)

      // Nested Data key preserves Swift Data description ("2 bytes") rather than NSData ("<0102>").
      let dataDict = NSMutableDictionary()
      dataDict[Data([0x01, 0x02])] = "payload"
      let dataParent = NSMutableDictionary()
      dataParent["inner"] = dataDict
      let decodedData = try Qs.decode(["root": dataParent] as [String: Any])
      let decodedDataOuter = try #require(decodedData["root"] as? [String: Any])
      let decodedDataInner = try #require(decodedDataOuter["inner"] as? [String: Any])
      #expect(decodedDataInner["2 bytes"] as? String == "payload")

      // Nested NSMutableSet bridges to an independent Set<AnyHashable> snapshot unaffected by later mutation.
      let mutableSet = NSMutableSet(object: "one")
      let setDict = NSMutableDictionary()
      setDict["s"] = mutableSet
      let setArray = NSMutableArray()
      setArray.add(mutableSet)
      let setResult = try Qs.decode(["d": setDict, "a": setArray] as [String: Any])
      let fromSetDict = try #require((setResult["d"] as? [String: Any])?["s"])
      let fromSetArray = try #require((setResult["a"] as? [Any])?.first)
      mutableSet.add("two")
      for value in [fromSetDict, fromSetArray] {
        let sameObject = (value as AnyObject) === (mutableSet as AnyObject)
        #expect(!sameObject)
        let bridged = try #require(value as? Set<AnyHashable>)
        #expect(bridged.count == 1)
        #expect(bridged.contains("one"))
      }
    #else
      // Darwin preserves Objective-C string-key precedence ("1" wins over NSNumber(true) -> "1").
      #expect(arrayInner["1"] as? String == "string")
      #expect(dictInner["1"] as? String == "string")
    #endif
  }
}
