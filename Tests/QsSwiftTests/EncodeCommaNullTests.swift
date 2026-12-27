import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  @Test("encode - strict null handling, custom encoder, and comma round-trip")
  func encode_strictNullsAndCommaRoundTrip() async throws {
    let data: [String: Any?] = [
      "nilValue": nil,
      "null": NSNull(),
      "list": ["single"],
    ]

    let result = try Qs.encode(
      data,
      options: EncodeOptions(
        listFormat: .comma,
        allowEmptyLists: true,
        encode: false,
        skipNulls: false,
        strictNullHandling: true,
        commaRoundTrip: true
      )
    )
    #expect(result.contains("nilValue"))
    #expect(result.contains("null"))
    #expect(result.contains("list[]=single"))

    let custom = try Qs.encode(
      ["value": "v"],
      options: EncodeOptions(
        encoder: { value, _, _ in
          if let s = value as? String { return "ENC:\(s)" }
          return "ENC"
        },
        listFormat: nil,
        encode: true,
        encodeValuesOnly: true,
        format: .rfc3986
      )
    )
    #expect(custom == "value=ENC:v")
  }

  // MARK: Encoder comma list tail paths

  @Test("encode - COMMA list with multiple elements returns a single scalar pair")
  func testCommaList_MultipleElements_SinglePair() async throws {
    #expect(
      try Qs.encode(
        ["a": ["x", "y"]],
        options: EncodeOptions(listFormat: .comma, encode: false)
      )
        == "a=x,y"
    )
  }

  @Test("encode - COMMA list with single element and round-trip adds []")
  func testCommaList_SingleElement_RoundTripAddsBrackets() async throws {
    // Build a stable UTC date (no parsing pitfalls)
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
    f.formatOptions = [.withInternetDateTime]  // no fractional seconds
    f.timeZone = TimeZone(secondsFromGMT: 0)

    let s = f.string(from: only)

    #expect(
      try Qs.encode(
        ["a": [only]],
        options: EncodeOptions(listFormat: .comma, encode: false, commaRoundTrip: true)
      ) == "a[]=\(s)"
    )
  }

  @Test("encode - COMMA list with single element and round-trip disabled omits []")
  func testCommaList_SingleElement_RoundTripDisabledOmitsBrackets() async throws {
    #expect(
      try Qs.encode(
        ["a": ["v"]],
        options: EncodeOptions(listFormat: .comma, encode: false, commaRoundTrip: false)
      ) == "a=v"
    )
  }

  @Test("encode: .comma + empty list returns no pairs (Undefined sentinel path)")
  func comma_empty_returns_no_pairs() throws {
    let opts = EncodeOptions(listFormat: .comma)
    // Top-level has no prefix, so this yields no "k=" pair at all.
    let out = try Qs.encode([Any](), options: opts)
    #expect(out == "")
  }

  @Test("encode: .comma + single element + commaRoundTrip adds [] to key")
  func comma_single_element_roundtrip() throws {
    let payload: [String: Any] = ["a": ["x"]]
    let opts = EncodeOptions(listFormat: .comma, commaRoundTrip: true)
    let out = try Qs.encode(payload, options: opts)
    #expect(out == "a%5B%5D=x")
  }

  @Test("encode: .comma + commaCompactNulls drops NSNull entries before joining")
  func comma_compactNulls_drops_NSNull_entries() throws {
    let payload: [String: Any] = [
      "a": ["b": ["one", NSNull(), "two", NSNull(), "three"]]
    ]

    let baseline = try Qs.encode(
      payload,
      options: EncodeOptions(listFormat: .comma, encode: false)
    )
    #expect(baseline == "a[b]=one,,two,,three")

    let compact = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaCompactNulls: true
      )
    )
    #expect(compact == "a[b]=one,two,three")
  }

  @Test("encode: .comma + commaCompactNulls drops optional nil entries before joining")
  func comma_compactNulls_drops_optional_nil_entries() throws {
    let payload: [String: Any] = ["a": ["one", nil, "two", nil, "three"] as [String?]]

    let baseline = try Qs.encode(
      payload,
      options: EncodeOptions(listFormat: .comma, encode: false)
    )
    #expect(baseline == "a=one,,two,,three")

    let compact = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaCompactNulls: true
      )
    )
    #expect(compact == "a=one,two,three")
  }

  @Test("encode: .comma + commaCompactNulls omits the key when all entries are null")
  func comma_compactNulls_omits_all_NSNulls() throws {
    let payload: [String: Any] = ["a": [NSNull(), NSNull()]]

    let baseline = try Qs.encode(
      payload,
      options: EncodeOptions(listFormat: .comma, encode: false)
    )
    #expect(baseline == "a=,")

    let compact = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaCompactNulls: true
      )
    )
    #expect(compact.isEmpty)
  }

  @Test("encode: .comma + commaCompactNulls omits the key when all entries are null")
  func comma_compactNulls_omits_all_nil() throws {
    let payload: [String: Any] = ["a": [nil, nil]]

    let baseline = try Qs.encode(
      payload,
      options: EncodeOptions(listFormat: .comma, encode: false)
    )
    #expect(baseline == "a=,")

    let compact = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaCompactNulls: true
      )
    )
    #expect(compact.isEmpty)
  }

  @Test("encode: .comma + commaCompactNulls omits the key when all entries are null")
  func comma_compactNulls_omits_all_NSNull_and_nil() throws {
    let payload: [String: Any] = ["a": [NSNull(), nil]]

    let baseline = try Qs.encode(
      payload,
      options: EncodeOptions(listFormat: .comma, encode: false)
    )
    #expect(baseline == "a=,")

    let compact = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaCompactNulls: true
      )
    )
    #expect(compact.isEmpty)
  }

  @Test("encode: .comma + commaCompactNulls preserves round-trip marker after filtering")
  func comma_compactNulls_preserves_round_trip_marker_NSNull() throws {
    let payload: [String: Any] = ["a": [NSNull(), "foo"]]

    let baseline = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaRoundTrip: true
      )
    )
    #expect(baseline == "a=,foo")

    let compact = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaRoundTrip: true,
        commaCompactNulls: true
      )
    )
    #expect(compact == "a[]=foo")
  }

  @Test("encode: .comma + commaCompactNulls preserves round-trip marker after filtering")
  func comma_compactNulls_preserves_round_trip_marker_nil() throws {
    let payload: [String: Any] = ["a": [nil, "foo"]]

    let baseline = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaRoundTrip: true
      )
    )
    #expect(baseline == "a=,foo")

    let compact = try Qs.encode(
      payload,
      options: EncodeOptions(
        listFormat: .comma,
        encode: false,
        commaRoundTrip: true,
        commaCompactNulls: true
      )
    )
    #expect(compact == "a[]=foo")
  }

  @Test("encode: .comma + encode=true + valuesOnly + commaCompactNulls")
  func comma_compactNulls_valuesOnly_encodes_once() throws {
    let payload: [String: Any] = ["a": ["c,d", NSNull(), "e%"]]
    let opts = EncodeOptions(listFormat: .comma, encode: true, encodeValuesOnly: true, commaCompactNulls: true)
    // Expect comma preserved as %2C and '%' encoded once
    #expect(try Qs.encode(payload, options: opts) == "a=c%2Cd,e%25")
  }

  @Test("encode: .comma keeps null slots with encodeValuesOnly")
  func comma_nullSlots_encodeValuesOnly() throws {
    let payload: [String: Any] = ["a": [NSNull(), "b"]]
    let opts = EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
    #expect(try Qs.encode(payload, options: opts) == "a=,b")
  }

  @Test("encode: .comma skipNulls omits single empty comma output")
  func comma_skipNulls_omits_single_empty_output() throws {
    let payload: [String: Any] = ["a": [NSNull()]]
    let opts = EncodeOptions(listFormat: .comma, skipNulls: true)
    #expect(try Qs.encode(payload, options: opts).isEmpty)
  }

  @Test("encode: .comma strictNullHandling renders single null as bare key")
  func comma_strictNullHandling_single_null_key_only() throws {
    let payload: [String: Any] = ["a": [NSNull()]]
    let opts = EncodeOptions(listFormat: .comma, strictNullHandling: true)
    #expect(try Qs.encode(payload, options: opts) == "a")
  }

  @Test("encode: .comma skipNulls preserves multi-null comma output")
  func comma_skipNulls_preserves_multi_null_slots() throws {
    let payload: [String: Any] = ["a": [NSNull(), NSNull()]]
    let opts = EncodeOptions(listFormat: .comma, skipNulls: true)
    #expect(try Qs.encode(payload, options: opts) == "a=,")
  }

  @Test("encode: allowEmptyLists renders foo[] for empty arrays")
  func empty_list_emits_brackets() throws {
    let opts = EncodeOptions(allowEmptyLists: true)
    let out = try Qs.encode(["foo": []], options: opts)
    #expect(out == "foo[]")
  }

  @Test("encode: NSNull non-strict yields key=")
  func nsnull_non_strict() throws {
    let out = try Qs.encode(["a": NSNull()])
    #expect(out == "a=")
  }

  @Test("encode: NSNull strict yields bare key")
  func nsnull_strict() throws {
    let out = try Qs.encode(["a": NSNull()], options: .init(strictNullHandling: true))
    #expect(out == "a")
  }

  @Test("encode: strict null key-only output uses configured formatter")
  func strictNull_keyOnly_applies_formatter() throws {
    let out = try Qs.encode(
      ["a b": NSNull(), "c d": "e f"],
      options: .init(format: .rfc1738, strictNullHandling: true)
    )
    #expect(out == "a+b&c+d=e+f")

    let custom = try Qs.encode(
      ["a b": NSNull()],
      options: .init(
        encoder: { value, _, _ in
          String(describing: value ?? "").replacingOccurrences(of: " ", with: "%20")
        },
        format: .rfc1738,
        strictNullHandling: true
      )
    )
    #expect(custom == "a+b")
  }

  @Test("encode: skipNulls drops NSNull leaf")
  func skip_nulls_drops() throws {
    let opts = EncodeOptions(skipNulls: true)
    let out = try Qs.encode(["a": NSNull(), "b": "1"], options: opts)
    #expect(out == "b=1")
  }

  @Test("Encoder.encode strictNullHandling key-only path for nil values")
  func encoder_strictNullHandling_nilKeyOnly() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()

    let noEncoder = try Encoder.encode(
      data: nil,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "flag",
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: true,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: nil,
      serializeDate: nil,
      sort: nil,
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 0
    )
    #expect(noEncoder as? String == "flag")

    let identity: ValueEncoder = { value, charset, format in
      let unexpectedContext = charset != nil || format != nil
      return String(describing: value ?? "") + (unexpectedContext ? ":unexpected" : "")
    }
    let withEncoder = try Encoder.encode(
      data: nil,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "flag",
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: true,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: identity,
      serializeDate: nil,
      sort: nil,
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 0
    )
    #expect(withEncoder as? String == "flag")
  }

  @Test("encode - COMMA filter replacement differing only in Unicode normalization is re-encoded")
  func commaEncodedValue_comparesUtf8BytesBeforeReusing() throws {
    final class LogBox: @unchecked Sendable {
      var values: [String] = []
    }

    let decomposed = "e\u{0301}"
    let composed = "\u{00E9}"
    let encodedLog = LogBox()
    let options = EncodeOptions(
      encoder: { value, _, _ in
        let text = value.map { String(describing: $0) } ?? ""
        encodedLog.values.append(text)
        return text
      },
      listFormat: .comma,
      filter: FunctionFilter { _, value in
        if value is String { return composed }
        return value
      }
    )

    let out = try Qs.encode(["a": [decomposed]], options: options)
    #expect(Array(out.utf8) == Array("a=\(composed)".utf8))
    #expect(encodedLog.values.count == 3)
    #expect(Array(encodedLog.values[0].utf8) == Array(decomposed.utf8))
    #expect(encodedLog.values[1] == "a")
    #expect(Array(encodedLog.values[2].utf8) == Array(composed.utf8))

    // Unchanged bytes still bypass duplicate encoding.
    let unchangedLog = LogBox()
    let passthrough = EncodeOptions(
      encoder: { value, _, _ in
        let text = value.map { String(describing: $0) } ?? ""
        unchangedLog.values.append(text)
        return text
      },
      listFormat: .comma,
      filter: FunctionFilter { _, value in value }
    )
    let outUnchanged = try Qs.encode(["a": [decomposed]], options: passthrough)
    #expect(Array(outUnchanged.utf8) == Array("a=\(decomposed)".utf8))
    #expect(unchangedLog.values.count == 2)
  }
}
