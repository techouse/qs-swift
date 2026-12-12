import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `interpretNumericEntities` parity with Node `qs` 6.17.x.
struct DecodeNumericEntitiesTests {
  private let smiley = "%26%239786%3B"  // percent-encoded "&#9786;"
  private let iso = DecodeOptions(charset: .isoLatin1, comma: true, interpretNumericEntities: true)

  // MARK: - qs 6.17.1 #629: entities are interpreted per comma-separated value

  @Test("interprets numeric entities per comma-separated value")
  func perCommaValue() throws {
    #expect(deepEqual(try Qs.decode("a=b,c", options: iso), ["a": ["b", "c"]]))
    #expect(deepEqual(try Qs.decode("a=\(smiley),%26%239786%3B", options: iso), ["a": ["☺", "☺"]]))
    #expect(deepEqual(try Qs.decode("a=%26%2344%3B,b%2Cc", options: iso), ["a": [",", "b,c"]]))
    #expect(deepEqual(try Qs.decode("a=,b,", options: iso), ["a": ["", "b", ""]]))
    #expect(deepEqual(try Qs.decode("a=b,c&a=d,e", options: iso), ["a": ["b", "c", "d", "e"]]))
    #expect(
      deepEqual(try Qs.decode("a[]=b,c&a[]=d,e", options: iso), ["a": [["b", "c"], ["d", "e"]]])
    )
    #expect(deepEqual(try Qs.decode("a[0]=b,c", options: iso), ["a": [["b", "c"]]]))
    #expect(
      deepEqual(
        try Qs.decode(
          "utf8=%26%2310003%3B&a=b,\(smiley)",
          options: .init(charsetSentinel: true, comma: true, interpretNumericEntities: true)
        ),
        ["a": ["b", "☺"]]
      )
    )
  }

  @Test("comma lists with entities still honour listLimit")
  func perCommaValueListLimit() throws {
    #expect(
      deepEqual(
        try Qs.decode("a=b,c,d", options: iso.copy(listLimit: 2)),
        ["a": ["0": "b", "1": "c", "2": "d"]]
      )
    )
    #expect(throws: DecodeError.self) {
      try Qs.decode("a=b,c,d", options: iso.copy(listLimit: 2, throwOnLimitExceeded: true))
    }
  }

  @Test("preserves falsy decoder results inside comma lists")
  func falsyDecoderResults() throws {
    let options = iso.copy(decoder: { str, charset, kind in
      if kind == .value {
        switch str {
        case "null": return nil
        case "0": return 0
        case "false": return false
        default: break
        }
      }
      return Utils.decode(str, charset: charset ?? .isoLatin1)
    })
    let result = try Qs.decode("a=null,0,false,\(smiley)", options: options)
    let list = try #require(result["a"] as? [Any])
    #expect(list.count == 4)
    #expect(list[0] is NSNull)
    #expect(list[1] as? Int == 0)
    #expect(list[2] as? Bool == false)
    #expect(list[3] as? String == "☺")
  }

  @Test("stringifies truthy non-string decoder results inside comma lists, as qs does")
  func truthyDecoderResultsAreStringified() throws {
    let options = iso.copy(decoder: { str, charset, kind in
      if kind == .value, str == "5" { return 5 }
      return Utils.decode(str, charset: charset ?? .isoLatin1)
    })
    let result = try Qs.decode("a=5,x", options: options)
    #expect(result["a"] as? [String] == ["5", "x"])
  }

  // MARK: - qs 6.17.1: code points above U+FFFF

  @Test("decodes numeric entities above U+FFFF")
  func astralCodePoints() throws {
    let options = DecodeOptions(charset: .isoLatin1, interpretNumericEntities: true)
    #expect(try Qs.decode("a=%26%23128512%3B", options: options)["a"] as? String == "😀")
    #expect(try Qs.decode("a=%26%231114111%3B", options: options)["a"] as? String == "\u{10FFFF}")
    #expect(
      try Qs.decode("a=%26%2355357%3B%26%2356832%3B", options: options)["a"] as? String == "😀"
    )
  }
}
