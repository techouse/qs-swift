import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Value-encoding parity with Node `qs` 6.17.1 for cases Swift already handled; these pin
/// the behaviour so it cannot regress.
struct EncodeValueEncodingTests {
  /// A string holding UTF-16 code units as given, including unpaired surrogates.
  private func utf16(_ units: [UInt16]) -> String {
    NSString(characters: units, length: units.count) as String
  }

  // MARK: - qs 6.17.1 cb075c5c: comma + encodeValuesOnly encoder arguments

  @Test("comma list values use the charset and format of every other value with encodeValuesOnly")
  func commaValuesOnlyEncoderArguments() throws {
    let commaValuesOnly = EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
    let iso = commaValuesOnly.copy(charset: .isoLatin1)
    let sorted = iso.copy(sort: { ($0 as? String ?? "").compare($1 as? String ?? "").rawValue })

    #expect(try Qs.encode(["a": ["é", "x"], "b": "é"], options: sorted) == "a=%E9,x&b=%E9")
    #expect(
      deepEqual(
        try Qs.decode(
          try Qs.encode(["a": ["é", "x"]], options: iso),
          options: .init(charset: .isoLatin1, comma: true)
        ),
        ["a": ["é", "x"]]
      )
    )
    #expect(try Qs.encode(["a": ["☺"]], options: iso) == "a=%26%239786%3B")
    #expect(
      try Qs.encode(
        ["a": ["(x)", "y z"], "b": "(x)"],
        options: commaValuesOnly.copy(
          format: .rfc1738,
          sort: { ($0 as? String ?? "").compare($1 as? String ?? "").rawValue }
        )
      ) == "a=(x),y+z&b=(x)"
    )
  }

  @Test("a custom encoder for comma list values receives the charset and format")
  func commaValuesOnlyCustomEncoder() throws {
    final class Calls: @unchecked Sendable {
      var items: [(String, String.Encoding?, Format?)] = []
    }
    let calls = Calls()
    let options = EncodeOptions(
      encoder: { value, charset, format in
        calls.items.append((value as? String ?? "", charset, format))
        return Utils.encode(value, charset: charset ?? .utf8, format: format ?? .rfc3986).uppercased()
      },
      listFormat: .comma,
      encodeValuesOnly: true
    )
    #expect(try Qs.encode(["a": ["b", "c"]], options: options) == "a=B,C")
    #expect(calls.items.map { $0.0 } == ["b", "c"])
    #expect(calls.items.allSatisfy { $0.1 == .utf8 && $0.2 == .rfc3986 })
  }

  // MARK: - qs 6.17.1 c3eb38d5: lone surrogates encode as U+FFFD

  @Test("encodes lone surrogates as U+FFFD without consuming the next character")
  func loneSurrogates() throws {
    let highX = utf16([0xD800, 0x78])
    let lowX = utf16([0xDC00, 0x78])
    #expect(try Qs.encode(["a": highX]) == "a=%EF%BF%BDx")
    #expect(try Qs.encode(["a": lowX]) == "a=%EF%BF%BDx")
    #expect(try Qs.encode([utf16([0xD800]): "b"]) == "%EF%BF%BD=b")
    #expect(try Qs.encode([utf16([0xDC00]): "b"]) == "%EF%BF%BD=b")
    #expect(
      try Qs.decode(try Qs.encode(["a": utf16([0x78, 0xD800, 0x79])]))["a"] as? String == "x\u{FFFD}y"
    )
    #expect(try Qs.encode(["a": ["b" + utf16([0xD800]): "c"]]) == "a%5Bb%EF%BF%BD%5D=c")
    #expect(
      try Qs.encode(["a": utf16([0xD800, 0x20, 0x78])], options: .init(format: .rfc1738))
        == "a=%EF%BF%BD+x"
    )
    #expect(
      try Qs.encode(
        ["a" + utf16([0xD800]): ["b": "c"]],
        options: .init(allowDots: true, encodeDotInKeys: true)
      )
        == "a%EF%BF%BD.b=c"
    )
    #expect(
      try Qs.encode(["a": ["x" + utf16([0xD800]), "y"]], options: .init(listFormat: .comma))
        == "a=x%EF%BF%BD%2Cy"
    )
    #expect(
      try Qs.encode(
        ["a": ["x" + utf16([0xD800]), "y"]],
        options: .init(listFormat: .comma, encodeValuesOnly: true)
      )
        == "a=x%EF%BF%BD,y"
    )
  }
}
