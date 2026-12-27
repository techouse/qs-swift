import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// The encoder half of `DecodeCombiningMarkTests`: a `.` or `%20` is found whatever character
/// stands next to it. Expected values from Node qs 6.17.2.
struct EncodeCombiningMarkTests {
  private let mark = "\u{0301}"
  private let prepend = "\u{0600}"  // joins with the character after it

  /// Compares bytes, since `==` on strings also accepts canonically equivalent text.
  private func encodes(_ value: Any, _ options: EncodeOptions, as expected: String) throws -> Bool {
    try Array(Qs.encode(value, options: options).utf8) == Array(expected.utf8)
  }

  @Test("encodeDotInKeys finds a dot next to a mark, at the top and in nested keys")
  func dots() throws {
    let dots = EncodeOptions(encodeDotInKeys: true)
    #expect(try encodes(["a.\(mark)b": 1], dots, as: "a%252E%CC%81b=1"))
    #expect(try encodes(["\(prepend).b": 1], dots, as: "%D8%80%252Eb=1"))
    #expect(try encodes(["x": ["a.\(mark)b": 1]], dots, as: "x.a%252E%CC%81b=1"))
    #expect(try encodes(["x": ["\(prepend).b": 1]], dots, as: "x.%D8%80%252Eb=1"))
    #expect(try encodes(["a.\(mark)b": ["c": 1]], dots, as: "a%252E%CC%81b.c=1"))
    #expect(try encodes(["x": ["a.\(mark)b": ["c": [1]]]], dots, as: "x.a%252E%CC%81b.c%5B0%5D=1"))

    let valuesOnly = EncodeOptions(encodeDotInKeys: true, encodeValuesOnly: true)
    #expect(try encodes(["a.\(mark)b": ["c": 1]], valuesOnly, as: "a%2E\(mark)b.c=1"))
    #expect(try encodes(["x": ["\(prepend).b": ["c": 1]]], valuesOnly, as: "x.\(prepend)%2Eb.c=1"))

    let brackets = EncodeOptions(allowDots: false, encodeDotInKeys: true, encodeValuesOnly: true)
    #expect(try encodes(["a.\(mark)": ["c": 1]], brackets, as: "a%2E\(mark)[c]=1"))

    let emptyLists = EncodeOptions(allowEmptyLists: true, encodeDotInKeys: true, encodeValuesOnly: true)
    #expect(try encodes(["x.\(mark)": [Any]()], emptyLists, as: "x%2E\(mark)[]"))
  }

  @Test("a key path writes every dot as %2E")
  func keyPath() {
    let path = KeyPathNode.fromMaterialized("a.\(mark)b").append("[\(prepend).c]")
    #expect(Array(path.asDotEncoded().materialize().utf8) == Array("a%2E\(mark)b[\(prepend)%2Ec]".utf8))
  }

  @Test("allowDots joins keys that begin or end with a mark")
  func joinedKeys() throws {
    let dots = EncodeOptions(allowDots: true, encode: false)
    #expect(try encodes(["a\(prepend)": ["\(mark)b": 1]], dots, as: "a\(prepend).\(mark)b=1"))
  }

  @Test("RFC 1738 and WHATWG write %20 as + in text that is not encoded")
  func spaces() throws {
    for format in [Format.rfc1738, .whatwg] {
      let valuesOnly = EncodeOptions(encodeValuesOnly: true, format: format)
      #expect(try encodes(["a%20\(mark)": " \(mark)"], valuesOnly, as: "a+\(mark)=+%CC%81"))
      let custom = EncodeOptions(encoder: { value, _, _ in "\(value ?? "")%20\u{0301}" }, format: format)
      #expect(try encodes(["a": "b"], custom, as: "a+\(mark)=b+\(mark)"))
    }
  }

  @Test("neighbouring keys that are only canonically equivalent keep their own spelling")
  func equivalentKeys() throws {
    let list: [String: Any] = ["a": [["\u{E9}": 1], ["e\(mark)": 2]]]
    #expect(try encodes(list, EncodeOptions(encode: false), as: "a[0][\u{E9}]=1&a[1][e\(mark)]=2"))
    let dots = EncodeOptions(allowDots: true, encode: false)
    #expect(try encodes(list, dots, as: "a[0].\u{E9}=1&a[1].e\(mark)=2"))
    let brackets = EncodeOptions(listFormat: .brackets, encode: false)
    #expect(try encodes(list, brackets, as: "a[][\u{E9}]=1&a[][e\(mark)]=2"))
  }
}
