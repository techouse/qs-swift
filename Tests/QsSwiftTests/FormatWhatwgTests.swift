import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// The WHATWG `application/x-www-form-urlencoded` format, added in Node `qs` 6.17.1.
struct FormatWhatwgTests {
  private let whatwg = EncodeOptions(format: .whatwg)

  /// The WHATWG urlencoded byte serializer, written from the spec as an independent oracle
  /// (checked against `URLSearchParams`): alphanumerics and `*-._` stay, a space becomes `+`,
  /// every other UTF-8 byte is `%XX`.
  private func urlSearchParams(_ text: String) -> String {
    var out = ""
    for byte in text.utf8 {
      switch byte {
      case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2A, 0x2D, 0x2E, 0x5F:
        out.append(Character(UnicodeScalar(byte)))
      case 0x20:
        out.append("+")
      default:
        out += String(format: "%%%02X", byte)
      }
    }
    return out
  }

  @Test("format metadata")
  func metadata() {
    #expect(Format.whatwg.description == "whatwg")
    #expect(Format.whatwg.formatter.apply("a%20b") == "a+b")
  }

  @Test("WHATWG serialization")
  func serialization() throws {
    #expect(try Qs.encode(["a": "b c"], options: whatwg) == "a=b+c")
    #expect(try Qs.encode(["a b": "c d"], options: whatwg) == "a+b=c+d")
    #expect(try Qs.encode(["a b": Data("a b".utf8)], options: whatwg) == "a+b=a+b")
    #expect(try Qs.encode(["a": "~"], options: whatwg) == "a=%7E")
    #expect(try Qs.encode(["a": "*"], options: whatwg) == "a=*")
    #expect(try Qs.encode(["foo(ref)": "bar"], options: whatwg) == "foo%28ref%29=bar")
    #expect(try Qs.encode(["a": "-._"], options: whatwg) == "a=-._")
    #expect(try Qs.encode(["a": "+&="], options: whatwg) == "a=%2B%26%3D")
    #expect(try Qs.encode(["a": ["b": "c d"]], options: whatwg) == "a%5Bb%5D=c+d")
    #expect(try Qs.encode(["a": "b c"], options: whatwg.copy(encode: false)) == "a=b c")
    #expect(Utils.encode("~*()", format: .whatwg) == "%7E*%28%29")
  }

  @Test("WHATWG with encodeValuesOnly, ISO-8859-1, custom encoders and comma lists")
  func combinations() throws {
    #expect(
      try Qs.encode(["a~b*": ["c d": "~* "]], options: whatwg.copy(encodeValuesOnly: true))
        == "a~b*[c d]=%7E*+"
    )
    #expect(try Qs.encode(["a": "~*\u{e9} "], options: whatwg.copy(charset: .isoLatin1)) == "a=%7E*%E9+")
    let wrapping = whatwg.copy(encoder: { value, charset, format in
      Utils.encode(value, charset: charset ?? .utf8, format: format ?? .rfc3986)
    })
    #expect(try Qs.encode(["a": "~* "], options: wrapping) == "a=%7E*+")
    #expect(try Qs.encode(["a": ["~ x", "*"]], options: whatwg.copy(listFormat: .comma)) == "a=%7E+x%2C*")
  }

  @Test("WHATWG serialization matches URLSearchParams")
  func matchesUrlSearchParams() throws {
    var samples = (0..<0x80).map { String(UnicodeScalar(UInt8($0))) }
    samples += ["\u{e9}", "\u{20ac}", "\u{FFFF}", "\u{1F4A9}", "a b~c*d(e)f"]
    for sample in samples {
      #expect(try Qs.encode(["k": sample], options: whatwg) == "k=\(urlSearchParams(sample))")
      #expect(try Qs.encode([sample: "v"], options: whatwg) == "\(urlSearchParams(sample))=v")
    }
    // Unpaired surrogates become U+FFFD, as URLSearchParams does.
    let lone = NSString(characters: [0x78, 0xDC00, 0x79], length: 3) as String
    #expect(try Qs.encode(["k": lone], options: whatwg) == "k=x%EF%BF%BDy")
    #expect(try Qs.encode(["a": ["b~": "c d"]], options: whatwg) == "a%5Bb%7E%5D=c+d")
  }
}
