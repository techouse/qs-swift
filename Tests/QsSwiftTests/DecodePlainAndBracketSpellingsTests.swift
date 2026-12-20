import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// A key sent both plain and with `[]` (upstream `qs` 33059e1 + 0ca5fa89, after 6.17.2).
/// Unlike JavaScript, Swift dictionaries have no prototype chain, so `__proto__` and keys
/// containing `__proto__` fold like ordinary data keys (intentional non-JS divergence).
struct DecodePlainAndBracketSpellingsTests {
  @Test("the plain and [] spellings combine in order")
  func spellingsCombineInOrder() throws {
    #expect(deepEqual(try Qs.decode("a[]=x&a[]=z&a=y"), ["a": ["x", "z", "y"]]))
    #expect(deepEqual(try Qs.decode("a=1&a[]=2&a=3"), ["a": ["1", "2", "3"]]))
    #expect(deepEqual(try Qs.decode("a[]=1&a=2&a[]=3"), ["a": ["1", "2", "3"]]))
    #expect(deepEqual(try Qs.decode("a=1&a%5B%5D=2&a=3&a%5b%5d=4"), ["a": ["1", "2", "3", "4"]]))
    #expect(deepEqual(try Qs.decode("a&a[]=1&a"), ["a": ["", "1", ""]]))
    #expect(
      deepEqual(
        try Qs.decode("a&a[]=1&a", options: DecodeOptions(strictNullHandling: true)),
        ["a": [NSNull(), "1", NSNull()]]
      )
    )
    #expect(deepEqual(try Qs.decode("a[b]=x&a[b][]=y&a[b]=z"), ["a": ["b": ["x", "y", "z"]]]))
    #expect(
      deepEqual(
        try Qs.decode("a.b=x&a.b[]=y&a.b=z", options: DecodeOptions(allowDots: true)),
        ["a": ["b": ["x", "y", "z"]]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode(
          "a%252ec=1&a%252Ec[]=2&a%252ec=3",
          options: DecodeOptions(allowDots: true, decodeDotInKeys: true)
        ),
        ["a.c": ["1", "2", "3"]]
      )
    )
    // Non-ASCII digits and negative numbers are not ASCII `^\[\d+\]$`, so they fold.
    #expect(deepEqual(try Qs.decode("a[١]=x&a[١][]=y&a[١]=z"), ["a": ["١": ["x", "y", "z"]]]))
    #expect(deepEqual(try Qs.decode("a[-1]=x&a[-1][]=y&a[-1]=z"), ["a": ["-1": ["x", "y", "z"]]]))
    // With `allowEmptyLists`, duplicate `a[]=` accumulates `["", ""]` (not the `""` sentinel).
    #expect(
      deepEqual(
        try Qs.decode("a[]=&a=x&a[]=", options: DecodeOptions(allowEmptyLists: true)),
        ["a": ["", "x", ""]]
      )
    )
    #expect(deepEqual(try Qs.decode("5[]=x&b=1&5=y"), ["5": ["x", "y"], "b": "1"]))
    #expect(deepEqual(try Qs.decode("5=x&b=1&5[]=y"), ["5": ["x", "y"], "b": "1"]))
    #expect(
      deepEqual(
        try Qs.decode("utf8=%E2%9C%93&a=1&a[]=2&a=3", options: DecodeOptions(charsetSentinel: true)),
        ["a": ["1", "2", "3"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a=1::a[]=2::a=3", options: DecodeOptions(delimiter: StringDelimiter("::"))),
        ["a": ["1", "2", "3"]]
      )
    )
  }

  @Test("survivor position stays in original OrderedDictionary order")
  func survivorOrderPreserved() throws {
    let plainFirst = try QsSwift.Decoder.parseQueryStringNodes("a=1&b=2&a[]=3")
    #expect(Array(plainFirst.keys) == ["a", "b"])

    let bracketFirst = try QsSwift.Decoder.parseQueryStringNodes("b=1&a[]=2&c=3&a=4")
    #expect(Array(bracketFirst.keys) == ["b", "a[]", "c"])

    let simultaneous = try QsSwift.Decoder.parseQueryStringNodes("a=1&b[]=2&a[]=3&b=4")
    #expect(Array(simultaneous.keys) == ["a", "b[]"])
    #expect(
      deepEqual(
        try Qs.decode("a=1&b[]=2&a[]=3&b=4"),
        ["a": ["1", "3"], "b": ["2", "4"]]
      )
    )
  }

  @Test("non-foldable shapes and option gates keep existing behavior")
  func nonFoldableShapesAndOptionGates() throws {
    #expect(
      deepEqual(try Qs.decode("a[]=x&a=y", options: DecodeOptions(depth: 0)), ["a[]": "x", "a": "y"])
    )
    #expect(
      deepEqual(
        try Qs.decode("a[]&a=x", options: DecodeOptions(allowEmptyLists: true)),
        ["a": ["x"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a[]=&a=x", options: DecodeOptions(allowEmptyLists: true)),
        ["a": ["x"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a=x&a[]=", options: DecodeOptions(allowEmptyLists: true)),
        ["a": ["x"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode(
          "a[]&a=x",
          options: DecodeOptions(allowEmptyLists: true, strictNullHandling: true)
        ),
        ["a": ["x"]]
      )
    )
    #expect(deepEqual(try Qs.decode("a[0]=x&a[0][]=y"), ["a": ["x", ["y"]]]))
    #expect(deepEqual(try Qs.decode("a[0]=x&a[0][]=y&a[0]=z"), ["a": [["x", "z", "y"]]]))
    #expect(deepEqual(try Qs.decode("a[01]=x&a[01][]=y&a[01]=z"), ["a": ["01": ["x", "z", "y"]]]))
    #expect(deepEqual(try Qs.decode("a[]=x&a[][]=y"), ["a": ["x", "y"]]))
    #expect(deepEqual(try Qs.decode("a=1&a[]=2&a=3&a[][]=4"), ["a": ["1", "3", "2", "4"]]))
    #expect(deepEqual(try Qs.decode("a[]=1&a[][]=2&a[]=3"), ["a": ["1", "3", "2"]]))
    #expect(deepEqual(try Qs.decode("a[][b]=x&a[][b][]=y"), ["a": [["b": ["x", "y"]]]]))
    #expect(deepEqual(try Qs.decode("a[][b]=1&a[][b][]=2&a[][b]=3"), ["a": [["b": ["1", "3", "2"]]]]))
    #expect(
      deepEqual(
        try Qs.decode("a=1&a[b]=2&a[b][]=3&a[b]=4"),
        ["a": ["0": "1", "1": ["b": ["2", "4"]], "b": ["3"]]]
      )
    )
    #expect(deepEqual(try Qs.decode("a[]x=v0&a[1]=v1&a[]x[]=v2"), ["a": ["v0", "v1", "v2"]]))
    #expect(
      deepEqual(
        try Qs.decode("a=1&a[]=2&a=3", options: DecodeOptions(duplicates: .first)),
        ["a": ["1", "2"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a=1&a[]=2&a=3", options: DecodeOptions(duplicates: .last)),
        ["a": ["3", "2"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a=1&a[]=2&a=3", options: DecodeOptions(parseLists: false)),
        ["a": ["0": ["1", "2"], "1": "3"]]
      )
    )
    // Bare `=` + `[]=` must not produce a phantom base `""`.
    #expect(deepEqual(try Qs.decode("=x&[]=y"), ["0": "y"]))
  }

  @Test("a named sibling turns the list into a map")
  func namedSibling() throws {
    let expected: [String: Any] = ["a": ["0": "x", "1": "y", "b": "z"]]
    #expect(deepEqual(try Qs.decode("a[]=x&a=y&a[b]=z"), expected))
    #expect(
      deepEqual(try Qs.decode("a[]=x&a=y&a.b=z", options: DecodeOptions(allowDots: true)), expected)
    )
  }

  @Test("comma groups, overflow limits, and strict list limits preserve arrival order")
  func commaAndOverflowLimits() throws {
    let options = DecodeOptions(listLimit: 1, comma: true)
    #expect(
      deepEqual(
        try Qs.decode("a=x,y&a=z&a[]=w", options: options),
        ["a": ["0": "x", "1": "y", "2": "z", "3": "w"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a=1,2&a[]=x&a=3", options: options),
        ["a": ["0": "1", "1": "2", "2": "x", "3": "3"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a[]=1,2&a=x&a[]=3,4", options: DecodeOptions(comma: true)),
        ["a": [["1", "2"], "x", ["3", "4"]]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a=x&a[]=y&a=z&a=w", options: DecodeOptions(listLimit: 1)),
        ["a": ["0": "x", "1": "y", "2": "z", "3": "w"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a[]=x&a=y&a[]=z", options: DecodeOptions(listLimit: 1)),
        ["a": ["0": "x", "1": "y", "2": "z"]]
      )
    )
    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      try Qs.decode(
        "a=x&a[]=y&a=z",
        options: DecodeOptions(listLimit: 2, throwOnLimitExceeded: true)
      )
    }
  }

  @Test("custom decoders (renaming and numeric keys) fold in arrival order")
  func customDecodersFold() throws {
    let renaming = DecodeOptions(
      decoder: { str, charset, kind in
        let decoded = Utils.decode(str, charset: charset ?? .utf8)
        if kind == .key {
          if decoded == "a[]" { return "b" }
          if decoded == "foo" { return "x" }
          if decoded == "bar" { return "x[]" }
        }
        return decoded
      }
    )
    #expect(deepEqual(try Qs.decode("a[]=1&b=2&b[]=3", options: renaming), ["b": ["1", "2", "3"]]))
    #expect(deepEqual(try Qs.decode("foo=1&bar=2&foo=3", options: renaming), ["x": ["1", "2", "3"]]))
    #expect(deepEqual(try Qs.decode("bar=1&foo=2&bar=3", options: renaming), ["x": ["1", "2", "3"]]))

    let numericDecoder = DecodeOptions(
      decoder: { str, _, kind -> Any? in
        if kind == .key, str == "5" { return 5 }
        return str
      }
    )
    #expect(
      deepEqual(
        try Qs.decode("5[]=x&b=1&5=y", options: numericDecoder),
        ["5": ["x", "y"], "b": "1"]
      )
    )
  }

  @Test("__proto__ keys fold as ordinary data in Swift")
  func protoKeysFoldAsOrdinaryData() throws {
    #expect(
      deepEqual(
        try Qs.decode("__proto__[]=x&__proto__=y&__proto__[]=z"),
        ["__proto__": ["x", "y", "z"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("x__proto__y=1&x__proto__y[]=2&x__proto__y=3"),
        ["x__proto__y": ["1", "2", "3"]]
      )
    )
  }

  @Test("strictDepth still throws for another key")
  func strictDepthStillThrows() {
    #expect(throws: DecodeError.depthExceeded(maxDepth: 1)) {
      try Qs.decode("a[]=x&a=y&b[c][d]=1", options: DecodeOptions(depth: 1, strictDepth: true))
    }
  }

  @Test("an array the decoder returns twice is not mutated")
  func sharedDecoderArrayUnchanged() throws {
    final class SharedArray: @unchecked Sendable {
      let array = NSMutableArray(array: ["s"])
    }
    let shared = SharedArray()
    let options = DecodeOptions(
      decoder: { str, _, kind -> Any? in
        if kind == .value, str == "S" { return shared.array }
        return str
      }
    )
    #expect(deepEqual(try Qs.decode("a=S&a[]=x&a=S", options: options), ["a": ["s", "x", "s"]]))
    #expect(shared.array == NSMutableArray(array: ["s"]))
  }
}
