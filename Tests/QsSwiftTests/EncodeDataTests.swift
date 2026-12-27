import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `Data` is written as its text, like a Node `Buffer`. Expected values from Node qs 6.17.2.
struct EncodeDataTests {
  private let malformed = Data([0xC3, 0x28])

  @Test("malformed UTF-8 Data becomes U+FFFD in every list format")
  func malformedInEveryMode() throws {
    #expect(try Qs.encode(["a": malformed]) == "a=%EF%BF%BD%28")
    #expect(try Qs.encode(["a": ["b": malformed]]) == "a%5Bb%5D=%EF%BF%BD%28")
    let list: [String: Any] = ["a": [malformed, "x"] as [Any]]
    let expected: [(ListFormat, String)] = [
      (.indices, "a%5B0%5D=%EF%BF%BD%28&a%5B1%5D=x"),
      (.brackets, "a%5B%5D=%EF%BF%BD%28&a%5B%5D=x"),
      (.repeatKey, "a=%EF%BF%BD%28&a=x"),
      (.comma, "a=%EF%BF%BD%28,x"),
    ]
    for (format, query) in expected {
      #expect(try Qs.encode(list, options: .init(listFormat: format)) == query)
    }
    #expect(try Qs.encode(["a": malformed], options: .init(format: .rfc1738)) == "a=%EF%BF%BD(")
    #expect(try Qs.encode(["a": malformed], options: .init(format: .whatwg)) == "a=%EF%BF%BD%28")
    #expect(try Qs.encode(["a": malformed], options: .init(encodeValuesOnly: true)) == "a=%EF%BF%BD%28")
  }

  @Test("each malformed sequence gives as many U+FFFD as in Node")
  func replacementCount() throws {
    // A cut-off sequence is one replacement; an encoded surrogate is one for each byte.
    #expect(try Qs.encode(["a": Data([0xF0, 0x9F, 0x98])]) == "a=%EF%BF%BD")
    #expect(try Qs.encode(["a": Data([0xED, 0xA0, 0x80])]) == "a=%EF%BF%BD%EF%BF%BD%EF%BF%BD")
  }

  @Test("Data in a nested comma list is written as its text, not as a byte count")
  func nestedCommaList() throws {
    let comma = EncodeOptions(listFormat: .comma)
    #expect(try Qs.encode(["a": [[malformed], "x"] as [Any]], options: comma) == "a=%EF%BF%BD%28,x")
    #expect(try Qs.encode(["a": [[Data("hi".utf8), "b"], "x"] as [Any]], options: comma) == "a=hi%2Cb,x")
    let latin1 = EncodeOptions(listFormat: .comma, charset: .isoLatin1)
    #expect(try Qs.encode(["a": [[Data([0xE9])], "x"] as [Any]], options: latin1) == "a=%E9,x")
  }

  @Test("a leading byte order mark is kept, encoded or not")
  func byteOrderMark() throws {
    let marked = Data([0xEF, 0xBB, 0xBF, 0x61])
    #expect(try Qs.encode(["a": marked]) == "a=%EF%BB%BFa")
    let plain = try Qs.encode(["a": marked], options: .init(encode: false))
    #expect(Array(plain.utf8) == Array("a=\u{FEFF}a".utf8))
  }

  @Test("ISO-8859-1 Data is still read as ISO-8859-1")
  func latin1() throws {
    #expect(try Qs.encode(["a": malformed], options: .init(charset: .isoLatin1)) == "a=%C3%28")
  }
}
