import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  // MARK: - Ported from https://github.com/atek-software/qsparser

  @Test("encoding - stringify a querystring object")
  func testEncoding_StringifyQueryStringObject() async throws {
    #expect(try Qs.encode(["a": "b"]) == "a=b")
    #expect(try Qs.encode(["a": 1]) == "a=1")
    #expect(try Qs.encode(["a": 1, "b": 2]) == "a=1&b=2")
    #expect(try Qs.encode(["a": "A_Z"]) == "a=A_Z")
    #expect(try Qs.encode(["a": "€"]) == "a=%E2%82%AC")
    #expect(try Qs.encode(["a": "\u{E000}"]) == "a=%EE%80%80")
    #expect(try Qs.encode(["a": "א"]) == "a=%D7%90")
    #expect(try Qs.encode(["a": "\u{10437}"]) == "a=%F0%90%90%B7")
  }

  @Test("encoding - stringify falsy values")
  func testEncoding_StringifyFalsyValues() async throws {
    #expect(try Qs.encode(nil as Any?) == "")
    #expect(try Qs.encode(nil as Any?, options: EncodeOptions(strictNullHandling: true)) == "")
    #expect(try Qs.encode(false) == "")
    #expect(try Qs.encode(0) == "")
    #expect(try Qs.encode([String: Any]()) == "")
  }

  @Test("encoding - stringify integers with custom encoder")
  func testEncoding_IntegersWithCustomEncoder() async throws {
    let encoder: ValueEncoder = { value, _, _ in
      if let v = value as? Int { return "\(v)n" }
      return value.map { String(describing: $0) } ?? ""
    }
    let options = EncodeOptions(encoder: encoder)
    let optionsValuesOnly = EncodeOptions(
      encoder: encoder,
      listFormat: .brackets,
      encodeValuesOnly: true
    )

    #expect(try Qs.encode(3) == "")
    #expect(try Qs.encode([3]) == "0=3")
    #expect(try Qs.encode([3], options: options) == "0=3n")
    #expect(try Qs.encode(["a": 3]) == "a=3")
    #expect(try Qs.encode(["a": 3], options: options) == "a=3n")
    #expect(
      try Qs.encode(
        ["a": [3]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=3"
    )
    #expect(try Qs.encode(["a": [3]], options: optionsValuesOnly) == "a[]=3n")
  }

  @Test("encoding - add query prefix")
  func testEncoding_AddQueryPrefix() async throws {
    let options = EncodeOptions(addQueryPrefix: true)
    #expect(try Qs.encode(["a": "b"], options: options) == "?a=b")
  }

  @Test("encoding - not add query prefix for empty objects")
  func testEncoding_NotAddQueryPrefixForEmpty() async throws {
    let options = EncodeOptions(addQueryPrefix: true)
    #expect(try Qs.encode([String: Any](), options: options) == "")
  }

  @Test("encoding - stringify nested falsy values")
  func testEncoding_StringifyNestedFalsyValues() async throws {
    let nested: [String: Any] = ["a": ["b": ["c": NSNull()]]]
    #expect(try Qs.encode(nested) == "a%5Bb%5D%5Bc%5D=")
    #expect(
      try Qs.encode(nested, options: EncodeOptions(strictNullHandling: true))
        == "a%5Bb%5D%5Bc%5D"
    )
    let qs1 = try Qs.encode(["a": ["b": ["c": false]]])
    #expect(qs1 == "a%5Bb%5D%5Bc%5D=false")
  }

  @Test("encoding - stringify nested objects")
  func testEncoding_StringifyNestedObjects() async throws {
    #expect(try Qs.encode(["a": ["b": "c"]]) == "a%5Bb%5D=c")
    #expect(try Qs.encode(["a": ["b": ["c": ["d": "e"]]]]) == "a%5Bb%5D%5Bc%5D%5Bd%5D=e")
  }

  @Test("encoding - stringify nested objects with dots notation")
  func testEncoding_NestedObjectsWithDots() async throws {
    let options = EncodeOptions(allowDots: true)
    #expect(try Qs.encode(["a": ["b": "c"]], options: options) == "a.b=c")
    #expect(try Qs.encode(["a": ["b": ["c": ["d": "e"]]]], options: options) == "a.b.c.d=e")
  }

  @Test("encoding - stringify array values")
  func testEncoding_ArrayValues() async throws {
    let data: [String: Any] = ["a": ["b", "c", "d"]]
    #expect(
      try Qs.encode(data, options: EncodeOptions(listFormat: .indices))
        == "a%5B0%5D=b&a%5B1%5D=c&a%5B2%5D=d"
    )
    #expect(
      try Qs.encode(data, options: EncodeOptions(listFormat: .brackets))
        == "a%5B%5D=b&a%5B%5D=c&a%5B%5D=d"
    )
    #expect(try Qs.encode(data, options: EncodeOptions(listFormat: .comma)) == "a=b,c,d")
    #expect(try Qs.encode(data) == "a%5B0%5D=b&a%5B1%5D=c&a%5B2%5D=d")
  }

  @Test("encoding - omit nulls when asked")
  func testEncoding_OmitNulls() async throws {
    let options = EncodeOptions(skipNulls: true)
    #expect(try Qs.encode(["a": "b", "c": NSNull()], options: options) == "a=b")
  }

  @Test("encoding - omit nested nulls when asked")
  func testEncoding_OmitNestedNulls() async throws {
    let options = EncodeOptions(skipNulls: true)
    #expect(try Qs.encode(["a": ["b": "c", "d": NSNull()]], options: options) == "a%5Bb%5D=c")
  }

  @Test("encoding - omit array indices when asked")
  func testEncoding_OmitArrayIndices() async throws {
    let options = EncodeOptions(listFormat: .repeatKey)
    #expect(try Qs.encode(["a": ["b", "c", "d"]], options: options) == "a=b&a=c&a=d")
  }

  @Test("encoding - handle non-array items with encodeValuesOnly")
  func testEncoding_HandleNonArrayItems() async throws {
    let options = EncodeOptions(encodeValuesOnly: true)
    let value: [String: Any] = ["a": "c"]
    #expect(try Qs.encode(value, options: options) == "a=c")
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a=c"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a=c"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true))
        == "a=c"
    )
  }

  @Test("encoding - handle array with single item")
  func testEncoding_HandleArraySingleItem() async throws {
    let options = EncodeOptions(encodeValuesOnly: true)
    let value: [String: Any] = ["a": ["c"]]
    #expect(try Qs.encode(value, options: options) == "a[0]=c")
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0]=c"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=c"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true))
        == "a=c"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(
          listFormat: .comma,
          encodeValuesOnly: true,
          commaRoundTrip: true
        )
      )
        == "a[]=c"
    )
  }

  @Test("encoding - handle array with multiple items")
  func testEncoding_HandleArrayMultipleItems() async throws {
    let options = EncodeOptions(encodeValuesOnly: true)
    let value: [String: Any] = ["a": ["c", "d"]]
    #expect(try Qs.encode(value, options: options) == "a[0]=c&a[1]=d")
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0]=c&a[1]=d"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=c&a[]=d"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true))
        == "a=c,d"
    )
  }

  @Test("encoding - handle array with multiple items containing commas")
  func testEncoding_HandleArrayMultipleItemsWithCommas() async throws {
    let value: [String: Any] = ["a": ["c,d", "e"]]
    #expect(try Qs.encode(value, options: EncodeOptions(listFormat: .comma)) == "a=c%2Cd,e")
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true))
        == "a=c%2Cd,e"
    )
  }

  @Test("encoding - stringify nested array values")
  func testEncoding_StringifyNestedArrayValues() async throws {
    let options = EncodeOptions(encodeValuesOnly: true)
    let value: [String: Any] = ["a": ["b": ["c", "d"]]]
    #expect(try Qs.encode(value, options: options) == "a[b][0]=c&a[b][1]=d")
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[b][0]=c&a[b][1]=d"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[b][]=c&a[b][]=d"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true))
        == "a[b]=c,d"
    )
  }

  @Test("encoding - stringify comma and empty array values")
  func testEncoding_StringifyCommaAndEmptyArrayValues() async throws {
    let value: [String: Any] = ["a": [",", "", "c,d%"]]

    // encode=false
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .indices, encode: false))
        == "a[0]=,&a[1]=&a[2]=c,d%"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .brackets, encode: false))
        == "a[]=,&a[]=&a[]=c,d%"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .comma, encode: false))
        == "a=,,,c,d%"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .repeatKey, encode: false))
        == "a=,&a=&a=c,d%"
    )

    // encodeValuesOnly=true
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0]=%2C&a[1]=&a[2]=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[]=%2C&a[]=&a[]=c%2Cd%25"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true))
        == "a=%2C,,c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: true)
      )
        == "a=%2C&a=&a=c%2Cd%25"
    )

    // encode keys and values
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: false)
      )
        == "a%5B0%5D=%2C&a%5B1%5D=&a%5B2%5D=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: false)
      )
        == "a%5B%5D=%2C&a%5B%5D=&a%5B%5D=c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .comma, encodeValuesOnly: false)
      )
        == "a=%2C,,c%2Cd%25"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: false)
      )
        == "a=%2C&a=&a=c%2Cd%25"
    )
  }

  @Test("encoding - stringify comma and empty non-array values")
  func testEncoding_StringifyCommaAndEmptyNonArrayValues() async throws {
    let value: [String: Any] = ["a": ",", "b": "", "c": "c,d%"]
    #expect(
      sortedPairs(try Qs.encode(value, options: EncodeOptions(listFormat: .indices, encode: false)))
        == sortedPairs("a=,&b=&c=c,d%")
    )
    #expect(
      sortedPairs(
        try Qs.encode(value, options: EncodeOptions(listFormat: .brackets, encode: false))
      ) == sortedPairs("a=,&b=&c=c,d%")
    )
    #expect(
      sortedPairs(try Qs.encode(value, options: EncodeOptions(listFormat: .comma, encode: false)))
        == sortedPairs("a=,&b=&c=c,d%")
    )
    #expect(
      sortedPairs(
        try Qs.encode(value, options: EncodeOptions(listFormat: .repeatKey, encode: false))
      ) == sortedPairs("a=,&b=&c=c,d%")
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(encodeValuesOnly: true))
        == "a=%2C&b=&c=c%2Cd%25"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(encodeValuesOnly: false))
        == "a=%2C&b=&c=c%2Cd%25"
    )
  }

  @Test("encoding - stringify nested array values with dots notation")
  func testEncoding_NestedArrayValuesWithDots() async throws {
    let value: [String: Any] = ["a": ["b": ["c", "d"]]]
    let options = EncodeOptions(allowDots: true, encodeValuesOnly: true)
    #expect(try Qs.encode(value, options: options) == "a.b[0]=c&a.b[1]=d")
    #expect(
      try Qs.encode(
        value,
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
        value,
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
        value,
        options: EncodeOptions(listFormat: .comma, allowDots: true, encodeValuesOnly: true)
      )
        == "a.b=c,d"
    )
  }

  @Test("encoding - stringify objects inside arrays")
  func testEncoding_ObjectsInsideArrays() async throws {
    let value: [String: Any] = ["a": [["b": "c"]]]
    let value2: [String: Any] = ["a": [["b": ["c": [1]]]]]
    #expect(try Qs.encode(value) == "a%5B0%5D%5Bb%5D=c")
    #expect(try Qs.encode(value2) == "a%5B0%5D%5Bb%5D%5Bc%5D%5B0%5D=1")
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .indices))
        == "a%5B0%5D%5Bb%5D=c"
    )
    #expect(
      try Qs.encode(value2, options: EncodeOptions(listFormat: .indices))
        == "a%5B0%5D%5Bb%5D%5Bc%5D%5B0%5D=1"
    )
    #expect(
      try Qs.encode(value, options: EncodeOptions(listFormat: .brackets))
        == "a%5B%5D%5Bb%5D=c"
    )
    #expect(
      try Qs.encode(value2, options: EncodeOptions(listFormat: .brackets))
        == "a%5B%5D%5Bb%5D%5Bc%5D%5B%5D=1"
    )
  }

  @Test("encoding - stringify arrays with mixed objects and primitives")
  func testEncoding_ArraysWithMixedObjectsAndPrimitives() async throws {
    let value: [String: Any] = ["a": [["b": 1], 2, 3]]
    let options = EncodeOptions(encodeValuesOnly: true)
    #expect(try Qs.encode(value, options: options) == "a[0][b]=1&a[1]=2&a[2]=3")
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a[0][b]=1&a[1]=2&a[2]=3"
    )
    #expect(
      try Qs.encode(
        value,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a[][b]=1&a[]=2&a[]=3"
    )
    let commaResult = try Qs.encode(
      value,
      options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
    )
    #expect(commaResult.contains("a="))
  }
}
