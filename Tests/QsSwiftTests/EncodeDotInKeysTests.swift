import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `encodeDotInKeys` parity with Node `qs` 6.17.1 (#564): only literal dots inside a key are
/// encoded, never the structural `.` separators that `allowDots` writes between keys.
struct EncodeDotInKeysTests {
  private let dots = EncodeOptions(allowDots: true, encodeDotInKeys: true)
  private let decodeDots = DecodeOptions(allowDots: true, decodeDotInKeys: true)

  @Test("does not encode the structural separator dots between nested keys")
  func structuralDotsStayPlain() throws {
    #expect(try Qs.encode(["a": ["b": ["c": "d"]]], options: dots) == "a.b.c=d")
    #expect(try Qs.encode(["a": ["b": ["c": ["d": "e"]]]], options: dots) == "a.b.c.d=e")
    #expect(
      deepEqual(
        try Qs.decode(try Qs.encode(["a": ["b": ["c": "d"]]], options: dots), options: decodeDots),
        ["a": ["b": ["c": "d"]]]
      )
    )
  }

  @Test("encodes only literal dots inside nested keys, at any depth")
  func literalDotsOnly() throws {
    #expect(try Qs.encode(["a": ["b.c": ["d": "e"]]], options: dots) == "a.b%252Ec.d=e")
    #expect(try Qs.encode(["a.b": ["c": ["d": "e"]]], options: dots) == "a%252Eb.c.d=e")
    #expect(try Qs.encode(["a": ["b": ["c.d": ["e": "f"]]]], options: dots) == "a.b.c%252Ed.e=f")
    #expect(try Qs.encode(["a": ["b": [1, 2]]], options: dots) == "a.b%5B0%5D=1&a.b%5B1%5D=2")
    #expect(
      try Qs.encode(["a": ["b.c": [1, 2]]], options: dots)
        == "a.b%252Ec%5B0%5D=1&a.b%252Ec%5B1%5D=2"
    )

    #expect(
      deepEqual(
        try Qs.decode(try Qs.encode(["a": ["b.c": ["d": "e"]]], options: dots), options: decodeDots),
        ["a": ["b.c": ["d": "e"]]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode(try Qs.encode(["a.b": ["c": ["d": "e"]]], options: dots), options: decodeDots),
        ["a.b": ["c": ["d": "e"]]]
      )
    )
  }

  @Test("with allowDots false, nested-key dots stay literal for object and scalar values")
  func allowDotsFalse() throws {
    let options = EncodeOptions(allowDots: false, encodeDotInKeys: true)
    #expect(try Qs.encode(["a": ["b.c": ["d": "e"]]], options: options) == "a%5Bb.c%5D%5Bd%5D=e")
    #expect(try Qs.encode(["a": ["b.c": "e"]], options: options) == "a%5Bb.c%5D=e")
  }

  @Test("encodeValuesOnly keeps the separators and encodes literal dots once")
  func encodeValuesOnly() throws {
    let options = dots.copy(encodeValuesOnly: true)
    #expect(try Qs.encode(["a": ["b.c": ["d": "e"]]], options: options) == "a.b%2Ec.d=e")
  }
}
