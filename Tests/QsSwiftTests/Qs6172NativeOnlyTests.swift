import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `qs@6.17.2` fixes whose upstream tests need JavaScript-only inputs, ported as the nearest
/// Swift equivalent (items 17, 21 and 22 of the sync brief). Swift already behaved this way;
/// these pin it.
struct Qs6172NativeOnlyTests {
  // MARK: - item 17 (#657): a key decoded to nil drops its parameter

  @Test("a decoder that returns nil for a key drops the pair without reusing the previous value")
  func nilKeyDropsPair() throws {
    let options = DecodeOptions(
      decoder: { value, charset, _ in
        guard let value, !value.isEmpty else { return nil }
        return Utils.decode(value, charset: charset ?? .isoLatin1)
      },
      listLimit: -1,
      charset: .isoLatin1,
      comma: true,
      interpretNumericEntities: true
    )
    #expect(deepEqual(try Qs.decode("a=b,c&=x", options: options), ["a": ["0": "b", "1": "c"]]))
    #expect(deepEqual(try Qs.decode("a=b&=x&c=d", options: options), ["a": "b", "c": "d"]))
  }

  // MARK: - item 21: null filter entries below the top level

  @Test("null and undefined entries of an iterable filter select nothing below the top level")
  func iterableFilterSkipsNullEntries() throws {
    let nested: [String: Any] = ["x": ["null": "y", "nil": "w", "undefined": "z", "c": "d"]]
    #expect(try Qs.encode(nested, options: .init(filter: IterableFilter(["x", NSNull()]))) == "")
    #expect(try Qs.encode(nested, options: .init(filter: IterableFilter(["x", Undefined.instance]))) == "")
    let optionals: [Any?] = ["x", nil, "c"]
    #expect(
      try Qs.encode(nested, options: .init(filter: IterableFilter(optionals.map { $0 as Any }))) == "x%5Bc%5D=d"
    )
    #expect(
      try Qs.encode(nested, options: .init(filter: IterableFilter(["x", NSNull(), Undefined.instance, "c"])))
        == "x%5Bc%5D=d"
    )
  }

  // MARK: - item 22: only empty strings are returned as-is by the value encoder

  private struct Described: CustomStringConvertible {
    let description: String
  }

  @Test("comma + encodeValuesOnly encodes a custom element's text")
  func customElementTextIsEncoded() throws {
    let options = EncodeOptions(listFormat: .comma, encodeValuesOnly: true)
    let entry = Described(description: "p q&r=s")
    let output = try Qs.encode(["a": ["b", entry, "c"]], options: options)
    #expect(output == "a=b,p%20q%26r%3Ds,c")
    #expect(deepEqual(try Qs.decode(output), ["a": "b,p q&r=s,c"]))
    #expect(try Qs.encode(["a": ["b", entry, "c"]], options: options.copy(format: .rfc1738)) == "a=b,p+q%26r%3Ds,c")
    #expect(try Qs.encode(["a": ["b", [Any](), "c"]], options: options) == "a=b,,c")
  }

  // MARK: - Stage D S-1: root []/[n] + bare numeric key JavaScript enumeration order

  @Test("root bracket keys colliding with bare numeric keys follow Node qs property order")
  func rootBracketNumericKeyCollisionsMatchNode() throws {
    #expect(deepEqual(try Qs.decode("[]=a&[]=b&1=c"), ["0": "a", "1": ["c", "b"]]))
    #expect(
      deepEqual(
        try Qs.decode("[]=a&[]=b&0=c&1=d"),
        ["0": ["c", "a"], "1": ["d", "b"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("[]=a&[]=b&[]=e&1=d"),
        ["0": "a", "1": ["d", "b"], "2": "e"]
      )
    )
    #expect(deepEqual(try Qs.decode("[]=x&0=y"), ["0": ["y", "x"]]))
    #expect(deepEqual(try Qs.decode("[0]=x&0=y"), ["0": ["y", "x"]]))
    #expect(deepEqual(try Qs.decode("[1]=x&1=y&0=z"), ["0": "z", "1": ["y", "x"]]))
    #expect(
      deepEqual(
        try Qs.decode("[]=a&[]=b&1=c&1=d"),
        ["0": "a", "1": ["c", "d", "b"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("[]=a&[]=b&a=1&0=q"),
        ["0": ["q", "a"], "1": "b", "a": "1"]
      )
    )
    #expect(deepEqual(try Qs.decode("[][x]=1&0=y"), ["0": ["y", ["x": "1"]]]))
    #expect(
      deepEqual(
        try Qs.decode("[][x]=1&0=y", options: .init(strictMerge: false)),
        ["0": ["y", ["x": "1"]]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("[]=a&[]=b&1=c", options: .init(listLimit: 1)),
        ["0": "a", "1": ["0": "c", "1": "b"]]
      )
    )
  }
}
