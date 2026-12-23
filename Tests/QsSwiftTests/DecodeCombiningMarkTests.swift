import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// The parser splits on code points, as Node does. A Swift `Character` can join a separator with
/// what follows it (a combining mark, LF after CR) or comes before it (U+0600), which used to hide
/// the separator or shift the split. Expected values from Node qs 6.17.2, except the order in
/// `bracketSpellings`, which is from qs commit 0ca5fa89.
struct DecodeCombiningMarkTests {
  private let mark = "\u{0301}"
  private let prepend = "\u{0600}"  // joins with the character after it

  /// Compares scalars, since `==` on strings also accepts canonically equivalent text.
  private func scalars(_ value: Any?) -> [UInt32]? {
    (value as? String)?.unicodeScalars.map(\.value)
  }

  private func child(_ map: [String: Any], _ keys: String...) -> Any? {
    keys.reduce(map as Any?) { ($0 as? [String: Any])?[$1] }
  }

  @Test("a mark after = stays in the value")
  func equals() throws {
    let nested = try Qs.decode("a[b]=\(mark)x")
    #expect(scalars(child(nested, "a", "b")) == [0x301, 0x78])
    #expect(scalars(try Qs.decode("a=\(mark)x")["a"]) == [0x301, 0x78])
    #expect(deepEqual(try Qs.decode("a[b]=\u{FE0F}x&c=\u{200D}"), ["a": ["b": "\u{FE0F}x"], "c": "\u{200D}"]))
    #expect(deepEqual(try Qs.decode("a[b]=1&\(prepend)=2"), ["a": ["b": "1"], prepend: "2"]))
  }

  @Test("a mark next to [ or ] does not hide the bracket")
  func brackets() throws {
    #expect(deepEqual(try Qs.decode("a[\(mark)b]=x"), ["a": ["\(mark)b": "x"]]))
    #expect(deepEqual(try Qs.decode("a%5B\(mark)b%5D=x"), ["a": ["\(mark)b": "x"]]))
    #expect(deepEqual(try Qs.decode("a[b]\(mark)=x"), ["a": ["b": "x"]]))
    #expect(deepEqual(try Qs.decode("a[b]\(mark)[c]=x"), ["a": ["b": ["c": "x"]]]))
    #expect(deepEqual(try Qs.decode("a[]\(mark)=x"), ["a": ["x"]]))
    #expect(deepEqual(try Qs.decode("[\(mark)a]=1&b[c]=2"), ["\(mark)a": "1", "b": ["c": "2"]]))
    #expect(deepEqual(try Qs.decode("a\(prepend)[b]=1"), ["a\(prepend)": ["b": "1"]]))
    #expect(deepEqual(try Qs.decode("a[b\(prepend)]=1"), ["a": ["b\(prepend)": "1"]]))
    #expect(deepEqual(try Qs.decode("a[b][\(mark)c=1"), ["a": ["b": ["[\(mark)c": "1"]]]))
    #expect(
      deepEqual(
        try Qs.decode("a[b][\(mark)c][d]=1", options: .init(depth: 1)),
        ["a": ["b": ["[\(mark)c][d]": "1"]]]
      )
    )
    #expect(throws: DecodeError.depthExceeded(maxDepth: 1)) {
      try Qs.decode("a[b][\(mark)c]=1", options: .init(depth: 1, strictDepth: true))
    }
  }

  @Test("plain and [] spellings of a key that ends in U+0600 are one key")
  func bracketSpellings() throws {
    #expect(
      deepEqual(try Qs.decode("a\(prepend)=1&a\(prepend)[]=2&a\(prepend)=3"), ["a\(prepend)": ["1", "2", "3"]])
    )
    #expect(
      deepEqual(try Qs.decode("a\(prepend)[]=1&a\(prepend)=2&a\(prepend)[]=3"), ["a\(prepend)": ["1", "2", "3"]])
    )
  }

  @Test("a mark after a dot does not hide the dot")
  func dots() throws {
    let dots = DecodeOptions(allowDots: true)
    #expect(deepEqual(try Qs.decode("a.\(mark)b=x", options: dots), ["a": ["\(mark)b": "x"]]))
    #expect(deepEqual(try Qs.decode("a%2E\(mark)b=x", options: dots), ["a": ["\(mark)b": "x"]]))
    #expect(
      deepEqual(
        try Qs.decode("a[x.\(mark)].\(mark)b.c=x", options: dots),
        ["a": ["x.\(mark)": ["\(mark)b": ["c": "x"]]]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a\(prepend).b=1&a\(prepend)=2", options: dots),
        ["a\(prepend)": [["b": "1"], "2"] as [Any]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a%252e\(mark)b=x&a%252E\(mark)b=y", options: .init(decodeDotInKeys: true)),
        ["a.\(mark)b": ["x", "y"]]
      )
    )
    // The scan that finds structured keys sees an encoded dot as well.
    #expect(QsSwift.Decoder.firstStructuredSplitIndex("a%2E\(mark)b", allowDots: true) == 1)
    #expect(QsSwift.Decoder.firstStructuredSplitIndex("a%2e\(mark)b", allowDots: true) == 1)
  }

  @Test("a mark after a delimiter does not hide the delimiter")
  func delimiters() throws {
    #expect(deepEqual(try Qs.decode("a[b]=1&\(mark)b=2"), ["a": ["b": "1"], "\(mark)b": "2"]))
    #expect(deepEqual(try Qs.decode("a[b]=\(prepend)&c=1"), ["a": ["b": prepend], "c": "1"]))
    let double = DecodeOptions(delimiter: StringDelimiter("&&"))
    #expect(deepEqual(try Qs.decode("a[b]=1&&\(mark)c=2", options: double), ["a": ["b": "1"], "\(mark)c": "2"]))
    // A delimiter is compared literally: é in one form does not match é in the other.
    let accent = DecodeOptions(delimiter: StringDelimiter("e\(mark)|"))
    #expect(deepEqual(try Qs.decode("a=\u{E9}|b=2", options: accent), ["a": "\u{E9}|b=2"]))
  }

  @Test("CR LF is two characters")
  func carriageReturnLineFeed() throws {
    func decode(_ delimiter: String) throws -> [String: Any] {
      try Qs.decode("a[b]=1\r\nc=2", options: .init(delimiter: StringDelimiter(delimiter)))
    }
    #expect(deepEqual(try decode("\n"), ["a": ["b": "1\r"], "c": "2"]))
    #expect(deepEqual(try decode("\r"), ["a": ["b": "1"], "\nc": "2"]))
    #expect(deepEqual(try decode("\r\n"), ["a": ["b": "1"], "c": "2"]))
  }

  @Test("the hex case of a dot escape before a mark does not split a key")
  func dotEscapeHexCase() throws {
    let options = DecodeOptions(decodeDotInKeys: true, duplicates: .last)
    #expect(deepEqual(try Qs.decode("a%252e\(mark)b=x&a%252E\(mark)b=y", options: options), ["a.\(mark)b": "y"]))
  }

  @Test("a mark after a comma does not hide the comma")
  func commas() throws {
    let comma = DecodeOptions(comma: true)
    #expect(deepEqual(try Qs.decode("a[]=x,\(mark)y,z", options: comma), ["a": [["x", "\(mark)y", "z"]]]))
    #expect(deepEqual(try Qs.decode("a[b]=x,\(mark)y", options: comma), ["a": ["b": ["x", "\(mark)y"]]]))
    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      try Qs.decode("a[b]=x,\(mark)y", options: .init(listLimit: 1, comma: true, throwOnLimitExceeded: true))
    }
  }

  @Test("a mark after + or a percent escape leaves the escape readable")
  func escapes() throws {
    for charset in [String.Encoding.utf8, .isoLatin1] {
      let options = DecodeOptions(charset: charset)
      #expect(scalars(try Qs.decode("a=+\(mark)b", options: options)["a"]) == [0x20, 0x301, 0x62])
      #expect(scalars(try Qs.decode("a=%41\(mark)", options: options)["a"]) == [0x41, 0x301])
      #expect(scalars(try Qs.decode("a=\(prepend)%41", options: options)["a"]) == [0x600, 0x41])
      #expect(scalars(try Qs.decode("a=%0D%0A+\(mark)", options: options)["a"]) == [0x0D, 0x0A, 0x20, 0x301])
    }
    let entities = DecodeOptions(charset: .isoLatin1, interpretNumericEntities: true)
    #expect(scalars(try Qs.decode("a=\(prepend)%26%2365;", options: entities)["a"]) == [0x600, 0x41])
  }

  @Test("a mark after the query prefix does not hide it")
  func queryPrefix() throws {
    let options = DecodeOptions(ignoreQueryPrefix: true)
    #expect(deepEqual(try Qs.decode("?\(mark)a=1", options: options), ["\(mark)a": "1"]))
    #expect(deepEqual(try Qs.decode("?\(mark)a[b]=1", options: options), ["\(mark)a": ["b": "1"]]))
  }
}
