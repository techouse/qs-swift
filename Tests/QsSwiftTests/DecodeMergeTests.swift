import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Regression tests for the decoder's merge engine (`DecodeMerge` on `DecodeList` / `DecodeMap`).
struct DecodeMergeTests {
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
    nonisolated(unsafe) let plainDict: NSDictionary = ["k": "v"]
    let plainDictOpts = DecodeOptions(decoder: { str, _, kind in
      if kind == .key { return plainDict }
      return str
    })
    #expect(plainDictOpts.decodeKey("a") == String(describing: plainDict))

    nonisolated(unsafe) let plainArray: NSArray = ["one", "two"]
    let plainArrayOpts = DecodeOptions(decoder: { str, _, kind in
      if kind == .key { return plainArray }
      return str
    })
    #expect(plainArrayOpts.decodeKey("a") == String(describing: plainArray))

    #if !os(Linux)
      let cyclicDict = NSMutableDictionary()
      cyclicDict["self"] = cyclicDict
      defer { cyclicDict.removeAllObjects() }
      try assertCyclicKeyDecoderTerminates(cyclicDict, expecting: ["self", "\(NSNull())"])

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
      @available(*, deprecated)
      typealias Legacy = LegacyDecoder
      nonisolated(unsafe) let legacyCycle = cyclicDict
      let legacy: Legacy = { _, _ in legacyCycle }
      let legacyOpts = DecodeOptions(legacyDecoder: legacy)
      let legacyKey = try #require(legacyOpts.decodeKey("a"))
      #expect(legacyKey.contains("\(NSNull())"))
      let legacyDecoded = try Qs.decode("a=1", options: legacyOpts)
      #expect(legacyDecoded.count == 1)
    #endif
  }

  private func assertCyclicKeyDecoderTerminates(
    _ container: Any,
    expecting fragments: [String]
  ) throws {
    nonisolated(unsafe) let cycle = container
    let configs: [DecodeOptions] = [
      DecodeOptions(decoder: { str, charset, kind in
        if kind == .key { return cycle }
        return Utils.decode(str, charset: charset ?? .utf8)
      }),
      DecodeOptions(
        decoder: { str, charset, kind in
          if kind == .key { return cycle }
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
}
