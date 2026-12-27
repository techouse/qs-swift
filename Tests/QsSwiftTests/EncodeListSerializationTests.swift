import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  @Test("encode - encodes a list value (indices/brackets/comma)")
  func testEncodesListValueVariants() async throws {
    // INDICES
    #expect(
      try Qs.encode(["a": ["b", "c", "d"]], options: EncodeOptions(listFormat: .indices))
        == "a%5B0%5D=b&a%5B1%5D=c&a%5B2%5D=d"
    )
    // BRACKETS
    #expect(
      try Qs.encode(["a": ["b", "c", "d"]], options: EncodeOptions(listFormat: .brackets))
        == "a%5B%5D=b&a%5B%5D=c&a%5B%5D=d"
    )
    // COMMA
    #expect(
      try Qs.encode(["a": ["b", "c", "d"]], options: EncodeOptions(listFormat: .comma))
        == "a=b,c,d"
    )
    // COMMA + roundTrip (multiple items: same as above)
    #expect(
      try Qs.encode(
        ["a": ["b", "c", "d"]],
        options: EncodeOptions(listFormat: .comma, commaRoundTrip: true)
      ) == "a=b,c,d"
    )
    // Default (indices)
    #expect(try Qs.encode(["a": ["b", "c", "d"]]) == "a%5B0%5D=b&a%5B1%5D=c&a%5B2%5D=d")
  }

  @Test("encode - omits nulls when asked")
  func testOmitsNullsWhenAsked() async throws {
    #expect(
      try Qs.encode(["a": "b", "c": NSNull()], options: EncodeOptions(skipNulls: true))
        == "a=b"
    )
    #expect(
      try Qs.encode(
        ["a": ["b": "c", "d": NSNull()]],
        options: EncodeOptions(skipNulls: true)
      ) == "a%5Bb%5D=c"
    )
  }

  @Test("encode - omits list indices when asked")
  func testOmitsListIndicesWhenAsked() async throws {
    // If your options support `indices: false`
    #expect(
      try Qs.encode(["a": ["b", "c", "d"]], options: EncodeOptions(indices: false))
        == "a=b&a=c&a=d"
    )
    // If instead you have a repeat-style format, uncomment this and adjust ListFormat accordingly:
    // #expect(try Qs.encode(["a": ["b", "c", "d"]], options: EncodeOptions(listFormat: .repeat)) == "a=b&a=c&a=d")
  }

  @Test("encode - omits map key/value pair when value is empty list")
  func testOmitsPairWhenEmptyList() async throws {
    #expect(try Qs.encode(["a": [] as [String], "b": "zz"]) == "b=zz")
  }

  @Test("encode - empty list handling with allowEmptyLists")
  func testEmptyListAllowEmptyLists() async throws {
    // Default / allowEmptyLists = false
    #expect(
      try Qs.encode(
        ["a": [] as [String], "b": "zz"],
        options: EncodeOptions(allowEmptyLists: false)
      )
        == "b=zz"
    )
    // allowEmptyLists = true
    #expect(
      try Qs.encode(
        ["a": [] as [String], "b": "zz"],
        options: EncodeOptions(allowEmptyLists: true)
      )
        == "a[]&b=zz"
    )
  }

  @Test("encode - allowEmptyLists + strictNullHandling")
  func testAllowEmptyListsStrictNullHandling() async throws {
    #expect(
      try Qs.encode(
        ["testEmptyList": [] as [String]],
        options: EncodeOptions(allowEmptyLists: true, strictNullHandling: true)
      ) == "testEmptyList[]"
    )
  }

  @Test("encode - NSNull value with strictNullHandling renders key/value pair")
  func encode_NSNullWithStrictNullHandlingProducesPair() async throws {
    let payload: [String: Any?] = ["a": NSNull()]
    let out = try Qs.encode(payload, options: EncodeOptions(strictNullHandling: true))
    #expect(out == "a")
  }

  @Test("encode - nil value with strictNullHandling uses custom encoder when provided")
  func encode_nilWithStrictNullHandlingRespectsCustomEncoder() async throws {
    let payload: [String: Any?] = ["a": nil]
    let opts = EncodeOptions(
      encoder: { value, _, _ in
        guard let token = value as? String else { return "" }
        return "enc(\(token))"
      },
      strictNullHandling: true
    )
    let out = try Qs.encode(payload, options: opts)
    // `nil` is null, like `NSNull`: only the encoded key is written (qs: `enc(a)`).
    #expect(out == "enc(a)")
  }

  // MARK: encodeValuesOnly: one item vs multiple items

  @Test("encode - non-list item with encodeValuesOnly")
  func testEncodeValuesOnlyNonList() async throws {
    #expect(
      try Qs.encode(
        ["a": "c"],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a=c"
    )
    #expect(
      try Qs.encode(
        ["a": "c"],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a=c"
    )
    #expect(
      try Qs.encode(
        ["a": "c"],
        options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
      )
        == "a=c"
    )
    #expect(try Qs.encode(["a": "c"], options: EncodeOptions(encodeValuesOnly: true)) == "a=c")
  }

  @Test("encode - list with a single item with encodeValuesOnly")
  func testEncodeValuesOnlySingleItemList() async throws {
    #expect(
      try Qs.encode(
        ["a": ["c"]],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0]=c"
    )
    #expect(
      try Qs.encode(
        ["a": ["c"]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=c"
    )
    #expect(
      try Qs.encode(
        ["a": ["c"]],
        options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
      )
        == "a=c"
    )
    #expect(
      try Qs.encode(
        ["a": ["c"]],
        options: EncodeOptions(
          listFormat: .comma,
          encodeValuesOnly: true,
          commaRoundTrip: true
        )
      ) == "a[]=c"
    )
    // Default list format with encodeValuesOnly
    #expect(
      try Qs.encode(["a": ["c"]], options: EncodeOptions(encodeValuesOnly: true))
        == "a[0]=c"
    )
  }

  @Test("encode - list with multiple items with encodeValuesOnly")
  func testEncodeValuesOnlyMultipleItemsList() async throws {
    #expect(
      try Qs.encode(
        ["a": ["c", "d"]],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0]=c&a[1]=d"
    )
    #expect(
      try Qs.encode(
        ["a": ["c", "d"]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=c&a[]=d"
    )
    #expect(
      try Qs.encode(
        ["a": ["c", "d"]],
        options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
      )
        == "a=c,d"
    )
    #expect(
      try Qs.encode(
        ["a": ["c", "d"]],
        options: EncodeOptions(
          listFormat: .comma,
          encodeValuesOnly: true,
          commaRoundTrip: true
        )
      ) == "a=c,d"
    )
    // Default list format with encodeValuesOnly
    #expect(
      try Qs.encode(["a": ["c", "d"]], options: EncodeOptions(encodeValuesOnly: true))
        == "a[0]=c&a[1]=d"
    )
  }

  @Test("encode - list with multiple items containing a comma")
  func testEncodeValuesOnlyMultipleItemsWithCommaInside() async throws {
    #expect(
      try Qs.encode(
        ["a": ["c,d", "e"]],
        options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
      )
        == "a=c%2Cd,e"
    )
    #expect(
      try Qs.encode(["a": ["c,d", "e"]], options: EncodeOptions(listFormat: .comma))
        == "a=c%2Cd,e"
    )
    #expect(
      try Qs.encode(
        ["a": ["c,d", "e"]],
        options: EncodeOptions(
          listFormat: .comma,
          encodeValuesOnly: true,
          commaRoundTrip: true
        )
      ) == "a=c%2Cd,e"
    )
    #expect(
      try Qs.encode(
        ["a": ["c,d", "e"]],
        options: EncodeOptions(listFormat: .comma, commaRoundTrip: true)
      ) == "a=c%2Cd,e"
    )
  }

  @Test("encode - encodes a nested list value with encodeValuesOnly")
  func testEncodesNestedListValue() async throws {
    #expect(
      try Qs.encode(
        ["a": ["b": ["c", "d"]]],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      ) == "a[b][0]=c&a[b][1]=d"
    )
    #expect(
      try Qs.encode(
        ["a": ["b": ["c", "d"]]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      ) == "a[b][]=c&a[b][]=d"
    )
    #expect(
      try Qs.encode(
        ["a": ["b": ["c", "d"]]],
        options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
      ) == "a[b]=c,d"
    )
    // Default with encodeValuesOnly (indices)
    #expect(
      try Qs.encode(
        ["a": ["b": ["c", "d"]]],
        options: EncodeOptions(encodeValuesOnly: true)
      ) == "a[b][0]=c&a[b][1]=d"
    )
  }

  @Test("encode - encodes comma and empty list values")
  func testEncodesCommaAndEmptyListValues() async throws {
    // encode=false (no percent-encoding)
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .indices, encode: false)
      )
        == "a[0]=,&a[1]=&a[2]=c,d%"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .brackets, encode: false)
      )
        == "a[]=,&a[]=&a[]=c,d%"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .comma, encode: false)
      )
        == "a=,,,c,d%"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .repeatKey, encode: false)
      )
        == "a=,&a=&a=c,d%"
    )

    // encode=true, encodeValuesOnly=true
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .brackets, encode: true, encodeValuesOnly: true)
      )
        == "a[]=%2C&a[]=&a[]=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .comma, encode: true, encodeValuesOnly: true)
      )
        == "a=%2C,,c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .repeatKey, encode: true, encodeValuesOnly: true)
      )
        == "a=%2C&a=&a=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .indices, encode: true, encodeValuesOnly: true)
      )
        == "a[0]=%2C&a[1]=&a[2]=c%2Cd%25"
    )

    // encode=true, encodeValuesOnly=false (default)
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .brackets, encode: true, encodeValuesOnly: false)
      )
        == "a%5B%5D=%2C&a%5B%5D=&a%5B%5D=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .comma, encode: true, encodeValuesOnly: false)
      )
        == "a=%2C,,c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(
          listFormat: .repeatKey,
          encode: true,
          encodeValuesOnly: false
        )
      )
        == "a=%2C&a=&a=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": [",", "", "c,d%"]],
        options: EncodeOptions(listFormat: .indices, encode: true, encodeValuesOnly: false)
      )
        == "a%5B0%5D=%2C&a%5B1%5D=&a%5B2%5D=c%2Cd%25"
    )
  }

  @Test("encode - encodes comma and empty non-list values")
  func testEncodesCommaAndEmptyNonListValues() async throws {
    // encode=false (no percent-encoding)
    #expect(
      sortedPairs(
        try Qs.encode(
          ["a": ",", "b": "", "c": "c,d%"],
          options: EncodeOptions(listFormat: .indices, encode: false)
        )
      ) == sortedPairs("a=,&b=&c=c,d%")
    )
    #expect(
      sortedPairs(
        try Qs.encode(
          ["a": ",", "b": "", "c": "c,d%"],
          options: EncodeOptions(listFormat: .brackets, encode: false)
        )
      ) == sortedPairs("a=,&b=&c=c,d%")
    )
    #expect(
      sortedPairs(
        try Qs.encode(
          ["a": ",", "b": "", "c": "c,d%"],
          options: EncodeOptions(listFormat: .comma, encode: false)
        )
      ) == sortedPairs("a=,&b=&c=c,d%")
    )
    #expect(
      sortedPairs(
        try Qs.encode(
          ["a": ",", "b": "", "c": "c,d%"],
          options: EncodeOptions(listFormat: .repeatKey, encode: false)
        )
      ) == sortedPairs("a=,&b=&c=c,d%")
    )

    // encode=true (values encoded)
    #expect(
      try Qs.encode(
        ["a": ",", "b": "", "c": "c,d%"],
        options: EncodeOptions(listFormat: .brackets, encode: true, encodeValuesOnly: true)
      )
        == "a=%2C&b=&c=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": ",", "b": "", "c": "c,d%"],
        options: EncodeOptions(listFormat: .comma, encode: true, encodeValuesOnly: true)
      )
        == "a=%2C&b=&c=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": ",", "b": "", "c": "c,d%"],
        options: EncodeOptions(listFormat: .repeatKey, encode: true, encodeValuesOnly: true)
      )
        == "a=%2C&b=&c=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": ",", "b": "", "c": "c,d%"],
        options: EncodeOptions(listFormat: .indices, encode: true, encodeValuesOnly: false)
      )
        == "a=%2C&b=&c=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": ",", "b": "", "c": "c,d%"],
        options: EncodeOptions(listFormat: .brackets, encode: true, encodeValuesOnly: false)
      )
        == "a=%2C&b=&c=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": ",", "b": "", "c": "c,d%"],
        options: EncodeOptions(listFormat: .comma, encode: true, encodeValuesOnly: false)
      )
        == "a=%2C&b=&c=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        ["a": ",", "b": "", "c": "c,d%"],
        options: EncodeOptions(
          listFormat: .repeatKey,
          encode: true,
          encodeValuesOnly: false
        )
      )
        == "a=%2C&b=&c=c%2Cd%25"
    )
  }

  @Test("encode - encodes a nested list value with dots notation")
  func testEncodesNestedListValueWithDots() async throws {
    #expect(
      try Qs.encode(
        ["a": ["b": ["c", "d"]]],
        options: EncodeOptions(
          listFormat: .indices,
          allowDots: true,
          encodeValuesOnly: true
        )
      )
        == "a.b[0]=c&a.b[1]=d"
    )
    #expect(
      try Qs.encode(
        ["a": ["b": ["c", "d"]]],
        options: EncodeOptions(
          listFormat: .brackets,
          allowDots: true,
          encodeValuesOnly: true
        )
      )
        == "a.b[]=c&a.b[]=d"
    )
    #expect(
      try Qs.encode(
        ["a": ["b": ["c", "d"]]],
        options: EncodeOptions(listFormat: .comma, allowDots: true, encodeValuesOnly: true)
      )
        == "a.b=c,d"
    )
    #expect(
      try Qs.encode(
        ["a": ["b": ["c", "d"]]],
        options: EncodeOptions(allowDots: true, encodeValuesOnly: true)
      )
        == "a.b[0]=c&a.b[1]=d"
    )
  }

  @Test("encode - encodes a map inside a list")
  func testEncodesMapInsideList() async throws {
    #expect(
      try Qs.encode(
        ["a": [["b": "c"]]],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0][b]=c"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": "c"]]],
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: true)
      )
        == "a[b]=c"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": "c"]]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[][b]=c"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": "c"]]],
        options: EncodeOptions(encodeValuesOnly: true)
      )
        == "a[0][b]=c"
    )

    #expect(
      try Qs.encode(
        ["a": [["b": ["c": [1]]]]],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0][b][c][0]=1"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": ["c": [1]]]]],
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: true)
      )
        == "a[b][c]=1"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": ["c": [1]]]]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[][b][c][]=1"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": ["c": [1]]]]],
        options: EncodeOptions(encodeValuesOnly: true)
      )
        == "a[0][b][c][0]=1"
    )
  }

  @Test("encode - encodes a list with mixed maps and primitives")
  func testEncodesListWithMixedMapsAndPrimitives() async throws {
    #expect(
      try Qs.encode(
        ["a": [["b": 1], 2, 3]],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0][b]=1&a[1]=2&a[2]=3"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": 1], 2, 3]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[][b]=1&a[]=2&a[]=3"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": 1], 2, 3]],
        options: EncodeOptions(encodeValuesOnly: true)
      )
        == "a[0][b]=1&a[1]=2&a[2]=3"
    )
  }

  @Test("encode - encodes a map inside a list with dots notation")
  func testEncodesMapInsideListWithDots() async throws {
    #expect(
      try Qs.encode(
        ["a": [["b": "c"]]],
        options: EncodeOptions(
          listFormat: .indices,
          allowDots: true,
          encodeValuesOnly: true
        )
      )
        == "a[0].b=c"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": "c"]]],
        options: EncodeOptions(
          listFormat: .brackets,
          allowDots: true,
          encodeValuesOnly: true
        )
      )
        == "a[].b=c"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": "c"]]],
        options: EncodeOptions(allowDots: true, encodeValuesOnly: true)
      )
        == "a[0].b=c"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": ["c": [1]]]]],
        options: EncodeOptions(
          listFormat: .indices,
          allowDots: true,
          encodeValuesOnly: true
        )
      )
        == "a[0].b.c[0]=1"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": ["c": [1]]]]],
        options: EncodeOptions(
          listFormat: .brackets,
          allowDots: true,
          encodeValuesOnly: true
        )
      )
        == "a[].b.c[]=1"
    )
    #expect(
      try Qs.encode(
        ["a": [["b": ["c": [1]]]]],
        options: EncodeOptions(allowDots: true, encodeValuesOnly: true)
      )
        == "a[0].b.c[0]=1"
    )
  }

  @Test("encode - does not omit map keys when indices = false")
  func testDoesNotOmitMapKeysWhenIndicesFalse() async throws {
    #expect(
      try Qs.encode(
        ["a": [["b": "c"]]],
        options: EncodeOptions(indices: false)
      )
        == "a%5Bb%5D=c"
    )
  }

  @Test("encode - uses indices notation for lists when indices=true")
  func testUsesIndicesNotationWhenIndicesTrue() async throws {
    #expect(
      try Qs.encode(
        ["a": ["b", "c"]],
        options: EncodeOptions(indices: true)
      )
        == "a%5B0%5D=b&a%5B1%5D=c"
    )
  }

  @Test("encode - uses indices notation for lists when no listFormat is specified")
  func testUsesIndicesNotationWhenNoListFormatSpecified() async throws {
    #expect(
      try Qs.encode(["a": ["b", "c"]])
        == "a%5B0%5D=b&a%5B1%5D=c"
    )
  }

  @Test("encode - uses indices notation for lists when listFormat=indices")
  func testUsesIndicesNotationWhenListFormatIndices() async throws {
    #expect(
      try Qs.encode(["a": ["b", "c"]], options: EncodeOptions(listFormat: .indices))
        == "a%5B0%5D=b&a%5B1%5D=c"
    )
  }

  @Test("encode - uses repeat notation for lists when listFormat=repeat")
  func testUsesRepeatNotationWhenListFormatRepeat() async throws {
    #expect(
      try Qs.encode(["a": ["b", "c"]], options: EncodeOptions(listFormat: .repeatKey))
        == "a=b&a=c"
    )
  }

  @Test("encode - uses brackets notation for lists when listFormat=brackets")
  func testUsesBracketsNotationWhenListFormatBrackets() async throws {
    #expect(
      try Qs.encode(["a": ["b", "c"]], options: EncodeOptions(listFormat: .brackets))
        == "a%5B%5D=b&a%5B%5D=c"
    )
  }

  @Test("encode - empty list across formats: default parameters")
  func testEmptyListDefaultParameters() async throws {
    let data: [String: Any] = [
      "a": [] as [Any],
      "b": [NSNull()] as [Any],
      "c": "c",
    ]
    #expect(
      sortedPairs(try Qs.encode(data, options: EncodeOptions(encode: false)))
        == sortedPairs("b[0]=&c=c")
    )
  }

  @Test("encode - empty list across formats: listFormat default variants")
  func testEmptyList_ListFormatDefaultVariants() async throws {
    let data: [String: Any] = [
      "a": [] as [Any],
      "b": [NSNull()] as [Any],
      "c": "c",
    ]

    // INDICES
    #expect(
      sortedPairs(try Qs.encode(data, options: EncodeOptions(listFormat: .indices, encode: false)))
        == sortedPairs("b[0]=&c=c")
    )
    // BRACKETS
    #expect(
      sortedPairs(try Qs.encode(data, options: EncodeOptions(listFormat: .brackets, encode: false)))
        == sortedPairs("b[]=&c=c")
    )
    // REPEAT
    #expect(
      sortedPairs(try Qs.encode(data, options: EncodeOptions(listFormat: .repeatKey, encode: false)))
        == sortedPairs("b=&c=c")
    )
    // COMMA
    #expect(
      sortedPairs(try Qs.encode(data, options: EncodeOptions(listFormat: .comma, encode: false)))
        == sortedPairs("b=&c=c")
    )
    // COMMA + roundTrip (single-item list -> brackets semantics)
    #expect(
      sortedPairs(
        try Qs.encode(
          data,
          options: EncodeOptions(listFormat: .comma, encode: false, commaRoundTrip: true)
        )
      ) == sortedPairs("b[]=&c=c")
    )
  }

  @Test("encode - empty list with strictNullHandling across formats")
  func testEmptyList_StrictNullHandling() async throws {
    let data: [String: Any] = [
      "a": [] as [Any],
      "b": [NSNull()] as [Any],
      "c": "c",
    ]

    // BRACKETS
    #expect(
      sortedPairs(
        try Qs.encode(
          data,
          options: EncodeOptions(
            listFormat: .brackets,
            encode: false,
            strictNullHandling: true
          )
        )
      ) == sortedPairs("b[]&c=c")
    )
    // REPEAT
    #expect(
      sortedPairs(
        try Qs.encode(
          data,
          options: EncodeOptions(
            listFormat: .repeatKey,
            encode: false,
            strictNullHandling: true
          )
        )
      ) == sortedPairs("b&c=c")
    )
    // COMMA
    #expect(
      sortedPairs(
        try Qs.encode(
          data,
          options: EncodeOptions(
            listFormat: .comma,
            encode: false,
            strictNullHandling: true
          )
        )
      ) == sortedPairs("b&c=c")
    )
    // COMMA + roundTrip
    #expect(
      sortedPairs(
        try Qs.encode(
          data,
          options: EncodeOptions(
            listFormat: .comma,
            encode: false,
            strictNullHandling: true,
            commaRoundTrip: true
          )
        )
      ) == sortedPairs("b[]&c=c")
    )
  }

  @Test("encode - empty list with skipNulls across formats")
  func testEmptyList_SkipNulls() async throws {
    let data: [String: Any] = [
      "a": [] as [Any],
      "b": [NSNull()] as [Any],
      "c": "c",
    ]

    #expect(
      try Qs.encode(
        data,
        options: EncodeOptions(listFormat: .indices, encode: false, skipNulls: true)
      ) == "c=c"
    )
    #expect(
      try Qs.encode(
        data,
        options: EncodeOptions(listFormat: .brackets, encode: false, skipNulls: true)
      ) == "c=c"
    )
    #expect(
      try Qs.encode(
        data,
        options: EncodeOptions(listFormat: .repeatKey, encode: false, skipNulls: true)
      ) == "c=c"
    )
    #expect(
      try Qs.encode(
        data,
        options: EncodeOptions(listFormat: .comma, encode: false, skipNulls: true)
      ) == "c=c"
    )
  }

  @Test("encode - objects inside lists")
  func testObjectsInsideLists() async throws {
    let obj: [String: Any] = ["a": ["b": ["c": "d", "e": "f"]]]
    let withList: [String: Any] = ["a": ["b": [["c": "d", "e": "f"]]]]

    #expect(
      sortedPairs(try Qs.encode(obj, options: EncodeOptions(encode: false)))
        == sortedPairs("a[b][c]=d&a[b][e]=f")
    )
    #expect(
      sortedPairs(try Qs.encode(obj, options: EncodeOptions(listFormat: .brackets, encode: false)))
        == sortedPairs("a[b][c]=d&a[b][e]=f")
    )
    #expect(
      sortedPairs(try Qs.encode(obj, options: EncodeOptions(listFormat: .indices, encode: false)))
        == sortedPairs("a[b][c]=d&a[b][e]=f")
    )
    #expect(
      sortedPairs(try Qs.encode(obj, options: EncodeOptions(listFormat: .repeatKey, encode: false)))
        == sortedPairs("a[b][c]=d&a[b][e]=f")
    )
    #expect(
      sortedPairs(try Qs.encode(obj, options: EncodeOptions(listFormat: .comma, encode: false)))
        == sortedPairs("a[b][c]=d&a[b][e]=f")
    )

    #expect(
      sortedPairs(try Qs.encode(withList, options: EncodeOptions(encode: false)))
        == sortedPairs("a[b][0][c]=d&a[b][0][e]=f")
    )
    #expect(
      sortedPairs(
        try Qs.encode(withList, options: EncodeOptions(listFormat: .brackets, encode: false))
      ) == sortedPairs("a[b][][c]=d&a[b][][e]=f")
    )
    #expect(
      sortedPairs(
        try Qs.encode(withList, options: EncodeOptions(listFormat: .indices, encode: false))
      ) == sortedPairs("a[b][0][c]=d&a[b][0][e]=f")
    )
    #expect(
      sortedPairs(
        try Qs.encode(withList, options: EncodeOptions(listFormat: .repeatKey, encode: false))
      ) == sortedPairs("a[b][c]=d&a[b][e]=f")
    )
  }

  @Test("encode - encodes lists with nulls")
  func testEncodesListsWithNulls() async throws {
    let listWithNulls: [Any] = [NSNull(), "2", NSNull(), NSNull(), "1"]

    #expect(
      try Qs.encode(
        ["a": listWithNulls],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0]=&a[1]=2&a[2]=&a[3]=&a[4]=1"
    )
    #expect(
      try Qs.encode(
        ["a": listWithNulls],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=&a[]=2&a[]=&a[]=&a[]=1"
    )
    #expect(
      try Qs.encode(
        ["a": listWithNulls],
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: true)
      )
        == "a=&a=2&a=&a=&a=1"
    )

    let nested1: [String: Any] = ["a": [NSNull(), ["b": [NSNull(), NSNull(), ["c": "1"]]]]]
    #expect(
      try Qs.encode(
        nested1,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0]=&a[1][b][0]=&a[1][b][1]=&a[1][b][2][c]=1"
    )
    #expect(
      try Qs.encode(
        nested1,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=&a[][b][]=&a[][b][]=&a[][b][][c]=1"
    )
    #expect(
      try Qs.encode(
        nested1,
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: true)
      )
        == "a=&a[b]=&a[b]=&a[b][c]=1"
    )

    let nested2: [String: Any] = [
      "a": [NSNull(), [NSNull(), [NSNull(), NSNull(), ["c": "1"]]]]
    ]
    #expect(
      try Qs.encode(
        nested2,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0]=&a[1][0]=&a[1][1][0]=&a[1][1][1]=&a[1][1][2][c]=1"
    )
    #expect(
      try Qs.encode(
        nested2,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=&a[][]=&a[][][]=&a[][][]=&a[][][][c]=1"
    )
    #expect(
      try Qs.encode(
        nested2,
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: true)
      )
        == "a=&a=&a=&a=&a[c]=1"
    )
  }
}
