import Foundation
import OrderedCollections

@_spi(Testing) @testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension UtilsTests {
  // MARK: - Utils.merge tests

  @Test("Utils.merge - merges Map with List")
  func testMergeMapWithList() async throws {
    let result = try Utils.merge(target: [0: "a"], source: [Undefined(), "b"])
    let out: [AnyHashable: Any] = result as! [AnyHashable: Any]
    // Compare contents directly to avoid NSNumber/Int key-bridging differences on Linux
    #expect(out.count == 2)
    #expect(out[AnyHashable(0)] as? String == "a")
    #expect(out[AnyHashable(1)] as? String == "b")
  }

  @Test("Utils.merge - merges two objects with the same key and different values")
  func testMergeTwoObjectsSameKeyDifferentValues() async throws {
    let target = ["foo": [["a": "a", "b": "b"], ["a": "aa"]]]
    let source = ["foo": [Undefined(), ["b": "bb"]]]
    let result = try Utils.merge(target: target, source: source)
    let expected = ["foo": [["a": "a", "b": "b"], ["a": "aa", "b": "bb"]]]

    // Deep comparison needed for nested structures
    let resultDict = result as! [String: Any]
    let expectedDict = expected as [String: Any]
    #expect(resultDict.keys == expectedDict.keys)
  }

  @Test("Utils.merge - merges two objects with the same key and different list values")
  func testMergeTwoObjectsSameKeyDifferentListValues() async throws {
    let target = ["foo": [["baz": ["15"]]]]
    let source = ["foo": [["baz": [Undefined(), "16"]]]]
    let result = try Utils.merge(target: target, source: source)
    let expected = ["foo": [["baz": ["15", "16"]]]]

    let resultDict = result as! [String: Any]
    let expectedDict = expected as [String: Any]
    #expect(resultDict.keys == expectedDict.keys)
  }

  @Test("Utils.merge - merges two objects with the same key and different values into a list")
  func testMergeTwoObjectsSameKeyIntoList() async throws {
    let target = ["foo": [["a": "b"]]]
    let source = ["foo": [["c": "d"]]]
    let result = try Utils.merge(target: target, source: source)
    let expected = ["foo": [["a": "b", "c": "d"]]]

    let resultDict = result as! [String: Any]
    let expectedDict = expected as [String: Any]
    #expect(resultDict.keys == expectedDict.keys)
  }

  @Test("Utils.merge - merges true into null")
  func testMergeTrueIntoNull() async throws {
    let result = try Utils.merge(target: nil, source: true)
    let resultArray = result as! [Any?]
    #expect(resultArray.count == 2)
    #expect(resultArray[0] == nil)
    #expect(resultArray[1] as! Bool == true)
  }

  @Test("Utils.merge - merges null into a list")
  func testMergeNullIntoList() async throws {
    let result = try Utils.merge(target: nil, source: [42])
    let resultArray = result as! [Any?]
    #expect(resultArray.count == 2)
    #expect(resultArray[0] == nil)
    #expect(resultArray[1] as! Int == 42)
  }

  @Test("Utils.merge - merges null into a set")
  func testMergeNullIntoSet() async throws {
    let result = try Utils.merge(target: nil, source: Set(["foo"]))
    let resultArray = result as! [Any?]
    #expect(resultArray.count == 2)
    #expect(resultArray[0] == nil)
    #expect(resultArray[1] as! String == "foo")
  }

  @Test("Utils.merge - merges String into set")
  func testMergeStringIntoSet() async throws {
    let result = try Utils.merge(target: Set(["foo"]), source: "bar")
    let resultSet = result as! Set<AnyHashable>
    #expect(resultSet.contains("foo"))
    #expect(resultSet.contains("bar"))
    #expect(resultSet.count == 2)
  }

  @Test("Utils.merge - merges two objects with the same key")
  func testMergeTwoObjectsSameKey() async throws {
    let result = try Utils.merge(target: ["a": "b"], source: ["a": "c"])
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("a"))

    let valueArray = resultDict["a"] as! [String]
    #expect(valueArray.contains("b"))
    #expect(valueArray.contains("c"))
  }

  @Test("Utils.merge - merges a standalone and an object into a list")
  func testMergeStandaloneAndObjectIntoList() async throws {
    let target = ["foo": "bar"]
    let source = ["foo": ["first": "123"]]
    let result = try Utils.merge(target: target, source: source)
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("foo"))

    let valueArray = resultDict["foo"] as! [Any]
    #expect(valueArray.count == 2)
  }

  @Test("Utils.merge - merges a standalone and two objects into a list")
  func testMergeStandaloneAndTwoObjectsIntoList() async throws {
    let target = ["foo": ["bar", ["first": "123"]]]
    let source = ["foo": ["second": "456"]]
    let result = try Utils.merge(target: target, source: source)
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("foo"))
  }

  @Test("Utils.merge - merges an object sandwiched by two standalones into a list")
  func testMergeObjectSandwichedByStandalones() async throws {
    let target = ["foo": ["bar", ["first": "123", "second": "456"]]]
    let source = ["foo": "baz"]
    let result = try Utils.merge(target: target, source: source)
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("foo"))

    let valueArray = resultDict["foo"] as! [Any]
    #expect(valueArray.count == 3)
  }

  @Test("Utils.merge - merges two lists into a list")
  func testMergeTwoListsIntoList() async throws {
    let result1 = try Utils.merge(target: ["foo"], source: ["bar", "xyzzy"])
    let resultArray1 = result1 as! [String]
    #expect(resultArray1 == ["foo", "bar", "xyzzy"])

    let result2 = try Utils.merge(target: ["foo": ["baz"]], source: ["foo": ["bar", "xyzzy"]])
    let resultDict2 = result2 as! [String: Any]
    #expect(resultDict2.keys.contains("foo"))

    let valueArray = resultDict2["foo"] as! [String]
    #expect(valueArray.count == 3)
  }

  @Test("Utils.merge - merges two sets into a list")
  func testMergeTwoSetsIntoList() async throws {
    let result1 = try Utils.merge(target: Set(["foo"]), source: Set(["bar", "xyzzy"]))
    let resultSet1 = result1 as! Set<AnyHashable>
    #expect(resultSet1.contains("foo"))
    #expect(resultSet1.contains("bar"))
    #expect(resultSet1.contains("xyzzy"))

    let result2 = try Utils.merge(
      target: ["foo": Set(["baz"])],
      source: ["foo": Set(["bar", "xyzzy"])]
    )
    let resultDict2 = result2 as! [String: Any]
    #expect(resultDict2.keys.contains("foo"))
  }

  @Test("Utils.merge - merges a set into a list")
  func testMergeSetIntoList() async throws {
    let result = try Utils.merge(target: ["foo": ["baz"]], source: ["foo": Set(["bar"])])
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("foo"))

    let valueArray = resultDict["foo"] as! [String]
    #expect(valueArray.contains("baz"))
    #expect(valueArray.contains("bar"))
  }

  @Test("Utils.merge - merges a list into a set")
  func testMergeListIntoSet() async throws {
    let result = try Utils.merge(target: ["foo": Set(["baz"])], source: ["foo": ["bar"]])
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("foo"))

    let valueSet = resultDict["foo"] as! Set<AnyHashable>
    #expect(valueSet.contains("baz"))
    #expect(valueSet.contains("bar"))
  }

  @Test("Utils.merge - merges a set into a list with multiple elements")
  func testMergeSetIntoListMultipleElements() async throws {
    let result = try Utils.merge(target: ["foo": ["baz"]], source: ["foo": Set(["bar", "xyzzy"])])
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("foo"))

    let valueArray = resultDict["foo"] as! [String]
    #expect(valueArray.count == 3)
  }

  @Test("Utils.merge - merges an object into a list")
  func testMergeObjectIntoList() async throws {
    let result = try Utils.merge(target: ["foo": ["bar"]], source: ["foo": ["baz": "xyzzy"]])
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("foo"))
  }

  @Test("Utils.merge - merges a list into an object")
  func testMergeListIntoObject() async throws {
    let result = try Utils.merge(target: ["foo": ["bar": "baz"]], source: ["foo": ["xyzzy"]])
    let resultDict = result as! [String: Any]
    #expect(resultDict.keys.contains("foo"))
  }

  @Test("Utils.merge - merge set with undefined with another set")
  func testMergeSetWithUndefinedWithAnotherSet() async throws {
    let undefined = Undefined()

    let result1 = try Utils.merge(
      target: ["foo": Set<AnyHashable>(["bar"])],
      source: ["foo": Set<AnyHashable>([undefined, "baz"])]
    )
    let resultDict1 = result1 as! [String: Any]
    #expect(resultDict1.keys.contains("foo"))

    let valueSet1 = resultDict1["foo"] as! Set<AnyHashable>
    #expect(valueSet1.contains("bar"))
    #expect(valueSet1.contains("baz"))

    let result2 = try Utils.merge(
      target: ["foo": Set<AnyHashable>([undefined, "bar"])],
      source: ["foo": Set<AnyHashable>(["baz"])]
    )
    let resultDict2 = result2 as! [String: Any]
    #expect(resultDict2.keys.contains("foo"))
  }

  @Test("Utils.merge - merge set of Maps with another set of Maps")
  func testMergeSetOfMapsWithAnotherSetOfMaps() async throws {
    let result1 = try Utils.merge(
      target: Set<AnyHashable>([["bar": "baz"]]),
      source: Set<AnyHashable>([["baz": "xyzzy"]])
    )
    let resultSet1 = result1 as! Set<AnyHashable>
    #expect(resultSet1.count >= 1)

    let result2 = try Utils.merge(
      target: ["foo": Set<AnyHashable>([["bar": "baz"]])],
      source: ["foo": Set<AnyHashable>([["baz": "xyzzy"]])]
    )
    let resultDict2 = result2 as! [String: Any]
    #expect(resultDict2.keys.contains("foo"))
  }

  @Test("Utils.merge - array overlay with Undefined preserves/replaces by index (default options)")
  func testMergeArrayOverlayWithUndefined_Default() async throws {
    let target: [Any?] = ["x", Undefined(), "z"]
    let source: [Any?] = [Undefined(), "Y", Undefined()]
    let merged = try Utils.merge(target: target, source: source) as! [Any?]
    #expect(merged.count == 3)
    #expect(merged[0] as? String == "x")  // undefined in source leaves target
    #expect(merged[1] as? String == "Y")  // replaced
    #expect(merged[2] as? String == "z")  // undefined in source leaves target
  }

  @Test("Utils.merge - array overlay with parseLists=false prunes remaining Undefined")
  func testMergeArrayOverlayWithUndefined_ParseListsFalsePrunes() async throws {
    let target: [Any?] = [Undefined(), "b", Undefined()]
    let source: [Any?] = [Undefined(), Undefined()]
    let opts = DecodeOptions(parseLists: false)
    let merged = try Utils.merge(target: target, source: source, options: opts) as! [Any?]
    // remaining Undefined entries are pruned under parseLists=false
    #expect(merged.count == 1)
    #expect(merged[0] as? String == "b")
  }

  @Test("Utils.merge - non-sequence source appends to array")
  func testMergeArrayWithNonSequenceSourceAppends() async throws {
    let target: [Any] = ["a", "b"]
    let merged = try Utils.merge(target: target, source: 42) as! [Any]
    #expect(merged.count == 3)
    #expect(merged[0] as? String == "a")
    #expect(merged[1] as? String == "b")
    #expect(merged[2] as? Int == 42)
  }

  @Test("Utils.merge - set target stays Set<AnyHashable> and ignores Undefined in source")
  func testMergeSetTargetPreservesTypeAndIgnoresUndefined() async throws {
    let undefined = Undefined()
    let target = Set<AnyHashable>(["a"])
    let source: [Any?] = [undefined, "c", "a"]
    let merged = try Utils.merge(target: target, source: source) as! Set<AnyHashable>
    #expect(merged.contains("a"))
    #expect(merged.contains("c"))
    #expect(merged.count == 2)
  }

  @Test("Utils.merge - enforces list limits in every array and primitive direction")
  func testMergeListLimitDirections() throws {
    let soft = DecodeOptions(listLimit: 1)
    let strict = DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)

    for (target, source) in [
      (["a"] as Any, "b" as Any),
      ("a" as Any, ["b", "c"] as Any),
      (["a"] as Any, ["b"] as Any),
    ] {
      let merged = try Utils.merge(target: target, source: source, options: soft)
      #expect(Utils.isOverflow(merged as? [AnyHashable: Any]))
      #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
        _ = try Utils.merge(target: target, source: source, options: strict)
      }
    }

    let exact = try Utils.merge(target: [Any](), source: "a", options: strict)
    #expect(exact as? [String] == ["a"])

    let negative = try Utils.merge(
      target: [Any](),
      source: "a",
      options: DecodeOptions(listLimit: -1)
    )
    #expect(Utils.isOverflow(negative as? [AnyHashable: Any]))
  }

  @Test("Utils.merge - enforces limits after nested array merges")
  func testMergeNestedArrayLimit() throws {
    let target: [Any] = [[AnyHashable("a"): 1]]
    let source: [Any] = [
      [AnyHashable("b"): 2],
      [AnyHashable("c"): 3],
    ]

    let merged = try #require(
      try Utils.merge(
        target: target,
        source: source,
        options: DecodeOptions(listLimit: 1)
      ) as? [AnyHashable: Any]
    )
    #expect(Utils.isOverflow(merged))
    let first = merged[AnyHashable(0)] as? [AnyHashable: Any]
    #expect(first?[AnyHashable("a")] as? Int == 1)
    #expect(first?[AnyHashable("b")] as? Int == 2)
    #expect((merged[AnyHashable(1)] as? [AnyHashable: Any])?[AnyHashable("c")] as? Int == 3)

    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Utils.merge(
        target: target,
        source: source,
        options: DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)
      )
    }
  }

  @Test("Utils.merge - recursively merges nested arrays before limit enforcement")
  func testMergeNestedArraysBeforeLimitEnforcement() throws {
    let target: [Any] = [["1", "2"]]
    let source: [Any] = [["1", "", "3"]]

    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      _ = try Utils.merge(
        target: target,
        source: source,
        options: DecodeOptions(listLimit: 3, throwOnLimitExceeded: true)
      )
    }

    let merged = try #require(
      try Utils.merge(
        target: target,
        source: source,
        options: DecodeOptions(listLimit: 3)
      ) as? [Any?]
    )
    let inner = try #require(merged[0] as? [AnyHashable: Any])
    #expect(Utils.isOverflow(inner))
    #expect(inner[AnyHashable(0)] as? String == "1")
    #expect(inner[AnyHashable(1)] as? String == "2")
    #expect(inner[AnyHashable(2)] as? String == "1")
    #expect(inner[AnyHashable(3)] as? String == "")
    #expect(inner[AnyHashable(4)] as? String == "3")
  }

  @Test("Utils.merge - sparse collisions append at the logical end")
  func testMergeSparseCollisionLimit() throws {
    let target: [Any] = [["1", "2"], Undefined.instance, ["1", "2"]]
    let source: [Any] = ["y"]

    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      _ = try Utils.merge(
        target: target,
        source: source,
        options: DecodeOptions(listLimit: 3, throwOnLimitExceeded: true)
      )
    }

    let merged = try #require(
      try Utils.merge(
        target: target,
        source: source,
        options: DecodeOptions(listLimit: 3)
      ) as? [AnyHashable: Any]
    )
    #expect(Utils.isOverflow(merged))
    #expect((merged[AnyHashable(0)] as? [String]) == ["1", "2"])
    #expect(merged[AnyHashable(1)] == nil)
    #expect((merged[AnyHashable(2)] as? [String]) == ["1", "2"])
    #expect(merged[AnyHashable(3)] as? String == "y")
  }

  @Test("Utils.merge - ignores falsy sources before list-limit enforcement")
  func testMergeFalsySourcesDoNotGrowLists() throws {
    for source: Any in ["", false, 0, NSNull()] {
      let merged = try Utils.merge(
        target: ["x"],
        source: source,
        options: DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)
      )
      #expect(merged as? [String] == ["x"])
    }
  }

  @Test("Utils.merge - preserves sparse positions for later cumulative growth")
  func testMergePreservesSparsePositionsForCumulativeGrowth() throws {
    let first = try #require(
      try Utils.merge(
        target: "x",
        source: [Undefined.instance, ""],
        options: DecodeOptions(listLimit: 3, throwOnLimitExceeded: true)
      ) as? [Any?]
    )
    try #require(first.count == 3)
    #expect(first[0] as? String == "x")
    #expect(first[1] is Undefined)
    #expect(first[2] as? String == "")

    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      _ = try Utils.merge(
        target: first,
        source: ["y"],
        options: DecodeOptions(listLimit: 3, throwOnLimitExceeded: true)
      )
    }
  }

  @Test("Utils.merge - treats numeric strings and integer indices as the same property")
  func testMergeNumericPropertyKeyEquivalence() {
    let nested = ["1", "2", "3"]
    let options = DecodeOptions(listLimit: 3, throwOnLimitExceeded: true)

    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      _ = try Utils.merge(
        target: [AnyHashable("0"): nested],
        source: ["1", "", "3"],
        options: options
      )
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      _ = try Utils.merge(
        target: ["1", "", "3"],
        source: [AnyHashable("0"): nested],
        options: options
      )
    }
  }

  @Test("Utils.merge - sparse primitive-array growth counts holes but omits them from overflow")
  func testMergeSparsePrimitiveArrayLimit() throws {
    let sparse: [Any] = [Undefined.instance, Undefined.instance, "y"]

    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      _ = try Utils.merge(
        target: "x",
        source: sparse,
        options: DecodeOptions(listLimit: 3, throwOnLimitExceeded: true)
      )
    }

    let soft = try #require(
      try Utils.merge(
        target: "x",
        source: sparse,
        options: DecodeOptions(listLimit: 3)
      ) as? [AnyHashable: Any]
    )
    #expect(Utils.isOverflow(soft))
    #expect(Utils.overflowMaxIndex(soft) == 3)
    #expect(soft[AnyHashable(0)] as? String == "x")
    #expect(soft[AnyHashable(1)] == nil)
    #expect(soft[AnyHashable(2)] == nil)
    #expect(soft[AnyHashable(3)] as? String == "y")

    let withinLimit =
      try Utils.merge(
        target: "x",
        source: sparse,
        options: DecodeOptions(listLimit: 4, throwOnLimitExceeded: true)
      ) as? [Any?]
    try #require(withinLimit?.count == 4)
    #expect(withinLimit?[0] as? String == "x")
    #expect(withinLimit?[1] is Undefined)
    #expect(withinLimit?[2] is Undefined)
    #expect(withinLimit?[3] as? String == "y")
  }

  @Test("Utils.merge - handles overflow objects")
  func testMergeOverflowObjects() async throws {
    let overflow =
      try Utils.combine(
        ["a"],
        "b",
        options: DecodeOptions(listLimit: 1)
      ) as? [AnyHashable: Any]
    #expect(Utils.isOverflow(overflow))

    if let overflow {
      let merged = try Utils.merge(target: overflow, source: "c") as? [AnyHashable: Any]
      #expect(Utils.isOverflow(merged))
      if let merged {
        let cleaned = merged.filter { !Utils.isOverflowKey($0.key) }
        #expect(cleaned[AnyHashable(0)] as? String == "a")
        #expect(cleaned[AnyHashable(2)] as? String == "c")
      }

      let mergedIntoPrimitive = try Utils.merge(target: "z", source: overflow) as? [AnyHashable: Any]
      #expect(Utils.isOverflow(mergedIntoPrimitive))
      if let mergedIntoPrimitive {
        let cleaned = mergedIntoPrimitive.filter { !Utils.isOverflowKey($0.key) }
        #expect(cleaned[AnyHashable(0)] as? String == "z")
        #expect(cleaned[AnyHashable(2)] as? String == "b")
      }
    }
  }

  @Test("Utils.merge - merges an array target into overflow values by numeric index")
  func testMergeOverflowIntoArrayTarget() async throws {
    let overflow =
      try Utils.combine(
        ["a"],
        "b",
        options: DecodeOptions(listLimit: 1)
      ) as? [AnyHashable: Any]
    #expect(Utils.isOverflow(overflow))

    if let overflow {
      let merged = try Utils.merge(target: ["z"], source: overflow) as? [AnyHashable: Any]
      #expect(Utils.isOverflow(merged))

      let appended = try Utils.merge(target: merged, source: "c") as? [AnyHashable: Any]
      #expect(Utils.isOverflow(appended))
      if let appended {
        let cleaned = appended.filter { !Utils.isOverflowKey($0.key) }
        #expect(cleaned[AnyHashable(0)] as? [String] == ["z", "a"])
        #expect(cleaned[AnyHashable(1)] as? String == "b")
        #expect(cleaned[AnyHashable(2)] as? String == "c")
      }
    }
  }

  @Test("Utils.merge - array target adopts larger overflow max index from source metadata")
  func testMergeArrayTarget_OverflowSourceMaxPropagation() async throws {
    let target: [Any?] = ["z"]
    let source = Utils.markOverflow(
      [
        AnyHashable(0): "a",
        AnyHashable(1): "b",
      ],
      maxIndex: 9
    )

    let merged = try Utils.merge(target: target, source: source) as? [AnyHashable: Any]
    #expect(Utils.isOverflow(merged))
    if let merged {
      #expect(Utils.overflowMaxIndex(merged) == 9)
      #expect(merged[AnyHashable(0)] as? [String] == ["z", "a"])
      #expect(merged[AnyHashable(1)] as? String == "b")
    }
  }

  @Test("Utils.merge - overflow target merges array source by numeric index")
  func testMergeOverflowTarget_ArraySourceIndexPath() async throws {
    let target = Utils.markOverflow([AnyHashable(0): "a"], maxIndex: 2)
    let source: [Any?] = ["x", nil, Undefined.instance]

    let merged = try Utils.merge(target: target, source: source) as? [AnyHashable: Any]
    #expect(Utils.isOverflow(merged))
    if let merged {
      #expect(merged[AnyHashable(0)] as? [String] == ["a", "x"])
      #expect(merged[AnyHashable(1)] is NSNull)
      #expect(Utils.overflowMaxIndex(merged) == 2)
    }
  }

  @Test("Utils.merge - overflow target appends sequence source by index")
  func testMergeOverflowTarget_SequenceSourceAppendPath() async throws {
    let target = Utils.markOverflow([AnyHashable(0): "a"], maxIndex: 0)
    let source = OrderedSet<AnyHashable>([AnyHashable("x"), AnyHashable("y")])

    let merged = try Utils.merge(target: target, source: source) as? [AnyHashable: Any]
    #expect(Utils.isOverflow(merged))
    if let merged {
      #expect((merged[AnyHashable(1)] as? AnyHashable)?.base as? String == "x")
      #expect((merged[AnyHashable(2)] as? AnyHashable)?.base as? String == "y")
      #expect(Utils.overflowMaxIndex(merged) == 2)
    }
  }

  @Test("Utils.merge - nil target with overflow source seeds NSNull at index zero")
  func testMergeNilTarget_OverflowSourceSeedsNSNull() async throws {
    let source = Utils.markOverflow(
      [
        AnyHashable(0): "a",
        AnyHashable(2): "c",
        AnyHashable("k"): "v",
      ],
      maxIndex: 2
    )

    let merged = try Utils.merge(target: nil, source: source) as? [AnyHashable: Any]
    #expect(Utils.isOverflow(merged))
    if let merged {
      #expect(merged[AnyHashable(0)] is NSNull)
      #expect(merged[AnyHashable(1)] as? String == "a")
      #expect(merged[AnyHashable(3)] as? String == "c")
      #expect(merged[AnyHashable("k")] as? String == "v")
      #expect(Utils.overflowMaxIndex(merged) == 3)
    }
  }

  @Test("Utils.merge - array target with plain dictionary source produces keyed map")
  func testMergeArrayTarget_PlainDictionaryConversionPath() async throws {
    let target: [Any] = ["left", "right"]
    let source: [AnyHashable: Any] = [
      AnyHashable("extra"): "value",
      AnyHashable(3): "tail",
    ]

    let merged = try Utils.merge(target: target, source: source) as? [AnyHashable: Any]
    #expect(merged != nil)
    if let merged {
      #expect(merged[AnyHashable(0)] as? String == "left")
      #expect(merged[AnyHashable(1)] as? String == "right")
      #expect(merged[AnyHashable("extra")] as? String == "value")
      #expect(merged[AnyHashable(3)] as? String == "tail")
    }
  }

  @Test("Utils.merge - iterative dictionary merge preserves larger source overflow max")
  func testMergeIterativeDictionary_OverflowMaxReconciliation() async throws {
    let target = Utils.markOverflow([AnyHashable(0): "a"], maxIndex: 0)
    let source = Utils.markOverflow([AnyHashable(1): "b"], maxIndex: 10)

    let merged = try Utils.merge(target: target, source: source) as? [AnyHashable: Any]
    #expect(Utils.isOverflow(merged))
    if let merged {
      #expect(merged[AnyHashable(1)] as? String == "b")
      #expect(Utils.overflowMaxIndex(merged) == 10)
    }
  }

  @Test("Utils.merge - does not propagate child overflow max into parent overflow metadata")
  func testMergeNestedOverflowDoesNotInflateParentMax() async throws {
    let parent: [AnyHashable: Any] = Utils.markOverflow(
      [
        AnyHashable(0): Utils.markOverflow(
          [AnyHashable(100): "target-child"],
          maxIndex: 100
        )
      ],
      maxIndex: 0
    )
    let source: [AnyHashable: Any] = [
      AnyHashable(0): Utils.markOverflow(
        [AnyHashable(101): "source-child"],
        maxIndex: 101
      )
    ]

    let merged = try Utils.merge(target: parent, source: source) as? [AnyHashable: Any]
    #expect(Utils.isOverflow(merged))

    if let merged {
      #expect(Utils.overflowMaxIndex(merged) == 0)

      let appended = try Utils.merge(target: merged, source: "tail") as? [AnyHashable: Any]
      #expect(Utils.isOverflow(appended))
      #expect(appended?[AnyHashable(1)] as? String == "tail")
      #expect(appended?[AnyHashable(102)] == nil)
    }
  }

  @Test("Utils.refreshOverflowMaxIndex - recomputes max numeric key")
  func testRefreshOverflowMaxIndex() async throws {
    var dict: [AnyHashable: Any] = [
      AnyHashable(0): "a",
      AnyHashable(2): "b",
      AnyHashable(NSNumber(value: 7)): "c",
      AnyHashable("x"): "y",
      AnyHashable(Utils.overflowKey): -1,
    ]

    Utils.refreshOverflowMaxIndex(&dict)
    #expect(Utils.overflowMaxIndex(dict) == 7)
  }

  @Test("Utils.merge - handles deeply nested dictionary merges without recursion overflow")
  func testMergeDeepDictionaries_NoRecursionOverflow() async throws {
    let depth = 1_500

    var target: [String: Any] = ["left": "a"]
    var source: [String: Any] = ["right": "b"]
    for _ in 0..<depth {
      target = ["p": target]
      source = ["p": source]
    }

    let merged = try Utils.merge(target: target, source: source) as? [AnyHashable: Any]
    #expect(merged != nil)

    var node: Any? = merged
    var traversed = 0
    while traversed < depth {
      guard let dict = node as? [AnyHashable: Any] else {
        Issue.record("Expected dictionary at depth \(traversed)")
        return
      }
      guard let next = dict[AnyHashable("p")] else {
        Issue.record("Missing 'p' key at depth \(traversed)")
        return
      }
      node = next
      traversed += 1
    }

    let leaf = node as? [AnyHashable: Any]
    #expect(leaf?[AnyHashable("left")] as? String == "a")
    #expect(leaf?[AnyHashable("right")] as? String == "b")
  }

  @Test("Utils.merge handles heterogeneous containers")
  func utils_merge_coversBranches() throws {
    let undefined = Undefined.instance

    // [Any?] target merged with dictionary source
    let targetArray: [Any?] = ["a", nil, undefined]
    let sourceDict: [AnyHashable: Any] = ["extra": "value"]
    let merged1 = try Utils.merge(target: targetArray, source: sourceDict, options: .init())
    #expect(merged1 is [AnyHashable: Any])
    if let mergedDict1 = merged1 as? [AnyHashable: Any] {
      #expect(mergedDict1["extra"] as? String == "value")
      #expect(mergedDict1[0] as? String == "a")
    }

    // Dictionary target merged with array source
    let merged2 = try Utils.merge(target: merged1, source: [undefined, "tail"], options: .init())
    #expect(merged2 is [AnyHashable: Any])

    // OrderedSet union and sequence merging
    let ordered = OrderedSet<AnyHashable>([1, 2])
    let mergedOrdered = try Utils.merge(target: ordered, source: OrderedSet([2, 3]), options: .init())
    #expect(mergedOrdered is OrderedSet<AnyHashable>)
    if let orderedResult = mergedOrdered as? OrderedSet<AnyHashable> {
      #expect(!orderedResult.isEmpty)
    }

    let orderedWithSequence = try Utils.merge(
      target: OrderedSet(["a"]),
      source: [undefined, "b"],
      options: .init()
    )
    if let orderedSequenceArray = orderedWithSequence as? [Any?] {
      #expect(orderedSequenceArray.contains { ($0 as? String) == "b" })
    }

    // Set union and sequence merging
    let mergedSet = try Utils.merge(target: Set([1, 2]), source: [undefined, 3], options: .init())
    if let setResult = mergedSet as? Set<AnyHashable> {
      #expect(setResult.contains { ($0 as? Int) == 3 })
    }

    // Array target with Undefined elements and parseLists disabled
    let options = DecodeOptions(parseLists: false)
    let arrayWithUndefined: [Any] = [undefined, "a"]
    let mergedArray =
      try Utils.merge(target: arrayWithUndefined, source: ["b", undefined], options: options) as? [Any]
    #expect(mergedArray?.compactMap { $0 as? String }.contains("b") == true)

    // Array target + sequence of maps recursively merges scalar collisions.
    let targetMaps: [Any] = [["k": "v"], Undefined.instance]
    let sourceMaps: [Any] = [["k": "override"], ["new": "value"]]
    if let mergedMaps = try Utils.merge(target: targetMaps, source: sourceMaps, options: .init()) as? [Any?] {
      let first = mergedMaps[0] as? [AnyHashable: Any]
      #expect(first?["k"] as? [String] == ["v", "override"])
    }

    // Dictionary target with non-sequence source coerces key from description
    let dictTarget: [AnyHashable: Any] = ["keep": 1]
    if let mergedDict = try Utils.merge(target: dictTarget, source: "flag", options: .init()) as? [AnyHashable: Any] {
      #expect(mergedDict.keys.contains { ($0 as? String) == "flag" })
    }

    // Nil target with array source produces array with filtered Undefined
    if let mergedFromNil = try Utils.merge(target: nil, source: ["a", undefined], options: .init()) as? [Any?] {
      #expect(mergedFromNil.contains { ($0 as? String) == "a" })
    }
  }

  @Test("Utils.merge extends OrderedSet<AnyHashable> with sequences and skips Undefined")
  func utils_merge_orderedSet_anyHashable_sequence() throws {
    let undefined = Undefined.instance
    let target = OrderedSet<AnyHashable>([AnyHashable("a")])
    let merged = try Utils.merge(target: target, source: [undefined, "b", "a"], options: .init())

    if let ordered = merged as? OrderedSet<AnyHashable> {
      #expect(ordered.contains("a"))
      #expect(ordered.contains("b"))
      #expect(ordered.count == 2)
    } else {
      Issue.record("OrderedSet branch did not return OrderedSet: \(String(describing: merged))")
    }

    if let unioned = try Utils.merge(target: target, source: OrderedSet([AnyHashable("b")]), options: .init())
      as? OrderedSet<AnyHashable>
    {
      #expect(unioned.elementsEqual([AnyHashable("a"), AnyHashable("b")]))
    } else {
      Issue.record("OrderedSet union branch not exercised")
    }

    if let unchanged = try Utils.merge(target: target, source: undefined, options: .init())
      as? OrderedSet<AnyHashable>
    {
      #expect(unchanged.elementsEqual(target))
    } else {
      Issue.record("OrderedSet Undefined branch not exercised")
    }
  }

  @Test("Utils.merge unions Set<AnyHashable> with sequence input")
  func utils_merge_set_anyHashable_sequence() throws {
    let undefined = Undefined.instance
    let target = Set<AnyHashable>(["seed"])
    let merged = try Utils.merge(target: target, source: [undefined, "extra"], options: .init())

    if let setResult = merged as? Set<AnyHashable> {
      #expect(setResult.contains("seed"))
      #expect(setResult.contains("extra"))
    } else {
      Issue.record("Set branch did not return Set: \(String(describing: merged))")
    }

    if let unchanged = try Utils.merge(target: target, source: undefined, options: .init()) as? Set<AnyHashable> {
      #expect(unchanged == target)
    } else {
      Issue.record("Set Undefined branch not exercised")
    }
  }

  @Test("Utils.merge applies qs collision rules to Swift [Any] sequence indices")
  func utils_merge_arraySequenceCollisions() throws {
    let undefined = Undefined.instance
    let target = [Any](arrayLiteral: undefined, "keep")
    let source: [Any] = ["replaced", "new"]
    if let merged = try Utils.merge(target: target, source: source, options: .init(parseLists: true)) as? [Any?] {
      #expect(merged[0] as? String == "replaced")
      #expect(merged[1] as? String == "keep")
      #expect(merged[2] as? String == "new")
      #expect(merged.count == 3)
    } else {
      Issue.record("Sequence collision branch not exercised")
    }
  }

  @Test("Utils.merge promotes array target to dictionary when merging with map")
  func utils_merge_arrayToDictionaryTarget() throws {
    let undefined = Undefined.instance
    let target: [Any] = ["a", undefined]
    let sourceDict: [AnyHashable: Any] = ["b": 2]
    let merged = try Utils.merge(target: target, source: sourceDict, options: .init())
    if let dict = merged as? [AnyHashable: Any] {
      #expect(dict[0] as? String == "a")
      #expect(dict["b"] as? Int == 2)
    } else {
      Issue.record("Array→dictionary promotion not exercised")
    }
  }

  @Test("Utils.merge dictionary target consumes OrderedSet sequences")
  func utils_merge_dictionaryOrderedSetSequence() throws {
    let target: [AnyHashable: Any] = ["existing": "value"]
    let ordered = OrderedSet<AnyHashable>([AnyHashable("first"), AnyHashable(2)])

    if let merged = try Utils.merge(target: target, source: ordered, options: .init()) as? [AnyHashable: Any] {
      #expect(merged["existing"] as? String == "value")
      #expect(merged[0] as? AnyHashable == AnyHashable("first"))
      #expect(merged[1] as? AnyHashable == AnyHashable(2))
    } else {
      Issue.record("OrderedSet sequence branch not exercised")
    }
  }

  @Test("Utils.merge merges nil targets with typed [Any] sources and preserves sparse positions")
  func utils_merge_nilTarget_typedArraySource() throws {
    let source: [Any] = [Undefined.instance, "ok", 42]
    if let merged = try Utils.merge(target: nil, source: source, options: .init()) as? [Any?] {
      #expect(merged.count == 4)
      let head = merged.first.flatMap { $0 }
      #expect(head == nil)
      #expect(merged[1] is Undefined)
      #expect(merged[2] as? String == "ok")
      #expect(merged[3] as? Int == 42)
    } else {
      Issue.record("Nil-target array merge branch not exercised")
    }
  }

  @Test("Utils.merge overlays arrays with scalars when no sequence is available")
  func utils_merge_arrayAppendsScalarOnNonSequenceSource() throws {
    let undefined = Undefined.instance
    let target: [Any] = [undefined, "keep"]
    let merged = try Utils.merge(target: target, source: "tail", options: .init())

    if let out = merged as? [Any?] {
      #expect(out.count == 3)
      #expect(out.first is Undefined)
      #expect(out.last as? String == "tail")
    } else if let out = merged as? [Any] {
      #expect(out.count == 3)
      #expect(out.first is Undefined)
      #expect(out.last as? String == "tail")
    } else {
      Issue.record("Array scalar overlay branch not exercised")
    }
  }
}
