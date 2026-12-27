import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

// MARK: - DecodeOptions.defaultDecode (Kotlin parity — behavior-level port)

@Suite("DecodeOptions.defaultDecode — key protections (behavioral parity)")
struct DecodeOptionsDefaultDecodeBehaviorTests {
  let charsets: [String.Encoding] = [.utf8, .isoLatin1]

  @Test("KEY maps %2E/%2e inside brackets to '.' when allowDots=true (UTF-8/ISO-8859-1)")
  func keyMapsEncodedDotInsideBrackets_allowDotsTrue() throws {
    for cs in charsets {
      let r1 = try Qs.decode("a[%2E]=x", options: .init(allowDots: true, charset: cs))
      #expect(((r1["a"] as? [String: Any])?["."] as? String) == "x")

      let r2 = try Qs.decode("a[%2e]=x", options: .init(allowDots: true, charset: cs))
      #expect(((r2["a"] as? [String: Any])?["."] as? String) == "x")
    }
  }

  @Test(
    "KEY maps %2E outside brackets to '.' when allowDots=true; independent of decodeDotInKeys (UTF-8/ISO)"
  )
  func keyMapsEncodedDotTopLevel_allowDotsTrue_independentOfDecodeDotInKeys() throws {
    for cs in charsets {
      var r = try Qs.decode(
        "a%2Eb=c",
        options: .init(allowDots: true, decodeDotInKeys: false, charset: cs)
      )
      #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")

      r = try Qs.decode(
        "a%2Eb=c",
        options: .init(allowDots: true, decodeDotInKeys: true, charset: cs)
      )
      #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
    }
  }

  @Test("non-KEY decodes %2E to '.' (control)")
  func valueDecodesEncodedDot() throws {
    for cs in charsets {
      let r = try Qs.decode("x=%2E", options: .init(charset: cs))
      #expect(r["x"] as? String == ".")
    }
  }

  @Test("KEY maps %2E/%2e inside brackets even when allowDots=false")
  func keyMapsEncodedDotInsideBrackets_allowDotsFalse() throws {
    for cs in charsets {
      let r1 = try Qs.decode("a[%2E]=x", options: .init(allowDots: false, charset: cs))
      #expect(((r1["a"] as? [String: Any])?["."] as? String) == "x")

      let r2 = try Qs.decode("a[%2e]=x", options: .init(allowDots: false, charset: cs))
      #expect(((r2["a"] as? [String: Any])?["."] as? String) == "x")
    }
  }

  @Test("KEY outside %2E decodes to '.' when allowDots=false (no protection outside brackets)")
  func keyTopLevelEncodedDot_allowDotsFalse() throws {
    for cs in charsets {
      let r = try Qs.decode("a%2Eb=c", options: .init(allowDots: false, charset: cs))
      #expect(r["a.b"] as? String == "c")
    }
  }
}

// MARK: - DecodeOptions interplay

@Suite("DecodeOptions: allowDots / decodeDotInKeys interplay")
struct DecodeOptionsInterplayParityTests {
  @Test(
    "decodeDotInKeys=true implies effective dot-splitting when allowDots is not explicitly false"
  )
  func decodeDotInKeysImpliesEffectiveAllowDots() throws {
    // When only decodeDotInKeys=true is provided, the implementation should behave as if top-level
    // dot-splitting were enabled.
    let r = try Qs.decode("a.b=c", options: .init(decodeDotInKeys: true))
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
  }
}

// MARK: - Encoded dot behavior in keys (%2E / %2e) — comprehensive coverage

@Suite("encoded dot behavior in keys (%2E / %2e)")
struct EncodedDotKeyBehaviorTests {

  @Test(
    "allowDots=false, decodeDotInKeys=false: encoded dots decode to literal '.'; no dot-splitting"
  )
  func encodedDot_noAllow_noDecodeDotKeys() throws {
    let opt = DecodeOptions(allowDots: false, decodeDotInKeys: false)

    var r = try Qs.decode("a%2Eb=c", options: opt)
    #expect(r["a.b"] as? String == "c")

    r = try Qs.decode("a%2eb=c", options: opt)
    #expect(r["a.b"] as? String == "c")
  }

  @Test(
    "allowDots=true, decodeDotInKeys=false: double-encoded dots are preserved inside segments; encoded and plain dots split"
  )
  func allowDots_true_decodeDotInKeys_false_behavior() throws {
    // Plain dot splits
    var r = try Qs.decode("a.b=c", options: .init(allowDots: true, decodeDotInKeys: false))
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")

    // Double-encoded dot stays encoded inside first segment (no extra split for that part)
    r = try Qs.decode(
      "name%252Eobj.first=John",
      options: .init(allowDots: true, decodeDotInKeys: false)
    )
    let seg = r["name%2Eobj"] as? [String: Any]
    #expect((seg?["first"] as? String) == "John")

    // Lowercase single-encoded inside the *first* segment → upstream percent-decoding
    // exposes the '.'; allowDots splits: "a%2eb.c=d" → a → b → c
    r = try Qs.decode(
      "a%2eb.c=d",
      options: .init(allowDots: true, decodeDotInKeys: false)
    )
    let a = r["a"] as? [String: Any]
    let b = a?["b"] as? [String: Any]
    #expect((b?["c"] as? String) == "d")
  }

  @Test(
    "allowDots=true, decodeDotInKeys=true: encoded dots become literal '.' inside a segment (no extra split)"
  )
  func allowDots_true_decodeDotInKeys_true_behavior() throws {
    var r = try Qs.decode(
      "name%252Eobj.first=John",
      options: .init(allowDots: true, decodeDotInKeys: true)
    )
    #expect(((r["name.obj"] as? [String: Any])?["first"] as? String) == "John")

    // Double-encoded single segment becomes a literal dot
    r = try Qs.decode(
      "a%252Eb=c",
      options: .init(allowDots: true, decodeDotInKeys: true)
    )
    #expect(r["a.b"] as? String == "c")

    // Lowercase variant inside brackets
    r = try Qs.decode(
      "a[%2e]=x",
      options: .init(allowDots: true, decodeDotInKeys: true)
    )
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")
  }

  @Test("bracket segment: %2E mapped based on decodeDotInKeys; case-insensitive")
  func bracketSegment_mapping_caseInsensitive() throws {
    // When disabled, keep '.' result (percent-decoding inside bracket) without further mapping
    var r = try Qs.decode(
      "a[%2E]=x",
      options: .init(allowDots: false, decodeDotInKeys: false)
    )
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")

    r = try Qs.decode(
      "a[%2e]=x",
      options: .init(allowDots: true, decodeDotInKeys: false)
    )
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")

    // When enabled, convert to '.' regardless of case
    r = try Qs.decode(
      "a[%2E]=x",
      options: .init(allowDots: true, decodeDotInKeys: true)
    )
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")
  }

  /// Invalid combination (decodeDotInKeys=true while allowDots=false): decoding throws.
  @Test("allowDots=false, decodeDotInKeys=true is invalid (decoding throws)")
  func parity_invalidCombo_PRECONDITION() throws {
    #expect(throws: DecodeError.decodeDotInKeysRequiresAllowDots) {
      try Qs.decode(
        "a[%2e]=x",
        options: .init(allowDots: false, decodeDotInKeys: true)
      )
    }
  }

  @Test("bare-key (no '='): behavior matches key decoding path")
  func bareKey_behavesLikeKeyDecoding() throws {
    // allowDots=false → %2E becomes '.'; no splitting; strictNullHandling → NSNull
    var r = try Qs.decode(
      "a%2Eb",
      options: .init(
        allowDots: false,
        decodeDotInKeys: false,
        strictNullHandling: true
      )
    )
    #expect(r.keys.contains("a.b"))
    #expect((r["a.b"] is NSNull))

    // allowDots=true & decodeDotInKeys=false — upstream exposes '.'; split on dot; empty value
    r = try Qs.decode(
      "a%2Eb",
      options: .init(allowDots: true, decodeDotInKeys: false)
    )
    let a = r["a"] as? [String: Any]
    #expect((a?["b"] as? String) == "")
  }

  @Test("depth=0 with allowDots=true: normalize dots without bracket splitting")
  func depthZero_disablesTopLevelDotSplitting() throws {
    let r = try Qs.decode("a.b=c", options: .init(allowDots: true, depth: 0))
    #expect(r["a[b]"] as? String == "c")
  }

  @Test("top-level dot→bracket conversion guardrails: leading/trailing/double dots")
  func dotToBracket_guardrails() throws {
    // Leading dot: ".a" → { "a": "x" } (when allowDots=true)
    var r = try Qs.decode(".a=x", options: .init(allowDots: true, decodeDotInKeys: false))
    #expect(((r["a"] as? String) == "x"))

    // Trailing dot: "a." remains literal
    r = try Qs.decode("a.=x", options: .init(allowDots: true, decodeDotInKeys: false))
    #expect(r["a."] as? String == "x")

    // Double dots: only the second dot (before a token) causes a split; middle dot is literal
    r = try Qs.decode("a..b=x", options: .init(allowDots: true, decodeDotInKeys: false))
    let a = r["a."] as? [String: Any]
    #expect((a?["b"] as? String) == "x")
  }

  // --- C# parity subset (top-level + bracket + charset) ---

  @Test(
    "top-level: allowDots=true, decodeDotInKeys=true → plain & encoded dots split (upper/lower)"
  )
  func parity_topLevel_allowDots_decodeDotInKeys_true() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: true)

    var r = try Qs.decode("a.b=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")

    r = try Qs.decode("a%2Eb=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")

    r = try Qs.decode("a%2eb=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
  }

  @Test(
    "top-level: allowDots=true, decodeDotInKeys=false → encoded dot also splits (upper/lower)"
  )
  func parity_topLevel_allowDots_true_decodeDotInKeys_false() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: false)

    var r = try Qs.decode("a%2Eb=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")

    r = try Qs.decode("a%2eb=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
  }

  @Test("allowDots=false, decodeDotInKeys=true is invalid")
  func parity_invalidCombo() throws {
    #expect(throws: DecodeError.decodeDotInKeysRequiresAllowDots) {
      try Qs.decode(
        "a%2Eb=c",
        options: .init(allowDots: false, decodeDotInKeys: true)
      )
    }
  }

  @Test("bracket segment: maps to '.' when decodeDotInKeys=true (case-insensitive)")
  func parity_bracket_mapsToDot_whenDecodeDotInKeysTrue() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: true)
    var r = try Qs.decode("a[%2E]=x", options: opt)
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")
    r = try Qs.decode("a[%2e]=x", options: opt)
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")
  }

  @Test(
    "bracket segment: when decodeDotInKeys=false, percent-decoding inside brackets yields '.' (case-insensitive)"
  )
  func parity_bracket_percentDecoding_whenDecodeDotInKeysFalse() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: false)
    var r = try Qs.decode("a[%2E]=x", options: opt)
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")
    r = try Qs.decode("a[%2e]=x", options: opt)
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")
  }

  @Test("value tokens always decode %2E → '.'")
  func parity_valueTokens_decode_percentDot() throws {
    let r = try Qs.decode("x=%2E")
    #expect(r["x"] as? String == ".")
  }

  @Test("latin1: allowDots=true, decodeDotInKeys=true behaves like UTF-8 for top-level & bracket")
  func parity_latin1_allowDots_true_decodeDotInKeys_true() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: true, charset: .isoLatin1)
    var r = try Qs.decode("a%2Eb=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
    r = try Qs.decode("a[%2E]=x", options: opt)
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")
  }

  @Test(
    "latin1: allowDots=true, decodeDotInKeys=false also splits top-level and decodes inside brackets"
  )
  func parity_latin1_allowDots_true_decodeDotInKeys_false() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: false, charset: .isoLatin1)
    var r = try Qs.decode("a%2Eb=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
    r = try Qs.decode("a[%2E]=x", options: opt)
    #expect(((r["a"] as? [String: Any])?["."] as? String) == "x")
  }

  @Test(
    "mixed-case encoded brackets + encoded dot after brackets (allowDots=true, decodeDotInKeys=true)"
  )
  func parity_mixedCase_encodedBrackets_plus_encodedDot_after() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: true)
    var r = try Qs.decode("a%5Bb%5D%5Bc%5D%2Ed=x", options: opt)
    #expect(
      (((r["a"] as? [String: Any])?["b"] as? [String: Any])?["c"] as? [String: Any])?["d"]
        as? String == "x"
    )
    r = try Qs.decode("a%5bb%5d%5bc%5d%2ed=x", options: opt)
    #expect(
      (((r["a"] as? [String: Any])?["b"] as? [String: Any])?["c"] as? [String: Any])?["d"]
        as? String == "x"
    )
  }

  @Test("nested brackets inside a bracket segment (balanced as one segment)")
  func parity_nestedBrackets_insideSegment() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: true)
    // "a[b%5Bc%5D].e=x" → key "b[c]" stays one segment; then ".e" splits
    let r = try Qs.decode("a[b%5Bc%5D].e=x", options: opt)
    let a = r["a"] as? [String: Any]
    #expect(((a?["b[c]"] as? [String: Any])?["e"] as? String) == "x")
  }

  @Test("mixed-case encoded brackets + encoded dot with allowDots=false & decodeDotInKeys=true throws")
  func parity_mixedCase_invalidCombo_throws() throws {
    #expect(throws: DecodeError.decodeDotInKeysRequiresAllowDots) {
      try Qs.decode(
        "a%5Bb%5D%5Bc%5D%2Ed=x",
        options: .init(allowDots: false, decodeDotInKeys: true)
      )
    }
  }

  @Test("bracket then encoded dot to next segment with allowDots=true")
  func parity_bracket_then_encodedDot_nextSegment() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: true)
    var r = try Qs.decode("a[b]%2Ec=x", options: opt)
    #expect((((r["a"] as? [String: Any])?["b"] as? [String: Any])?["c"] as? String) == "x")
    r = try Qs.decode("a[b]%2ec=x", options: opt)
    #expect((((r["a"] as? [String: Any])?["b"] as? [String: Any])?["c"] as? String) == "x")
  }

  @Test("mixed-case: top-level encoded dot then bracket with allowDots=true")
  func parity_topLevel_encodedDot_then_bracket() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: true)
    let r = try Qs.decode("a%2E[b]=x", options: opt)
    // A dot before a bracket stays in the parent key, as in qs: {"a.": {"b": "x"}}.
    #expect(((r["a."] as? [String: Any])?["b"] as? String) == "x")
    #expect(r["a"] == nil)
  }

  @Test("top-level lowercase encoded dot splits when allowDots=true (decodeDotInKeys=false)")
  func parity_lowercaseEncodedDot_allowDots_true_decodeDotInKeys_false() throws {
    let opt = DecodeOptions(allowDots: true, decodeDotInKeys: false)
    let r = try Qs.decode("a%2eb=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
  }

  @Test("dot before index with allowDots=true: index remains index")
  func parity_dotBeforeIndex_allowDots_true() throws {
    let opt = DecodeOptions(allowDots: true)
    let r = try Qs.decode("foo[0].baz[0]=15&foo[0].bar=2", options: opt)
    let foo = r["foo"] as? [Any]
    let zero = foo?.first as? [String: Any]
    #expect((zero?["bar"] as? String) == "2")
    #expect((zero?["baz"] as? [String]) == ["15"])
  }

  @Test("trailing dot ignored when allowDots=true")
  func parity_trailingDot_ignored_allowDots_true() throws {
    let r = try Qs.decode("user.email.=x", options: .init(allowDots: true))
    #expect(((r["user"] as? [String: Any])?["email"] as? String) == "x")
  }

  // NOTE: The Kotlin test "kind-aware decoder receives KEY ..." is omitted here:
  // Swift's ValueDecoder currently has the signature (String?, String.Encoding?) -> Any?
  // and does not receive a DecodeKind. Once you add a kind-aware hook, you can port that test.
}
