import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension DecodeTests {
  @Test("parseQueryStringValues - duplicates policy")
  func testDuplicatesPolicy() throws {
    // combine
    do {
      let opts = DecodeOptions(duplicates: .combine)
      let res = try Decoder.parseQueryStringValues("a=1&a=2", options: opts)
      #expect(asStrings(res["a"]) == ["1", "2"])
    }

    // first
    do {
      let opts = DecodeOptions(duplicates: .first)
      let res = try Decoder.parseQueryStringValues("a=1&a=2", options: opts)
      #expect("\(res["a"]!)" == "1")
    }

    // last
    do {
      let opts = DecodeOptions(duplicates: .last)
      let res = try Decoder.parseQueryStringValues("a=1&a=2", options: opts)
      #expect("\(res["a"]!)" == "2")
    }
  }
}

// MARK: - Duplicates option

@Suite("duplicates option")
struct DuplicatesTests {
  @Test("duplicates: default is .combine")
  func dupDefaultCombine() throws {
    let r = try Qs.decode("foo=bar&foo=baz")
    #expect((r["foo"] as? [String]) == ["bar", "baz"])
  }

  @Test("duplicates: .combine")
  func dupCombine() throws {
    let r = try Qs.decode("foo=bar&foo=baz", options: .init(duplicates: .combine))
    #expect((r["foo"] as? [String]) == ["bar", "baz"])
  }

  @Test("duplicates: .first")
  func dupFirst() throws {
    let r = try Qs.decode("foo=bar&foo=baz", options: .init(duplicates: .first))
    #expect(r["foo"] as? String == "bar")
  }

  @Test("duplicates: .last")
  func dupLast() throws {
    let r = try Qs.decode("foo=bar&foo=baz", options: .init(duplicates: .last))
    #expect(r["foo"] as? String == "baz")
  }

  @Test("duplicates: [] notation always combines")
  func dupBracketNotationAlwaysCombines() throws {
    let first = try Qs.decode("foo[]=bar&foo[]=baz", options: .init(duplicates: .first))
    #expect(first["foo"] as? [String] == ["bar", "baz"])

    let last = try Qs.decode("foo[]=bar&foo[]=baz", options: .init(duplicates: .last))
    #expect(last["foo"] as? [String] == ["bar", "baz"])
  }
}

// MARK: - Parameter limit

@Suite("parameter limit")
struct ParameterLimitTests {
  @Test("no error within parameter limit")
  func withinLimit() throws {
    let r = try Qs.decode(
      "a=1&b=2&c=3",
      options: .init(parameterLimit: 5, throwOnLimitExceeded: true)
    )
    #expect(r["a"] as? String == "1")
    #expect(r["b"] as? String == "2")
    #expect(r["c"] as? String == "3")
  }

  @Test("throws when parameter limit exceeded (throwOnLimitExceeded = true)")
  func limitExceededThrows() {
    var didThrow = false
    do {
      _ = try Qs.decode(
        "a=1&b=2&c=3&d=4&e=5&f=6",
        options: .init(parameterLimit: 3, throwOnLimitExceeded: true)
      )
    } catch let e as DecodeError {
      if case .parameterLimitExceeded(let limit) = e { #expect(limit == 3) }
      didThrow = true
    } catch { didThrow = true }
    #expect(didThrow)
  }

  @Test("silently truncates when throwOnLimitExceeded = false (default)")
  func truncatesWhenNotThrowing1() throws {
    let r = try Qs.decode("a=1&b=2&c=3&d=4&e=5", options: .init(parameterLimit: 3))
    #expect(r.keys.sorted() == ["a", "b", "c"])
  }

  @Test("silently truncates when parameter limit exceeded without error")
  func truncatesWhenNotThrowing2() throws {
    let r = try Qs.decode(
      "a=1&b=2&c=3&d=4&e=5",
      options: .init(parameterLimit: 3, throwOnLimitExceeded: false)
    )
    #expect(r.keys.sorted() == ["a", "b", "c"])
  }

  @Test("allows unlimited when parameterLimit = .max")
  func unlimitedWhenMax() throws {
    let r = try Qs.decode(
      "a=1&b=2&c=3&d=4&e=5&f=6",
      options: .init(parameterLimit: .max)
    )
    #expect(r.keys.sorted() == ["a", "b", "c", "d", "e", "f"])
  }
}

@Test("parseQueryStringValues throws when parameter limit exceeded")
func parseQuery_enforcesParameterLimit() {
  let options = DecodeOptions(parameterLimit: 1, throwOnLimitExceeded: true)
  #expect(throws: DecodeError.parameterLimitExceeded(limit: 1)) {
    _ = try Decoder.parseQueryStringValues("a=1&b=2", options: options)
  }
}

@Test("parseQueryStringValues honors charset sentinel")
func parseQuery_honorsCharsetSentinel() throws {
  let options = DecodeOptions(charsetSentinel: true)
  let out = try Decoder.parseQueryStringValues(
    "utf8=%E2%9C%93&value=%E4%B8%AD",
    options: options
  )
  #expect(out["value"] as? String == "中")
}

@Test("parseQueryStringValues uses custom scalar decoder")
func parseQuery_usesCustomDecoder() throws {
  let options = DecodeOptions(decoder: { value, _, _ in value?.uppercased() })
  let out = try Decoder.parseQueryStringValues("key=value", options: options)
  #expect(out["KEY"] as? String == "VALUE")
}

@Test("parseQueryStringValues interprets numeric entities in latin1 mode")
func parseQuery_interpretsNumericEntities() throws {
  let options = DecodeOptions(charset: .isoLatin1, interpretNumericEntities: true)
  let out = try Decoder.parseQueryStringValues("value=%26%239786%3B", options: options)
  #expect(out["value"] as? String == "☺")
}
