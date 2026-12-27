import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension DecodeTests {
  @Test("parseQueryStringValues applies custom decoder to comma lists")
  func parseQueryStringValues_customDecoderCommaLists() throws {
    let opts = DecodeOptions(
      decoder: { token, _, kind in
        guard kind == .value else { return token }
        return token?.uppercased()
      },
      comma: true
    )

    let result = try Decoder.parseQueryStringValues("tags=a,b", options: opts)
    #expect(asStrings(result["tags"]) == ["A", "B"])
  }

  @Test("comma: false")
  func testComma_False() async throws {
    do {
      let r = try Qs.decode("a[]=b&a[]=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a[0]=b&a[1]=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a=b,c")
      #expect((r["a"] as? String) == "b,c")
    }
    do {
      let r = try Qs.decode("a=b&a=c")
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
  }

  @Test("comma: true")
  func testComma_True() async throws {
    let opts = DecodeOptions(comma: true)

    do {
      let r = try Qs.decode("a[]=b&a[]=c", options: opts)
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a[0]=b&a[1]=c", options: opts)
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a=b,c", options: opts)
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
    do {
      let r = try Qs.decode("a=b&a=c", options: opts)
      #expect(asStrings(r["a"]) == ["b", "c"])
    }
  }

  @Test("comma: true with list limit exceeded throws error")
  func testComma_ListLimit_Throws() async throws {
    let opts = DecodeOptions(listLimit: 3, comma: true, throwOnLimitExceeded: true)
    do {
      _ = try Qs.decode("a=b,c,d,e,f", options: opts)
      #expect(Bool(false))  // should not reach
    } catch {
      // Your error conforms to CustomStringConvertible; this checks the message.
      #expect(
        String(describing: error)
          == "List limit exceeded. Only 3 elements allowed in a list."
      )
    }
  }

  @Test("comma: listLimit 0 throws before comma split when throwOnLimitExceeded is enabled")
  func testComma_ListLimit_Zero_Throws() throws {
    let opts = DecodeOptions(listLimit: 0, comma: true, throwOnLimitExceeded: true)
    #expect(throws: DecodeError.listLimitExceeded(limit: 0)) {
      _ = try Qs.decode("a=b,c", options: opts)
    }
  }

  @Test("comma: Int.min listLimit throws without overflow when throwOnLimitExceeded is enabled")
  func testComma_ListLimit_IntMin_Throws() throws {
    let opts = DecodeOptions(listLimit: .min, comma: true, throwOnLimitExceeded: true)
    #expect(throws: DecodeError.listLimitExceeded(limit: .min)) {
      _ = try Qs.decode("a=seed&a=b,c", options: opts)
    }
  }

  @Test("comma helper: listLimit 0 allows a scalar but rejects growing a list (qs 6.17.0)")
  func testParseListValue_ZeroLimitThrowsImmediately() throws {
    // qs 6.17.0 (#627): a scalar is not a list, so it never exceeds a zero limit.
    let scalar = try Decoder.parseListValue(
      "value",
      options: .init(listLimit: 0, throwOnLimitExceeded: true),
      currentListLength: 0
    )
    #expect(scalar as? String == "value")

    #expect(throws: DecodeError.listLimitExceeded(limit: 0)) {
      _ = try Decoder.parseListValue(
        "value",
        options: .init(listLimit: 0, throwOnLimitExceeded: true),
        currentListLength: 1
      )
    }
  }

  @Test("comma helper: throwing path checks the current token, not cumulative length")
  func testParseListValue_ThrowingCommaBranches() throws {
    #expect(throws: DecodeError.listLimitExceeded(limit: -1)) {
      _ = try Decoder.parseListValue(
        "a,b",
        options: .init(listLimit: -1, comma: true, throwOnLimitExceeded: true),
        currentListLength: 0
      )
    }

    let parsed = try Decoder.parseListValue(
      "a,b",
      options: .init(listLimit: 2, comma: true, throwOnLimitExceeded: true),
      currentListLength: 1
    )

    let list = parsed as? [String]
    #expect(list == ["a", "b"])

    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Decoder.parseListValue(
        "a,b,c",
        options: .init(listLimit: 1, comma: true, throwOnLimitExceeded: true),
        currentListLength: 0
      )
    }
  }

  @Test("comma helper: non-throwing values are split before cumulative enforcement")
  func testParseListValue_NonThrowingNegativeLimitReturnsSplitValue() throws {
    let parsed = try Decoder.parseListValue(
      "a,b",
      options: .init(listLimit: -1, comma: true, throwOnLimitExceeded: false),
      currentListLength: 0
    )

    #expect(parsed as? [String] == ["a", "b"])
  }

  @Test("comma helper: throwing scalar append uses current list length gate")
  func testParseListValue_ThrowingScalarAppendUsesCurrentLength() {
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Decoder.parseListValue(
        "value",
        options: .init(listLimit: 1, throwOnLimitExceeded: true),
        currentListLength: 1
      )
    }
  }

  @Test("comma: non-throwing overflow falls back to indexed map (qs 6.14.2 parity)")
  func testComma_ListLimit_NonThrowingOverflowFallsBackToMap() throws {
    let opts = DecodeOptions(listLimit: 1, comma: true, throwOnLimitExceeded: false)
    let r = try Qs.decode("a=b,c", options: opts)
    let a = asDictString(r["a"])
    #expect((a?["0"] as? String) == "b")
    #expect((a?["1"] as? String) == "c")
  }

  @Test("comma: explicit [] key keeps list-of-lists shape on non-throw overflow")
  func testComma_ListLimit_NonThrowingOverflowExplicitArrayKeyKeepsListShape() throws {
    let opts = DecodeOptions(listLimit: 1, comma: true, throwOnLimitExceeded: false)
    let r = try Qs.decode("a[]=b,c", options: opts)
    let a = r["a"] as? [Any]
    let first = a?.first as? [Any]
    #expect(a?.count == 1)
    #expect(asStrings(first) == ["b", "c"])
  }

  @Test("comma: explicit [] groups stay nested above the old allocation threshold")
  func testComma_ListLimit_ExplicitArrayKeyHugeStaysNested() throws {
    let opts = DecodeOptions(listLimit: 1, comma: true, throwOnLimitExceeded: false)
    let count = 5_000
    let rhs = Array(repeating: "x", count: count).joined(separator: ",")

    let r = try Qs.decode("a[]=\(rhs)", options: opts)
    let outer = r["a"] as? [Any]
    let inner = outer?.first as? [String]
    #expect(outer?.count == 1)
    #expect(inner?.count == count)
    #expect(inner?.first == "x")
    #expect(inner?.last == "x")
  }

  @Test("comma: negative list limit still falls back to indexed map when non-throwing")
  func testComma_NegativeListLimit_NonThrowingFallsBackToMap() throws {
    let opts = DecodeOptions(listLimit: -1, comma: true, throwOnLimitExceeded: false)
    let r = try Qs.decode("a=b,c", options: opts)
    let a = asDictString(r["a"])
    #expect((a?["0"] as? String) == "b")
    #expect((a?["1"] as? String) == "c")
  }

  @Test("qs 6.16: later comma arrays append flatly to overflow maps")
  func qs6160_overflowFlatCommaAppends() throws {
    let repeated = "a=1,2,3,4,5,6&a=7,8&a=9,10"
    let defaultValues = (0...20).map(String.init)
    let cases: [(String, DecodeOptions, [String])] = [
      (repeated, .init(listLimit: 5, comma: true), (1...10).map(String.init)),
      ("a=" + defaultValues.joined(separator: ",") + "&a=x,y", .init(comma: true), defaultValues + ["x", "y"]),
    ]
    for (query, options, expected) in cases {
      let decoded = try Qs.decode(query, options: options)
      let overflow = try #require(asDictString(decoded["a"]))
      #expect(overflow.count == expected.count)
      for (index, value) in expected.enumerated() {
        #expect(overflow[String(index)] as? String == value)
      }
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 5)) {
      try Qs.decode(repeated, options: .init(listLimit: 5, comma: true, throwOnLimitExceeded: true))
    }
  }

  @Test("qs 6.16: overflow bracket-push appends preserve one inner group level")
  func qs6160_overflowBracketedGroupAppend() throws {
    let decoded = try Qs.decode(
      "a[]=1&a[]=2&a[]=3&a[]=4,5",
      options: .init(listLimit: 2, comma: true)
    )
    let overflow = try #require(asDictString(decoded["a"]))
    #expect(overflow.count == 4)
    #expect(overflow["0"] as? String == "1")
    #expect(overflow["1"] as? String == "2")
    #expect(overflow["2"] as? String == "3")
    #expect(overflow["3"] as? [String] == ["4", "5"])
  }

  @Test("comma overflow appended after a duplicate is flattened (qs 6.17.2)")
  func testComma_ListLimit_NonThrowingDuplicateKeyFlattensOverflow() throws {
    let opts = DecodeOptions(listLimit: 1, comma: true, throwOnLimitExceeded: false)
    let r = try Qs.decode("a=x&a=b,c", options: opts)
    let a = asDictString(r["a"])
    #expect(a?.count == 3)
    #expect((a?["0"] as? String) == "x")
    #expect((a?["1"] as? String) == "b")
    #expect((a?["2"] as? String) == "c")
  }

  @Test("comma overflow fallback still percent-decodes split elements")
  func testComma_ListLimit_NonThrowingOverflowDecodesElements() throws {
    let opts = DecodeOptions(listLimit: 1, comma: true, throwOnLimitExceeded: false)
    let r = try Qs.decode("a=b%20c,d%20e", options: opts)
    let a = asDictString(r["a"])
    #expect((a?["0"] as? String) == "b c")
    #expect((a?["1"] as? String) == "d e")
  }

  @Test("comma overflow fallback applies custom scalar decoder per element")
  func testComma_ListLimit_NonThrowingOverflowAppliesCustomDecoder() throws {
    let decoder: ScalarDecoder = { token, _, kind in
      guard kind == .value else { return token }
      guard let token else { return nil }
      return "X:\(token)"
    }

    let opts = DecodeOptions(
      decoder: decoder,
      listLimit: 1,
      comma: true,
      throwOnLimitExceeded: false
    )
    let r = try Qs.decode("a=b,c", options: opts)
    let a = asDictString(r["a"])
    #expect((a?["0"] as? String) == "X:b")
    #expect((a?["1"] as? String) == "X:c")
  }

  @Test("comma + iso entities keep the list, which then overflows softly (qs 6.17.1)")
  func testComma_ListLimit_NonThrowingOverflowIsoEntitiesPerElement() throws {
    let opts = DecodeOptions(
      listLimit: 1,
      charset: .isoLatin1,
      comma: true,
      interpretNumericEntities: true,
      throwOnLimitExceeded: false
    )
    let r = try Qs.decode("a=1,%26%239786%3B", options: opts)
    let a = asDictString(r["a"])
    #expect(a?.count == 2)
    #expect(a?["0"] as? String == "1")
    #expect(a?["1"] as? String == "☺")
  }

  // MARK: - GHSA-w7fw-mjwx-w883 parity (qs PR #545 / v6.14.2)
  //
  // Upstream mapping notes:
  // - JS qs `arrayLimit` -> QsSwift `listLimit`
  // - JS qs `parse(...)` -> `Qs.decode(...)`
  // - `throwOnLimitExceeded` semantics are the same

  @Test("GHSA-w7fw-mjwx-w883: comma split respects listLimit when throwing (listLimit=1)")
  func testGHSA_CommaSplit_Throwing_ListLimitOne() throws {
    let opts = DecodeOptions(listLimit: 1, comma: true, throwOnLimitExceeded: true)
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      _ = try Qs.decode("a=1,2", options: opts)
    }
  }

  @Test("GHSA-w7fw-mjwx-w883: comma split respects listLimit when throwing (listLimit=0)")
  func testGHSA_CommaSplit_Throwing_ListLimitZero() throws {
    let opts = DecodeOptions(listLimit: 0, comma: true, throwOnLimitExceeded: true)
    #expect(throws: DecodeError.listLimitExceeded(limit: 0)) {
      _ = try Qs.decode("a=1,2", options: opts)
    }
  }

  @Test("GHSA-w7fw-mjwx-w883: non-throwing overflow falls back to indexed map")
  func testGHSA_CommaSplit_NonThrowing_IndexedMapFallback() throws {
    let opts = DecodeOptions(listLimit: 0, comma: true, throwOnLimitExceeded: false)
    let decoded = try Qs.decode("a=1,2", options: opts)
    let a = asDictString(decoded["a"])
    #expect((a?["0"] as? String) == "1")
    #expect((a?["1"] as? String) == "2")
  }

  @Test("qs 6.16: bracketed comma groups enforce inner and outer boundaries")
  func qs6160_bracketedCommaGroupBoundaries() throws {
    let options = DecodeOptions(listLimit: 3, comma: true, throwOnLimitExceeded: true)
    let query = "a[]=1,2,3&a[]=4,5,6&a[]=7"
    let decoded = try Qs.decode(query, options: options)
    let outer = try #require(decoded["a"] as? [Any])
    try #require(outer.count == 3)
    #expect(outer[0] as? [String] == ["1", "2", "3"])
    #expect(outer[1] as? [String] == ["4", "5", "6"])
    #expect(outer[2] as? String == "7")
    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      try Qs.decode(query + "&a[]=8", options: options)
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      try Qs.decode("a[]=1,2,3,4", options: options)
    }
    let twoGroups = try Qs.decode(
      "a[]=1,2&a[]=3,4",
      options: .init(listLimit: 2, comma: true, throwOnLimitExceeded: true)
    )
    #expect(as2DStrings(twoGroups["a"]) == [["1", "2"], ["3", "4"]])
    #expect(throws: DecodeError.listLimitExceeded(limit: 0)) {
      try Qs.decode("a[]=1,2,3", options: .init(listLimit: 0, comma: true, throwOnLimitExceeded: true))
    }
  }

  @Test("qs 6.15.3: oversized flat comma values throw before value decoding")
  func qs6153_flatCommaThrowsBeforeDecoding() {
    final class Counter: @unchecked Sendable {
      var valueCalls = 0
    }
    let counter = Counter()
    let decoder: ScalarDecoder = { token, _, kind in
      if kind == .value { counter.valueCalls += 1 }
      return token
    }

    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      _ = try Qs.decode(
        "a=1,2,3",
        options: DecodeOptions(
          decoder: decoder,
          listLimit: 2,
          comma: true,
          throwOnLimitExceeded: true
        )
      )
    }
    #expect(counter.valueCalls == 0)
  }

  @Test("qs 6.16: oversized bracketed comma groups fail before value decoding")
  func qs6160_bracketedCommaThrowsBeforeDecoding() throws {
    final class Counter: @unchecked Sendable {
      var valueCalls = 0
    }
    let counter = Counter()
    let decoder: ScalarDecoder = { token, _, kind in
      if kind == .value {
        counter.valueCalls += 1
        return token.map { "decoded:\($0)" }
      }
      return token
    }
    let options = DecodeOptions(decoder: decoder, listLimit: 3, comma: true, throwOnLimitExceeded: true)
    for query in ["a[]=1,2,3,4", "a[b][]=1,2,3,4", "a[][]=1,2,3,4"] {
      #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
        try Qs.decode(query, options: options)
      }
    }
    #expect(counter.valueCalls == 0)
    let decoded = try Qs.decode("a[]=1,2,3", options: options)
    #expect(as2DStrings(decoded["a"]) == [["decoded:1", "decoded:2", "decoded:3"]])
  }

  @Test("qs 6.16: comma limits precede duplicate policies and map input materialization")
  func qs6160_strictCommaInputVariants() throws {
    for duplicates in [Duplicates.first, .last] {
      #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
        try Qs.decode(
          "a[]=ok&a[]=1,2,3,4",
          options: .init(listLimit: 3, comma: true, duplicates: duplicates, throwOnLimitExceeded: true)
        )
      }
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 3)) {
      try Qs.decode(
        ["a": "1,2,3,4"],
        options: .init(listLimit: 3, comma: true, throwOnLimitExceeded: true)
      )
    }
    let rawComma = try Qs.decode(
      "a[]=1%2C2,3",
      options: .init(listLimit: 2, comma: true, throwOnLimitExceeded: true)
    )
    #expect(as2DStrings(rawComma["a"]) == [["1,2", "3"]])
    let soft = try Qs.decode("a[]=1,2,3,4", options: .init(listLimit: 3, comma: true))
    #expect(as2DStrings(soft["a"]) == [["1", "2", "3", "4"]])
  }

  // MARK: - Comma parsing

  @Test("decode - comma=true basic cases")
  func testDecode_CommaParsing() async throws {
    do {
      let r = try Qs.decode("foo=bar,tee", options: DecodeOptions(comma: true))
      #expect(asStrings(r["foo"]) == ["bar", "tee"])
    }
    do {
      let r = try Qs.decode("foo[bar]=coffee,tee", options: DecodeOptions(comma: true))
      let foo = r["foo"] as? [String: Any]
      #expect(asStrings(foo?["bar"]) == ["coffee", "tee"])
    }
    do {
      let r = try Qs.decode("foo=", options: DecodeOptions(comma: true))
      #expect((r["foo"] as? String) == "")
    }
    do {
      let r1 = try Qs.decode("foo", options: DecodeOptions(comma: true))
      #expect((r1["foo"] as? String) == "")
      let r2 = try Qs.decode(
        "foo",
        options: DecodeOptions(comma: true, strictNullHandling: true)
      )
      #expect(isNSNullValue(r2["foo"]))
    }
    do {
      #expect(asStrings(try Qs.decode("a[0]=c")["a"]) == ["c"])
      #expect(asStrings(try Qs.decode("a[]=c")["a"]) == ["c"])
      #expect(
        asStrings(try Qs.decode("a[]=c", options: DecodeOptions(comma: true))["a"]) == ["c"]
      )
    }
    do {
      #expect(asStrings(try Qs.decode("a[0]=c&a[1]=d")["a"]) == ["c", "d"])
      #expect(asStrings(try Qs.decode("a[]=c&a[]=d")["a"]) == ["c", "d"])
      #expect(
        asStrings(try Qs.decode("a=c,d", options: DecodeOptions(comma: true))["a"]) == [
          "c", "d",
        ]
      )
    }
  }

  @Test("decode - comma in map values")
  func testDecode_CommaInMapValues() async throws {
    let input = ["foo": "bar,tee"]
    let r1 = try Qs.decode(input, options: DecodeOptions(comma: false))
    #expect((r1["foo"] as? String) == "bar,tee")

    let r2 = try Qs.decode(input, options: DecodeOptions(comma: true))
    #expect(asStrings(r2["foo"]) == ["bar", "tee"])
  }

  @Test("decode - custom number decoder with comma=true")
  func testDecode_NumberDecoder_Comma() async throws {
    let numberDecoder: ScalarDecoder = { s, _, _ in
      if let s, let n = Int(s) { return n }
      return Utils.decode(s, charset: .utf8)
    }
    let r1 = try Qs.decode("foo=1", options: DecodeOptions(decoder: numberDecoder, comma: true))
    #expect((r1["foo"] as? Int) == 1)
    let r0 = try Qs.decode("foo=0", options: DecodeOptions(decoder: numberDecoder, comma: true))
    #expect((r0["foo"] as? Int) == 0)
  }

  @Test("decode - brackets hold lists of lists with comma=true")
  func testDecode_Comma_ListOfLists() async throws {
    do {
      let r = try Qs.decode("foo[]=1,2,3&foo[]=4,5,6", options: DecodeOptions(comma: true))
      #expect(as2DStrings(r["foo"]) == [["1", "2", "3"], ["4", "5", "6"]])
    }
    do {
      let r = try Qs.decode("foo[]=1,2,3&foo[]=", options: DecodeOptions(comma: true))
      // second element is the empty string
      let foo = r["foo"] as? [Any]
      #expect(asStrings(foo?.first) == ["1", "2", "3"])
      #expect((foo?.dropFirst().first as? String) == "")
    }
    do {
      let r = try Qs.decode("foo[]=1,2,3&foo[]=,", options: DecodeOptions(comma: true))
      #expect(as2DStrings(r["foo"]) == [["1", "2", "3"], ["", ""]])
    }
    do {
      let r = try Qs.decode("foo[]=1,2,3&foo[]=a", options: DecodeOptions(comma: true))
      let foo = r["foo"] as? [Any]
      #expect(asStrings(foo?.first) == ["1", "2", "3"])
      #expect((foo?.dropFirst().first as? String) == "a")
    }
  }

  @Test("decode - percent-encoded commas treated as text with comma=true")
  func testDecode_CommaPercentEncoded() async throws {
    do {
      let r = try Qs.decode("foo=a%2Cb", options: DecodeOptions(comma: true))
      #expect((r["foo"] as? String) == "a,b")
    }
    do {
      let r = try Qs.decode("foo=a%2C%20b,d", options: DecodeOptions(comma: true))
      #expect(asStrings(r["foo"]) == ["a, b", "d"])
    }
    do {
      let r = try Qs.decode("foo=a%2C%20b,c%2C%20d", options: DecodeOptions(comma: true))
      #expect(asStrings(r["foo"]) == ["a, b", "c, d"])
    }
  }
}
