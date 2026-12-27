import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Darwin)
  import CoreFoundation
#endif

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  @Test("encode - set-like scalars are preserved")
  func encode_setLikeScalarsArePreserved() async throws {
    let value = try Qs.encode(
      [
        "tags": Set(["red"]),
        "ordered": OrderedSet(["blue"]),
      ],
      options: EncodeOptions(encode: false)
    )

    let parts = Set(value.split(separator: "&").map(String.init))
    #expect(parts.contains { $0.hasPrefix("tags=") && $0 != "tags=" })
    #expect(parts.contains { $0.hasPrefix("ordered=") && $0 != "ordered=" })
  }

  @Test("encode - Default DateTime serialization")
  func testDefaultDateTimeSerialization() async throws {
    // Parse 2023-01-01T00:00:00.001Z
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let dateTime = f.date(from: "2023-01-01T00:00:00.001Z")!

    // Default serialization (encode=false, dateSerializer=nil)
    let result = try Qs.encode(
      ["date": dateTime],
      options: EncodeOptions(
        dateSerializer: nil,
        encode: false
      )
    )
    #expect(result == "date=2023-01-01T00:00:00.001Z")

    // List of DateTimes with comma format
    let result2 = try Qs.encode(
      ["dates": [dateTime, dateTime]],
      options: EncodeOptions(
        dateSerializer: nil,
        listFormat: .comma,
        encode: false
      )
    )
    #expect(result2 == "dates=2023-01-01T00:00:00.001Z,2023-01-01T00:00:00.001Z")
  }

  @Test("encode - encodes bigints with custom encoder")
  func testEncodeBigints() throws {
    let threeI64: Int64 = 3

    // Append "n" for integer-like values; otherwise defer to normal encoding.
    let encodeWithN: ValueEncoder = { value, _, _ in
      if let v = value as? Int {
        return "\(v)n"
      }
      if let v = value as? Int64 {
        return "\(v)n"
      }
      if let v = value as? UInt {
        return "\(v)n"
      }
      if let v = value as? NSNumber {
        #if canImport(Darwin)
          if CFNumberIsFloatType(v) == false {
            // Treat non-floating NSNumbers as integers (Apple platforms)
            return "\(v.int64Value)n"
          }
        #else
          // On Linux (swift-corelibs-foundation), CoreFoundation helpers are unavailable.
          // Consider the value "integer-like" if its Double form equals its Int64 form.
          let d = v.doubleValue
          let i = v.int64Value
          if d.isFinite && d == Double(i) {
            return "\(i)n"
          }
        #endif
      }
      // Everything else: use default encoding without the "n" suffix
      return Utils.encode(value, charset: .utf8, format: .rfc3986)
    }

    // Baselines (no custom encoder)
    #expect(try Qs.encode(threeI64) == "")
    #expect(try Qs.encode([threeI64]) == "0=3")
    #expect(try Qs.encode(["a": threeI64]) == "a=3")

    // With custom encoder
    #expect(try Qs.encode([3], options: .init(encoder: encodeWithN)) == "0=3n")
    #expect(try Qs.encode(["a": 3], options: .init(encoder: encodeWithN)) == "a=3n")

    // Indexless, values-only case
    #expect(
      try Qs.encode(
        ["a": [threeI64]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      ) == "a[]=3"
    )
    #expect(
      try Qs.encode(
        ["a": [threeI64]],
        options: EncodeOptions(
          encoder: encodeWithN,
          listFormat: .brackets,
          encodeValuesOnly: true
        )
      ) == "a[]=3n"
    )
  }

  @Test("encode - url encodes values")
  func testUrlEncodesValues() async throws {
    #expect(try Qs.encode(["a": "b c"]) == "a=b%20c")
  }

  @Test("encode - encodes a date using default serializer")
  func testEncodesDate() async throws {
    // Build ISO8601 with fractional seconds (matches default serializer used elsewhere in tests)
    let now = Date()
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let dateString = iso.string(from: now)
    let expected = "a=" + Utils.encode(dateString, charset: .utf8, format: .rfc3986)
    #expect(try Qs.encode(["a": now]) == expected)
  }

  @Test("encode - encodes boolean values")
  func testEncodesBooleanValues() async throws {
    #expect(try Qs.encode(["a": true]) == "a=true")
    let qs1 = try Qs.encode(["a": ["b": true]])
    #expect(qs1 == "a%5Bb%5D=true")
    #expect(try Qs.encode(["b": false]) == "b=false")
    let qs2 = try Qs.encode(["b": ["c": false]])
    #expect(qs2 == "b%5Bc%5D=false")
  }

  @Test("encode - encodes buffer (Data) values")
  func testEncodesBufferValues() async throws {
    let buf = "test".data(using: .utf8)!
    #expect(try Qs.encode(["a": buf]) == "a=test")
    #expect(try Qs.encode(["a": ["b": buf]]) == "a%5Bb%5D=test")
  }

  @Test("encode - can disable uri encoding")
  func testCanDisableUriEncoding() async throws {
    #expect(try Qs.encode(["a": "b"], options: EncodeOptions(encode: false)) == "a=b")
    #expect(try Qs.encode(["a": ["b": "c"]], options: EncodeOptions(encode: false)) == "a[b]=c")
    #expect(
      sortedPairs(
        try Qs.encode(
          ["a": "b", "c": NSNull()],
          options: EncodeOptions(encode: false, strictNullHandling: true)
        )
      ) == sortedPairs("a=b&c")
    )
  }

  @Test("encode - serializeDate option")
  func testSerializeDateOption() async throws {
    let date = Date()

    // Default behavior: encode(dateString) where dateString is default-serialized date
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let dateString = f.string(from: date)
    #expect(
      try Qs.encode(["a": date])
        == "a=\(Utils.encode(dateString, charset: .utf8, format: .rfc3986))"
    )

    // Custom date serializer: epoch millis (system default tz doesn't affect epoch)
    let serializeDate: DateSerializer = { d in
      String(Int64(d.timeIntervalSince1970 * 1000))
    }
    #expect(
      try Qs.encode(["a": date], options: EncodeOptions(dateSerializer: serializeDate))
        == "a=\(Int64(date.timeIntervalSince1970 * 1000))"
    )

    // Specific date: epoch=6 -> custom serializer multiplies by 7 => 42
    let specificDate = Date(timeIntervalSince1970: 0.006)
    let customSerializeDate: DateSerializer = { d in
      String(Int64(d.timeIntervalSince1970 * 1000) * 7)
    }
    #expect(
      try Qs.encode(
        ["a": specificDate],
        options: EncodeOptions(dateSerializer: customSerializeDate)
      )
        == "a=42"
    )

    // List with COMMA format
    #expect(
      try Qs.encode(
        ["a": [date]],
        options: EncodeOptions(dateSerializer: serializeDate, listFormat: .comma)
      ) == "a=\(Int64(date.timeIntervalSince1970 * 1000))"
    )
    // List with COMMA + commaRoundTrip=true => brackets for single-item list
    #expect(
      try Qs.encode(
        ["a": [date]],
        options: EncodeOptions(
          dateSerializer: serializeDate,
          listFormat: .comma,
          commaRoundTrip: true
        )
      ) == "a%5B%5D=\(Int64(date.timeIntervalSince1970 * 1000))"
    )
  }

  @Test("encode - RFC 1738 serialization")
  func testRFC1738Serialization() async throws {
    #expect(try Qs.encode(["a": "b c"], options: EncodeOptions(format: .rfc1738)) == "a=b+c")
    #expect(
      try Qs.encode(["a b": "c d"], options: EncodeOptions(format: .rfc1738)) == "a+b=c+d"
    )
    #expect(
      try Qs.encode(
        ["a b": "a b".data(using: .utf8)!],
        options: EncodeOptions(format: .rfc1738)
      )
        == "a+b=a+b"
    )
    #expect(
      try Qs.encode(["foo(ref)": "bar"], options: EncodeOptions(format: .rfc1738))
        == "foo(ref)=bar"
    )
  }

  @Test("encode - RFC 3986 spaces serialization")
  func testRFC3986SpacesSerialization() async throws {
    #expect(try Qs.encode(["a": "b c"], options: EncodeOptions(format: .rfc3986)) == "a=b%20c")
    #expect(
      try Qs.encode(["a b": "c d"], options: EncodeOptions(format: .rfc3986)) == "a%20b=c%20d"
    )
    #expect(
      try Qs.encode(
        ["a b": "a b".data(using: .utf8)!],
        options: EncodeOptions(format: .rfc3986)
      )
        == "a%20b=a%20b"
    )
  }

  @Test("encode - Backward compatibility to RFC 3986")
  func testBackwardCompatibilityRFC3986() async throws {
    // Default format should behave like RFC3986
    #expect(try Qs.encode(["a": "b c"]) == "a=b%20c")
    #expect(try Qs.encode(["a b": "a b".data(using: .utf8)!]) == "a%20b=a%20b")
  }

  @Test("encode - encodeValuesOnly variants")
  func testEncodeValuesOnlyVariants() async throws {
    let input: [String: Any] = [
      "a": "b",
      "c": ["d", "e=f"],
      "f": [["g"], ["h"]],
    ]

    // encodeValuesOnly + indices
    #expect(
      try Qs.encode(
        input,
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "a=b&c[0]=d&c[1]=e%3Df&f[0][0]=g&f[1][0]=h"
    )
    // encodeValuesOnly + brackets
    #expect(
      try Qs.encode(
        input,
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "a=b&c[]=d&c[]=e%3Df&f[][]=g&f[][]=h"
    )
    // encodeValuesOnly + repeat
    #expect(
      try Qs.encode(
        input,
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: true)
      )
        == "a=b&c=d&c=e%3Df&f=g&f=h"
    )

    // No encodeValuesOnly, indices
    let input2: [String: Any] = [
      "a": "b",
      "c": ["d", "e"],
      "f": [["g"], ["h"]],
    ]
    #expect(
      try Qs.encode(input2, options: EncodeOptions(listFormat: .indices))
        == "a=b&c%5B0%5D=d&c%5B1%5D=e&f%5B0%5D%5B0%5D=g&f%5B1%5D%5B0%5D=h"
    )
    // No encodeValuesOnly, brackets
    #expect(
      try Qs.encode(input2, options: EncodeOptions(listFormat: .brackets))
        == "a=b&c%5B%5D=d&c%5B%5D=e&f%5B%5D%5B%5D=g&f%5B%5D%5B%5D=h"
    )
    // No encodeValuesOnly, repeat
    #expect(
      try Qs.encode(input2, options: EncodeOptions(listFormat: .repeatKey))
        == "a=b&c=d&c=e&f=g&f=h"
    )
  }

  @Test("encode - encodeValuesOnly with strictNullHandling")
  func testEncodeValuesOnlyStrictNullHandling() async throws {
    #expect(
      try Qs.encode(
        ["a": ["b": NSNull()]],
        options: EncodeOptions(encodeValuesOnly: true, strictNullHandling: true)
      ) == "a[b]"
    )
  }

  @Test("encode - respects a charset of iso-8859-1")
  func testRespectsCharsetIsoLatin() async throws {
    #expect(try Qs.encode(["æ": "æ"], options: EncodeOptions(charset: .isoLatin1)) == "%E6=%E6")
  }

  @Test("encode - encodes unrepresentable chars as numeric entities in iso-8859-1 mode")
  func testEncodesUnrepresentableInIsoLatin() async throws {
    #expect(
      try Qs.encode(["a": "☺"], options: EncodeOptions(charset: .isoLatin1))
        == "a=%26%239786%3B"
    )
  }

  @Test("encode - respects an explicit charset of utf-8 (default)")
  func testRespectsExplicitCharsetUtf8() async throws {
    #expect(try Qs.encode(["a": "æ"], options: EncodeOptions(charset: .utf8)) == "a=%C3%A6")
  }

  @Test("encode - charsetSentinel option")
  func testCharsetSentinelOption() async throws {
    #expect(
      try Qs.encode(["a": "æ"], options: EncodeOptions(charset: .utf8, charsetSentinel: true))
        == "utf8=%E2%9C%93&a=%C3%A6"
    )
    #expect(
      try Qs.encode(
        ["a": "æ"],
        options: EncodeOptions(charset: .isoLatin1, charsetSentinel: true)
      )
        == "utf8=%26%2310003%3B&a=%E6"
    )
    #expect(
      try Qs.encode(
        ["a": "1", "b": "2"],
        options: EncodeOptions(charsetSentinel: true, delimiter: ";")
      ) == "utf8=%E2%9C%93;a=1;b=2"
    )
    #expect(
      try Qs.encode(
        ["a": NSNull()],
        options: EncodeOptions(charsetSentinel: true, skipNulls: true)
      )
      .isEmpty
    )
  }

  @Test("encode - encodes url")
  func testEncodesUrl() async throws {
    let s = "https://example.com?foo=bar&baz=qux"
    #expect(
      try Qs.encode(
        ["url": s],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "url=https%3A%2F%2Fexample.com%3Ffoo%3Dbar%26baz%3Dqux"
    )

    let url = URL(string: "https://example.com/some/path?foo=bar&baz=qux")!
    #expect(
      try Qs.encode(
        ["url": url],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "url=https%3A%2F%2Fexample.com%2Fsome%2Fpath%3Ffoo%3Dbar%26baz%3Dqux"
    )
  }

  // MARK: encode non-Strings

  @Test("encode - encodes a null value")
  func testEncodeNullValue() async throws {
    #expect(try Qs.encode(["a": NSNull()]) == "a=")
  }

  @Test("encode - encodes boolean values (non-Strings)")
  func testEncodeBooleanValues_Primitive() async throws {
    #expect(try Qs.encode(["a": true]) == "a=true")
    #expect(try Qs.encode(["a": false]) == "a=false")
  }

  @Test("encode - encodes number values (non-Strings)")
  func testEncodeNumberValues_Primitive() async throws {
    #expect(try Qs.encode(["a": 0]) == "a=0")
    #expect(try Qs.encode(["a": 1]) == "a=1")
    #expect(try Qs.encode(["a": 1.1]) == "a=1.1")
  }

  @Test("encode - encodes a buffer value (Data)")
  func testEncodeBufferValue_Primitive() async throws {
    #expect(try Qs.encode(["a": "test".data(using: .utf8)!]) == "a=test")
  }

  @Test("encode=false serializes Data as decoded text (not Data description)")
  func testEncodeFalse_DataIsStringifiedAsText() async throws {
    let bytes = Data("a b".utf8)
    let plain = try Qs.encode(["a": bytes], options: .init(encode: false))
    #expect(plain == "a=a b")

    let comma = try Qs.encode(["a": [bytes]], options: .init(listFormat: .comma, encode: false))
    #expect(comma == "a=a b")
  }

  @Test("encode=false keeps malformed UTF-8 Data visible")
  func testEncodeFalse_InvalidUTF8DataDoesNotCollapseToEmpty() async throws {
    let invalid = Data([0xC3, 0x28])  // malformed UTF-8 sequence
    let expected = String(decoding: invalid, as: UTF8.self)

    let plain = try Qs.encode(["a": invalid], options: .init(encode: false))
    #expect(plain == "a=\(expected)")

    let comma = try Qs.encode(
      ["a": [invalid]],
      options: .init(listFormat: .comma, encode: false)
    )
    #expect(comma == "a=\(expected)")
  }

  @Test("encode unwraps Optional.some values before stringifying")
  func testEncodeUnwrapsOptionalSomeValues() async throws {
    let optionalInt: Int? = 42
    let optionalText: String? = "hello world"

    let result = try Qs.encode(
      ["a": optionalInt as Any, "b": optionalText as Any],
      options: .init(encode: false)
    )

    let parts = Set(result.split(separator: "&").map(String.init))
    #expect(parts.contains("a=42"))
    #expect(parts.contains("b=hello world"))
    #expect(!parts.contains(where: { $0.contains("Optional(") }))
  }

  @Test("encode unwraps Optional<Data> for plain and comma paths")
  func testEncodeUnwrapsOptionalDataValues() async throws {
    let optionalData: Data? = Data("a b".utf8)

    let plain = try Qs.encode(["a": optionalData as Any], options: .init(encode: false))
    #expect(plain == "a=a b")

    let comma = try Qs.encode(
      ["a": [optionalData as Any]],
      options: .init(listFormat: .comma, encode: false)
    )
    #expect(comma == "a=a b")
  }

  @Test("encode - encodes a date value (non-Strings)")
  func testEncodeDateValue_Primitive() async throws {
    let now = Date()
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let expected = "a=\(Utils.encode(f.string(from: now), charset: .utf8, format: .rfc3986))"
    #expect(try Qs.encode(["a": now]) == expected)
  }

  @Test("encode - encodes a list value (non-Strings)")
  func testEncodeListValue_Primitive() async throws {
    #expect(try Qs.encode(["a": [1, 2, 3]]) == "a%5B0%5D=1&a%5B1%5D=2&a%5B2%5D=3")
  }

  @Test("encode - encodes a map value (non-Strings)")
  func testEncodeMapValue_Primitive() async throws {
    #expect(try Qs.encode(["a": ["b": "c"]]) == "a%5Bb%5D=c")
  }

  @Test("encode - encodes a URL/URI value (non-Strings)")
  func testEncodeURI_Primitive() async throws {
    let uri = URL(string: "https://example.com?foo=bar&baz=qux")!
    #expect(try Qs.encode(["a": uri]) == "a=https%3A%2F%2Fexample.com%3Ffoo%3Dbar%26baz%3Dqux")
  }

  @Test("encode - encodes a map with a null map as a child (non-Strings)")
  func testEncodeMapWithNullChild_Primitive() async throws {
    var obj: [String: Any?] = ["a": [String: Any?]()]
    if var child = obj["a"] as? [String: Any?] {
      child["b"] = "c"
      obj["a"] = child
    }
    #expect(try Qs.encode(obj) == "a%5Bb%5D=c")
  }

  private enum DummyEnum: String { case LOREM }

  @Test("encode - encodes a map with an enum as a child")
  func testEncodeMapWithEnumChild() async throws {
    let obj: [String: Any] = [
      "a": DummyEnum.LOREM.rawValue,
      "b": "foo",
      "c": 1,
      "d": 1.234,
      "e": true,
    ]
    #expect(try Qs.encode(obj) == "a=LOREM&b=foo&c=1&d=1.234&e=true")
  }

  @Test("encode - does not encode an Undefined")
  func testDoesNotEncodeUndefined() async throws {
    #expect(try Qs.encode(["a": Undefined()]) == "")
  }

  // MARK: encodes Instant

  @Test("encode - Instant with encode=false as ISO_INSTANT (…Z)")
  func testInstant_EncodeFalse_ISOInstant() async throws {
    let inst = Date(timeIntervalSince1970: 0.007)  // 1970-01-01T00:00:00.007Z
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let iso = f.string(from: inst)
    #expect(try Qs.encode(["a": inst], options: EncodeOptions(encode: false)) == "a=\(iso)")
  }

  @Test("encode - Instant with default settings (percent-encoded)")
  func testInstant_DefaultSettings_PercentEncoded() async throws {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let inst = f.date(from: "2020-01-02T03:04:05.006Z")!
    let expected = "a=\(Utils.encode(f.string(from: inst), charset: .utf8, format: .rfc3986))"
    #expect(try Qs.encode(["a": inst]) == expected)
  }

  @Test("encode - COMMA list stringifies Instant elements before join (encode=false)")
  func testInstant_CommaList_Stringifies_EncodeFalse() async throws {
    // Build dates without parsing
    var c1 = DateComponents()
    c1.calendar = Calendar(identifier: .gregorian)
    c1.timeZone = TimeZone(secondsFromGMT: 0)
    c1.year = 2020
    c1.month = 1
    c1.day = 2
    c1.hour = 3
    c1.minute = 4
    c1.second = 5
    let a = c1.date!

    var c2 = DateComponents()
    c2.calendar = Calendar(identifier: .gregorian)
    c2.timeZone = TimeZone(secondsFromGMT: 0)
    c2.year = 2021
    c2.month = 2
    c2.day = 3
    c2.hour = 4
    c2.minute = 5
    c2.second = 6
    let b = c2.date!

    // Expected string (no fractional seconds)
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    f.timeZone = TimeZone(secondsFromGMT: 0)
    let sa = f.string(from: a)
    let sb = f.string(from: b)

    #expect(
      try Qs.encode(
        ["a": [a, b]],
        options: EncodeOptions(listFormat: .comma, encode: false)
      ) == "a=\(sa),\(sb)"
    )
  }

  @Test("encode - COMMA list encodes comma when encode=true")
  func testInstant_CommaList_EncodesWhenEncodeTrue() async throws {
    // Build dates deterministically (no parsing)
    var c1 = DateComponents()
    c1.calendar = Calendar(identifier: .gregorian)
    c1.timeZone = TimeZone(secondsFromGMT: 0)
    c1.year = 2020
    c1.month = 1
    c1.day = 2
    c1.hour = 3
    c1.minute = 4
    c1.second = 5
    let a = c1.date!

    var c2 = DateComponents()
    c2.calendar = Calendar(identifier: .gregorian)
    c2.timeZone = TimeZone(secondsFromGMT: 0)
    c2.year = 2021
    c2.month = 2
    c2.day = 3
    c2.hour = 4
    c2.minute = 5
    c2.second = 6
    let b = c2.date!

    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    f.timeZone = TimeZone(secondsFromGMT: 0)

    // Each date is encoded on its own and joined with a literal `,` (qs 6.17.2).
    let expected =
      "a="
      + [a, b].map { Utils.encode(f.string(from: $0), charset: .utf8, format: .rfc3986) }.joined(separator: ",")

    #expect(
      try Qs.encode(["a": [a, b]], options: EncodeOptions(listFormat: .comma)) == expected
    )
  }

  @Test("encode - single-item COMMA list: no [] by default")
  func testInstant_SingleItemComma_NoBracketsByDefault() async throws {
    var c = DateComponents()
    c.calendar = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(secondsFromGMT: 0)
    c.year = 2020
    c.month = 1
    c.day = 2
    c.hour = 3
    c.minute = 4
    c.second = 5
    let only = c.date!

    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    f.timeZone = TimeZone(secondsFromGMT: 0)

    let s = f.string(from: only)
    #expect(
      try Qs.encode(["a": [only]], options: EncodeOptions(listFormat: .comma, encode: false))
        == "a=\(s)"
    )
  }

  @Test("encode - single-item COMMA list adds [] when commaRoundTrip=true (components)")
  func testInstant_SingleItemComma_AddsBracketsWhenRoundTrip_Components() async throws {
    // Build the date without parsing to avoid formatter strictness
    var comps = DateComponents()
    comps.calendar = Calendar(identifier: .gregorian)
    comps.timeZone = TimeZone(secondsFromGMT: 0)
    comps.year = 2020
    comps.month = 1
    comps.day = 2
    comps.hour = 3
    comps.minute = 4
    comps.second = 5
    let only = comps.date!

    // Formatter for expected string (no fractional seconds)
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    f.timeZone = TimeZone(secondsFromGMT: 0)
    let s = f.string(from: only)

    // Expect: single-item COMMA list uses [] when commaRoundTrip=true
    #expect(
      try Qs.encode(
        ["a": [only]],
        options: EncodeOptions(listFormat: .comma, encode: false, commaRoundTrip: true)
      ) == "a[]=\(s)"
    )
  }

  @Test("encode - indexed list (INDICES) with Instants")
  func testInstant_IndexedList_Default() async throws {
    // Build stable UTC dates
    var c1 = DateComponents()
    c1.calendar = Calendar(identifier: .gregorian)
    c1.timeZone = TimeZone(secondsFromGMT: 0)
    c1.year = 2020
    c1.month = 1
    c1.day = 2
    c1.hour = 3
    c1.minute = 4
    c1.second = 5
    let a = c1.date!

    var c2 = DateComponents()
    c2.calendar = Calendar(identifier: .gregorian)
    c2.timeZone = TimeZone(secondsFromGMT: 0)
    c2.year = 2021
    c2.month = 2
    c2.day = 3
    c2.hour = 4
    c2.minute = 5
    c2.second = 6
    let b = c2.date!

    // Format as ISO8601 without fractional seconds
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    f.timeZone = TimeZone(secondsFromGMT: 0)

    let ea = Utils.encode(f.string(from: a), charset: .utf8, format: .rfc3986)
    let eb = Utils.encode(f.string(from: b), charset: .utf8, format: .rfc3986)

    // Default listFormat is .indices and encode=true, so keys/values are percent-encoded
    #expect(try Qs.encode(["a": [a, b]]) == "a%5B0%5D=\(ea)&a%5B1%5D=\(eb)")
  }

  @Test("encode: default ISO8601 date serializer uses fractional seconds when present")
  func date_iso8601_fractional() throws {
    let withMillis = Date(timeIntervalSince1970: 1.234)
    let noMillis = Date(timeIntervalSince1970: 2.0)

    let out = try Qs.encode(["a": withMillis, "b": noMillis])
    // Shapes (don’t pin exact time zone if you don’t want brittleness)
    #expect(out.contains("a=") && out.contains("b="))
    #expect(out.contains(".234"))  // fractional seconds present
    #expect(!out.contains("b=."))
  }
}
