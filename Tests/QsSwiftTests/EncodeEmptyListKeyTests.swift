import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// The key of an empty list under `allowEmptyLists`, at parity with Node `qs` 6.17.1 (#561).
struct EncodeEmptyListKeyTests {
  private let empty = EncodeOptions(allowEmptyLists: true)

  @Test("encodes the key of an empty list")
  func encodesKey() throws {
    #expect(try Qs.encode(["a b": [Any]()], options: empty) == "a%20b[]")
    #expect(try Qs.encode(["a b": [Any]()], options: empty.copy(format: .rfc1738)) == "a+b[]")
    #expect(try Qs.encode(["a b": [Any]()], options: empty.copy(encodeValuesOnly: true)) == "a b[]")
    #expect(try Qs.encode(["a b": [Any]()], options: empty.copy(encode: false)) == "a b[]")
  }

  @Test("encoded empty-list keys round-trip, including & and =")
  func roundTrip() throws {
    let input: [String: Any] = ["a b": [Any](), "a&b=c": [Any]()]
    let encoded = try Qs.encode(
      input,
      options: empty.copy(sort: { lhs, rhs in
        (lhs as? String ?? "").compare(rhs as? String ?? "").rawValue
      })
    )
    #expect(encoded == "a%20b[]&a%26b%3Dc[]")
    #expect(deepEqual(try Qs.decode(encoded, options: .init(allowEmptyLists: true)), input))
  }

  @Test("nested and dotted empty-list keys are encoded like the value path")
  func nestedKeys() throws {
    #expect(
      try Qs.encode(["a b": ["x"]], options: empty.copy(listFormat: .brackets)) == "a%20b%5B%5D=x"
    )
    #expect(try Qs.encode(["a": ["b c": [Any]()]], options: empty) == "a%5Bb%20c%5D[]")
    #expect(try Qs.encode(["a": ["b": [Any]()]], options: empty) == "a%5Bb%5D[]")
    #expect(
      try Qs.encode(["a.b": [Any]()], options: empty.copy(allowDots: true, encodeDotInKeys: true))
        == "a%252Eb[]"
    )
    #expect(
      deepEqual(
        try Qs.decode(
          "a%252Eb[]",
          options: .init(allowDots: true, decodeDotInKeys: true, allowEmptyLists: true)
        ),
        ["a.b": [Any]()]
      )
    )
  }

  @Test("unencoded keys are formatted: RFC 1738 writes %20 as +")
  func formatterAppliesWithoutEncoding() throws {
    #expect(
      try Qs.encode(["a%20b": [Any]()], options: empty.copy(encode: false, format: .rfc1738)) == "a+b[]"
    )
  }
}
