import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `listLimit` checks inside the decode merge, at parity with Node `qs` 6.17.x.
struct DecodeMergeLimitTests {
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
}
