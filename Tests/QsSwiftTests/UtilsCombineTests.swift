import Foundation
import OrderedCollections

@_spi(Testing) @testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension UtilsTests {
  // MARK: - Utils.combine tests

  @Test("Utils.combine - combines both lists")
  func testCombineBothLists() async throws {
    let a = [1]
    let b = [2]
    let combined: [Int] = Utils.combine(a, b)

    // Verify original arrays are unchanged
    #expect(a == [1])
    #expect(b == [2])

    // Verify the combined result
    #expect(combined == [1, 2])
  }

  @Test("Utils.combine - combines one list and one non-list")
  func testCombineOneListOneNonList() async throws {
    let aN = 1
    let a = [aN]
    let bN = 2
    let b = [bN]

    let combinedAnB: [Int] = Utils.combine(aN, b)
    #expect(b == [bN])
    #expect(combinedAnB == [1, 2])

    let combinedABn: [Int] = Utils.combine(a, bN)
    #expect(a == [aN])
    #expect(combinedABn == [1, 2])
  }

  @Test("Utils.combine - combines neither is a list")
  func testCombineNeitherIsList() async throws {
    let a = 1
    let b = 2
    let combined: [Int] = Utils.combine(a, b)

    #expect(combined == [1, 2])
  }

  @Test("Utils.combine - preserves order when combining list and scalar")
  func testCombineListAndScalarPreservesOrder() async throws {
    let result1: [String] = Utils.combine(["a"], "b")
    #expect(result1 == ["a", "b"])

    let result2: [Int] = Utils.combine(1, [2, 3])
    #expect(result2 == [1, 2, 3])
  }

  @Test("Utils.combine - applies list limit and overflow tracking")
  func testCombineListLimitOverflow() async throws {
    let under = try Utils.combine(
      ["a", "b"],
      "c",
      options: DecodeOptions(listLimit: 10)
    )
    #expect((under as? [Any]) != nil)

    let exact = try Utils.combine(
      ["a", "b"],
      "c",
      options: DecodeOptions(listLimit: 3)
    )
    #expect((exact as? [Any]) != nil)

    let over = try Utils.combine(
      ["a", "b", "c"],
      "d",
      options: DecodeOptions(listLimit: 3)
    )
    let overDict = over as? [AnyHashable: Any]
    #expect(overDict != nil)
    #expect(Utils.isOverflow(overDict))
    if let overDict {
      let cleaned = overDict.filter { !Utils.isOverflowKey($0.key) }
      #expect(cleaned[AnyHashable(0)] as? String == "a")
      #expect(cleaned[AnyHashable(3)] as? String == "d")
    }

    let zero = try Utils.combine([], "a", options: DecodeOptions(listLimit: 0))
    let zeroDict = zero as? [AnyHashable: Any]
    #expect(zeroDict != nil)
    if let zeroDict {
      let cleaned = zeroDict.filter { !Utils.isOverflowKey($0.key) }
      #expect(cleaned[AnyHashable(0)] as? String == "a")
    }
  }

  @Test("Utils.combine - appends to overflow objects")
  func testCombineAppendsToOverflow() async throws {
    let overflow = try Utils.combine(["a"], "b", options: DecodeOptions(listLimit: 1))
    let overflowDict = overflow as? [AnyHashable: Any]
    #expect(Utils.isOverflow(overflowDict))

    let combined = try Utils.combine(overflow, "c", options: DecodeOptions(listLimit: 10))
    let combinedDict = combined as? [AnyHashable: Any]
    #expect(Utils.isOverflow(combinedDict))
    if let combinedDict {
      let cleaned = combinedDict.filter { !Utils.isOverflowKey($0.key) }
      #expect(cleaned[AnyHashable(0)] as? String == "a")
      #expect(cleaned[AnyHashable(2)] as? String == "c")
    }
  }

  @Test("Utils.combine - enforces strict and negative list limits")
  func testCombineStrictAndNegativeLimits() throws {
    let exact = try Utils.combine(
      ["a"],
      "b",
      options: DecodeOptions(listLimit: 2, throwOnLimitExceeded: true)
    )
    #expect(exact as? [String] == ["a", "b"])

    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Utils.combine(
        ["a"],
        "b",
        options: DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)
      )
    }

    let negative = try Utils.combine([], "a", options: DecodeOptions(listLimit: -1))
    #expect(Utils.isOverflow(negative as? [AnyHashable: Any]))

    #expect(throws: DecodeError.listLimitExceeded(limit: -1)) {
      _ = try Utils.combine(
        [],
        "a",
        options: DecodeOptions(listLimit: -1, throwOnLimitExceeded: true)
      )
    }
  }

  @Test("Utils.combine - strict mode rejects an existing overflow without mutation")
  func testCombineStrictExistingOverflow() throws {
    let overflow = try #require(
      try Utils.combine(["a"], "b", options: DecodeOptions(listLimit: 1))
        as? [AnyHashable: Any]
    )

    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Utils.combine(
        overflow,
        ["c", "d"],
        options: DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)
      )
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Utils.merge(
        target: overflow,
        source: "c",
        options: DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)
      )
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Utils.merge(
        target: "z",
        source: overflow,
        options: DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)
      )
    }
    #expect(overflow[AnyHashable(2)] == nil)
    #expect(Utils.overflowMaxIndex(overflow) == 1)
  }

  @Test("Overflow index arithmetic preserves values at Int.max without trapping")
  func testOverflowIndexArithmeticAtIntMax() throws {
    let boundary = Utils.markOverflow(
      [AnyHashable(Int.max): "x"],
      maxIndex: Int.max
    )
    let options = DecodeOptions(listLimit: 20)

    let combined = try #require(
      try Utils.combine(boundary, "y", options: options) as? [Any]
    )
    let combinedMap = try #require(combined[0] as? [AnyHashable: Any])
    #expect(!Utils.isOverflow(combinedMap))
    #expect(combinedMap[AnyHashable(Int.max)] as? String == "x")
    #expect(combined[1] as? String == "y")

    let appendedArray = try #require(
      try Utils.combine(boundary, ["y", "z"], options: options) as? [Any]
    )
    try #require(appendedArray.count == 3)
    let arrayMap = try #require(appendedArray[0] as? [AnyHashable: Any])
    #expect(!Utils.isOverflow(arrayMap))
    #expect(arrayMap[AnyHashable(Int.max)] as? String == "x")
    #expect(appendedArray[1] as? String == "y")
    #expect(appendedArray[2] as? String == "z")

    let merged = try #require(
      try Utils.merge(
        target: boundary,
        source: OrderedSet<AnyHashable>(["y", "z"]),
        options: options
      ) as? [Any]
    )
    let mergedMap = try #require(merged[0] as? [AnyHashable: Any])
    #expect(!Utils.isOverflow(mergedMap))
    #expect(mergedMap[AnyHashable(Int.max)] as? String == "x")
    #expect(merged[1] as? String == "y")
    #expect(merged[2] as? String == "z")

    let shifted = try #require(
      try Utils.merge(target: "z", source: boundary, options: options) as? [Any]
    )
    #expect(shifted[0] as? String == "z")
    let shiftedMap = try #require(shifted[1] as? [AnyHashable: Any])
    #expect(!Utils.isOverflow(shiftedMap))
    #expect(shiftedMap[AnyHashable(Int.max)] as? String == "x")
  }

  @Test("qs 6.16: overflow appends spread arrays once and normalize nullable elements")
  func qs6160_combineSpreadsNullableOverflowAppend() throws {
    let overflow = try Utils.combine(["a"], "b", options: DecodeOptions(listLimit: 1))
    let options = DecodeOptions(listLimit: 10)
    let combined = try #require(
      try Utils.combine(overflow, ["c", "d"], options: options) as? [AnyHashable: Any]
    )
    #expect(Utils.isOverflow(combined))
    #expect(combined[AnyHashable(0)] as? String == "a")
    #expect(combined[AnyHashable(1)] as? String == "b")
    #expect(combined[AnyHashable(2)] as? String == "c")
    #expect(combined[AnyHashable(3)] as? String == "d")

    let nullable: [Any?] = [nil, "e"]
    let combinedWithNil = try #require(
      try Utils.combine(overflow, nullable, options: options) as? [AnyHashable: Any]
    )
    #expect(combinedWithNil[AnyHashable(2)] is NSNull)
    #expect(combinedWithNil[AnyHashable(3)] as? String == "e")

    let emptyAppend = try Utils.combine(overflow, [Any](), options: options)
    let afterEmpty = try #require(
      try Utils.combine(emptyAppend, "c", options: options) as? [AnyHashable: Any]
    )
    #expect(afterEmpty[AnyHashable(2)] as? String == "c")
    #expect(afterEmpty[AnyHashable(3)] == nil)
  }
}
