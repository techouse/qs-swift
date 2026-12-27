import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Where a query part splits into key and value, at parity with Node `qs` 6.17.2.
struct DecodeKeySplitTests {
  // MARK: - qs 6.17.2 #658: an encoded `]=` after the first `=` does not move the split

  @Test("splits on the first = when encoded brackets come after it")
  func encodedBracketsAfterFirstEquals() throws {
    #expect(deepEqual(try Qs.decode("q=%5B1%5D=2"), ["q": "[1]=2"]))
    #expect(deepEqual(try Qs.decode("role=guest%5Bx%5Dy%5D=z"), ["role": "guest[x]y]=z"]))
    #expect(deepEqual(try Qs.decode("role=guest%5D=admin"), ["role": "guest]=admin"]))
    #expect(deepEqual(try Qs.decode("q=x%5B%5D=1"), ["q": "x[]=1"]))
    #expect(deepEqual(try Qs.decode("next=/search?filter%5Bname%5D=x"), ["next": "/search?filter[name]=x"]))
    #expect(deepEqual(try Qs.decode("a=%5Bx%5D=1&b=%5By%5D=2"), ["a": "[x]=1", "b": "[y]=2"]))
    #expect(deepEqual(try Qs.decode("q=%5b1%5d=2"), ["q": "[1]=2"]))
  }

  @Test("an encoded bracket group that opens before the first = may contain =")
  func encodedGroupBeforeFirstEquals() throws {
    #expect(deepEqual(try Qs.decode("a%5B>=%5D=23"), ["a": [">=": "23"]]))
    #expect(deepEqual(try Qs.decode("a%5b>=%5d=23"), ["a": [">=": "23"]]))
    #expect(deepEqual(try Qs.decode("a[>=]=23"), ["a": [">=": "23"]]))
    #expect(deepEqual(try Qs.decode("a[%3E=]=23"), ["a": [">=": "23"]]))
  }

  @Test("a bracket used as the delimiter also splits on its percent escape")
  func bracketDelimiter() throws {
    let open = DecodeOptions(delimiter: StringDelimiter("["))
    #expect(deepEqual(try Qs.decode("a%5Bk=v]=w", options: open), ["a": "", "k=v]": "w"]))
    #expect(deepEqual(try Qs.decode("a=x%5bb=y", options: open), ["a": "x", "b": "y"]))
    let close = DecodeOptions(delimiter: StringDelimiter("]"))
    #expect(deepEqual(try Qs.decode("a=x%5Db=y", options: close), ["a": "x", "b": "y"]))
    #expect(throws: DecodeError.parameterLimitExceeded(limit: 1)) {
      try Qs.decode("a=x%5Bb=y", options: open.copy(parameterLimit: 1, throwOnLimitExceeded: true))
    }
  }

  // Expected values from Node qs 6.17.2, which splits the raw and the unescaped query and lets `]=`
  // end the key if the raw part holds a literal one, or if the two splits differ in length.
  @Test("an escape that is not part of a bracket delimiter stays an escape for the key split")
  func bracketDelimiterKeepsEscapes() throws {
    func decode(_ query: String, _ delimiter: String, limit: Int = 1000) throws -> [String: Any] {
      try Qs.decode(query, options: .init(delimiter: StringDelimiter(delimiter), parameterLimit: limit))
    }
    #expect(deepEqual(try decode("a=x%5D=y", "]|"), ["a": "x]=y"]))
    #expect(deepEqual(try decode("a=x]=y", "]|"), ["a=x]": "y"]))
    #expect(deepEqual(try decode("a=x%5D|b=2", "]|"), ["a": "x", "b": "2"]))
    // The literal `]=` counts for its own part only.
    #expect(deepEqual(try decode("a=1]=2]|b=x%5D=y", "]|"), ["a=1]": "2", "b": "x]=y"]))
    #expect(deepEqual(try decode("a%5Bb%5D=v]|c=1%5D=2", "]|"), ["a": ["b": "v"], "c": "1]=2"]))
    #expect(deepEqual(try decode("a%5B>=%5D=2]|b=x%5D=y", "]|"), ["a": [">=": "2"], "b": "x]=y"]))
    // An escaped delimiter makes the splits differ, but only within parameterLimit.
    #expect(deepEqual(try decode("a=x%5D=y%5D|b=2", "]|"), ["a=x]": "y", "b": "2"]))
    #expect(deepEqual(try decode("a=x%5D=y%5D|b=2", "]|", limit: 1), ["a": "x]=y"]))
    #expect(deepEqual(try decode("a%5Bk=v%5D=w", "["), ["a": "", "k=v]": "w"]))
  }

  @Test("a literal ]= still ends the key wherever it is")
  func literalBracketEquals() throws {
    #expect(deepEqual(try Qs.decode("a=%5Bx]=1"), ["a=": ["x": "1"]]))
    #expect(deepEqual(try Qs.decode("a=b]=c"), ["a=b]": "c"]))
  }

  // MARK: - qs 6.17.2 item 7: a `[]` key with no `=` always combines

  @Test("a bracketed key with no = combines regardless of duplicates")
  func bracketKeyWithoutEqualsCombines() throws {
    #expect(deepEqual(try Qs.decode("b[]=1&b[]", options: .init(duplicates: .first)), ["b": ["1", ""]]))
    #expect(deepEqual(try Qs.decode("b[]=1&b[]", options: .init(duplicates: .last)), ["b": ["1", ""]]))
    #expect(deepEqual(try Qs.decode("b[]&b[]=1", options: .init(duplicates: .last)), ["b": ["", "1"]]))
    let firstNull = try Qs.decode(
      "b[]=1&b[]",
      options: .init(duplicates: .first, strictNullHandling: true)
    )
    let list = try #require(firstNull["b"] as? [Any])
    #expect(list.count == 2)
    #expect(list.first as? String == "1")
    #expect(list.last is NSNull)
    #expect(deepEqual(try Qs.decode("[]=1&[]", options: .init(duplicates: .first)), ["0": "1", "1": ""]))
  }

  // MARK: - qs 6.17.2 item 10: the hex case of an escape decoded by decodeDotInKeys

  @Test("the hex case of a decoded key escape does not split a key")
  func hexCaseOfDecodedEscape() throws {
    let dots = DecodeOptions(decodeDotInKeys: true)
    #expect(deepEqual(try Qs.decode("a%252eb=x&a%252Eb=y", options: dots.copy(duplicates: .last)), ["a.b": "y"]))
    #expect(deepEqual(try Qs.decode("a%252eb=x&a%252Eb=y", options: dots.copy(duplicates: .first)), ["a.b": "x"]))
    #expect(deepEqual(try Qs.decode("a%252eb&a%252Eb=y", options: dots.copy(duplicates: .last)), ["a.b": "y"]))
    #expect(
      deepEqual(
        try Qs.decode(
          "a.b%252ec=x&a.b%252Ec=y",
          options: .init(allowDots: true, decodeDotInKeys: true, duplicates: .last)
        ),
        ["a": ["b.c": "y"]]
      )
    )
  }

  // MARK: - qs 6.17.2 item 17: a key the decoder maps to nil drops the whole part

  @Test("a part whose key decodes to nil is skipped, value included")
  func nilKeySkipsPart() throws {
    let options = DecodeOptions(
      decoder: { str, charset, kind in
        if kind == .key, str == "skip" { return nil }
        return Utils.decode(str, charset: charset ?? .utf8)
      },
      listLimit: -1,
      comma: true
    )
    #expect(deepEqual(try Qs.decode("a=1&skip=x,y&b=2", options: options), ["a": "1", "b": "2"]))
    #expect(deepEqual(try Qs.decode("a=1,2&skip&b=2", options: options), ["a": ["0": "1", "1": "2"], "b": "2"]))
  }

  // MARK: - historical: a dot before a bracket stays in the parent key

  @Test("with allowDots, a dot before a bracket is part of the parent key")
  func dotBeforeBracket() throws {
    let dots = DecodeOptions(allowDots: true)
    #expect(deepEqual(try Qs.decode("a.[b]=x", options: dots), ["a.": ["b": "x"]]))
    #expect(deepEqual(try Qs.decode("a.[b].c=x", options: dots), ["a.": ["b": ["c": "x"]]]))
    #expect(deepEqual(try Qs.decode("a.[]=x", options: dots), ["a.": ["x"]]))
    #expect(deepEqual(try Qs.decode("a.%5Bb%5D=x", options: dots), ["a.": ["b": "x"]]))
    #expect(deepEqual(try Qs.decode("a.[b=x", options: dots), ["a.": ["[b": "x"]]))
    #expect(deepEqual(try Qs.decode("a.[b]=x", options: dots.copy(depth: 0)), ["a.[b]": "x"]))
    #expect(
      deepEqual(try Qs.decode("a.[b]=x", options: .init(decodeDotInKeys: true)), ["a.": ["b": "x"]])
    )
    // Unchanged: a dot after a closing bracket, and "a..b".
    #expect(deepEqual(try Qs.decode("a[b].[c]=x", options: dots), ["a": ["b": ["c": "x"]]]))
    #expect(deepEqual(try Qs.decode("a..b=x", options: dots), ["a.": ["b": "x"]]))
  }
}
