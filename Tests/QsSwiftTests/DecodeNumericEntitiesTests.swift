import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `interpretNumericEntities` parity with Node `qs` 6.17.x.
struct DecodeNumericEntitiesTests {
  private let smiley = "%26%239786%3B"  // percent-encoded "&#9786;"
  private let iso = DecodeOptions(charset: .isoLatin1, comma: true, interpretNumericEntities: true)

  // MARK: - qs 6.17.1 #629: entities are interpreted per comma-separated value

  @Test("interprets numeric entities per comma-separated value")
  func perCommaValue() throws {
    #expect(deepEqual(try Qs.decode("a=b,c", options: iso), ["a": ["b", "c"]]))
    #expect(deepEqual(try Qs.decode("a=\(smiley),%26%239786%3B", options: iso), ["a": ["☺", "☺"]]))
    #expect(deepEqual(try Qs.decode("a=%26%2344%3B,b%2Cc", options: iso), ["a": [",", "b,c"]]))
    #expect(deepEqual(try Qs.decode("a=,b,", options: iso), ["a": ["", "b", ""]]))
    #expect(deepEqual(try Qs.decode("a=b,c&a=d,e", options: iso), ["a": ["b", "c", "d", "e"]]))
    #expect(
      deepEqual(try Qs.decode("a[]=b,c&a[]=d,e", options: iso), ["a": [["b", "c"], ["d", "e"]]])
    )
    #expect(deepEqual(try Qs.decode("a[0]=b,c", options: iso), ["a": [["b", "c"]]]))
    #expect(
      deepEqual(
        try Qs.decode(
          "utf8=%26%2310003%3B&a=b,\(smiley)",
          options: .init(charsetSentinel: true, comma: true, interpretNumericEntities: true)
        ),
        ["a": ["b", "☺"]]
      )
    )
  }

  @Test("comma lists with entities still honour listLimit")
  func perCommaValueListLimit() throws {
    #expect(
      deepEqual(
        try Qs.decode("a=b,c,d", options: iso.copy(listLimit: 2)),
        ["a": ["0": "b", "1": "c", "2": "d"]]
      )
    )
    #expect(throws: DecodeError.self) {
      try Qs.decode("a=b,c,d", options: iso.copy(listLimit: 2, throwOnLimitExceeded: true))
    }
  }

  @Test("preserves falsy decoder results inside comma lists")
  func falsyDecoderResults() throws {
    let options = iso.copy(decoder: { str, charset, kind in
      if kind == .value {
        switch str {
        case "null": return nil
        case "0": return 0
        case "false": return false
        default: break
        }
      }
      return Utils.decode(str, charset: charset ?? .isoLatin1)
    })
    let result = try Qs.decode("a=null,0,false,\(smiley)", options: options)
    let list = try #require(result["a"] as? [Any])
    #expect(list.count == 4)
    #expect(list[0] is NSNull)
    #expect(list[1] as? Int == 0)
    #expect(list[2] as? Bool == false)
    #expect(list[3] as? String == "☺")
  }

  @Test("stringifies truthy non-string decoder results inside comma lists, as qs does")
  func truthyDecoderResultsAreStringified() throws {
    let options = iso.copy(decoder: { str, charset, kind in
      if kind == .value, str == "5" { return 5 }
      return Utils.decode(str, charset: charset ?? .isoLatin1)
    })
    let result = try Qs.decode("a=5,x", options: options)
    #expect(result["a"] as? [String] == ["5", "x"])
  }

  @Test("keeps falsy floating-point decoder results and stringifies truthy ones")
  func floatingPointDecoderResults() throws {
    // qs only interprets truthy values (`value ? interpretNumericEntities(String(value)) : value`),
    // so a decoder's 0 and NaN stay numbers while 1.5 becomes "1.5". Expected values from Node qs 6.17.2.
    let options = DecodeOptions(
      decoder: { str, charset, kind in
        if kind == .value {
          switch str {
          case "zero": return 0.0
          case "nan": return Double.nan
          case "half": return 1.5
          default: break
          }
        }
        return Utils.decode(str, charset: charset ?? .isoLatin1)
      },
      charset: .isoLatin1,
      interpretNumericEntities: true
    )
    let scalars = try Qs.decode("a=zero&b=nan&c=half&d=%26%2365%3B", options: options)
    #expect(scalars["a"] as? Double == 0)
    #expect((scalars["b"] as? Double)?.isNaN == true)
    #expect(scalars["c"] as? String == "1.5")
    #expect(scalars["d"] as? String == "A")

    let list = try #require(
      try Qs.decode("a=zero,half,nan,%26%2365%3B", options: options.copy(comma: true))["a"] as? [Any]
    )
    #expect(list.count == 4)
    #expect(list[0] as? Double == 0)
    #expect(list[1] as? String == "1.5")
    #expect((list[2] as? Double)?.isNaN == true)
    #expect(list[3] as? String == "A")
  }

  @Test("stringifies UInt64.max returned as an NSNumber by the decoder")
  func wideNSNumberDecoderResult() throws {
    // UInt64.max fits none of Bool, Int and Double exactly, so its truthiness comes from the
    // NSNumber itself. Node qs 6.17.2 with a BigInt, the JavaScript counterpart:
    //   qs.parse('a=big', {charset: 'iso-8859-1', interpretNumericEntities: true,
    //     decoder: (s, d, c, t) => (t === 'value' ? 18446744073709551615n : d(s, d, c))})
    //   -> {a: '18446744073709551615'}
    let options = DecodeOptions(
      decoder: { str, charset, kind in
        if kind == .value, str == "big" { return NSNumber(value: UInt64.max) }
        return Utils.decode(str, charset: charset ?? .isoLatin1)
      },
      charset: .isoLatin1,
      interpretNumericEntities: true
    )
    let scalar = try Qs.decode("a=big", options: options)
    #expect(scalar["a"] as? String == "18446744073709551615")
    let list = try #require(try Qs.decode("a=big,%26%2365%3B", options: options.copy(comma: true))["a"] as? [Any])
    #expect(list.count == 2)
    #expect(list[0] as? String == "18446744073709551615")
    #expect(list[1] as? String == "A")
  }

  // MARK: - qs 6.17.1: code points above U+FFFF

  @Test("decodes numeric entities above U+FFFF")
  func astralCodePoints() throws {
    let options = DecodeOptions(charset: .isoLatin1, interpretNumericEntities: true)
    #expect(try Qs.decode("a=%26%23128512%3B", options: options)["a"] as? String == "😀")
    #expect(try Qs.decode("a=%26%231114111%3B", options: options)["a"] as? String == "\u{10FFFF}")
    #expect(
      try Qs.decode("a=%26%2355357%3B%26%2356832%3B", options: options)["a"] as? String == "😀"
    )
  }

  // MARK: - qs 6.17.2 (Decision A): lone surrogate halves and values past U+10FFFF

  private var isoEntities: DecodeOptions { .init(charset: .isoLatin1, interpretNumericEntities: true) }

  private func entities(_ query: String) throws -> Any? {
    try Qs.decode(query, options: isoEntities)["x"]
  }

  @Test("a numeric entity for a lone surrogate half decodes to U+FFFD")
  func loneSurrogateHalves() throws {
    #expect(try entities("x=%26%2355296%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=%26%2356319%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=%26%2356320%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=%26%2357343%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=a%26%2355357%3Bz") as? String == "a\u{FFFD}z")
    #expect(try entities("x=%26%2356832%3B%26%2355357%3B") as? String == "\u{FFFD}\u{FFFD}")
    #expect(try entities("x=%26%2356320%3B%26%2356320%3B") as? String == "\u{FFFD}\u{FFFD}")
    #expect(try entities("x=%26%2356319%3B%26%2356320%3B") as? String == "\u{10FC00}")
    #expect(try entities("x=%26%2355357%3B%26%2355357%3B%26%2356832%3B") as? String == "\u{FFFD}😀")
    #expect(try entities("x=%26%2355357%3B%26%2356832%3B%26%2356832%3B") as? String == "😀\u{FFFD}")
    #expect(try entities("x=%26%2355357%3B%26%2365%3B") as? String == "\u{FFFD}A")
    #expect(try entities("x=%26%2355357%3B%26%2356832%3B%26%2365%3B") as? String == "😀A")
    #expect(
      deepEqual(
        try Qs.decode("x=%26%2355357%3B,%26%2356832%3B", options: isoEntities.copy(comma: true)),
        ["x": ["\u{FFFD}", "\u{FFFD}"]]
      )
    )
    #expect(
      try
        Qs
        .decode(
          "utf8=%26%2310003%3B&x=%26%2355296%3B",
          options: .init(charsetSentinel: true, interpretNumericEntities: true)
        )["x"] as? String == "\u{FFFD}"
    )
  }

  @Test("numeric entities above U+10FFFF decode to U+FFFD and never wrap")
  func aboveMaximumCodePoint() throws {
    #expect(try entities("x=%26%231114112%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=%26%231114172%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=%26%234294967356%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=%26%2399999999999999999999%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=%26%2318446744073709551676%3B") as? String == "\u{FFFD}")
    #expect(try entities("x=%26%23x110000%3B") as? String == "\u{FFFD}")
  }

  @Test("a 5,000-digit entity decodes to U+FFFD")
  func veryLongDigitRun() throws {
    let digits = String(repeating: "9", count: 5000)
    #expect(try entities("x=%26%23\(digits)%3B") as? String == "\u{FFFD}")
    #expect(Utils.interpretNumericEntities("&#" + digits + ";tail") == "\u{FFFD}tail")
    let zeros = String(repeating: "0", count: 5000) + "65"
    #expect(Utils.interpretNumericEntities("&#" + zeros + ";") == "A")
  }

  @Test("only ASCII digits form an entity")
  func asciiDigitsOnly() {
    #expect(Utils.interpretNumericEntities("&#\u{0661}\u{0662};") == "&#\u{0661}\u{0662};")
    #expect(Utils.interpretNumericEntities("&#;&#x;&#65") == "&#;&#x;&#65")
    #expect(Utils.interpretNumericEntities("&#0;") == "\u{0}")
  }

  // MARK: - containers from a custom decoder

  /// Decodes `a=1` with a decoder that returns `value` for the value.
  private func interpreted(_ value: Any?) throws -> Any? {
    nonisolated(unsafe) let value = value
    let options = DecodeOptions(
      decoder: { str, _, kind in kind == .key ? str : value },
      charset: .isoLatin1,
      interpretNumericEntities: true
    )
    return try Qs.decode("a=1", options: options)["a"]
  }

  @Test("a dictionary from a custom decoder is interpreted in its own text")
  func dictionaryFromDecoder() throws {
    #expect(try interpreted(["k": "&#65;"]) as? String == #"["k": "A"]"#)
    #expect(try interpreted([1: "A"]) as? String == #"[1: "A"]"#)
    #expect(try interpreted([String: Any]()) as? String == "[:]")
    let foundation: NSDictionary = ["k": "A"]
    #expect(try interpreted(foundation) as? String == String(describing: foundation))
  }

  @Test("containers inside a list from a custom decoder are interpreted in their own text")
  func containersInListFromDecoder() throws {
    let list: [Any] = ["&#65;", "", 0, ["k": "&#66;"], ["x", "&#67;"], NSNull()]
    let result = try #require(try interpreted(list) as? [Any])
    #expect(deepEqual(result, ["A", "", 0, #"["k": "B"]"#, #"["x", "C"]"#, NSNull()] as [Any]))

    let commaOptions = iso.copy(decoder: { str, _, kind in kind == .key ? str : ["k": str ?? ""] })
    #expect(
      deepEqual(try Qs.decode("a=x,y", options: commaOptions), ["a": [#"["k": "x"]"#, #"["k": "y"]"#]])
    )
  }

  @Test("a list from a custom decoder for one comma element is interpreted in its own text")
  func listForCommaElementFromDecoder() throws {
    let options = iso.copy(decoder: { str, _, kind in kind == .value && str == "b" ? ["x", "&#65;"] : str })
    #expect(deepEqual(try Qs.decode("k=a,b", options: options), ["k": ["a", #"["x", "A"]"#]]))
  }

  // Foundation on Linux crashes when a list or dictionary that contains itself is read.
  #if !os(Linux)
    @Test("a Foundation container that contains itself is cut before its text is read")
    func cyclicContainerFromDecoder() throws {
      let dictionary = NSMutableDictionary()
      dictionary["k"] = "&#65;"
      dictionary["self"] = dictionary
      defer { dictionary.removeAllObjects() }
      let text = try #require(try interpreted(dictionary) as? String)
      #expect(text.contains(#""k": "#) && text.contains("A") && !text.contains("&#65;"))
      #expect(text.contains("\"self\": \(NSNull())"))

      let array = NSMutableArray(array: ["&#66;"])
      array.add(array)
      array.add(NSArray(object: array))
      defer { array.removeAllObjects() }
      let result = try #require(try interpreted(array) as? [Any])
      #expect(result.count == 3)
      #expect(result[0] as? String == "B")
      #expect(result[1] is NSNull)
      #expect(result[2] as? String == "[\(NSNull())]")
    }
  #endif
}
