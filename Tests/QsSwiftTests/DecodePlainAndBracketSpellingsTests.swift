import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// A key sent both plain and with `[]` (upstream `qs` 33059e1, after 6.17.2). Expected values are
/// Node `qs` 6.17.2's. Cases that need options added after 6.17.2, Symbol keys or JavaScript
/// prototype keys are not ported.
struct DecodePlainAndBracketSpellingsTests {
  @Test("the plain and [] spellings combine in order")
  func spellingsCombineInOrder() throws {
    #expect(deepEqual(try Qs.decode("a[]=x&a[]=z&a=y"), ["a": ["x", "z", "y"]]))
    #expect(
      deepEqual(try Qs.decode("a[]=x&a=y", options: DecodeOptions(depth: 0)), ["a[]": "x", "a": "y"])
    )
    #expect(
      deepEqual(
        try Qs.decode("a[]&a=x", options: DecodeOptions(allowEmptyLists: true)),
        ["a": ["x"]]
      )
    )
    #expect(deepEqual(try Qs.decode("a[0]=x&a[0][]=y"), ["a": ["x", ["y"]]]))
    #expect(deepEqual(try Qs.decode("a[]=x&a[][]=y"), ["a": ["x", "y"]]))
    #expect(deepEqual(try Qs.decode("a[][b]=x&a[][b][]=y"), ["a": [["b": ["x", "y"]]]]))
    #expect(deepEqual(try Qs.decode("a[]x=v0&a[1]=v1&a[]x[]=v2"), ["a": ["v0", "v1", "v2"]]))
  }

  @Test("a named sibling turns the list into a map")
  func namedSibling() throws {
    let expected: [String: Any] = ["a": ["0": "x", "1": "y", "b": "z"]]
    #expect(deepEqual(try Qs.decode("a[]=x&a=y&a[b]=z"), expected))
    #expect(
      deepEqual(try Qs.decode("a[]=x&a=y&a.b=z", options: DecodeOptions(allowDots: true)), expected)
    )
  }

  @Test("a comma group past the limit, then a duplicate, then a [] value: each value once")
  func commaGroupPastTheLimit() throws {
    let options = DecodeOptions(listLimit: 1, comma: true)
    #expect(
      deepEqual(
        try Qs.decode("a=x,y&a=z&a[]=w", options: options),
        ["a": ["0": "x", "1": "y", "2": "z", "3": "w"]]
      )
    )
  }

  @Test("a key the decoder renames joins the other spellings")
  func renamedKey() throws {
    let options = DecodeOptions(
      decoder: { str, charset, kind in
        let decoded = Utils.decode(str, charset: charset ?? .utf8)
        return kind == .key && decoded == "a[]" ? "b" : decoded
      }
    )
    #expect(deepEqual(try Qs.decode("a[]=1&b=2&b[]=3", options: options), ["b": ["1", "2", "3"]]))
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
    #expect(deepEqual(try Qs.decode("a=S&a[]=x&a=S", options: options), ["a": ["s", "s", "x"]]))
    #expect(shared.array == NSMutableArray(array: ["s"]))
  }
}
