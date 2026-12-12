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
}
