import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `charsetSentinel` decoding parity with Node `qs` 6.17.2.
struct DecodeCharsetSentinelTests {
  private let sentinel = DecodeOptions(charsetSentinel: true)

  @Test("drops a utf8 sentinel with an unknown value and keeps the configured charset")
  func unknownSentinelIsDropped() throws {
    #expect(deepEqual(try Qs.decode("utf8=foo&%C3%B8=%C3%B8", options: sentinel), ["ø": "ø"]))
    #expect(deepEqual(try Qs.decode("a=b&utf8=foo", options: sentinel), ["a": "b"]))
    #expect(deepEqual(try Qs.decode("a[b]=c&utf8=foo", options: sentinel), ["a": ["b": "c"]]))
  }

  @Test("only the first utf8 part is the sentinel")
  func onlyFirstSentinelCounts() throws {
    let iso = sentinel.copy(charset: .isoLatin1)
    #expect(
      deepEqual(
        try Qs.decode("utf8=foo&utf8=%E2%9C%93&%C3%B8=%C3%B8", options: iso),
        ["utf8": "â\u{9C}\u{93}", "Ã¸": "Ã¸"]
      )
    )
  }

  @Test("recognizes the utf8 sentinel in either hex case (qs 6.17.2)")
  func sentinelHexCase() throws {
    let iso = sentinel.copy(charset: .isoLatin1)
    #expect(deepEqual(try Qs.decode("utf8=%e2%9c%93&a=%C3%B8", options: iso), ["a": "ø"]))
    #expect(deepEqual(try Qs.decode("utf8=%E2%9c%93&a=%C3%B8", options: iso), ["a": "ø"]))
    #expect(deepEqual(try Qs.decode("utf8=%26%2310003%3b&a=%F8", options: sentinel), ["a": "ø"]))
  }
}
