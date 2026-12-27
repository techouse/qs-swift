import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension DecodeTests {
  @Test("allows enabling dot notation")
  func testAllowDots() async throws {
    do {
      let r = try Qs.decode("a.b=c")
      #expect((r["a.b"] as? String) == "c")
    }
    do {
      let r = try Qs.decode("a.b=c", options: DecodeOptions(allowDots: true))
      let a = r["a"] as? [String: Any]
      #expect((a?["b"] as? String) == "c")
    }
  }

  @Test("qs 6.15.3: unbalanced bracket keys retain qs's lenient literal segments")
  func qs6153_unbalancedBracketKeys() throws {
    let cases: [(String, [String: Any])] = [
      ("a[bc=v", ["a": ["[bc": "v"]]),
      ("a[=v", ["a": ["[": "v"]]),
      ("a[b][c=v", ["a": ["b": ["[c": "v"]]]),
      ("a[b]c[d=v", ["a": ["b": ["[d": "v"]]]),
      ("filters[customtags:Env: Prod=v", ["filters": ["[customtags:Env: Prod": "v"]]),
      ("][a=v", ["]": ["[a": "v"]]),
      ("a][b=v", ["a]": ["[b": "v"]]),
      ("a[b[c=v", ["a": ["[b[c": "v"]]),
      ("a[b[c]=v", ["a": ["[b[c]": "v"]]),
      ("a[b][c[d=v", ["a": ["b": ["[c[d": "v"]]]),
      ("[abc=v", ["[abc": "v"]),
      ("[[]b=v", ["[[]b": "v"]),
      ("a]b=v", ["a]b": "v"]),
      ("a[b]extra=v", ["a": ["b": "v"]]),
    ]

    for (query, expected) in cases {
      let decoded = try Qs.decode(query)
      #expect(NSDictionary(dictionary: decoded).isEqual(to: expected), Comment(rawValue: query))
    }
  }

  @Test("qs 6.15.3: unbalanced bracket handling respects depth and allowDots")
  func qs6153_unbalancedBracketOptions() throws {
    let depthFive = try Qs.decode(
      "a[b]c[d]e[f=v",
      options: DecodeOptions(depth: 5)
    )
    #expect(
      NSDictionary(dictionary: depthFive)
        .isEqual(
          to: ["a": ["b": ["d": ["[f": "v"]]]]
        )
    )

    let depthOne = try Qs.decode(
      "a[b]c[d]e[f=v",
      options: DecodeOptions(depth: 1)
    )
    #expect(
      NSDictionary(dictionary: depthOne)
        .isEqual(
          to: ["a": ["b": ["[d]e[f": "v"]]]
        )
    )

    let depthZero = try Qs.decode("a[bc=v", options: DecodeOptions(depth: 0))
    #expect(depthZero["a[bc"] as? String == "v")

    let dotted = try Qs.decode("a.b[c=v", options: DecodeOptions(allowDots: true))
    #expect(
      NSDictionary(dictionary: dotted)
        .isEqual(
          to: ["a": ["b": ["[c": "v"]]]
        )
    )
  }

  @Test("decode dot keys correctly")
  func testDecodeDotKeysVariants() async throws {
    // 1) allowDots=false, decodeDotInKeys=false
    do {
      let r = try Qs.decode(
        "name%252Eobj.first=John&name%252Eobj.last=Doe",
        options: DecodeOptions(allowDots: false, decodeDotInKeys: false)
      )
      #expect((r["name%2Eobj.first"] as? String) == "John")
      #expect((r["name%2Eobj.last"] as? String) == "Doe")
    }

    // 2) allowDots=true, decodeDotInKeys=false → dot splits only real dots
    do {
      let r = try Qs.decode(
        "name.obj.first=John&name.obj.last=Doe",
        options: DecodeOptions(allowDots: true, decodeDotInKeys: false)
      )
      let name = r["name"] as? [String: Any]
      let obj = name?["obj"] as? [String: Any]
      #expect((obj?["first"] as? String) == "John")
      #expect((obj?["last"] as? String) == "Doe")
    }

    // 3) allowDots=true, decodeDotInKeys=false with %2E literal kept
    do {
      let r = try Qs.decode(
        "name%252Eobj.first=John&name%252Eobj.last=Doe",
        options: DecodeOptions(allowDots: true, decodeDotInKeys: false)
      )
      let name = r["name%2Eobj"] as? [String: Any]
      #expect((name?["first"] as? String) == "John")
      #expect((name?["last"] as? String) == "Doe")
    }

    // 4) allowDots=true, decodeDotInKeys=true → %2E becomes '.' and dot splitting applies
    do {
      let r = try Qs.decode(
        "name%252Eobj.first=John&name%252Eobj.last=Doe",
        options: DecodeOptions(allowDots: true, decodeDotInKeys: true)
      )
      let name = r["name.obj"] as? [String: Any]
      #expect((name?["first"] as? String) == "John")
      #expect((name?["last"] as? String) == "Doe")
    }

    // 5) deep structure, allowDots=false, decodeDotInKeys=false
    do {
      let r = try Qs.decode(
        "name%252Eobj%252Esubobject.first%252Egodly%252Ename=John&name%252Eobj%252Esubobject.last=Doe",
        options: DecodeOptions(allowDots: false, decodeDotInKeys: false)
      )
      #expect((r["name%2Eobj%2Esubobject.first%2Egodly%2Ename"] as? String) == "John")
      #expect((r["name%2Eobj%2Esubobject.last"] as? String) == "Doe")
    }

    // 6) deep structure, allowDots=true, decodeDotInKeys=false
    do {
      let r = try Qs.decode(
        "name.obj.subobject.first.godly.name=John&name.obj.subobject.last=Doe",
        options: DecodeOptions(allowDots: true, decodeDotInKeys: false)
      )
      let name = r["name"] as? [String: Any]
      let obj = name?["obj"] as? [String: Any]
      let sub = obj?["subobject"] as? [String: Any]
      let first = sub?["first"] as? [String: Any]
      let godly = first?["godly"] as? [String: Any]
      #expect((godly?["name"] as? String) == "John")
      #expect((sub?["last"] as? String) == "Doe")
    }

    // 7) allowDots=true, decodeDotInKeys=true on %2E form
    do {
      let r = try Qs.decode(
        "name%252Eobj%252Esubobject.first%252Egodly%252Ename=John&name%252Eobj%252Esubobject.last=Doe",
        options: DecodeOptions(allowDots: true, decodeDotInKeys: true)
      )
      let sub = r["name.obj.subobject"] as? [String: Any]
      #expect((sub?["first.godly.name"] as? String) == "John")
      #expect((sub?["last"] as? String) == "Doe")
    }

    // 8) defaults (allowDots=false, decodeDotInKeys default false)
    do {
      let r1 = try Qs.decode("name%252Eobj.first=John&name%252Eobj.last=Doe")
      #expect((r1["name%2Eobj.first"] as? String) == "John")
      #expect((r1["name%2Eobj.last"] as? String) == "Doe")

      let r2 = try Qs.decode(
        "name%252Eobj.first=John&name%252Eobj.last=Doe",
        options: DecodeOptions(decodeDotInKeys: false)
      )
      #expect((r2["name%2Eobj.first"] as? String) == "John")
      #expect((r2["name%2Eobj.last"] as? String) == "Doe")

      let r3 = try Qs.decode(
        "name%252Eobj.first=John&name%252Eobj.last=Doe",
        options: DecodeOptions(decodeDotInKeys: true)
      )
      let obj = r3["name.obj"] as? [String: Any]
      #expect((obj?["first"] as? String) == "John")
      #expect((obj?["last"] as? String) == "Doe")
    }
  }

  @Test("decode dot keys with decodeDotInKeys=true and allowDots unset")
  func testDecodeDotKeys_DecodeDotsOnly() async throws {
    let r = try Qs.decode(
      "name%252Eobj%252Esubobject.first%252Egodly%252Ename=John&name%252Eobj%252Esubobject.last=Doe",
      options: DecodeOptions(decodeDotInKeys: true)
    )
    let sub = r["name.obj.subobject"] as? [String: Any]
    #expect((sub?["first.godly.name"] as? String) == "John")
    #expect((sub?["last"] as? String) == "Doe")
  }

  @Test("parses a single nested string")
  func testSingleNested() async throws {
    let r = try Qs.decode("a[b]=c")
    let a = r["a"] as? [String: Any]
    #expect((a?["b"] as? String) == "c")
  }

  @Test("parses a double nested string")
  func testDoubleNested() async throws {
    let r = try Qs.decode("a[b][c]=d")
    let a = r["a"] as? [String: Any]
    let b = a?["b"] as? [String: Any]
    #expect((b?["c"] as? String) == "d")
  }

  @Test("defaults to a depth of 5")
  func testDefaultDepth5() async throws {
    let r = try Qs.decode("a[b][c][d][e][f][g][h]=i")
    let a = r["a"] as? [String: Any]
    let b = a?["b"] as? [String: Any]
    let c = b?["c"] as? [String: Any]
    let d = c?["d"] as? [String: Any]
    let e = d?["e"] as? [String: Any]
    let f = e?["f"] as? [String: Any]
    // at this point the remainder should be a single key "[g][h]"
    #expect((f?["[g][h]"] as? String) == "i")
  }

  @Test("only parses one level when depth = 1")
  func testDepthOne() async throws {
    do {
      let r = try Qs.decode("a[b][c]=d", options: DecodeOptions(depth: 1))
      let a = r["a"] as? [String: Any]
      let b = a?["b"] as? [String: Any]
      #expect((b?["[c]"] as? String) == "d")
    }
    do {
      let r = try Qs.decode("a[b][c][d]=e", options: DecodeOptions(depth: 1))
      let a = r["a"] as? [String: Any]
      let b = a?["b"] as? [String: Any]
      #expect((b?["[c][d]"] as? String) == "e")
    }
  }

  @Test("uses original key when depth = 0")
  func testDepthZero() async throws {
    do {
      let r = try Qs.decode("a[0]=b&a[1]=c", options: DecodeOptions(depth: 0))
      #expect((r["a[0]"] as? String) == "b")
      #expect((r["a[1]"] as? String) == "c")
    }
    do {
      let r = try Qs.decode(
        "a[0][0]=b&a[0][1]=c&a[1]=d&e=2",
        options: DecodeOptions(depth: 0)
      )
      #expect((r["a[0][0]"] as? String) == "b")
      #expect((r["a[0][1]"] as? String) == "c")
      #expect((r["a[1]"] as? String) == "d")
      #expect((r["e"] as? String) == "2")
    }
  }

  // MARK: - Simple nesting + brackets

  @Test("decode - simple/double nested strings")
  func testDecode_Nesting() async throws {
    #expect(((try Qs.decode("a[b]=c")["a"] as? [String: Any])?["b"] as? String) == "c")
    let r2 = try Qs.decode("a[b][c]=d")
    let a2 = r2["a"] as? [String: Any]
    let b2 = a2?["b"] as? [String: Any]
    #expect((b2?["c"] as? String) == "d")
  }

  // MARK: - Bracket edge keys

  @Test("decode - params starting with closing bracket")
  func testDecode_StartingWithClosingBracket() async throws {
    #expect((try Qs.decode("]=toString")["]"] as? String) == "toString")
    #expect((try Qs.decode("]]=toString")["]]"] as? String) == "toString")
    #expect((try Qs.decode("]hello]=toString")["]hello]"] as? String) == "toString")
  }

  @Test("decode - params starting with starting bracket")
  func testDecode_StartingWithStartingBracket() async throws {
    #expect((try Qs.decode("[=toString")["["] as? String) == "toString")
    #expect((try Qs.decode("[[=toString")["[["] as? String) == "toString")
    #expect((try Qs.decode("[hello[=toString")["[hello["] as? String) == "toString")
  }
}

// MARK: - qs 6.15.2 parse parity

@Suite("qs 6.15.2 parse parity")
struct Qs6152DecodeParityTests {
  @Test("strictMerge wraps object/scalar conflicts by default and keeps legacy escape hatch")
  func strictMergeObjectScalarConflict() throws {
    let r = try Qs.decode("a[b]=c&a=d")
    let a = r["a"] as? [Any]
    let first = a?.first as? [String: Any]
    #expect(first?["b"] as? String == "c")
    #expect(a?[1] as? String == "d")

    let legacy = try Qs.decode("a[b]=c&a=d", options: .init(strictMerge: false))
    let legacyA = legacy["a"] as? [String: Any]
    #expect(legacyA?["b"] as? String == "c")
    #expect(legacyA?["d"] as? Bool == true)
  }

  @Test("qs 6.17.2: an empty or null scalar colliding with an object is kept (#651)")
  func emptyScalarObjectConflictsAreKept() throws {
    // qs 6.17.2 merges falsy values instead of dropping them, so the strictMerge conflict
    // keeps both sides (earlier versions ignored the empty value).
    let empty = try Qs.decode("a[b]=c&a=")
    let emptyList = try #require(empty["a"] as? [Any])
    #expect(emptyList.count == 2)
    #expect((emptyList.first as? [String: Any])?["b"] as? String == "c")
    #expect(emptyList.last as? String == "")

    let strictNull = try Qs.decode("a[b]=c&a", options: .init(strictNullHandling: true))
    let nullList = try #require(strictNull["a"] as? [Any])
    #expect(nullList.count == 2)
    #expect((nullList.first as? [String: Any])?["b"] as? String == "c")
    #expect(nullList.last is NSNull)
  }

  @Test("allowDots is normalized before depth zero")
  func allowDotsDepthZeroNormalizesKey() throws {
    let r = try Qs.decode("a.b=c", options: .init(allowDots: true, depth: 0))
    #expect(r["a[b]"] as? String == "c")
  }

  @Test("nested and literal bracket groups remain key content")
  func nestedLiteralBracketGroups() throws {
    let search = try Qs.decode("search[withbracket[]]=foobar")
    #expect((search["search"] as? [String: Any])?["withbracket[]"] as? String == "foobar")

    let nested = try Qs.decode("a[b[c[]]]=d")
    #expect((nested["a"] as? [String: Any])?["b[c[]]"] as? String == "d")

    let list = try Qs.decode("list[][x[]]=y")
    let first = (list["list"] as? [Any])?.first as? [String: Any]
    #expect(first?["x[]"] as? String == "y")

    let unterminated = try Qs.decode("a[[]b=c")
    #expect((unterminated["a"] as? [String: Any])?["[[]b"] as? String == "c")
  }

  @Test("percent-encoded bracket text is not treated as structure after one decode")
  func encodedBracketRegressions() throws {
    let top = try Qs.decode("a%25255Bb=c")
    #expect(top["a%255Bb"] as? String == "c")

    let nested = try Qs.decode("a%5Bb%25255Bc%5D=d")
    #expect((nested["a"] as? [String: Any])?["b%255Bc"] as? String == "d")
  }

  @Test("custom key decoder nil skips the pair in the full parser")
  func customKeyDecoderNilSkipsPair() throws {
    let options = DecodeOptions(decoder: { value, _, kind in
      if kind == .key, value == "drop" { return nil }
      return value
    })

    let r = try Qs.decode("drop=x&keep=y", options: options)
    #expect(r["drop"] == nil)
    #expect(r["keep"] as? String == "y")
  }
}

// MARK: - strictDepth option

@Suite("strictDepth option")
struct StrictDepthTests {

  // Throw cases
  @Test("throws for nested objects when strictDepth = true")
  func depthThrows_Objects() {
    var didThrow = false
    do {
      _ = try Qs.decode(
        "a[b][c][d][e][f][g][h][i]=j",
        options: .init(depth: 1, strictDepth: true)
      )
    } catch let e as DecodeError {
      if case .depthExceeded(let max) = e { #expect(max == 1) }
      didThrow = true
    } catch {
      didThrow = true
    }
    #expect(didThrow)
  }

  @Test("throws for nested lists when strictDepth = true")
  func depthThrows_Lists() {
    var didThrow = false
    do {
      _ = try Qs.decode(
        "a[0][1][2][3][4]=b",
        options: .init(depth: 3, strictDepth: true)
      )
    } catch { didThrow = true }
    #expect(didThrow)
  }

  @Test("throws for mixed maps/lists when strictDepth = true")
  func depthThrows_Mixed() {
    var didThrow = false
    do {
      _ = try Qs.decode(
        "a[b][c][0][d][e]=f",
        options: .init(depth: 3, strictDepth: true)
      )
    } catch { didThrow = true }
    #expect(didThrow)
  }

  @Test("throws for different value types when strictDepth = true")
  func depthThrows_DifferentTypes() {
    var didThrow = false
    do {
      _ = try Qs.decode(
        "a[b][c][d][e]=true&a[b][c][d][f]=42",
        options: .init(depth: 3, strictDepth: true)
      )
    } catch { didThrow = true }
    #expect(didThrow)
  }

  // Non-throw cases
  @Test("depth = 0 with strictDepth = true does not throw")
  func depthZeroDoesNotThrow() throws {
    _ = try Qs.decode(
      "a[b][c][d][e]=true&a[b][c][d][f]=42",
      options: .init(depth: 0, strictDepth: true)
    )
  }

  @Test("parses when depth is within limit with strictDepth = true")
  func depthWithinLimit_Strict() throws {
    let r = try Qs.decode("a[b]=c", options: .init(depth: 1, strictDepth: true))
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
  }

  @Test("does not throw when depth exceeds limit and strictDepth = false")
  func depthExceeds_NoStrict() throws {
    let r = try Qs.decode("a[b][c][d][e][f][g][h][i]=j", options: .init(depth: 1))
    // Expect the remainder to be treated as a literal bracketed segment
    let a = r["a"] as? [String: Any]
    let b = a?["b"] as? [String: Any]
    #expect((b?["[c][d][e][f][g][h][i]"] as? String) == "j")
  }

  @Test("parses when depth is within limit with strictDepth = false")
  func depthWithinLimit_NoStrict() throws {
    let r = try Qs.decode("a[b]=c", options: .init(depth: 1))
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
  }

  @Test("does not throw when depth is exactly at the limit with strictDepth = true")
  func depthExactlyLimit_Strict() throws {
    let r = try Qs.decode("a[b][c]=d", options: .init(depth: 2, strictDepth: true))
    let b = (r["a"] as? [String: Any])?["b"] as? [String: Any]
    #expect(b?["c"] as? String == "d")
  }
}

// MARK: - Remainder wrapping & strictDepth behavior (ported expectations)

@Suite("splitKeyIntoSegments — remainder wrapping & strictDepth behavior")
struct RemainderWrappingStrictDepthTests {

  @Test(
    "allowDots=true, depth=1: wrap the remainder from the next unprocessed bracket"
  )
  func remainderWrapped_allowDots_depth1() throws {
    let segs = try QsSwift.Decoder.splitKeyIntoSegments(
      originalKey: "a.b.c",
      allowDots: true,
      maxDepth: 1,
      strictDepth: false
    )
    #expect(segs == ["a", "[b]", "[[c]]"])  // Kotlin: ["a","[b]","[[c]]"]
  }

  @Test(
    "bracketed input, depth=2: collect two groups, wrap remainder as a single synthetic segment"
  )
  func remainderWrapped_bracketed_depth2() throws {
    let segs = try QsSwift.Decoder.splitKeyIntoSegments(
      originalKey: "a[b][c][d]",
      allowDots: false,
      maxDepth: 2,
      strictDepth: false
    )
    #expect(segs == ["a", "[b]", "[c]", "[[d]]"])  // Kotlin: ["a","[b]","[c]","[[d]]"]
  }

  @Test(
    "unterminated bracket group: do not throw even with strictDepth=true; wrap raw remainder"
  )
  func unterminatedBracket_noThrowStrict() throws {
    // Unterminated after first '[': "a[b[c" -> ["a", "[[b[c]"]
    let segs = try QsSwift.Decoder.splitKeyIntoSegments(
      originalKey: "a[b[c",
      allowDots: false,
      maxDepth: 5,
      strictDepth: true
    )
    #expect(segs == ["a", "[[b[c]"])
  }

  @Test("strictDepth=true: well-formed depth overflow throws")
  func wellFormedDepthOverflow_throws() {
    var didThrow = false
    do {
      _ = try QsSwift.Decoder.splitKeyIntoSegments(
        originalKey: "a[b][c][d]",
        allowDots: false,
        maxDepth: 2,
        strictDepth: true
      )
    } catch {
      didThrow = true
    }
    #expect(didThrow)
  }

  @Test("depth=0: normalize dots but never split brackets")
  func depthZero_neverSplit() throws {
    var segs = try QsSwift.Decoder.splitKeyIntoSegments(
      originalKey: "a.b.c",
      allowDots: true,
      maxDepth: 0,
      strictDepth: false
    )
    #expect(segs == ["a[b][c]"])  // depth=0: dot-normalized but not split

    segs = try QsSwift.Decoder.splitKeyIntoSegments(
      originalKey: "a[b][c]",
      allowDots: false,
      maxDepth: 0,
      strictDepth: false
    )
    #expect(segs == ["a[b][c]"])  // depth=0: never split
  }
}
