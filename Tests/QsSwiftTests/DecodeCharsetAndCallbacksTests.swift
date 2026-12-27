import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension DecodeTests {
  @Test("DecodeOptions convenience decoders bridge legacy closures")
  func decodeOptions_convenienceLegacy() {
    let legacy: LegacyDecoder = { value, charset in
      let label = charset == .utf8 ? "utf8" : "other"
      return "\(label):\(value ?? "nil")"
    }

    let options = DecodeOptions(legacyDecoder: legacy)
    let decoded = options.getDecoder("value", charset: String.Encoding.utf8) as? String
    #expect(decoded == "utf8:value")

    let fallback = options.decodeValue("other", charset: String.Encoding.isoLatin1) as? String
    #expect(fallback == "other:other")
  }
}

// MARK: - Custom decoder / charset

@Suite("custom decoder")
struct CustomDecoderTests {
  @Test("decode - custom decoder (toy kanji example)")
  func testDecode_CustomDecoder() async throws {
    let custom: ScalarDecoder = { s, _, _ in
      s?
        .replacingOccurrences(of: "%8c%a7", with: "県")
        .replacingOccurrences(of: "%91%e5%8d%e3%95%7b", with: "大阪府")
    }
    let r = try Qs.decode("%8c%a7=%91%e5%8d%e3%95%7b", options: DecodeOptions(decoder: custom))
    #expect((r["県"] as? String) == "大阪府")
  }

  @Test("decode - ISO-8859-1 charset")
  func testDecode_ISO8859_1() async throws {
    let r = try Qs.decode("%A2=%BD", options: DecodeOptions(charset: .isoLatin1))
    #expect((r["¢"] as? String) == "½")
  }
}

// MARK: - DecodeOptions parity with Kotlin (DecodeOptionsSpec.kt)
@Suite("DecodeOptions (Kotlin parity)")
struct DecodeOptionsParityTests {
  private let charsets: [String.Encoding] = [.utf8, .isoLatin1]

  @Test("KEY maps %2E/%2e inside brackets to '.' when allowDots=true (UTF-8/ISO-8859-1)")
  func keyProtectsEncodedDotsInsideBrackets_allowDotsTrue() throws {
    for cs in charsets {
      let opts = DecodeOptions(allowDots: true)
      #expect((opts.decode("a[%2E]", cs, .key) as? String) == "a[.]")
      #expect((opts.decode("a[%2e]", cs, .key) as? String) == "a[.]")
    }
  }

  @Test(
    "KEY maps %2E outside brackets to '.' when allowDots=true; independent of decodeDotInKeys"
  )
  func keyMapsEncodedDotOutsideBrackets_allowDotsTrue() throws {
    for cs in charsets {
      let opts1 = DecodeOptions(allowDots: true, decodeDotInKeys: false)
      let opts2 = DecodeOptions(allowDots: true, decodeDotInKeys: true)
      #expect((opts1.decode("a%2Eb", cs, .key) as? String) == "a.b")
      #expect((opts2.decode("a%2Eb", cs, .key) as? String) == "a.b")
    }
  }

  @Test("non-KEY (VALUE) decodes %2E to '.' (control)")
  func nonKeyDecodesPercentNormally() throws {
    for cs in charsets {
      let opts = DecodeOptions(allowDots: true)
      #expect((opts.decode("%2E", cs, .value) as? String) == ".")
    }
  }

  @Test("KEY maps %2E/%2e inside brackets even when allowDots=false")
  func keyMapsInsideBrackets_allowDotsFalse() throws {
    for cs in charsets {
      let opts = DecodeOptions(allowDots: false)
      #expect((opts.decode("a[%2E]", cs, .key) as? String) == "a[.]")
      #expect((opts.decode("a[%2e]", cs, .key) as? String) == "a[.]")
    }
  }

  @Test("KEY outside %2E decodes to '.' when allowDots=false (no protection outside brackets)")
  func keyOutsideBracket_allowDotsFalse() throws {
    for cs in charsets {
      let opts = DecodeOptions(allowDots: false)
      #expect((opts.decode("a%2Eb", cs, .key) as? String) == "a.b")
      #expect((opts.decode("a%2eb", cs, .key) as? String) == "a.b")
    }
  }

  @Test("decodeDotInKeys=true implies getAllowDots=true when allowDots not explicitly false")
  func decodeDotInKeysImpliesAllowDots() throws {
    let opts = DecodeOptions(decodeDotInKeys: true)
    #expect(opts.getAllowDots == true)
  }

  @Test("Decoder null return is honored (no fallback to default)")
  func decoderNilIsHonored() throws {
    let opts = DecodeOptions(decoder: { _, _, _ in nil })
    #expect(opts.decode("foo", .utf8, .value) == nil)
    #expect(opts.decode("bar", .utf8, .key) == nil)
  }

  @Test("Single decoder acts like 'legacy' when ignoring kind (no default applied first)")
  func singleDecoderBehavesLikeLegacy() throws {
    let opts = DecodeOptions(decoder: { s, _, _ in s?.uppercased() })
    #expect((opts.decode("abc", .utf8, .value) as? String) == "ABC")
    // For keys, custom decoder gets the raw token; no default percent-decoding first.
    #expect((opts.decode("a%2Eb", .utf8, .key) as? String) == "A%2EB")
  }

  @Test("copy() preserves and overrides the decoder")
  func copyPreservesAndOverridesDecoder() throws {
    let original = DecodeOptions(decoder: { s, _, k in
      guard let s else { return nil }
      let tag = (k == .key) ? "KEY" : "VALUE"
      return "K:\(tag):\(s)"
    })

    // Copy without overrides preserves decoder
    let copy1 = original.copy()
    #expect((copy1.decode("v", .utf8, .value) as? String) == "K:VALUE:v")
    #expect((copy1.decode("k", .utf8, .key) as? String) == "K:KEY:k")

    // Override the decoder
    let copy2 = original.copy(decoder: { s, _, k in
      guard let s else { return nil }
      let tag = (k == .key) ? "KEY" : "VALUE"
      return "K2:\(tag):\(s)"
    })
    #expect((copy2.decode("v", .utf8, .value) as? String) == "K2:VALUE:v")
    #expect((copy2.decode("k", .utf8, .key) as? String) == "K2:KEY:k")
  }

  @Test("decodeKey coerces non-string decoder result via String(describing:)")
  func decodeKeyCoercesNonString() throws {
    let opts = DecodeOptions(decoder: { _, _, _ in 42 })
    #expect(opts.decodeKey("anything", charset: .utf8) == "42")
  }
}

// MARK: - Charset tests

@Suite("charset")
struct CharsetDecodeTests {
  // Shared encoded constants
  let urlEncodedCheckmarkInUtf8 = "%E2%9C%93"  // ✓
  let urlEncodedOSlashInUtf8 = "%C3%B8"  // ø
  let urlEncodedNumCheckmark = "%26%2310003%3B"  // "&#10003;" percent-encoded
  let urlEncodedNumSmiley = "%26%239786%3B"  // "&#9786;" percent-encoded

  @Test("prefers UTF-8 sentinel over default ISO-8859-1")
  func sentinelPrefersUtf8OverIso() throws {
    let s =
      "utf8=\(urlEncodedCheckmarkInUtf8)&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)"
    let r = try Qs.decode(s, options: .init(charset: .isoLatin1, charsetSentinel: true))
    #expect(r["ø"] as? String == "ø")
  }

  @Test("prefers ISO-8859-1 sentinel over default UTF-8")
  func sentinelPrefersIsoOverUtf8() throws {
    let s = "utf8=\(urlEncodedNumCheckmark)&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)"
    let r = try Qs.decode(s, options: .init(charset: .utf8, charsetSentinel: true))
    #expect(r["Ã¸"] as? String == "Ã¸")
  }

  @Test("sentinel need not appear first")
  func sentinelOrderDoesNotMatter() throws {
    let s = "a=\(urlEncodedOSlashInUtf8)&utf8=\(urlEncodedNumCheckmark)"
    let r = try Qs.decode(s, options: .init(charset: .utf8, charsetSentinel: true))
    #expect(r["a"] as? String == "Ã¸")
  }

  @Test("ignores unknown sentinel value")
  func ignoresUnknownSentinelValue() throws {
    let s = "utf8=foo&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)"
    let r = try Qs.decode(s, options: .init(charset: .utf8, charsetSentinel: true))
    #expect(r["ø"] as? String == "ø")
  }

  @Test("sentinel switches to UTF-8 when no default charset is given")
  func sentinelSwitchesToUtf8WhenNoDefault() throws {
    let s =
      "utf8=\(urlEncodedCheckmarkInUtf8)&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)"
    let r = try Qs.decode(s, options: .init(charsetSentinel: true))
    #expect(r["ø"] as? String == "ø")
  }

  @Test("sentinel switches to ISO-8859-1 when no default charset is given")
  func sentinelSwitchesToIsoWhenNoDefault() throws {
    let s = "utf8=\(urlEncodedNumCheckmark)&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)"
    let r = try Qs.decode(s, options: .init(charsetSentinel: true))
    #expect(r["Ã¸"] as? String == "Ã¸")
  }

  @Test("interprets numeric entities in ISO-8859-1 when interpretNumericEntities")
  func interpretNumericEntitiesIso() throws {
    let r = try Qs.decode(
      "foo=\(urlEncodedNumSmiley)",
      options: .init(charset: .isoLatin1, interpretNumericEntities: true)
    )
    #expect(r["foo"] as? String == "☺")
  }

  @Test("custom decoder may return nil (iso-8859-1 + interpretNumericEntities)")
  func customDecoderReturningNilIso() throws {
    let decoder: ScalarDecoder = { str, charset, _ in
      guard let s = str, !s.isEmpty else { return nil }
      return Utils.decode(s, charset: charset ?? .utf8)
    }

    let r = try Qs.decode(
      "foo=&bar=\(urlEncodedNumSmiley)",
      options: .init(decoder: decoder, charset: .isoLatin1, interpretNumericEntities: true)
    )

    #expect(r["foo"] is NSNull)  // nil bridged to NSNull
    #expect(r["bar"] as? String == "☺")  // numeric entity interpreted
  }

  @Test("does not interpret numeric entities in ISO-8859-1 when flag is absent")
  func noInterpretWithoutFlagIso() throws {
    let r = try Qs.decode(
      "foo=\(urlEncodedNumSmiley)",
      options: .init(charset: .isoLatin1)
    )
    #expect(r["foo"] as? String == "&#9786;")
  }

  @Test("comma:true + ISO-8859-1 + interpretNumericEntities preserves the comma list (qs 6.17.1)")
  func commaIsoPreservesList() throws {
    // a[]=<comma list>; each element is interpreted on its own, and because "[]=" was used
    // the list is wrapped as one element.
    let r = try Qs.decode(
      "b&a[]=1,\(urlEncodedNumSmiley)",
      options: .init(charset: .isoLatin1, comma: true, interpretNumericEntities: true)
    )

    #expect(r["b"] as? String == "")
    #expect((r["a"] as? [Any])?.count == 1)
    #expect(((r["a"] as? [Any])?.first as? [Any]) as? [String] == ["1", "☺"])
  }

  @Test("does not interpret numeric entities when charset is UTF-8 (even if flag set)")
  func noInterpretWhenUtf8() throws {
    let r = try Qs.decode(
      "foo=\(urlEncodedNumSmiley)",
      options: .init(charset: .utf8, interpretNumericEntities: true)
    )
    #expect(r["foo"] as? String == "&#9786;")
  }

  @Test("does not interpret %uXXXX in ISO-8859-1 mode")
  func noPercentUInIso() throws {
    let r = try Qs.decode("%u263A=%u263A", options: .init(charset: .isoLatin1))
    #expect(r["%u263A"] as? String == "%u263A")
  }
}

// MARK: - DecodeOptions key/value decoding + custom decoder behavior (C# parity)

@Suite("DecodeOptions: key/value decoding + custom decoder behavior")
struct DecodeOptionsCustomDecoderParity {

  @Test("kind-aware decoder receives KEY for top-level and bracketed keys")
  func kindAwareDecoderReceivesKey() throws {
    // Thread-safe, sendable sink that avoids capturing a non-sendable mutable array.
    final class CallSink: @unchecked Sendable {
      private var _items: [(String?, DecodeKind)] = []
      private let lock = NSLock()
      func add(_ s: String?, _ k: DecodeKind?) {
        lock.lock()
        defer { lock.unlock() }
        _items.append((s, k ?? .value))
      }
      var items: [(String?, DecodeKind)] {
        lock.lock()
        defer { lock.unlock() }
        return _items
      }
    }

    let sink = CallSink()

    let dec: ScalarDecoder = { s, _, k in
      sink.add(s, k)
      return s  // echo back
    }

    _ = try Qs.decode(
      "a%2Eb=c&a[b]=d",
      options: .init(allowDots: true, decoder: dec, decodeDotInKeys: true)
    )

    #expect(
      sink.items.contains {
        $0.1 == .key && ($0.0 == "a%2Eb" || $0.0 == "a[b]")
      }
    )
    #expect(
      sink.items.contains {
        $0.1 == .value && ($0.0 == "c" || $0.0 == "d")
      }
    )
  }

  @Test(
    "Single decoder acts like 'legacy' when ignoring kind (no default percent-decoding first)"
  )
  func singleDecoderLegacyBehavior() throws {
    let dec: ScalarDecoder = { s, _, _ in s?.uppercased() }

    // Keys and values are fed raw to the decoder; no default percent-decoding first.
    var r = try Qs.decode("abc=def", options: .init(decoder: dec))
    #expect(r["ABC"] as? String == "DEF")

    // Encoded dot stays encoded because our custom decoder never percent-decodes.
    r = try Qs.decode("a%2Eb=z", options: .init(allowDots: false, decoder: dec))
    #expect(r["A%2EB"] as? String == "Z")
  }

  @Test("decoder wins over legacyDecoder when both are provided")
  func decoderWinsOverLegacyDecoder() throws {
    @available(*, deprecated)
    typealias Legacy = LegacyDecoder
    let legacy: Legacy = { v, _ in "L:\(v ?? "null")" }
    let dec: ScalarDecoder = { v, _, k in "K:\(k ?? .value):\(v ?? "null")" }
    let opt = DecodeOptions(decoder: dec, legacyDecoder: legacy)

    let r = try Qs.decode("x=y", options: opt)
    #expect(r["K:key:x"] as? String == "K:value:y")
  }

  @Test("decodeKey coerces non-string decoder result via String(describing:)")
  func decodeKeyCoercesToString() throws {
    let dec: ScalarDecoder = { _, _, k in
      if k == .key { return 42 } else { return "v" }
    }
    let r = try Qs.decode("anything=v", options: .init(decoder: dec))
    #expect(r["42"] as? String == "v")
  }

  // Note: Kotlin rejects (allowDots=false, decodeDotInKeys=true) when the options are built;
  // Swift's initializer cannot throw, so decoding with them throws
  // `DecodeError.decodeDotInKeysRequiresAllowDots` instead (see DecodeOptionsValidationTests).
}
