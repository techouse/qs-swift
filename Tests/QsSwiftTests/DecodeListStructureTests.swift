import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension DecodeTests {
  @Test("decode - nested list handling in parseObject")
  func testDecode_NestedListHandling() async throws {
    // a) Round trip: a = [[ "nested" ]]
    let query1 = try Qs.encode(["a": [["nested"]]])
    let result1 = try Qs.decode(query1)
    #expect(as2DStrings(result1["a"] as Any?) == [["nested"]])

    // b) From string: a[0][0]=value  -> a = [[ "value" ]]
    let result2 = try Qs.decode("a[0][0]=value", options: DecodeOptions(depth: 5))
    #expect(as2DStrings(result2["a"] as Any?) == [["value"]])

    // c) a[0][]=first&a[0][]=second  -> a = [[ "first", "second" ]]
    let result3 = try Qs.decode("a[0][]=first&a[0][]=second")
    #expect(as2DStrings(result3["a"] as Any?) == [["first", "second"]])

    // d) a[0][2]=third  -> a = [[ "third" ]]
    let result4 = try Qs.decode("a[0][2]=third")
    #expect(as2DStrings(result4["a"] as Any?) == [["third"]])
  }

  @Test("Decoder.parseObject treats [] as dictionary key when lists are disabled")
  func parseObject_treatsEmptySegmentAsDictionaryKey() throws {
    let options = DecodeOptions(parseLists: false)
    let parsed = try Decoder.parseObject(
      chain: ["[]"],
      value: "value",
      options: options,
      valuesParsed: true
    )
    let dict = parsed as? [String: Any]
    #expect(dict?["0"] as? String == "value")
  }

  @Test("Decoder.parseObject normalizes optional arrays into NSNull placeholders")
  func parseObject_normalizesOptionalArrays() throws {
    let options = DecodeOptions(allowEmptyLists: true, strictNullHandling: true)
    let list: [Any?] = ["alpha", nil, Undefined.instance]
    let parsed = try Decoder.parseObject(
      chain: ["[]"],
      value: list,
      options: options,
      valuesParsed: true
    )
    let array = parsed as? [Any]
    #expect(array?.count == 3)
    #expect(array?[0] as? String == "alpha")

    let bridged = array as? NSArray
    #expect(bridged?[1] is NSNull)
    #expect(bridged?[2] is Undefined)
  }

  @Test("Decoder.parseObject maps optional array leaves to NSNull placeholders")
  func parseObject_optionalArrayLeafProducesNSNulls() throws {
    let options = DecodeOptions(allowEmptyLists: true)
    let list: [Any?] = ["first", nil, nil]
    let parsed = try Decoder.parseObject(
      chain: ["[]"],
      value: list,
      options: options,
      valuesParsed: true
    )

    let bridged = parsed as? NSArray
    #expect(bridged?.count == 3)
    #expect(bridged?[0] as? String == "first")
    #expect(bridged?[1] is NSNull)
    #expect(bridged?[2] is NSNull)
  }

  @Test("Decoder.parseObject reuses nested list length when appending []")
  func parseObject_reusesExistingListLength() throws {
    let nested: [Any?] = [[Any?](["existing", "values"])]
    let parsed = try Decoder.parseObject(
      chain: ["0", "[]"],
      value: nested,
      options: DecodeOptions(),
      valuesParsed: true
    )
    let dict = parsed as? [String: Any]
    let list = dict?["0"] as? [Any]
    #expect(list?.count == 1)
    let inner = list?.first as? [Any]
    #expect(inner?.count == 2)
    #expect(inner?.first as? String == "existing")
    #expect(inner?.last as? String == "values")
  }

  @Test("Decoder.parseObject falls back to zero list length for non-integer parent keys")
  func parseObject_nonIntegerParentKeyFallsBackToZeroListLength() throws {
    let parsed = try Decoder.parseObject(
      chain: ["parent", "[]"],
      value: "new",
      options: DecodeOptions(),
      valuesParsed: false
    )

    let dict = parsed as? [String: Any]
    let list = dict?["parent"] as? [Any]
    #expect(list?.count == 1)
    #expect(list?.first as? String == "new")
  }

  @Test("allows empty lists in obj values")
  func testAllowEmptyListsInObj() async throws {
    do {
      let r = try Qs.decode("foo[]&bar=baz", options: DecodeOptions(allowEmptyLists: true))
      #expect(asStrings(r["foo"]) == [])
      #expect((r["bar"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode("foo[]&bar=baz", options: DecodeOptions(allowEmptyLists: false))
      #expect(asStrings(r["foo"]) == [""])
      #expect((r["bar"] as? String) == "baz")
    }
  }

  @Test("allowEmptyLists + strictNullHandling")
  func testAllowEmptyLists_StrictNullHandling() async throws {
    // Requires Decoder.parseObject to treat NSNull like "empty" when allowEmptyLists is true.
    let r = try Qs.decode(
      "testEmptyList[]",
      options: DecodeOptions(allowEmptyLists: true, strictNullHandling: true)
    )
    #expect(asStrings(r["testEmptyList"]) == [])
  }

  @Test("parses a simple list")
  func testSimpleList() async throws {
    let r = try Qs.decode("a=b&a=c")
    #expect(asStrings(r["a"]) == ["b", "c"])
  }

  @Test("parses an explicit list")
  func testExplicitList() async throws {
    do {
      let r = try Qs.decode("a[]=b")
      #expect(asStrings(r["a"]) == ["b"])
    }
    do {
      let r = try Qs.decode("a[]=b&a[]=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a[]=b&a[]=c&a[]=d")
      #expect(asStrings(r["a"]) == ["b", "c", "d"])
    }
  }

  @Test("parses a mix of simple and explicit lists")
  func testMixedLists() async throws {
    do {
      let r = try Qs.decode("a=b&a[]=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a[]=b&a=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a[0]=b&a=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a=b&a[0]=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }

    do {
      let r = try Qs.decode("a[1]=b&a=c", options: DecodeOptions(listLimit: 20))
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a[]=b&a=c", options: DecodeOptions(listLimit: 0))
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect((a?["1"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a[]=b&a=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }

    do {
      let r = try Qs.decode("a=b&a[1]=c", options: DecodeOptions(listLimit: 20))
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a=b&a[]=c", options: DecodeOptions(listLimit: 0))
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect((a?["1"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a=b&a[]=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
  }

  @Test("parses a nested list")
  func testNestedList() async throws {
    do {
      let r = try Qs.decode("a[b][]=c&a[b][]=d")
      let a = r["a"] as? [String: Any]
      #expect(asStrings(a?["b"]) == ["c", "d"])
    }
    do {
      let r = try Qs.decode("a[>=]=25")
      let a = r["a"] as? [String: Any]
      #expect((a?[">="] as? String) == "25")
    }
  }

  @Test("decodes nested lists with parentKey not null")
  func testNestedListWithIndexParent() async throws {
    let r = try Qs.decode("a[0][]=b")
    #expect(as2DStrings(r["a"]) == [["b"]])
  }

  @Test("decode - allows to specify list indices")
  func testDecode_ListIndices() async throws {
    do {
      let r = try Qs.decode("a[1]=c&a[0]=b&a[2]=d")
      #expect(asStrings(r["a"]) == ["b", "c", "d"])
    }
    do {
      let r = try Qs.decode("a[1]=c&a[0]=b")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a[1]=c", options: DecodeOptions(listLimit: 20))
      #expect(asStrings(r["a"]) == ["c"])
    }
    do {
      // listLimit = 0 → all explicit numeric indices stay map keys
      let r = try Qs.decode("a[1]=c", options: DecodeOptions(listLimit: 0))
      let a = asDictString(r["a"])
      #expect((a?["1"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a[1]=c")
      #expect(asStrings(r["a"]) == ["c"])
    }
    do {
      // parseLists = false → keep indices as *string* keys
      let r = try Qs.decode("a[0]=b&a[2]=c", options: DecodeOptions(parseLists: false))
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect((a?["2"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a[0]=b&a[2]=c", options: DecodeOptions(parseLists: true))
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a[1]=b&a[15]=c", options: DecodeOptions(parseLists: false))
      let a = asDictString(r["a"])
      #expect((a?["1"] as? String) == "b")
      #expect((a?["15"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a[1]=b&a[15]=c", options: DecodeOptions(parseLists: true))
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
  }

  @Test("decode - limits specific list indices to listLimit")
  func testDecode_ListIndexLimit() async throws {
    do {
      let r = try Qs.decode("a[19]=a", options: DecodeOptions(listLimit: 20))
      #expect(asStrings(r["a"]) == ["a"])
    }
    do {
      let r = try Qs.decode("a[20]=a", options: DecodeOptions(listLimit: 20))
      let a = asDictString(r["a"])
      #expect((a?["20"] as? String) == "a")
    }
    do {
      let r = try Qs.decode("a[20]=a")
      let a = asDictString(r["a"])
      #expect((a?["20"] as? String) == "a")
    }
    do {
      let r = try Qs.decode("a[21]=a")
      let a = asDictString(r["a"])
      #expect((a?["21"] as? String) == "a")
    }
    do {
      #expect(throws: DecodeError.listLimitExceeded(limit: 20)) {
        _ = try Qs.decode(
          "a[20]=a",
          options: DecodeOptions(listLimit: 20, throwOnLimitExceeded: true)
        )
      }
    }
  }

  @Test("decode - transforms lists to maps")
  func testDecode_ListsToMaps() async throws {
    do {
      let r = try Qs.decode("foo[0]=bar&foo[bad]=baz")
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode("foo[bad]=baz&foo[0]=bar")
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo[bad]=baz&foo[]=bar")
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo[]=bar&foo[bad]=baz")
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode("foo[bad]=baz&foo[]=bar&foo[]=foo")
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["1"] as? String) == "foo")
    }
    do {
      let r = try Qs.decode("foo[0][a]=a&foo[0][b]=b&foo[1][a]=aa&foo[1][b]=bb")
      let foo = r["foo"] as? [Any]
      let m0 = foo?[0] as? [String: Any]
      let m1 = foo?[1] as? [String: Any]
      #expect((m0?["a"] as? String) == "a")
      #expect((m0?["b"] as? String) == "b")
      #expect((m1?["a"] as? String) == "aa")
      #expect((m1?["b"] as? String) == "bb")
    }
  }

  @Test("decode - transforms lists to maps (dot notation)")
  func testDecode_ListsToMaps_DotNotation() async throws {
    do {
      let r = try Qs.decode(
        "foo[0].baz=bar&fool.bad=baz",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let zero = foo?.first as? [String: Any]
      #expect((zero?["baz"] as? String) == "bar")
      let fool = r["fool"] as? [String: Any]
      #expect((fool?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode(
        "foo[0].baz=bar&fool.bad.boo=baz",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let zero = foo?.first as? [String: Any]
      #expect((zero?["baz"] as? String) == "bar")
      let fool = r["fool"] as? [String: Any]
      let bad = fool?["bad"] as? [String: Any]
      #expect((bad?["boo"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode(
        "foo[0][0].baz=bar&fool.bad=baz",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let level1 = foo?.first as? [Any]
      let level2 = level1?.first as? [String: Any]
      #expect((level2?["baz"] as? String) == "bar")
      let fool = r["fool"] as? [String: Any]
      #expect((fool?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode(
        "foo[0].baz[0]=15&foo[0].bar=2",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let zero = foo?.first as? [String: Any]
      #expect(asStrings(zero?["baz"]) == ["15"])
      #expect((zero?["bar"] as? String) == "2")
    }
    do {
      let r = try Qs.decode(
        "foo[0].baz[0]=15&foo[0].baz[1]=16&foo[0].bar=2",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let zero = foo?.first as? [String: Any]
      #expect(asStrings(zero?["baz"]) == ["15", "16"])
      #expect((zero?["bar"] as? String) == "2")
    }
    do {
      let r = try Qs.decode("foo.bad=baz&foo[0]=bar", options: DecodeOptions(allowDots: true))
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo.bad=baz&foo[]=bar", options: DecodeOptions(allowDots: true))
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo[]=bar&foo.bad=baz", options: DecodeOptions(allowDots: true))
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode(
        "foo.bad=baz&foo[]=bar&foo[]=foo",
        options: DecodeOptions(allowDots: true)
      )
      let foo = asDictAnyHashable(r["foo"])
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["1"] as? String) == "foo")
    }
    do {
      let r = try Qs.decode(
        "foo[0].a=a&foo[0].b=b&foo[1].a=aa&foo[1].b=bb",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let m0 = foo?[0] as? [String: Any]
      let m1 = foo?[1] as? [String: Any]
      #expect((m0?["a"] as? String) == "a")
      #expect((m0?["b"] as? String) == "b")
      #expect((m1?["a"] as? String) == "aa")
      #expect((m1?["b"] as? String) == "bb")
    }
  }

  @Test("decode - correctly prunes undefined values when converting a list to a map")
  func testDecode_PruneUndefinedOnListToMap() async throws {
    let r = try Qs.decode("a[2]=b&a[99999999]=c")
    let a = asDictAnyHashable(r["a"])
    #expect((a?["2"] as? String) == "b")
    #expect((a?["99999999"] as? String) == "c")
  }

  @Test("decode - parses lists of maps")
  func testDecode_ListOfMaps() async throws {
    do {
      let r = try Qs.decode("a[][b]=c")
      let a = r["a"] as? [Any]
      let m0 = a?.first as? [String: Any]
      #expect((m0?["b"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a[0][b]=c")
      let a = r["a"] as? [Any]
      let m0 = a?.first as? [String: Any]
      #expect((m0?["b"] as? String) == "c")
    }
  }

  @Test("decode - allows for empty strings in lists")
  func testDecode_EmptyStringsInLists() async throws {
    do {
      let r = try Qs.decode("a[]=b&a[]=&a[]=c")
      #expect(asStrings(r["a"]) == ["b", "", "c"])
    }
    do {
      let r = try Qs.decode(
        "a[0]=b&a[1]&a[2]=c&a[19]=",
        options: DecodeOptions(listLimit: 20, strictNullHandling: true)
      )
      let arr = r["a"] as? [Any]
      #expect((arr?[0] as? String) == "b")
      #expect(isNSNullValue(arr?[1]))
      #expect((arr?[2] as? String) == "c")
      #expect((arr?[3] as? String) == "")
    }
    do {
      let r = try Qs.decode(
        "a[]=b&a[]&a[]=c&a[]=",
        options: DecodeOptions(listLimit: 0, strictNullHandling: true)
      )
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect(isNSNullValue(a?["1"]))
      #expect((a?["2"] as? String) == "c")
      #expect((a?["3"] as? String) == "")
    }
    do {
      let r = try Qs.decode(
        "a[0]=b&a[1]=&a[2]=c&a[19]",
        options: DecodeOptions(listLimit: 20, strictNullHandling: true)
      )
      let arr = r["a"] as? [Any]
      #expect((arr?[0] as? String) == "b")
      #expect((arr?[1] as? String) == "")
      #expect((arr?[2] as? String) == "c")
      #expect(isNSNullValue(arr?[3]))
    }
    do {
      let r = try Qs.decode(
        "a[]=b&a[]=&a[]=c&a[]",
        options: DecodeOptions(listLimit: 0, strictNullHandling: true)
      )
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect((a?["1"] as? String) == "")
      #expect((a?["2"] as? String) == "c")
      #expect(isNSNullValue(a?["3"]))
    }
    do {
      let r = try Qs.decode("a[]=&a[]=b&a[]=c")
      #expect(asStrings(r["a"]) == ["", "b", "c"])
    }
  }

  @Test("decode - compacts sparse lists")
  func testDecode_CompactsSparseLists() async throws {
    // a[10]=1&a[2]=2  -> ["2","1"]
    do {
      let r = try Qs.decode("a[10]=1&a[2]=2", options: DecodeOptions(listLimit: 20))
      #expect(asStrings(r["a"]) == ["2", "1"])
    }

    // a[1][b][2][c]=1 -> ["a": [ { "b": [ { "c": "1" } ] } ]]
    do {
      let r = try Qs.decode("a[1][b][2][c]=1", options: DecodeOptions(listLimit: 20))
      let a = arrayElements(r["a"])
      #expect(a?.count == 1)

      if let level1 = a?.first.flatMap(asDictString) {
        let bArr = arrayElements(level1["b"])
        #expect(bArr?.count == 1)

        if let firstMap = bArr?.first.flatMap(asDictString) {
          #expect((firstMap["c"] as? String) == "1")
        } else {
          Issue.record("Expected nested map at a[0].b[0]")
        }
      } else {
        Issue.record("Expected dictionary at a[0]")
      }
    }

    // a[1][2][3][c]=1 -> ["a": [[[ { "c": "1" } ]]]]
    do {
      let r = try Qs.decode("a[1][2][3][c]=1", options: DecodeOptions(listLimit: 20))
      let a = arrayElements(r["a"])
      #expect(a?.count == 1)

      if let l1 = a?.first.flatMap(arrayElements) {
        #expect(l1.count == 1)

        if let l2 = l1.first.flatMap(arrayElements) {
          #expect(l2.count == 1)

          if let l3 = l2.first.flatMap(asDictString) {
            #expect((l3["c"] as? String) == "1")
          } else {
            Issue.record("Expected dictionary at a[0][0][0]")
          }
        } else {
          Issue.record("Expected array at a[0][0]")
        }
      } else {
        Issue.record("Expected array at a[0]")
      }
    }

    // a[1][2][3][c][1]=1 -> ["a": [[[ { "c": ["1"] } ]]]]
    do {
      let r = try Qs.decode("a[1][2][3][c][1]=1", options: DecodeOptions(listLimit: 20))
      let a = arrayElements(r["a"])
      #expect(a?.count == 1)

      if let l1 = a?.first.flatMap(arrayElements) {
        #expect(l1.count == 1)

        if let l2 = l1.first.flatMap(arrayElements) {
          #expect(l2.count == 1)

          if let l3 = l2.first.flatMap(asDictString) {
            let c = arrayElements(l3["c"])
            #expect(c?.count == 1)
            #expect(c?.first as? String == "1")
          } else {
            Issue.record("Expected dictionary at a[0][0][0]")
          }
        } else {
          Issue.record("Expected array at a[0][0]")
        }
      } else {
        Issue.record("Expected array at a[0]")
      }
    }
  }

  @Test("decode - does not error when parsing a very long list")
  func testDecode_LongList() async throws {
    var s = "a[]=a"
    // Roughly double the string repeatedly to exceed 128KB of bytes
    while s.utf8.count < 128 * 1024 {
      s.append("&")
      s.append(s)
    }
    // Should not throw
    _ = try Qs.decode(s)
  }

  @Test("decode - parses lists of maps")
  func testDecode_ListsOfMaps() async throws {
    do {
      let r = try Qs.decode("a[][b]=c")
      let a = r["a"] as? [Any]
      let first = a?.first as? [String: Any]
      #expect((first?["b"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a[0][b]=c")
      let a = r["a"] as? [Any]
      let first = a?.first as? [String: Any]
      #expect((first?["b"] as? String) == "c")
    }
  }

  @Test("decode - allows empty strings in lists (strictNullHandling variants)")
  func testDecode_EmptyStringsInLists1() async throws {
    #expect(asStrings(try Qs.decode("a[]=b&a[]=&a[]=c")["a"]) == ["b", "", "c"])

    do {
      let r = try Qs.decode(
        "a[0]=b&a[1]&a[2]=c&a[19]=",
        options: DecodeOptions(listLimit: 20, strictNullHandling: true)
      )
      // after compaction, ["b", null, "c", ""]
      let a = r["a"] as? [Any]
      #expect((a?[0] as? String) == "b")
      #expect(isNSNullValue(a?[1]))
      #expect((a?[2] as? String) == "c")
      #expect((a?[3] as? String) == "")
    }
    do {
      let r = try Qs.decode(
        "a[]=b&a[]&a[]=c&a[]=",
        options: DecodeOptions(listLimit: 0, strictNullHandling: true)
      )
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect(isNSNullValue(a?["1"]))
      #expect((a?["2"] as? String) == "c")
      #expect((a?["3"] as? String) == "")
    }
    do {
      let r = try Qs.decode(
        "a[0]=b&a[1]=&a[2]=c&a[19]",
        options: DecodeOptions(listLimit: 20, strictNullHandling: true)
      )
      let a = r["a"] as? [Any]
      #expect((a?[0] as? String) == "b")
      #expect((a?[1] as? String) == "")
      #expect((a?[2] as? String) == "c")
      #expect(isNSNullValue(a?[3]))
    }
    do {
      let r = try Qs.decode(
        "a[]=b&a[]=&a[]=c&a[]",
        options: DecodeOptions(listLimit: 0, strictNullHandling: true)
      )
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect((a?["1"] as? String) == "")
      #expect((a?["2"] as? String) == "c")
      #expect(isNSNullValue(a?["3"]))
    }
    #expect(asStrings(try Qs.decode("a[]=&a[]=b&a[]=c")["a"]) == ["", "b", "c"])
  }

  // MARK: - Transforms lists to maps (mixed keys)

  @Test("decode - transforms lists to maps when mixed")
  func testDecode_TransformsListsToMaps() async throws {
    do {
      let r = try Qs.decode("foo[0]=bar&foo[bad]=baz")
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode("foo[bad]=baz&foo[0]=bar")
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo[bad]=baz&foo[]=bar")
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo[]=bar&foo[bad]=baz")
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode("foo[bad]=baz&foo[]=bar&foo[]=foo")
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["1"] as? String) == "foo")
    }
    do {
      let r = try Qs.decode("foo[0][a]=a&foo[0][b]=b&foo[1][a]=aa&foo[1][b]=bb")
      let foo = r["foo"] as? [Any]
      let m0 = foo?.first as? [String: Any]
      let m1 = foo?.dropFirst().first as? [String: Any]
      #expect((m0?["a"] as? String) == "a")
      #expect((m0?["b"] as? String) == "b")
      #expect((m1?["a"] as? String) == "aa")
      #expect((m1?["b"] as? String) == "bb")
    }
  }

  // MARK: - Dot notation + lists to maps

  @Test("decode - transforms lists to maps (dot notation)")
  func testDecode_TransformsListsToMaps_Dot() async throws {
    do {
      let r = try Qs.decode(
        "foo[0].baz=bar&fool.bad=baz",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let first = foo?.first as? [String: Any]
      #expect((first?["baz"] as? String) == "bar")
      let fool = r["fool"] as? [String: Any]
      #expect((fool?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode(
        "foo[0].baz=bar&fool.bad.boo=baz",
        options: DecodeOptions(allowDots: true)
      )
      let fool = r["fool"] as? [String: Any]
      let bad = fool?["bad"] as? [String: Any]
      #expect((bad?["boo"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode(
        "foo[0][0].baz=bar&fool.bad=baz",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let l0 = foo?.first as? [Any]
      let first = l0?.first as? [String: Any]
      #expect((first?["baz"] as? String) == "bar")
      let fool = r["fool"] as? [String: Any]
      #expect((fool?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode(
        "foo[0].baz[0]=15&foo[0].bar=2",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let first = foo?.first as? [String: Any]
      #expect(asStrings(first?["baz"]) == ["15"])
      #expect((first?["bar"] as? String) == "2")
    }
    do {
      let r = try Qs.decode(
        "foo[0].baz[0]=15&foo[0].baz[1]=16&foo[0].bar=2",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let first = foo?.first as? [String: Any]
      #expect(asStrings(first?["baz"]) == ["15", "16"])
      #expect((first?["bar"] as? String) == "2")
    }
    do {
      let r = try Qs.decode("foo.bad=baz&foo[0]=bar", options: DecodeOptions(allowDots: true))
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo.bad=baz&foo[]=bar", options: DecodeOptions(allowDots: true))
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo[]=bar&foo.bad=baz", options: DecodeOptions(allowDots: true))
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["bad"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode(
        "foo.bad=baz&foo[]=bar&foo[]=foo",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [String: Any]
      #expect((foo?["bad"] as? String) == "baz")
      #expect((foo?["0"] as? String) == "bar")
      #expect((foo?["1"] as? String) == "foo")
    }
    do {
      let r = try Qs.decode(
        "foo[0].a=a&foo[0].b=b&foo[1].a=aa&foo[1].b=bb",
        options: DecodeOptions(allowDots: true)
      )
      let foo = r["foo"] as? [Any]
      let m0 = foo?.first as? [String: Any]
      let m1 = foo?.dropFirst().first as? [String: Any]
      #expect((m0?["a"] as? String) == "a")
      #expect((m0?["b"] as? String) == "b")
      #expect((m1?["a"] as? String) == "aa")
      #expect((m1?["b"] as? String) == "bb")
    }
  }

  // MARK: - Prune undefined when converting list→map

  @Test("decode - prunes undefined when converting list→map")
  func testDecode_PrunesUndefined() async throws {
    let r = try Qs.decode("a[2]=b&a[99999999]=c")
    let a = r["a"] as? [String: Any]
    #expect((a?["2"] as? String) == "b")
    #expect((a?["99999999"] as? String) == "c")
  }
}

private func asDictAnyHashable(_ v: Any?) -> [AnyHashable: Any]? { v as? [AnyHashable: Any] }
