import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// ISO-8859-1 encoding parity with Node `qs` 6.17.x.
struct EncodeIsoLatin1Tests {
  private let iso = EncodeOptions(charset: .isoLatin1)

  // MARK: - qs 6.17.1: `+` is percent-encoded so it round-trips

  @Test("encodes a literal + as %2B in ISO-8859-1 so it round-trips")
  func plusRoundTrips() throws {
    #expect(try Qs.encode(["a": "b+c"], options: iso) == "a=b%2Bc")
    #expect(try Qs.encode(["a+b": "c"], options: iso) == "a%2Bb=c")
    let decoded = try Qs.decode(
      try Qs.encode(["a": "b+c"], options: iso),
      options: .init(charset: .isoLatin1)
    )
    #expect(decoded["a"] as? String == "b+c")
  }

  @Test("a + next to escaped characters is encoded too")
  func plusAmongEscapes() throws {
    #expect(try Qs.encode(["a": "+☺ +"], options: iso) == "a=%2B%26%239786%3B%20%2B")
    #expect(try Qs.encode(["a": "+ +"], options: iso.copy(format: .rfc1738)) == "a=%2B+%2B")
  }

  // MARK: - qs 6.17.2: one numeric entity per code point

  @Test("a character above U+FFFF is one numeric entity of its code point")
  func astralCharacterIsOneEntity() throws {
    #expect(try Qs.encode(["a": "😀"], options: iso) == "a=%26%23128512%3B")
    #expect(try Qs.encode(["a": "😀😀"], options: iso) == "a=%26%23128512%3B%26%23128512%3B")
    #expect(try Qs.encode(["a": "ä😀"], options: iso) == "a=%E4%26%23128512%3B")
    #expect(try Qs.encode(["😀": "x"], options: iso) == "%26%23128512%3B=x")
    #expect(try Qs.encode(["a": ["😀", "x"]], options: iso) == "a%5B0%5D=%26%23128512%3B&a%5B1%5D=x")
    let decoded = try Qs.decode(
      try Qs.encode(["a": "😀"], options: iso),
      options: .init(charset: .isoLatin1, interpretNumericEntities: true)
    )
    #expect(decoded["a"] as? String == "😀")
  }

  @Test("an unpaired surrogate is written as the entity of U+FFFD")
  func loneSurrogateIsReplacementEntity() throws {
    let lone = { (units: [UInt16]) in NSString(characters: units, length: units.count) as String }
    #expect(try Qs.encode(["a": lone([0x61, 0xD83D, 0x62])], options: iso) == "a=a%26%2365533%3Bb")
    #expect(try Qs.encode(["a": lone([0xDE00])], options: iso) == "a=%26%2365533%3B")
  }

  // MARK: - historical: parentheses are encoded in every format

  @Test("( and ) are percent-encoded in ISO-8859-1 whatever the format")
  func parenthesesAreEncoded() throws {
    let input: [String: Any] = ["a(b)": "(*~ +@/._-)ä€"]
    #expect(try Qs.encode(input, options: iso) == "a%28b%29=%28*%7E%20%2B@/._-%29%E4%26%238364%3B")
    #expect(
      try Qs.encode(input, options: iso.copy(format: .rfc1738)) == "a%28b%29=%28*%7E+%2B@/._-%29%E4%26%238364%3B"
    )
    #expect(
      try Qs.encode(input, options: iso.copy(format: .whatwg)) == "a%28b%29=%28*%7E+%2B@/._-%29%E4%26%238364%3B"
    )
    // UTF-8 with RFC 1738 still leaves them alone, as qs does.
    #expect(try Qs.encode(["a": "(b)"], options: .init(format: .rfc1738)) == "a=(b)")
  }
}
