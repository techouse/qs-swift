import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension DecodeTests {
  // MARK: - qs 6.15.3 cumulative list-limit parity

  @Test("qs 6.15.3: cumulative comma growth enforces listLimit")
  func qs6153_cumulativeCommaGrowth() throws {
    let strict = DecodeOptions(listLimit: 5, comma: true, throwOnLimitExceeded: true)
    #expect(throws: DecodeError.listLimitExceeded(limit: 5)) {
      _ = try Qs.decode("a=1,2,3&a=4,5,6", options: strict)
    }

    let exact = try Qs.decode("a=1,2,3&a=4,5", options: strict)
    #expect(asStrings(exact["a"]) == ["1", "2", "3", "4", "5"])

    let soft = try Qs.decode(
      "a=1,2,3&a=4,5,6",
      options: DecodeOptions(listLimit: 5, comma: true)
    )
    let overflow = asDictString(soft["a"])
    #expect(overflow?["0"] as? String == "1")
    #expect(overflow?["5"] as? String == "6")
  }

  @Test("qs 6.15.3: duplicate scalar and bracket growth throws at the boundary")
  func qs6153_duplicateGrowthThrows() {
    let options = DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)
    for query in ["a=x&a=y", "a[]=x&a[]=y"] {
      #expect(throws: DecodeError.listLimitExceeded(limit: 1), Comment(rawValue: query)) {
        _ = try Qs.decode(query, options: options)
      }
    }
  }

  @Test("qs 6.15.3: mixed list notation enforces listLimit")
  func qs6153_mixedListGrowth() throws {
    let queries = ["a=x&a[0]=y", "a[0]=x&a=y", "a[0]=x&a[]=y"]
    let strict = DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)

    for query in queries {
      #expect(throws: DecodeError.listLimitExceeded(limit: 1), Comment(rawValue: query)) {
        _ = try Qs.decode(query, options: strict)
      }

      let decoded = try Qs.decode(query, options: DecodeOptions(listLimit: 1))
      let overflow = asDictString(decoded["a"])
      #expect(overflow?["0"] as? String == "x", Comment(rawValue: query))
      #expect(overflow?["1"] as? String == "y", Comment(rawValue: query))
    }
  }

  @Test("qs 6.17.2: sparse elements after a scalar count present elements (#649)")
  func qs6172_sparseScalarMergeCountsElements() throws {
    // qs 6.15.3 counted the holes of `a[2]` and overflowed; qs 6.17.2 counts two elements.
    let query = "a=x&a[2]=y"

    let strict = try Qs.decode(query, options: DecodeOptions(listLimit: 3, throwOnLimitExceeded: true))
    #expect(asStrings(strict["a"]) == ["x", "y"])

    let soft = try Qs.decode(query, options: DecodeOptions(listLimit: 3))
    #expect(asStrings(soft["a"]) == ["x", "y"])

    let withinLimit = try Qs.decode(
      query,
      options: DecodeOptions(listLimit: 4, throwOnLimitExceeded: true)
    )
    #expect(asStrings(withinLimit["a"]) == ["x", "y"])
  }

  @Test("qs 6.15.3: threshold index maps preserve overflow metadata across mixed merges")
  func qs6153_thresholdIndexOverflowMetadata() throws {
    let cases: [(String, Int, [String: String])] = [
      ("a[1]=x&a=y", 1, ["1": "x", "2": "y"]),
      // qs 6.17.2: an index past listLimit keeps its key when a scalar comes first
      ("a=x&a[1]=y", 1, ["0": "x", "1": "y"]),
      ("a[1]=x&a[]=y", 1, ["0": "y", "1": "x"]),
      ("a[0]=x&a=y", -1, ["0": "x", "1": "y"]),
      ("a=x&a[0]=y", -1, ["0": "x", "1": "y"]),
    ]

    for (query, limit, expected) in cases {
      let decoded = try Qs.decode(query, options: DecodeOptions(listLimit: limit))
      let overflow = asDictString(decoded["a"])
      #expect(overflow?.count == expected.count, Comment(rawValue: query))
      for (key, value) in expected {
        #expect(overflow?[key] as? String == value, Comment(rawValue: query))
      }
    }
  }

  @Test("canonical numeric bracket indices stop at 2^53 - 1 with checked overflow arithmetic (Decision D9)")
  func canonicalNumericBracketIndicesStopAtMaxSafeInteger() throws {
    // Keys >= 2^53 (including 9007199254740992 and 9007199254740994) stay ordinary string
    // dictionary keys and are never rejected by throwOnLimitExceeded.
    for index in [
      "9007199254740992",
      "9007199254740993",
      "9007199254740994",
      String(Int64.max - 1),
      String(Int64.max),
      "99999999999999999999999999",
    ] {
      for shouldThrow in [false, true] {
        let opts = DecodeOptions(throwOnLimitExceeded: shouldThrow)
        let forward = try Qs.decode("a[\(index)]=x&a=y", options: opts)
        let values = try #require(forward["a"] as? [Any])
        try #require(values.count == 2)
        let indexed = try #require(values.first as? [String: Any])
        #expect(indexed[index] as? String == "x", Comment(rawValue: index))
        #expect(values[1] as? String == "y", Comment(rawValue: index))

        let reverse = try Qs.decode("a=y&a[\(index)]=x", options: opts)
        let reverseValues = try #require(reverse["a"] as? [Any])
        try #require(reverseValues.count == 2)
        #expect(reverseValues.first as? String == "y", Comment(rawValue: index))
        let reverseIndexed = try #require(reverseValues[1] as? [String: Any])
        #expect(reverseIndexed[index] as? String == "x", Comment(rawValue: index))
      }
    }

    // Repeated append after 2^53: stays a plain conflict list instead of JS float64 overwrite.
    let twoAppendAboveCap = try Qs.decode("a[9007199254740992]=x&a=y&[a]=z")
    #expect(
      deepEqual(
        twoAppendAboveCap,
        ["a": [["9007199254740992": "x"], "y", "z"] as [Any]]
      )
    )

    // 2^53 - 1 is the maximum canonical index: triggers listLimit and increments without float64 loss.
    #expect(throws: DecodeError.listLimitExceeded(limit: 20)) {
      _ = try Qs.decode(
        "a[9007199254740991]=x&a=y",
        options: DecodeOptions(throwOnLimitExceeded: true)
      )
    }

    let twoAppendAtCap = try Qs.decode("a[9007199254740991]=x&a=y&[a]=z")
    let twoAppendMap = try #require(asDictString(twoAppendAtCap["a"]))
    #expect(twoAppendMap.count == 3)
    #expect(twoAppendMap["9007199254740991"] as? String == "x")
    #expect(twoAppendMap["9007199254740992"] as? String == "y")
    #expect(twoAppendMap["9007199254740993"] as? String == "z")

    // Explicit non-canonical key at 2^53 is preserved; append skips to 2^53 + 1.
    let explicitBeforeAppend = try Qs.decode(
      "a[9007199254740991]=x&a[9007199254740992]=kept&a=y"
    )
    let explicitBeforeMap = try #require(asDictString(explicitBeforeAppend["a"]))
    #expect(explicitBeforeMap.count == 3)
    #expect(explicitBeforeMap["9007199254740991"] as? String == "x")
    #expect(explicitBeforeMap["9007199254740992"] as? String == "kept")
    #expect(explicitBeforeMap["9007199254740993"] as? String == "y")

    // Explicit non-canonical key arriving after generated 2^53 merges rather than overwriting.
    let explicitAfterAppend = try Qs.decode(
      "a[9007199254740991]=x&a=y&a[9007199254740992]=kept"
    )
    #expect(
      deepEqual(
        explicitAfterAppend,
        [
          "a": [
            "9007199254740991": "x",
            "9007199254740992": ["y", "kept"],
          ] as [String: Any]
        ]
      )
    )
  }

  @Test("qs 6.17.2: list values merged into an overflowed list are appended")
  func qs6172_overflowValuesMergeWithBracketAssignments() throws {
    // An overflow map stands for a list past listLimit, so a list merged into it appends after
    // the highest index instead of merging into index 0 (qs 6.17.2, #670).
    let cases: [(String, [String: Any])] = [
      (
        "a=1,2&a[]=x",
        ["0": "1", "1": "2", "2": "x"]
      ),
      (
        "a[]=x&a=1,2",
        ["0": "x", "1": "1", "2": "2"]
      ),
      (
        "a=x&a=x&a[]=x",
        ["0": "x", "1": "x", "2": "x"]
      ),
    ]

    for (query, expected) in cases {
      let decoded = try Qs.decode(
        query,
        options: DecodeOptions(listLimit: 1, comma: true)
      )
      let actual = try #require(decoded["a"] as? [String: Any])
      #expect(NSDictionary(dictionary: actual).isEqual(to: expected), Comment(rawValue: query))
    }

    let sparse = try Qs.decode(
      "a=1,2&a[2]=z&a[]=x",
      options: DecodeOptions(listLimit: 2, comma: true)
    )
    let sparseValue = try #require(sparse["a"] as? [String: Any])
    #expect(
      NSDictionary(dictionary: sparseValue)
        .isEqual(
          to: ["0": "1", "1": "2", "2": "z", "3": "x"]
        )
    )
  }

  @Test("qs 6.15.3: nested bracket growth enforces the cumulative limit")
  func qs6153_nestedBracketGrowth() throws {
    let query = "a[0][]=1&a[0][]=2&a[0][]=3"
    let decoded = try Qs.decode(
      query,
      options: DecodeOptions(listLimit: 3, throwOnLimitExceeded: true)
    )
    #expect(as2DStrings(decoded["a"] as Any?) == [["1", "2", "3"]])

    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      _ = try Qs.decode(
        query,
        options: DecodeOptions(listLimit: 2, throwOnLimitExceeded: true)
      )
    }
  }

  @Test("qs 6.15.3: nested comma arrays merge before enforcing listLimit")
  func qs6153_nestedCommaArraysMergeBeforeLimitEnforcement() throws {
    let query = "a[0]=1,2&a[]=1,,3"

    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      _ = try Qs.decode(
        query,
        options: DecodeOptions(listLimit: 3, comma: true, throwOnLimitExceeded: true)
      )
    }

    let decoded = try Qs.decode(
      query,
      options: DecodeOptions(listLimit: 3, comma: true)
    )
    let outer = try #require(decoded["a"] as? [Any])
    let inner = try #require(asDictString(outer.first))
    #expect(inner["0"] as? String == "1")
    #expect(inner["1"] as? String == "2")
    #expect(inner["2"] as? String == "1")
    #expect(inner["3"] as? String == "")
    #expect(inner["4"] as? String == "3")
  }

  @Test("qs 6.17.1: sparse array collisions count present elements against listLimit")
  func qs6171_sparseArrayCollisionsCountPresentElements() throws {
    // qs 6.15.3 counted the holes of the sparse list too and overflowed; qs 6.17.1 counts
    // the three present elements, which fit a limit of 3.
    let query = "a[2]=1,2&a[]=1,2&a[0]=y"
    for throwing in [false, true] {
      let decoded = try Qs.decode(
        query,
        options: DecodeOptions(listLimit: 3, comma: true, throwOnLimitExceeded: throwing)
      )
      let list = try #require(decoded["a"] as? [Any])
      try #require(list.count == 3)
      #expect(list[0] as? [String] == ["1", "2"])
      #expect(list[1] as? [String] == ["1", "2"])
      #expect(list[2] as? String == "y")
    }
  }

  @Test("qs 6.17.1: sparse positions do not count toward listLimit")
  func qs6171_sparsePositionsDoNotCountTowardLimit() throws {
    let query = "a=x&a[1]&a[]=y"
    for throwing in [false, true] {
      let decoded = try Qs.decode(
        query,
        options: DecodeOptions(listLimit: 3, throwOnLimitExceeded: throwing)
      )
      #expect(asStrings(decoded["a"]) == ["x", "", "y"])
    }
  }

  @Test("qs 6.15.3: numeric string and integer keys collide when lists are disabled")
  func qs6153_numericPropertyKeysCollideWhenListsAreDisabled() throws {
    let cases: [(query: String, nested: [String])] = [
      ("a[0]=1,2,3&a=1,,3", ["1", "2", "3", "1"]),
      ("a=1,,3&a[0]=1,2,3", ["1", "1", "2", "3"]),
    ]

    for item in cases {
      #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
        _ = try Qs.decode(
          item.query,
          options: DecodeOptions(
            listLimit: 3,
            comma: true,
            parseLists: false,
            throwOnLimitExceeded: true
          )
        )
      }

      let decoded = try Qs.decode(
        item.query,
        options: DecodeOptions(listLimit: 3, comma: true, parseLists: false)
      )
      let outer = try #require(asDictString(decoded["a"]))
      let nested = try #require(asDictString(outer["0"]))
      for (index, expected) in item.nested.enumerated() {
        #expect(nested[String(index)] as? String == expected)
      }
      #expect(outer["1"] as? String == "")
      #expect(outer["2"] as? String == "3")
    }
  }

  @Test("qs 6.17.2: falsy scalar merges grow lists like any value (#651)")
  func qs6172_falsyScalarMergeGrowsList() throws {
    // qs 6.15.3 dropped the empty value; qs 6.17.2 merges it, so it counts toward the limit.
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Qs.decode("a[0]=x&a=", options: DecodeOptions(listLimit: 1, throwOnLimitExceeded: true))
    }
    let soft = try Qs.decode("a[0]=x&a=", options: DecodeOptions(listLimit: 1))
    let overflow = try #require(asDictString(soft["a"]))
    #expect(overflow.count == 2)
    #expect(overflow["0"] as? String == "x")
    #expect(overflow["1"] as? String == "")
    #expect(asStrings(try Qs.decode("a[0]=x&a=")["a"]) == ["x", ""])
  }

  @Test("qs 6.17.2: numeric entities keep the comma list, which is flattened on overflow")
  func qs6172_numericEntitiesKeepCommaListBeforeSoftOverflow() throws {
    let decoded = try Qs.decode(
      "a=x&a=%26%239786%3B,%26%239787%3B",
      options: DecodeOptions(
        listLimit: 1,
        charset: .isoLatin1,
        comma: true,
        interpretNumericEntities: true
      )
    )
    let overflow = try #require(asDictString(decoded["a"]))
    // qs 6.17.1 nested the overflowed group; qs 6.17.2 flattens it after the existing value.
    #expect(overflow.count == 3)
    #expect(overflow["0"] as? String == "x")
    #expect(overflow["1"] as? String == "☺")
    #expect(overflow["2"] as? String == "☻")
  }

  @Test("qs 6.15.3: negative listLimit overflows duplicate growth")
  func qs6153_negativeLimitDuplicateGrowth() throws {
    let decoded = try Qs.decode("a=x&a=y", options: DecodeOptions(listLimit: -1))
    let overflow = asDictString(decoded["a"])
    #expect(overflow?["0"] as? String == "x")
    #expect(overflow?["1"] as? String == "y")

    // qs 6.17.0 (#627): a single scalar builds no list, so only the duplicate throws.
    let single = try Qs.decode("a=x", options: DecodeOptions(listLimit: -1, throwOnLimitExceeded: true))
    #expect(single["a"] as? String == "x")
    #expect(throws: DecodeError.listLimitExceeded(limit: -1)) {
      _ = try Qs.decode(
        "a=x&a=y",
        options: DecodeOptions(listLimit: -1, throwOnLimitExceeded: true)
      )
    }
  }

  // MARK: - List limit + disabling list parsing
  // NOTE: numeric “map” keys are strings in Swift ("0","1",...)

  @Test("decode - list limit overrides")
  func testDecode_ListLimitOverrides() async throws {
    do {
      let r = try Qs.decode("a[0]=b", options: DecodeOptions(listLimit: -1))
      let a = r["a"] as? [String: Any]
      #expect((a?["0"] as? String) == "b")
    }
    do {
      let r = try Qs.decode("a[0]=b", options: DecodeOptions(listLimit: 0))
      let a = r["a"] as? [String: Any]
      #expect((a?["0"] as? String) == "b")
    }
    do {
      let r = try Qs.decode("a[-1]=b", options: DecodeOptions(listLimit: -1))
      let a = r["a"] as? [String: Any]
      #expect((a?["-1"] as? String) == "b")
    }
    do {
      let r = try Qs.decode("a[-1]=b", options: DecodeOptions(listLimit: 0))
      let a = r["a"] as? [String: Any]
      #expect((a?["-1"] as? String) == "b")
    }
    do {
      let r = try Qs.decode("a[0]=b&a[1]=c", options: DecodeOptions(listLimit: -1))
      let a = r["a"] as? [String: Any]
      #expect((a?["0"] as? String) == "b")
      #expect((a?["1"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a[0]=b&a[1]=c", options: DecodeOptions(listLimit: 0))
      let a = r["a"] as? [String: Any]
      #expect((a?["0"] as? String) == "b")
      #expect((a?["1"] as? String) == "c")
    }
  }

  @Test("decode - disable list parsing")
  func testDecode_DisableListParsing() async throws {
    let r1 = try Qs.decode("a[0]=b&a[1]=c", options: DecodeOptions(parseLists: false))
    let a1 = r1["a"] as? [String: Any]
    #expect((a1?["0"] as? String) == "b")
    #expect((a1?["1"] as? String) == "c")

    let r2 = try Qs.decode("a[]=b", options: DecodeOptions(parseLists: false))
    let a2 = r2["a"] as? [String: Any]
    #expect((a2?["0"] as? String) == "b")
  }
}

// MARK: - List limit

@Suite("list limit")
struct ListLimitTests {
  @Test("no error when list is within limit")
  func listWithinLimit() throws {
    let r = try Qs.decode(
      "a[]=1&a[]=2&a[]=3",
      options: .init(listLimit: 5, throwOnLimitExceeded: true)
    )
    #expect((r["a"] as? [String]) == ["1", "2", "3"])
  }

  @Test("throws when list limit exceeded")
  func listLimitExceededThrows() {
    var didThrow = false
    do {
      _ = try Qs.decode(
        "a[]=1&a[]=2&a[]=3&a[]=4",
        options: .init(listLimit: 3, throwOnLimitExceeded: true)
      )
    } catch let e as DecodeError {
      if case .listLimitExceeded(let limit) = e { #expect(limit == 3) }
      didThrow = true
    } catch { didThrow = true }
    #expect(didThrow)
  }

  @Test("converts list to map when index > limit")
  func listBecomesMapWhenIndexBeyondLimit() throws {
    let r = try Qs.decode(
      "a[1]=1&a[2]=2&a[3]=3&a[4]=4&a[5]=5&a[6]=6",
      options: .init(listLimit: 5)
    )
    let a = r["a"] as? [String: Any]
    #expect(a?["1"] as? String == "1")
    #expect(a?["6"] as? String == "6")
    #expect(a?.count == 6)
  }

  @Test("handles list limit of zero correctly")
  func listLimitZero() throws {
    let r = try Qs.decode("a[]=1&a[]=2", options: .init(listLimit: 0))
    let a = asDictString(r["a"])
    #expect((a?["0"] as? String) == "1")
    #expect((a?["1"] as? String) == "2")
    #expect(a?.count == 2)
  }

  @Test("list limit applies to [] overflow")
  func listLimitAppliesToEmptyBracketOverflow() throws {
    let attack = Array(repeating: "a[]=x", count: 105).joined(separator: "&")
    let result = try Qs.decode(attack, options: .init(listLimit: 100))
    let a = asDictString(result["a"])
    #expect(a?.count == 105)
    #expect((a?["0"] as? String) == "x")
    #expect((a?["104"] as? String) == "x")
  }

  @Test("list limit boundary conditions for []")
  func listLimitBoundaryConditions() throws {
    do {
      let result = try Qs.decode(
        "a[]=1&a[]=2&a[]=3",
        options: .init(listLimit: 3)
      )
      #expect(asStrings(result["a"]) == ["1", "2", "3"])
    }
    do {
      let result = try Qs.decode(
        "a[]=1&a[]=2&a[]=3&a[]=4",
        options: .init(listLimit: 3)
      )
      let a = asDictString(result["a"])
      #expect((a?["0"] as? String) == "1")
      #expect((a?["3"] as? String) == "4")
      #expect(a?.count == 4)
    }
    do {
      let result = try Qs.decode(
        "a[]=1&a[]=2",
        options: .init(listLimit: 1)
      )
      let a = asDictString(result["a"])
      #expect((a?["0"] as? String) == "1")
      #expect((a?["1"] as? String) == "2")
      #expect(a?.count == 2)
    }
  }

  @Test("list limit applies to duplicate keys")
  func listLimitAppliesToDuplicateKeys() throws {
    let under = try Qs.decode("a=b&a=c&a=d", options: .init(listLimit: 20))
    #expect(asStrings(under["a"]) == ["b", "c", "d"])

    let over = try Qs.decode("a=b&a=c&a=d", options: .init(listLimit: 2))
    let a = asDictString(over["a"])
    #expect((a?["0"] as? String) == "b")
    #expect((a?["2"] as? String) == "d")
    #expect(a?.count == 3)
  }

  @Test("negative list limit throws (when throwOnLimitExceeded = true)")
  func negativeListLimitThrows() {
    var didThrow = false
    do {
      _ = try Qs.decode(
        "a[]=1&a[]=2",
        options: .init(listLimit: -1, throwOnLimitExceeded: true)
      )
    } catch { didThrow = true }
    #expect(didThrow)
  }

  @Test("applies list limit to nested lists")
  func nestedListsRespectLimit() {
    var didThrow = false
    do {
      _ = try Qs.decode(
        "a[0][]=1&a[0][]=2&a[0][]=3&a[0][]=4",
        options: .init(listLimit: 3, throwOnLimitExceeded: true)
      )
    } catch { didThrow = true }
    #expect(didThrow)
  }
}
