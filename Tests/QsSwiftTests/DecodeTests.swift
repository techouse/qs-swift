import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

struct DecodeTests {
  @Test("decode - throws when input is not a String or Dictionary")
  func testDecode_Throws_WhenInputTypeInvalid() async throws {
    #expect(throws: Error.self) {
      _ = try Qs.decode(123)  // not String, not [String: Any]
    }
  }

  @Test("decode - parses a simple string")
  func testDecode_ParsesSimpleString() async throws {
    // "0=foo" → key "0"
    do {
      let r = try Qs.decode("0=foo")
      #expect((r["0"] as? String) == "foo")
    }

    // '+' decodes to space
    do {
      let r = try Qs.decode("foo=c++")
      #expect((r["foo"] as? String) == "c  ")
    }

    // bracketed keys with operators
    do {
      let r = try Qs.decode("a[>=]=23")
      let a = r["a"] as? [String: Any?]
      #expect((a?[">="] as? String) == "23")
    }
    do {
      let r = try Qs.decode("a[<=>]==23")
      let a = r["a"] as? [String: Any?]
      #expect((a?["<=>"] as? String) == "=23")
    }
    do {
      let r = try Qs.decode("a[==]=23")
      let a = r["a"] as? [String: Any?]
      #expect((a?["=="] as? String) == "23")
    }

    // strictNullHandling: key without '=' yields nil, else empty string
    do {
      let r = try Qs.decode("foo", options: DecodeOptions(strictNullHandling: true))
      #expect(r.keys.contains("foo"))
      #expect(isNSNull(r["foo"]))
    }

    do {
      let r1 = try Qs.decode("foo=bar&baz", options: DecodeOptions(strictNullHandling: true))
      #expect((r1["foo"] as? String) == "bar")
      #expect(r1.keys.contains("baz"))
      #expect(isNSNull(r1["baz"]))
    }

    do {
      let r2 = try Qs.decode("foo")
      let r3 = try Qs.decode("foo=")
      #expect((r2["foo"] as? String) == "")
      #expect((r3["foo"] as? String) == "")
    }

    // basic parsing
    do {
      let r = try Qs.decode("foo=bar")
      #expect((r["foo"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode(" foo = bar = baz ")
      #expect((r[" foo "] as? String) == " bar = baz ")
    }
    do {
      let r = try Qs.decode("foo=bar=baz")
      #expect((r["foo"] as? String) == "bar=baz")
    }
    do {
      let r = try Qs.decode("foo=bar&bar=baz")
      #expect((r["foo"] as? String) == "bar")
      #expect((r["bar"] as? String) == "baz")
    }
    do {
      let r = try Qs.decode("foo2=bar2&baz2=")
      #expect((r["foo2"] as? String) == "bar2")
      #expect((r["baz2"] as? String) == "")
    }

    // multi-param example
    do {
      let r = try Qs.decode("cht=p3&chd=t:60,40&chs=250x100&chl=Hello|World")
      #expect((r["cht"] as? String) == "p3")
      #expect((r["chd"] as? String) == "t:60,40")
      #expect((r["chs"] as? String) == "250x100")
      #expect((r["chl"] as? String) == "Hello|World")
    }
  }

  @Test("decode - supports keys that begin with a number")
  func testDecode_KeyBeginsWithNumber() async throws {
    let r = try Qs.decode("a[12b]=c")
    let a = r["a"] as? [String: Any]
    #expect((a?["12b"] as? String) == "c")
  }

  @Test("decode - supports encoded equals signs")
  func testDecode_EncodedEquals() async throws {
    let r = try Qs.decode("he%3Dllo=th%3Dere")
    #expect((r["he=llo"] as? String) == "th=ere")
  }

  @Test("decode - is ok with url encoded strings")
  func testDecode_URLEncodedSegments() async throws {
    do {
      let r = try Qs.decode("a[b%20c]=d")
      let a = r["a"] as? [String: Any]
      #expect((a?["b c"] as? String) == "d")
    }
    do {
      let r = try Qs.decode("a[b]=c%20d")
      let a = r["a"] as? [String: Any]
      #expect((a?["b"] as? String) == "c d")
    }
  }

  @Test("decode - allows brackets in the value")
  func testDecode_BracketsInValue() async throws {
    do {
      let r = try Qs.decode(#"pets=["tobi"]"#)
      #expect((r["pets"] as? String) == #"["tobi"]"#)
    }
    do {
      let r = try Qs.decode(#"operators=[">=", "<="]"#)
      #expect((r["operators"] as? String) == #"[">=", "<="]"#)
    }
  }

  @Test("decode - allows empty values")
  func testDecode_EmptyInput() async throws {
    #expect((try Qs.decode("")).isEmpty)
    #expect((try Qs.decode(nil as Any?)).isEmpty)
  }

  @Test("decode - supports malformed uri characters")
  func testDecode_MalformedURI() async throws {
    do {
      let r = try Qs.decode("{%:%}", options: DecodeOptions(strictNullHandling: true))
      #expect(r.keys.contains("{%:%}"))
      #expect(isNSNullValue(r["{%:%}"]))
    }
    do {
      let r = try Qs.decode("{%:%}=")
      #expect((r["{%:%}"] as? String) == "")
    }
    do {
      let r = try Qs.decode("foo=%:%}")
      #expect((r["foo"] as? String) == "%:%}")
    }
  }

  @Test("decode - does not produce empty keys")
  func testDecode_NoEmptyKeys() async throws {
    let r = try Qs.decode("_r=1&")
    #expect((r["_r"] as? String) == "1")
  }

  @Test("decode - parses semi-parsed strings")
  func testDecode_SemiParsed() async throws {
    do {
      let r = try Qs.decode("a[b]=c")
      let a = r["a"] as? [String: Any]
      #expect((a?["b"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a[b]=c&a[d]=e")
      let a = r["a"] as? [String: Any]
      #expect((a?["b"] as? String) == "c")
      #expect((a?["d"] as? String) == "e")
    }
  }

  @Test("decode - parses jquery-param strings")
  func testDecode_jQueryParam() async throws {
    let encoded =
      "filter%5B0%5D%5B%5D=int1&filter%5B0%5D%5B%5D=%3D&filter%5B0%5D%5B%5D=77&filter%5B%5D=and&filter%5B2%5D%5B%5D=int2&filter%5B2%5D%5B%5D=%3D&filter%5B2%5D%5B%5D=8"
    let r = try Qs.decode(encoded)
    let filter = r["filter"] as? [Any]
    #expect((filter?[0] as? [String]) == ["int1", "=", "77"])
    #expect((filter?[1] as? String) == "and")
    #expect((filter?[2] as? [String]) == ["int2", "=", "8"])
  }

  @Test("decode - continues parsing when no parent is found")
  func testDecode_NoParent() async throws {
    do {
      let r = try Qs.decode("[]=&a=b")
      #expect((r["0"] as? String) == "")  // "0" as a string key
      #expect((r["a"] as? String) == "b")
    }
    do {
      let r = try Qs.decode("[]&a=b", options: DecodeOptions(strictNullHandling: true))
      #expect(isNSNullValue(r["0"]))  // still "0" as a string key
      #expect((r["a"] as? String) == "b")
    }
    do {
      let r = try Qs.decode("[foo]=bar")
      #expect((r["foo"] as? String) == "bar")
    }
  }

  // MARK: - Delimiters

  @Test("decode - parses with alternative string delimiter")
  func testDecode_AltStringDelimiter() async throws {
    let r = try Qs.decode("a=b;c=d", options: DecodeOptions(delimiter: StringDelimiter(";")))
    #expect((r["a"] as? String) == "b")
    #expect((r["c"] as? String) == "d")
  }

  @Test("decode - parses with alternative regex delimiter")
  func testDecode_AltRegexDelimiter() async throws {
    let r = try Qs.decode(
      "a=b; c=d",
      options: DecodeOptions(delimiter: RegexDelimiter("[;,] *"))
    )
    #expect((r["a"] as? String) == "b")
    #expect((r["c"] as? String) == "d")
  }

  // MARK: - Parameter limit

  @Test("decode - parameter limit override")
  func testDecode_ParameterLimitOverride() async throws {
    let r = try Qs.decode("a=b&c=d", options: DecodeOptions(parameterLimit: 1))
    #expect(r.count == 1)
    #expect((r["a"] as? String) == "b")
  }

  @Test("decode - parameter limit Int.max")
  func testDecode_ParameterLimitMax() async throws {
    let r = try Qs.decode("a=b&c=d", options: DecodeOptions(parameterLimit: .max))
    #expect((r["a"] as? String) == "b")
    #expect((r["c"] as? String) == "d")
  }

  // MARK: - Ignore query prefix

  @Test("decode - allows for query string prefix")
  func testDecode_IgnoreQueryPrefix() async throws {
    do {
      let r = try Qs.decode("?foo=bar", options: DecodeOptions(ignoreQueryPrefix: true))
      #expect((r["foo"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("foo=bar", options: DecodeOptions(ignoreQueryPrefix: true))
      #expect((r["foo"] as? String) == "bar")
    }
    do {
      let r = try Qs.decode("?foo=bar", options: DecodeOptions(ignoreQueryPrefix: false))
      #expect((r["?foo"] as? String) == "bar")
    }
  }

  // MARK: - jQuery-style param strings

  @Test("decode - parses jquery-param strings")
  func testDecode_jQueryParam1() async throws {
    let encoded =
      "filter%5B0%5D%5B%5D=int1&filter%5B0%5D%5B%5D=%3D&filter%5B0%5D%5B%5D=77&filter%5B%5D=and&filter%5B2%5D%5B%5D=int2&filter%5B2%5D%5B%5D=%3D&filter%5B2%5D%5B%5D=8"
    let r = try Qs.decode(encoded)
    let filter = r["filter"] as? [Any]
    #expect(asStrings(filter?.first) == ["int1", "=", "77"])
    #expect((filter?.dropFirst().first as? String) == "and")
    #expect(asStrings(filter?.dropFirst(2).first) == ["int2", "=", "8"])
  }

  // MARK: - Misc edge cases

  @Test("decode - does not produce empty keys")
  func testDecode_NoEmptyKeys1() async throws {
    let r = try Qs.decode("_r=1&")
    #expect(r.keys.sorted() == ["_r"])
    #expect((r["_r"] as? String) == "1")
  }

  // MARK: - Malformed URI characters

  @Test("decode - supports malformed URI chars")
  func testDecode_MalformedURI1() async throws {
    do {
      let r = try Qs.decode("{%:%}", options: DecodeOptions(strictNullHandling: true))
      #expect(r.keys.contains("{%:%}"))
      #expect(isNSNullValue(r["{%:%}"]))
    }
    do {
      let r = try Qs.decode("{%:%}=")
      #expect((r["{%:%}"] as? String) == "")
    }
    do {
      let r = try Qs.decode("foo=%:%}")
      #expect((r["foo"] as? String) == "%:%}")
    }
  }

  // MARK: - Misc small ones

  @Test("decode - add keys to maps")
  func testDecode_AddKeysToMaps() async throws {
    let r = try Qs.decode("a[b]=c")
    let a = r["a"] as? [String: Any]
    #expect((a?["b"] as? String) == "c")
  }

  @Test("decode - can return null maps and mixed indexes")
  func testDecode_CanReturnNullMaps() async throws {
    // a[b]=c & a[hasOwnProperty]=d
    do {
      let r = try Qs.decode("a[b]=c&a[hasOwnProperty]=d")
      let a = r["a"] as? [String: Any]
      #expect((a?["b"] as? String) == "c")
      #expect((a?["hasOwnProperty"] as? String) == "d")
    }

    // nil input → empty
    #expect(try Qs.decode(nil as Any?).isEmpty)

    // a[]=b & a[c]=d → map with "0" and "c"
    do {
      let r = try Qs.decode("a[]=b&a[c]=d")
      let a = r["a"] as? [String: Any]
      #expect((a?["0"] as? String) == "b")
      #expect((a?["c"] as? String) == "d")
    }
  }
}

// MARK: - Helpers

private func unwrapOptional(_ any: Any) -> Any? {
  let m = Mirror(reflecting: any)
  guard m.displayStyle == .optional else { return any }
  return m.children.first?.value
}

func arrayElements(_ value: Any?) -> [Any]? {
  guard let value = value.flatMap(unwrapOptional) else { return nil }
  if let array = value as? [Any?] {
    return array.map { element in
      if let element {
        return unwrapOptional(element) ?? NSNull()
      }
      return NSNull()
    }
  }
  if let array = value as? [Any] {
    return array.map { unwrapOptional($0) ?? NSNull() }
  }
  if let array = value as? NSArray {
    return array.map { unwrapOptional($0) ?? NSNull() }
  }
  return nil
}

func as2DStrings(_ value: Any?) -> [[String]]? {
  guard let outer = arrayElements(value) else { return nil }
  var out: [[String]] = []
  out.reserveCapacity(outer.count)
  for innerAny in outer {
    guard let inner = arrayElements(innerAny) else { return nil }
    guard let row = asStrings(inner) else { return nil }
    out.append(row)
  }
  return out
}

private func isNSNull(_ v: Any??) -> Bool {
  switch v {
  case .some(.some(_ as NSNull)): return true
  default: return false
  }
}

func isNSNullValue(_ v: Any?) -> Bool { v is NSNull }

/// The elements as strings, or `nil` when any of them is not one, so no assertion passes by dropping it.
func asStrings(_ v: Any?) -> [String]? {
  guard let elements = arrayElements(v) else { return nil }
  let strings = elements.compactMap { unwrapOptional($0) as? String }
  return strings.count == elements.count ? strings : nil
}

private func flatStrings(_ v: Any?) -> [String]? {
  guard let elements = v as? [Any] else { return nil }
  let strings = elements.compactMap { ($0 as AnyObject) as? String }
  return strings.count == elements.count ? strings : nil
}

func asDictString(_ v: Any?) -> [String: Any]? {
  v as? [String: Any]
}
