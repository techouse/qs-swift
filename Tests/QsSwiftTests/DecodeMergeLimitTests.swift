import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `listLimit` checks inside the decode merge, at parity with Node `qs` 6.17.x.
struct DecodeMergeLimitTests {
  @Test("an owned duplicate accumulator grows in place until listLimit")
  func duplicateAccumulator() throws {
    let options = DecodeOptions(listLimit: 1024)
    let input = DecodeList([0 as Any])
    let initial = try DecodeMerge.combine(input, 1, options: options, firstIsOwned: false)
    let owned = try #require(initial as? DecodeList)
    #expect(owned !== input)
    for index in 2..<1024 {
      let next = try DecodeMerge.combine(owned, index, options: options, firstIsOwned: true)
      #expect(next as? DecodeList === owned)
    }
    #expect(input.count == 1)
    #expect(owned.count == 1024)
    #expect(throws: DecodeError.listLimitExceeded(limit: 1024)) {
      try DecodeMerge.combine(owned, 1024, options: options.copy(throwOnLimitExceeded: true), firstIsOwned: true)
    }
    #expect(owned.count == 1024)
    let overflow = try DecodeMerge.combine(owned, 1024, options: options, firstIsOwned: true)
    #expect((overflow as? DecodeMap)?.overflowMaxIndex == 1024)
    #expect((overflow as? DecodeMap)?["1024"] as? Int == 1024)
  }

  @Test("interleaved duplicates grow independently and preserve comma groups and decoder types")
  func interleavedDuplicates() throws {
    let options = DecodeOptions(
      decoder: { value, _, kind in
        if kind == .key { return value }
        return Int(value ?? "")
      },
      listLimit: 5,
      comma: true
    )
    let result = try Qs.decode("a=1&b[]=1,2&a=2&b[]=3&a=3,4&b[]=4,5&a=5", options: options)
    #expect(result["a"] as? [Int] == [1, 2, 3, 4, 5])
    #expect(deepEqual(result["b"], [[1, 2], 3, [4, 5]] as [Any]))
    let oversized = try Qs.decode("a=1&a=2&a=3,4,5,6,7,8", options: options)
    let map = try #require(oversized["a"] as? [String: Int])
    #expect((0..<8).compactMap { map[String($0)] } == Array(1...8))
  }

  // MARK: - qs 6.17.1: count present elements, not holes

  @Test("counts the elements of a sparse indexed list on merge, not its holes")
  func sparseListCountsElements() throws {
    let strict = DecodeOptions(throwOnLimitExceeded: true)
    #expect(deepEqual(try Qs.decode("a[]=new&a[19]=19&a[0]=0"), ["a": ["new", "19", "0"]]))
    #expect(
      deepEqual(try Qs.decode("a[]=new&a[19]=19&a[0]=0", options: strict), ["a": ["new", "19", "0"]])
    )
    #expect(deepEqual(try Qs.decode("a[0]=w&a[19]=x&a[]=y"), ["a": ["w", "x", "y"]]))
    #expect(deepEqual(try Qs.decode("a[19]=x&a=y"), ["a": ["x", "y"]]))
    #expect(deepEqual(try Qs.decode("a[19]=x&a=y", options: strict), ["a": ["x", "y"]]))
  }

  @Test("more present elements than listLimit still overflow when the list has holes")
  func sparseListStillOverflows() throws {
    #expect(
      deepEqual(
        try Qs.decode("a[1]=x&a[]=y&a[]=z", options: .init(listLimit: 2)),
        ["a": ["0": "y", "1": "x", "2": "z"]]
      )
    )
    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      try Qs.decode("a[1]=x&a[]=y&a[]=z", options: .init(listLimit: 2, throwOnLimitExceeded: true))
    }
  }

  // MARK: - qs 6.17.1: the pair built for colliding values honours listLimit

  @Test("enforces listLimit when differently spelled keys collide")
  func collidingKeysHonourLimit() throws {
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      try Qs.decode("[a]=x&a=y", options: .init(listLimit: 1, throwOnLimitExceeded: true))
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      try Qs.decode("a[b]=x&a=y", options: .init(listLimit: 1, throwOnLimitExceeded: true))
    }
    #expect(
      deepEqual(try Qs.decode("[a]=x&a=y", options: .init(listLimit: 1)), ["a": ["0": "x", "1": "y"]])
    )
    #expect(
      deepEqual(
        try Qs.decode("a[b]=x&a=y", options: .init(listLimit: 1)),
        ["a": ["0": ["b": "x"], "1": "y"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a[b]=x&a=y", options: .init(listLimit: 2, throwOnLimitExceeded: true)),
        ["a": [["b": "x"], "y"]]
      )
    )
  }

  @Test("merge: the two-element list for colliding values is limited")
  func limitedPairOnMerge() throws {
    let strictOne = DecodeOptions(listLimit: 1, strictMerge: true, throwOnLimitExceeded: true)
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      try DecodeMerge.merge(DecodeMap(), "baz", options: strictOne)
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 0)) {
      try DecodeMerge.merge("a", "b", options: .init(listLimit: 0, throwOnLimitExceeded: true))
    }

    let conflict = try #require(
      try DecodeMerge.merge(DecodeMap(), "baz", options: .init(listLimit: 1, strictMerge: true))
        as? DecodeMap
    )
    #expect(conflict.overflowMaxIndex == 1)
    #expect(conflict["1"] as? String == "baz")

    let pair = try #require(try DecodeMerge.merge("a", "b", options: .init(listLimit: 1)) as? DecodeMap)
    #expect(pair.overflowMaxIndex == 1)
    #expect(pair["0"] as? String == "a")
    #expect(pair["1"] as? String == "b")

    let within = try #require(
      try DecodeMerge.merge("a", "b", options: .init(listLimit: 2, throwOnLimitExceeded: true))
        as? DecodeList
    )
    #expect(within.length == 2)
  }

  // MARK: - qs 6.17.1: an overflow container's index is seeded from its own keys

  @Test("merge: the next overflow value lands after the highest numeric key already held")
  func overflowSeedOnMerge() throws {
    let overflow = try #require(
      try DecodeMerge.combine(DecodeList(["a" as Any]), "b", options: .init(listLimit: 0)) as? DecodeMap
    )
    #expect(overflow.isOverflow)

    let target = DecodeMap()
    target.set("keep", at: 2)
    target.set("zz", for: "z")
    let merged = try #require(try DecodeMerge.merge(target, overflow, options: .init()) as? DecodeMap)
    #expect(merged.overflowMaxIndex == 2)
    _ = try DecodeMerge.merge(merged, "c", options: .init())
    #expect(merged["3"] as? String == "c")
    #expect(merged["2"] as? String == "keep")
    #expect(merged.count == 5)
  }

  // MARK: - Decision D9: generated-index provenance, monotonic shift, checked Int.max overflow

  @Test("Decision D9: scalar shifts move canonical and generated slots while preserving explicit keys >= 2^53")
  func decisionD9ShiftProvenanceAndExplicitPreservation() throws {
    let maxSafe = DecodeKeys.maximumSafeArrayIndex  // 9007199254740991
    let overflow = DecodeMap()
    overflow.set("zero", at: 0)
    overflow.set("edge", at: maxSafe)
    overflow.set("kept", for: String(maxSafe + 1))  // explicit non-canonical key
    overflow.overflowMaxIndex = maxSafe

    // First scalar shift: "0" -> "1", maxSafe skips occupied explicit maxSafe+1 to maxSafe+2,
    // and explicit key maxSafe+1 stays untouched.
    let shiftedOnce = try #require(
      try DecodeMerge.merge("lead1", overflow, options: .init()) as? DecodeMap
    )
    #expect(shiftedOnce["0"] as? String == "lead1")
    #expect(shiftedOnce["1"] as? String == "zero")
    #expect(shiftedOnce[String(maxSafe + 1)] as? String == "kept")
    #expect(shiftedOnce[String(maxSafe + 2)] as? String == "edge")
    #expect(shiftedOnce.overflowMaxIndex == maxSafe + 2)
    #expect(shiftedOnce.generatedIndices == [maxSafe + 2])

    // Second scalar shift: tracked generated slot maxSafe+2 shifts monotonically to maxSafe+3,
    // while explicit non-canonical key maxSafe+1 remains untouched.
    let shiftedTwice = try #require(
      try DecodeMerge.merge("lead2", shiftedOnce, options: .init()) as? DecodeMap
    )
    #expect(shiftedTwice["0"] as? String == "lead2")
    #expect(shiftedTwice["1"] as? String == "lead1")
    #expect(shiftedTwice["2"] as? String == "zero")
    #expect(shiftedTwice[String(maxSafe + 1)] as? String == "kept")
    #expect(shiftedTwice[String(maxSafe + 3)] as? String == "edge")
    #expect(shiftedTwice.overflowMaxIndex == maxSafe + 3)
    #expect(shiftedTwice.generatedIndices == [maxSafe + 3])
  }

  @Test("Decision D9: an overflow source's generated slot moves the target's cursor; an explicit one names it")
  func decisionD9OverflowSourceSlotProvenance() throws {
    // Node qs 6.17.2 on the same shape below 2^53, where every numeric key is an index:
    //   r = merge(markOverflow({0: 'a'}, 0), markOverflow({0: 'b', 5: 'g'}, 5), {arrayLimit: 1})
    //     -> {0: 'a', 1: 'b', 5: 'g'}
    //   merge(r, 'c', {arrayLimit: 1}) -> {0: 'a', 1: 'b', 5: 'g', 6: 'c'}
    // Past 2^53 - 1 a key is not canonical, so only its provenance makes it an index (Decision D9).
    let maxSafe = DecodeKeys.maximumSafeArrayIndex  // 9007199254740991
    let options = DecodeOptions(listLimit: 1)
    func merged(generated: Bool) throws -> DecodeMap {
      let target = DecodeMap()
      target.set("a", at: 0)
      target.overflowMaxIndex = 0
      let source = DecodeMap()
      source.set("b", at: 0)
      source.set("g", for: String(maxSafe + 1))
      if generated {
        source.overflowMaxIndex = maxSafe + 1
        source.recordGeneratedIndex(maxSafe + 1)
      } else {
        source.overflowMaxIndex = 0
        source.isNamedOverflow = true
      }
      let result = try #require(try DecodeMerge.merge(target, source, options: options) as? DecodeMap)
      #expect(result === target)
      #expect(result["0"] as? String == "a")
      #expect(result["1"] as? String == "b")
      #expect(result[String(maxSafe + 1)] as? String == "g")
      #expect(result.count == 3)
      return try #require(try DecodeMerge.merge(result, "c", options: options) as? DecodeMap)
    }

    // A generated slot is an index: the cursor moves to it, so the next value goes after it.
    let fromGenerated = try merged(generated: true)
    #expect(fromGenerated[String(maxSafe + 2)] as? String == "c")
    #expect(fromGenerated.overflowMaxIndex == maxSafe + 2)
    #expect(fromGenerated.generatedIndices == [maxSafe + 1, maxSafe + 2])
    #expect(!fromGenerated.isNamedOverflow)

    // The same key given explicitly is a name: the target becomes a map past listLimit and keeps
    // its cursor, so the next value takes index 2.
    let fromExplicit = try merged(generated: false)
    #expect(fromExplicit["2"] as? String == "c")
    #expect(fromExplicit.overflowMaxIndex == 2)
    #expect(fromExplicit.generatedIndices == nil)
    #expect(fromExplicit.isNamedOverflow)
  }

  @Test("Decision D9: a key-by-key merge keeps an overflow source's generated slots generated")
  func decisionD9KeyByKeyMergeKeepsGeneratedSlots() throws {
    // Node qs 6.17.2 on the same shape below 2^53:
    //   merge({b: 'n'}, markOverflow({0: 'x', 4: 'e', 5: 'g'}, 5), {arrayLimit: 1})
    //     -> {0: 'x', 4: 'e', 5: 'g', b: 'n'}, an overflow object at index 5
    // (A scalar shift there would move `b` to `NaN`; explicit keys stay put here, Decision D9.)
    let maxSafe = DecodeKeys.maximumSafeArrayIndex
    let target = DecodeMap()
    target.set("n", for: "b")
    let source = DecodeMap()
    source.set("x", at: 0)
    source.set("e", at: maxSafe)
    source.set("g", at: maxSafe + 1)
    source.overflowMaxIndex = maxSafe + 1
    source.recordGeneratedIndex(maxSafe + 1)

    let merged = try #require(try DecodeMerge.merge(target, source, options: .init()) as? DecodeMap)
    #expect(merged === target)
    #expect(merged.count == 4)
    #expect(merged.overflowMaxIndex == maxSafe + 1)
    #expect(merged.generatedIndices == [maxSafe + 1])
    #expect(merged.isNamedOverflow)

    // A scalar put in front moves the canonical and the generated slots and leaves `b` where it is.
    let shifted = try #require(try DecodeMerge.merge("lead", merged, options: .init()) as? DecodeMap)
    #expect(shifted["0"] as? String == "lead")
    #expect(shifted["1"] as? String == "x")
    #expect(shifted[String(maxSafe + 1)] as? String == "e")
    #expect(shifted[String(maxSafe + 2)] as? String == "g")
    #expect(shifted["b"] as? String == "n")
    #expect(shifted.count == 5)
    #expect(shifted.overflowMaxIndex == maxSafe + 2)
    #expect(shifted.generatedIndices == [maxSafe + 1, maxSafe + 2])
  }

  /// An overflow map that holds `values`, whose indices past 2^53 - 1 were generated.
  private func overflowMap(_ values: [(Int64, String)], explicit: [(String, String)] = []) -> DecodeMap {
    let map = DecodeMap()
    for (index, value) in values {
      map.set(value, at: index)
      map.recordGeneratedIndex(index)
    }
    for (key, value) in explicit { map.set(value, for: key) }
    map.overflowMaxIndex = values.map(\.0).max()
    return map
  }

  @Test("Decision D9: an appended explicit key moves the generated slot that has its name")
  func decisionD9AppendedExplicitKeyMovesGeneratedSlot() throws {
    let maxSafe = DecodeKeys.maximumSafeArrayIndex
    let options = DecodeOptions(listLimit: 1)
    let target = overflowMap([(maxSafe, "x"), (maxSafe + 1, "y")])
    let source = overflowMap([(0, "z")], explicit: [(String(maxSafe + 1), "kept")])

    let result = try #require(try DecodeMerge.combine(target, source, options: options) as? DecodeMap)
    #expect(result[String(maxSafe)] as? String == "x")
    #expect(result[String(maxSafe + 1)] as? String == "kept")
    #expect(result[String(maxSafe + 2)] as? String == "y")
    #expect(result[String(maxSafe + 3)] as? String == "z")
    #expect(result.count == 4)
    #expect(result.generatedIndices == [maxSafe + 2, maxSafe + 3])
    #expect(result.overflowMaxIndex == maxSafe + 3)

    // The next value goes after the last one, and a scalar in front leaves the explicit key alone.
    let appended = try #require(try DecodeMerge.combine(result, "end", options: options) as? DecodeMap)
    #expect(appended[String(maxSafe + 4)] as? String == "end")
    #expect(appended[String(maxSafe + 1)] as? String == "kept")
  }

  @Test("Decision D9: several appended explicit keys move generated slots past each other")
  func decisionD9AppendedExplicitKeysReserveTheirNames() throws {
    let maxSafe = DecodeKeys.maximumSafeArrayIndex
    let explicit = [4, 2, 1].map { (String(maxSafe + $0), "kept\($0)") }
    for keys in [explicit, explicit.reversed()] {
      let target = overflowMap([(maxSafe, "x"), (maxSafe + 1, "y1"), (maxSafe + 2, "y2")])
      let source = DecodeMap()
      for (key, value) in keys { source.set(value, for: key) }
      source.overflowMaxIndex = 0
      let result = try #require(
        try DecodeMerge.combine(target, source, options: .init(listLimit: 1)) as? DecodeMap
      )
      for (key, value) in explicit { #expect(result[key] as? String == value) }
      // maxSafe + 4 is taken by an explicit key, so the moved slots go to 3 and 5, in order.
      #expect(result[String(maxSafe + 3)] as? String == "y1")
      #expect(result[String(maxSafe + 5)] as? String == "y2")
      #expect(result.count == 6)
      #expect(result.generatedIndices == [maxSafe + 3, maxSafe + 5])
      #expect(result.overflowMaxIndex == maxSafe + 5)
    }
  }

  @Test("Decision D9: checked arithmetic reports listLimitExceeded instead of overflowing Int64.max")
  func decisionD9CheckedIntMaxOverflow() throws {
    let options = DecodeOptions(listLimit: 5)
    let saturated = DecodeMap()
    saturated.set("0", at: 0)
    saturated.set("edge", for: String(Int64.max))
    saturated.overflowMaxIndex = Int64.max
    saturated.recordGeneratedIndex(Int64.max)

    #expect(throws: DecodeError.listLimitExceeded(limit: 5)) {
      _ = try DecodeMerge.merge(saturated, "extra", options: options)
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 5)) {
      _ = try DecodeMerge.merge("lead", saturated, options: options)
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 5)) {
      _ = try DecodeMerge.combine(saturated, "extra", options: options)
    }
    #expect(Utils.nextOverflowIndex(after: Int.max) == nil)
    #expect(Utils.nextOverflowIndex(after: Int64.max) == nil)
    #expect(Utils.nextOverflowIndex(after: DecodeKeys.maximumSafeArrayIndex) == DecodeKeys.maximumSafeArrayIndex + 1)
    #expect(
      Utils.nextOverflowIndex(after: DecodeKeys.maximumSafeArrayIndex + 1) == DecodeKeys.maximumSafeArrayIndex + 2
    )
  }

  @Test("Decision D9: bounded canonical parser uses Int64 bounds independently of pointer width")
  func decisionD9BoundedCanonicalParsing() throws {
    #expect(DecodeKeys.maximumArrayIndex == 4_294_967_294)
    #expect(DecodeKeys.maximumSafeArrayIndex == 9_007_199_254_740_991)
    #expect(DecodeKeys.canonicalIndex("0") == 0)
    #expect(DecodeKeys.canonicalIndex("2147483648") == 2_147_483_648)
    #expect(DecodeKeys.canonicalIndex("4294967294") == 4_294_967_294)
    #expect(DecodeKeys.canonicalIndex("9007199254740991") == 9_007_199_254_740_991)
    #expect(DecodeKeys.canonicalIndex("9007199254740992") == nil)
    #expect(DecodeKeys.canonicalIndex("01") == nil)
    #expect(DecodeKeys.canonicalIndex("") == nil)
    #expect(DecodeKeys.canonicalIndex(String(repeating: "9", count: 5000)) == nil)
    #expect(DecodeKeys.arrayIndex("2147483648") == 2_147_483_648)
    #expect(DecodeKeys.arrayIndex("4294967294") == 4_294_967_294)
    #expect(DecodeKeys.arrayIndex("4294967295") == nil)
    #expect(DecodeKeys.boundedCanonicalInt64(String(Int64.max), maxDigits: 19) == Int64.max)
    #expect(DecodeKeys.boundedCanonicalInt64("9223372036854775808", maxDigits: 19) == nil)

    // Thresholds above 32-bit Int.max (2^31 - 1) must still trigger strict limits and JS index order.
    let strict = DecodeOptions(throwOnLimitExceeded: true)
    #expect(throws: DecodeError.listLimitExceeded(limit: 20)) {
      _ = try Qs.decode("a[2147483648]=x", options: strict)
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 20)) {
      _ = try Qs.decode("a[9007199254740991]=x", options: strict)
    }
    let mid = try Qs.decode("[2147483648]=a&2147483648=b")
    #expect(mid["2147483648"] as? [String] == ["b", "a"])
    let upper = try Qs.decode("[4294967294]=a&4294967294=b")
    #expect(upper["4294967294"] as? [String] == ["b", "a"])
    let pastArrayMax = try Qs.decode("[4294967295]=a&4294967295=b")
    #expect(pastArrayMax["4294967295"] as? [String] == ["a", "b"])
  }

  @Test("Stage C5-R2 M2: sparse DecodeList growth stays in checked Int64 across 32-bit Int.max")
  func sparseDecodeListGrowthAcross32BitBoundary() throws {
    let limit32 = Int(Int32.max)  // 2_147_483_647
    let options = DecodeOptions(listLimit: limit32)

    // Both scalar orders and list-collision append must grow past 2^31 - 1 in Int64 without trapping.
    let trailingScalar = try Qs.decode("a[2147483646]=x&a=y", options: options)
    #expect(trailingScalar["a"] as? [String] == ["x", "y"])

    let leadingScalar = try Qs.decode("a=y&a[2147483646]=x", options: options)
    #expect(leadingScalar["a"] as? [String] == ["y", "x"])

    let collidingIndex = try Qs.decode("a[2147483646]=x&[a][2147483646]=y", options: options)
    #expect(collidingIndex["a"] as? [String] == ["x", "y"])

    // Adjacent controls below and at limit32.
    let below = try Qs.decode("a[2147483645]=x&a=y", options: options)
    #expect(below["a"] as? [String] == ["x", "y"])
    let atLimit = try Qs.decode("a[2147483647]=x&a=y", options: options)
    #expect(atLimit["a"] as? [String: String] == ["2147483647": "x", "2147483648": "y"])

    // Checked Int64 overflow on DecodeList helpers reports listLimitExceeded instead of trapping.
    let nearMax = DecodeList(index: Int64.max - 1, value: "x")
    #expect(nearMax.length == Int64.max)
    #expect(throws: DecodeError.listLimitExceeded(limit: 5)) {
      try nearMax.tryAppend("y", limit: 5)
    }
    let lead = DecodeList(["y" as Any])
    #expect(throws: DecodeError.listLimitExceeded(limit: 5)) {
      try lead.tryAppendSpreading(nearMax, limit: 5)
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 5)) {
      try nearMax.trySet("z", at: Int64.max, limit: 5)
    }
  }

  @Test("Stage C5-R3 M3: sparse output guards contiguous array byte-size including header overhead")
  func sparseOutputStorageSizeBoundary() throws {
    let limit32 = Int(Int32.max)
    let signed32Max = DecodeFinalizer.maxSparseArrayCount(
      maxByteCount: UInt64(Int32.max),
      maxElementCount: UInt64(Int32.max),
      headerBytes: 16,
      elementStride: 16
    )
    #expect(signed32Max == 134_217_726)
    #expect(
      DecodeFinalizer.canRepresentSparseArray(
        length: 134_217_726,
        maxByteCount: UInt64(Int32.max),
        maxElementCount: UInt64(Int32.max),
        headerBytes: 16,
        elementStride: 16
      )
    )
    #expect(
      !DecodeFinalizer.canRepresentSparseArray(
        length: 134_217_727,
        maxByteCount: UInt64(Int32.max),
        maxElementCount: UInt64(Int32.max),
        headerBytes: 16,
        elementStride: 16
      )
    )
    #expect(
      !DecodeFinalizer.canRepresentSparseArray(
        length: 2_147_483_647,
        maxByteCount: UInt64(Int32.max),
        maxElementCount: UInt64(Int32.max),
        headerBytes: 16,
        elementStride: 16
      )
    )

    // Unsigned 32-bit swift_allocObject header boundary: 268_435_454 * 16 + 16 = 2^32 - 16 fits;
    // 268_435_455 * 16 + 16 = 2^32 overflows UInt32.
    let unsigned32Max = DecodeFinalizer.maxSparseArrayCount(
      maxByteCount: UInt64(UInt32.max),
      maxElementCount: UInt64(Int32.max),
      headerBytes: 16,
      elementStride: 16
    )
    #expect(unsigned32Max == 268_435_454)
    #expect(
      DecodeFinalizer.canRepresentSparseArray(
        length: 268_435_454,
        maxByteCount: UInt64(UInt32.max),
        maxElementCount: UInt64(Int32.max),
        headerBytes: 16,
        elementStride: 16
      )
    )
    #expect(
      !DecodeFinalizer.canRepresentSparseArray(
        length: 268_435_455,
        maxByteCount: UInt64(UInt32.max),
        maxElementCount: UInt64(Int32.max),
        headerBytes: 16,
        elementStride: 16
      )
    )
    #expect(DecodeFinalizer.canRepresentSparseArray(length: 0))
    #expect(!DecodeFinalizer.canRepresentSparseArray(length: -1))
    #expect(DecodeFinalizer.maxSparseArrayCount(maxByteCount: 8, headerBytes: 16, elementStride: 16) == 0)
    #expect(DecodeFinalizer.maxSparseArrayCount(maxByteCount: 1024, headerBytes: 16, elementStride: 0) == 0)

    // Host target boundary: maxSparseArrayCount() + 1 is rejected in sparse mode before reserveCapacity,
    // while compact mode succeeds on the exact same DecodeList.
    let hostMax = DecodeFinalizer.maxSparseArrayCount()
    #expect(DecodeFinalizer.canRepresentSparseArray(length: hostMax))
    #expect(!DecodeFinalizer.canRepresentSparseArray(length: hostMax + 1))
    let unrepresentableHost = DecodeList(index: hostMax, value: "x")
    let hostRoot = DecodeMap()
    hostRoot.set(unrepresentableHost, for: "a")
    #expect(throws: DecodeError.listLimitExceeded(limit: limit32)) {
      _ = try DecodeFinalizer.finalize(hostRoot, allowSparseLists: true, listLimit: limit32)
    }
    let hostCompact = try DecodeFinalizer.finalize(hostRoot, allowSparseLists: false, listLimit: limit32)
    #expect(hostCompact["a"] as? [String] == ["x"])

    // Simulate the 32-bit watchOS public example ("a[2147483646]=x") and header boundary in DecodeFinalizer.
    let watch32Example = DecodeList(index: 2_147_483_646, value: "x")
    #expect(throws: DecodeError.listLimitExceeded(limit: limit32)) {
      _ = try DecodeFinalizer.convert(
        watch32Example,
        mode: .sparseAsNull,
        listLimit: limit32,
        maxSparseCount: signed32Max
      )
    }
    let watch32FirstOverflow = DecodeList(index: signed32Max, value: "x")
    #expect(throws: DecodeError.listLimitExceeded(limit: limit32)) {
      _ = try DecodeFinalizer.convert(
        watch32FirstOverflow,
        mode: .sparseAsNull,
        listLimit: limit32,
        maxSparseCount: signed32Max
      )
    }
    let watch32Compact = try DecodeFinalizer.convert(
      watch32Example,
      mode: .compact,
      listLimit: limit32,
      maxSparseCount: signed32Max
    )
    #expect(watch32Compact as? [String] == ["x"])

    // Public API compact control at 32-bit boundary and direct 32-bit sparse rejection.
    let publicCompact = try Qs.decode("a[2147483646]=x", options: DecodeOptions(listLimit: limit32))
    #expect(publicCompact["a"] as? [String] == ["x"])
    #if _pointerBitWidth(_32)
      #expect(throws: DecodeError.listLimitExceeded(limit: Int.max)) {
        _ = try Qs.decode(
          "a[2147483646]=x",
          options: DecodeOptions(allowSparseLists: true, listLimit: Int.max)
        )
      }
    #endif
  }
}
