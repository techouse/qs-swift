import Foundation
import OrderedCollections

@_spi(Testing) @testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

struct UtilsTests {
  // MARK: - Utils.encode tests

  @Test("Utils.encode - encodes various values correctly")
  func testEncodeVariousValues() async throws {
    // Basic encoding
    #expect(Utils.encode("foo+bar") == "foo%2Bbar")

    // Exceptions (characters that should not be encoded)
    #expect(Utils.encode("foo-bar") == "foo-bar")
    #expect(Utils.encode("foo_bar") == "foo_bar")
    #expect(Utils.encode("foo~bar") == "foo~bar")
    #expect(Utils.encode("foo.bar") == "foo.bar")

    // Space encoding
    #expect(Utils.encode("foo bar") == "foo%20bar")

    // Parentheses
    #expect(Utils.encode("foo(bar)") == "foo%28bar%29")
    #expect(Utils.encode("foo(bar)", format: .rfc1738) == "foo(bar)")

    // Enum encoding
    #expect(Utils.encode(DummyEnum.lorem) == "LOREM")

    // Values that should not be encoded (return empty string)
    // Array
    #expect(Utils.encode([1, 2]) == "")
    // Dictionary
    #expect(Utils.encode(["a": "b"]) == "")
    // Undefined
    #expect(Utils.encode(Undefined()) == "")
  }

  @Test("Utils.encode - encode huge string")
  func testEncodeHugeString() async throws {
    let hugeString = String(repeating: "a", count: 1_000_000)
    #expect(Utils.encode(hugeString) == hugeString)
  }

  @Test("Utils.encode - encodes utf8")
  func testEncodeUtf8() async throws {
    #expect(Utils.encode("foo+bar", charset: .utf8) == "foo%2Bbar")
    // exceptions
    #expect(Utils.encode("foo-bar", charset: .utf8) == "foo-bar")
    #expect(Utils.encode("foo_bar", charset: .utf8) == "foo_bar")
    #expect(Utils.encode("foo~bar", charset: .utf8) == "foo~bar")
    #expect(Utils.encode("foo.bar", charset: .utf8) == "foo.bar")
    // space
    #expect(Utils.encode("foo bar", charset: .utf8) == "foo%20bar")
    // parentheses
    #expect(Utils.encode("foo(bar)", charset: .utf8) == "foo%28bar%29")
    #expect(Utils.encode("foo(bar)", charset: .utf8, format: .rfc1738) == "foo(bar)")
  }

  @Test("Utils.encode - encodes latin1")
  func testEncodeLatin1() async throws {
    // qs 6.17.1: a literal `+` is percent-encoded so it does not decode back to a space
    #expect(Utils.encode("foo+bar", charset: .isoLatin1) == "foo%2Bbar")
    // exceptions
    #expect(Utils.encode("foo-bar", charset: .isoLatin1) == "foo-bar")
    #expect(Utils.encode("foo_bar", charset: .isoLatin1) == "foo_bar")
    #expect(Utils.encode("foo~bar", charset: .isoLatin1) == "foo%7Ebar")
    #expect(Utils.encode("foo.bar", charset: .isoLatin1) == "foo.bar")
    // space
    #expect(Utils.encode("foo bar", charset: .isoLatin1) == "foo%20bar")
    // parentheses
    #expect(Utils.encode("foo(bar)", charset: .isoLatin1) == "foo%28bar%29")
    #expect(Utils.encode("foo(bar)", charset: .isoLatin1, format: .rfc1738) == "foo%28bar%29")
  }

  @Test("Utils.encode - encodes empty string")
  func testEncodeEmptyString() async throws {
    #expect(Utils.encode("") == "")
  }

  @Test("Utils.encode - encodes parentheses with default format")
  func testEncodeParenthesesDefaultFormat() async throws {
    #expect(Utils.encode("(abc)") == "%28abc%29")
  }

  @Test("Utils.encode - encodes unicode with ISO-8859-1 charset")
  func testEncodeUnicodeIso88591() async throws {
    #expect(
      Utils.encode("abc 123 💩", charset: .isoLatin1)
        == "abc%20123%20%26%23128169%3B"
    )
  }

  @Test("Utils.encode - encodes unicode with UTF-8 charset")
  func testEncodeUnicodeUtf8() async throws {
    #expect(Utils.encode("abc 123 💩") == "abc%20123%20%F0%9F%92%A9")
  }

  @Test("Utils.encode - encodes long strings efficiently")
  func testEncodeLongStrings() async throws {
    let longString = String(repeating: " ", count: 1500)
    let expectedString = String(repeating: "%20", count: 1500)
    #expect(Utils.encode(longString) == expectedString)
  }

  @Test("Utils.encode - preserves an emoji across the first qs chunk boundary")
  func testEncodeEmojiAtFirstChunkBoundary() {
    let prefix = String(repeating: "a", count: 1_023)
    #expect(Utils.encode(prefix + "😀") == prefix + "%F0%9F%98%80")
  }

  @Test("Utils.encode - preserves an emoji across a later qs chunk boundary")
  func testEncodeEmojiAtLaterChunkBoundary() {
    let prefix = String(repeating: "a", count: 2_047)
    #expect(Utils.encode(prefix + "😀") == prefix + "%F0%9F%98%80")
  }

  @Test("Utils.encode - encodes parentheses")
  func testEncodeParentheses() async throws {
    #expect(Utils.encode("()") == "%28%29")
    #expect(Utils.encode("()", format: .rfc1738) == "()")
  }

  @Test("Utils.encode - encodes multi-byte unicode characters")
  func testEncodeMultiByteUnicode() async throws {
    #expect(Utils.encode("Āက豈") == "%C4%80%E1%80%80%EF%A4%80")
  }

  @Test("Utils.encode - encodes surrogate pairs")
  func testEncodeSurrogatePairs() async throws {
    #expect(Utils.encode("\u{1F4A9}") == "%F0%9F%92%A9")
    #expect(Utils.encode("💩") == "%F0%9F%92%A9")
  }

  @Test("Utils.encode - encodes emoji with ISO-8859-1 charset")
  func testEncodeEmojiIso88591() async throws {
    #expect(Utils.encode("💩", charset: .isoLatin1) == "%26%23128169%3B")
  }

  @Test("Utils.encode - encodes nil values")
  func testEncodeNilValues() async throws {
    #expect(Utils.encode(nil) == "")
  }

  @Test("Utils.encode - encodes byte arrays")
  func testEncodeByteArrays() async throws {
    let data = "test".data(using: .utf8)!
    #expect(Utils.encode(data) == "test")
  }

  @Test("Utils.encode - returns empty string for unsupported types")
  func testEncodeUnsupportedTypes() async throws {
    #expect(Utils.encode([1, 2, 3]) == "")
    #expect(Utils.encode(["a": "b"]) == "")
    #expect(Utils.encode(Undefined()) == "")
  }

  @Test("Utils.encode - handles special characters")
  func testEncodeSpecialCharacters() async throws {
    #expect(Utils.encode("~._-") == "~._-")
    #expect(Utils.encode("!@#$%^&*()") == "%21%40%23%24%25%5E%26%2A%28%29")
  }

  @Test("Utils.encode - latin1 encodes characters as numeric entities when not representable")
  func testEncodeLatin1NumericEntities() async throws {
    let out = Utils.encode("☺", charset: .isoLatin1, format: .rfc3986)
    #expect(out == "%26%239786%3B")
  }

  @Test("Utils.encode - RFC1738 leaves parentheses unescaped")
  func testEncodeRfc1738Parentheses() async throws {
    let out = Utils.encode("()", charset: .utf8, format: .rfc1738)
    #expect(out == "()")
  }

  @Test("Utils.encode - encodes surrogate pairs (emoji) correctly")
  func testEncodeSurrogatePairsEmoji() async throws {
    #expect(Utils.encode("😀") == "%F0%9F%98%80")
  }

  @Test("Utils.encode - encodes Data")
  func testEncodeData() async throws {
    let data = "ä".data(using: .utf8)!
    #expect(Utils.encode(data) == "%C3%A4")

    let hiData = "hi".data(using: .utf8)!
    #expect(Utils.encode(hiData) == "hi")
  }

  // MARK: - Utils.decode tests

  @Test("Utils.decode - decodes URL encoded strings")
  func testDecodeUrlEncodedStrings() async throws {
    #expect(Utils.decode("foo%2Bbar") == "foo+bar")
  }

  @Test("Utils.decode - handles exceptions (characters that don't need decoding)")
  func testDecodeExceptions() async throws {
    #expect(Utils.decode("foo-bar") == "foo-bar")
    #expect(Utils.decode("foo_bar") == "foo_bar")
    #expect(Utils.decode("foo~bar") == "foo~bar")
    #expect(Utils.decode("foo.bar") == "foo.bar")
  }

  @Test("Utils.decode - decodes spaces")
  func testDecodeSpaces() async throws {
    #expect(Utils.decode("foo%20bar") == "foo bar")
  }

  @Test("Utils.decode - decodes parentheses")
  func testDecodeParentheses() async throws {
    #expect(Utils.decode("foo%28bar%29") == "foo(bar)")
  }

  @Test("Utils.decode - decodes utf8")
  func testDecodeUtf8() async throws {
    #expect(Utils.decode("foo%2Bbar", charset: .utf8) == "foo+bar")
    // exceptions
    #expect(Utils.decode("foo-bar", charset: .utf8) == "foo-bar")
    #expect(Utils.decode("foo_bar", charset: .utf8) == "foo_bar")
    #expect(Utils.decode("foo~bar", charset: .utf8) == "foo~bar")
    #expect(Utils.decode("foo.bar", charset: .utf8) == "foo.bar")
    // space
    #expect(Utils.decode("foo%20bar", charset: .utf8) == "foo bar")
    // parentheses
    #expect(Utils.decode("foo%28bar%29", charset: .utf8) == "foo(bar)")
  }

  @Test("Utils.decode - decode latin1")
  func testDecodeLatin1() async throws {
    #expect(Utils.decode("foo+bar", charset: .isoLatin1) == "foo bar")
    // exceptions
    #expect(Utils.decode("foo-bar", charset: .isoLatin1) == "foo-bar")
    #expect(Utils.decode("foo_bar", charset: .isoLatin1) == "foo_bar")
    #expect(Utils.decode("foo%7Ebar", charset: .isoLatin1) == "foo~bar")
    #expect(Utils.decode("foo.bar", charset: .isoLatin1) == "foo.bar")
    // space
    #expect(Utils.decode("foo%20bar", charset: .isoLatin1) == "foo bar")
    // parentheses
    #expect(Utils.decode("foo%28bar%29", charset: .isoLatin1) == "foo(bar)")
  }

  @Test("Utils.decode - decodes URL-encoded strings")
  func testDecodeUrlEncodedStrings2() async throws {
    #expect(Utils.decode("a+b") == "a b")
    #expect(Utils.decode("name%2Eobj") == "name.obj")
    #expect(Utils.decode("name%2Eobj%2Efoo", charset: .isoLatin1) == "name.obj.foo")
  }

  // MARK: - Utils.escape tests

  @Test("Utils.escape - handles basic alphanumerics (remain unchanged)")
  func testEscapeBasicAlphanumerics() async throws {
    #expect(
      Utils.escape("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789@*_+-./")
        == "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789@*_+-./"
    )
    #expect(Utils.escape("abc123") == "abc123")
  }

  @Test("Utils.escape - handles accented characters (Latin-1 range uses %XX)")
  func testEscapeAccentedCharacters() async throws {
    #expect(Utils.escape("äöü") == "%E4%F6%FC")
  }

  @Test("Utils.escape - handles non-ASCII that falls outside Latin-1 uses %uXXXX")
  func testEscapeNonAsciiOutsideLatin1() async throws {
    #expect(Utils.escape("ć") == "%u0107")
  }

  @Test("Utils.escape - handles characters that are defined as safe")
  func testEscapeSafeCharacters() async throws {
    #expect(Utils.escape("@*_+-./") == "@*_+-./")
  }

  @Test("Utils.escape - handles parentheses (in RFC3986 they are encoded)")
  func testEscapeParenthesesRfc3986() async throws {
    #expect(Utils.escape("(") == "%28")
    #expect(Utils.escape(")") == "%29")
  }

  @Test("Utils.escape - handles space character")
  func testEscapeSpaceCharacter() async throws {
    #expect(Utils.escape(" ") == "%20")
  }

  @Test("Utils.escape - handles tilde as safe")
  func testEscapeTildeAsSafe() async throws {
    #expect(Utils.escape("~") == "%7E")
  }

  @Test("Utils.escape - handles unsafe punctuation")
  func testEscapeUnsafePunctuation() async throws {
    #expect(Utils.escape("!") == "%21")
    #expect(Utils.escape(",") == "%2C")
  }

  @Test("Utils.escape - handles mixed safe and unsafe characters")
  func testEscapeMixedSafeUnsafe() async throws {
    #expect(Utils.escape("hello world!") == "hello%20world%21")
  }

  @Test("Utils.escape - handles multiple spaces")
  func testEscapeMultipleSpaces() async throws {
    #expect(Utils.escape("a b c") == "a%20b%20c")
  }

  @Test("Utils.escape - handles string with various punctuation")
  func testEscapeVariousPunctuation() async throws {
    #expect(Utils.escape("Hello, World!") == "Hello%2C%20World%21")
  }

  @Test("Utils.escape - handles null character")
  func testEscapeNullCharacter() async throws {
    #expect(Utils.escape("\u{0000}") == "%00")
  }

  @Test("Utils.escape - handles emoji")
  func testEscapeEmoji() async throws {
    #expect(Utils.escape("😀") == "%uD83D%uDE00")
  }

  @Test("Utils.escape - handles RFC1738 format where parentheses are safe")
  func testEscapeRfc1738Parentheses() async throws {
    #expect(Utils.escape("(", format: .rfc1738) == "(")
    #expect(Utils.escape(")", format: .rfc1738) == ")")
  }

  @Test("Utils.escape - handles mixed test with RFC1738")
  func testEscapeMixedRfc1738() async throws {
    #expect(Utils.escape("(hello)!", format: .rfc1738) == "(hello)%21")
  }

  @Test("Utils.escape - escape huge string")
  func testEscapeHugeString() async throws {
    let hugeString = String(repeating: "äöü", count: 1_000_000)
    let expectedString = String(repeating: "%E4%F6%FC", count: 1_000_000)
    #expect(Utils.escape(hugeString) == expectedString)
  }

  // MARK: - Utils.unescape tests

  @Test("Utils.unescape - No escapes")
  func testUnescapeNoEscapes() async throws {
    #expect(Utils.unescape("abc123") == "abc123")
  }

  @Test("Utils.unescape - Hex escapes with uppercase hex digits")
  func testUnescapeHexUppercase() async throws {
    #expect(Utils.unescape("%E4%F6%FC") == "äöü")
  }

  @Test("Utils.unescape - Hex escapes with lowercase hex digits")
  func testUnescapeHexLowercase() async throws {
    #expect(Utils.unescape("%e4%f6%fc") == "äöü")
  }

  @Test("Utils.unescape - Unicode escape")
  func testUnescapeUnicode() async throws {
    #expect(Utils.unescape("%u0107") == "ć")
  }

  @Test("Utils.unescape - Unicode escape with lowercase digits")
  func testUnescapeUnicodeLowercase() async throws {
    #expect(Utils.unescape("%u0061") == "a")
  }

  @Test("Utils.unescape - Characters that do not need escaping")
  func testUnescapeNoEscapingNeeded() async throws {
    #expect(Utils.unescape("@*_+-./") == "@*_+-./")
  }

  @Test("Utils.unescape - Hex escapes for punctuation")
  func testUnescapeHexPunctuation() async throws {
    #expect(Utils.unescape("%28") == "(")
    #expect(Utils.unescape("%29") == ")")
    #expect(Utils.unescape("%20") == " ")
    #expect(Utils.unescape("%7E") == "~")
  }

  @Test("Utils.unescape - A long string with only safe characters")
  func testUnescapeLongSafeString() async throws {
    #expect(
      Utils.unescape("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789@*_+-./")
        == "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789@*_+-./"
    )
  }

  @Test("Utils.unescape - A mix of Unicode and hex escapes")
  func testUnescapeMixedUnicodeHex() async throws {
    #expect(Utils.unescape("%u0041%20%42") == "A B")
  }

  @Test("Utils.unescape - A mix of literal text and hex escapes")
  func testUnescapeMixedLiteralHex() async throws {
    #expect(Utils.unescape("hello%20world") == "hello world")
  }

  @Test(
    "Utils.unescape - A literal percent sign that is not followed by a valid escape remains unchanged"
  )
  func testUnescapeLiteralPercent() async throws {
    #expect(Utils.unescape("100% sure") == "100% sure")
  }

  @Test("Utils.unescape - Mixed Unicode and hex escapes")
  func testUnescapeMixedUnicodeHex2() async throws {
    #expect(Utils.unescape("%u0041%65") == "Ae")
  }

  @Test("Utils.unescape - Escaped percent signs that do not form a valid escape remain unchanged")
  func testUnescapeInvalidEscapePercent() async throws {
    #expect(Utils.unescape("50%% off") == "50%% off")
  }

  @Test("Utils.unescape - Consecutive escapes producing multiple spaces")
  func testUnescapeConsecutiveEscapes() async throws {
    #expect(Utils.unescape("%20%u0020") == "  ")
  }

  @Test("Utils.unescape - An invalid escape sequence should remain unchanged")
  func testUnescapeInvalidEscapeSequence() async throws {
    #expect(Utils.unescape("abc%g") == "abc%g")
  }

  @Test("Utils.unescape - An invalid Unicode escape sequence should remain unchanged")
  func testUnescapeInvalidUnicodeEscape() async throws {
    #expect(Utils.unescape("%uZZZZ") == "%uZZZZ")
    #expect(Utils.unescape("%u12") == "%u12")
    #expect(Utils.unescape("abc%") == "abc%")
  }

  @Test("Utils.unescape - huge string")
  func testUnescapeHugeString() async throws {
    let hugeString = String(repeating: "%E4%F6%FC", count: 1_000_000)
    let expectedString = String(repeating: "äöü", count: 1_000_000)
    #expect(Utils.unescape(hugeString) == expectedString)
  }

  @Test("Utils.unescape - leaves trailing '%' literal when incomplete escape")
  func testUnescapeTrailingPercent() async throws {
    #expect(Utils.unescape("%") == "%")
  }

  @Test("Utils.unescape - leaves incomplete %uXXXX literal")
  func testUnescapeIncompleteUnicode() async throws {
    #expect(Utils.unescape("%u12") == "%u12")
  }

  @Test("Utils.unescape - handles bad hex after %")
  func testUnescapeBadHex() async throws {
    #expect(Utils.unescape("%GZ") == "%GZ")
  }

  // MARK: - Utils.interpretNumericEntities tests

  @Test("Utils.interpretNumericEntities - returns input unchanged when there are no entities")
  func testInterpretNumericEntitiesNoEntities() async throws {
    #expect(Utils.interpretNumericEntities("hello world") == "hello world")
    #expect(Utils.interpretNumericEntities("100% sure") == "100% sure")
  }

  @Test("Utils.interpretNumericEntities - decodes a single decimal entity")
  func testInterpretNumericEntitiesSingleDecimal() async throws {
    #expect(Utils.interpretNumericEntities("A = &#65;") == "A = A")
    #expect(Utils.interpretNumericEntities("&#48;&#49;&#50;") == "012")
  }

  @Test("Utils.interpretNumericEntities - decodes multiple entities in a sentence")
  func testInterpretNumericEntitiesMultipleEntities() async throws {
    let input = "Hello &#87;&#111;&#114;&#108;&#100;!"
    let expected = "Hello World!"
    #expect(Utils.interpretNumericEntities(input) == expected)
  }

  @Test(
    "Utils.interpretNumericEntities - decodes surrogate pair represented as two decimal entities (emoji)"
  )
  func testInterpretNumericEntitiesSurrogatePairEmoji() async throws {
    // U+1F4A9 (💩) as surrogate halves: 55357 (0xD83D), 56489 (0xDCA9)
    #expect(Utils.interpretNumericEntities("&#55357;&#56489;") == "💩")
  }

  @Test("Utils.interpretNumericEntities - entities can appear at string boundaries")
  func testInterpretNumericEntitiesStringBoundaries() async throws {
    #expect(Utils.interpretNumericEntities("&#65;BC") == "ABC")
    #expect(Utils.interpretNumericEntities("ABC&#33;") == "ABC!")
    #expect(Utils.interpretNumericEntities("&#65;") == "A")
  }

  @Test("Utils.interpretNumericEntities - mixes literals and entities")
  func testInterpretNumericEntitiesMixedLiteralsEntities() async throws {
    // '=' is 61
    #expect(Utils.interpretNumericEntities("x&#61;y") == "x=y")
    #expect(Utils.interpretNumericEntities("x=&#61;y") == "x==y")
  }

  @Test("Utils.interpretNumericEntities - malformed or unsupported patterns remain unchanged")
  func testInterpretNumericEntitiesMalformedPatternsUnchanged() async throws {
    // No digits
    #expect(Utils.interpretNumericEntities("&#;") == "&#;")
    // Missing terminating semicolon
    #expect(Utils.interpretNumericEntities("&#12") == "&#12")
    // Space inside
    #expect(Utils.interpretNumericEntities("&# 12;") == "&# 12;")
    // Negative / non-digit after '#'
    #expect(Utils.interpretNumericEntities("&#-12;") == "&#-12;")
    // Mixed garbage
    #expect(Utils.interpretNumericEntities("&#+;") == "&#+;")
  }

  @Test("Utils.interpretNumericEntities - out-of-range code points decode to U+FFFD (qs 6.17.2)")
  func testInterpretNumericEntitiesOutOfRangeReplaced() async throws {
    // Max valid is 0x10FFFF (1114111). One above is not a code point, so it becomes U+FFFD,
    // as in Node qs 6.17.2 and HTML (it was kept literal before).
    #expect(Utils.interpretNumericEntities("&#1114112;") == "\u{FFFD}")
  }

  @Test("Utils.interpretNumericEntities - hex form basic cases (lower/upper X and hex digits)")
  func testInterpretNumericEntitiesHexBasicCases() async throws {
    // lower/upper X supported
    #expect(Utils.interpretNumericEntities("&#x41;") == "A")
    #expect(Utils.interpretNumericEntities("&#X41;") == "A")
    // sequence of hex entities
    #expect(Utils.interpretNumericEntities("&#x41;&#x42;&#x43;") == "ABC")
    // lowercase hex digits
    #expect(Utils.interpretNumericEntities("&#x4a;") == "J")  // 0x4A = 'J'
  }

  @Test("Utils.interpretNumericEntities - hex form handles supplementary planes and surrogate halves")
  func testInterpretNumericEntitiesHexSupplementary() async throws {
    // Single hex entity in supplementary plane
    #expect(Utils.interpretNumericEntities("&#x1F4A9;") == "💩")
    #expect(Utils.interpretNumericEntities("&#x1F600;") == "😀")
    // Surrogate halves expressed in hex pair up
    #expect(Utils.interpretNumericEntities("&#xD83D;&#xDCA9;") == "💩")
    #expect(Utils.interpretNumericEntities("&#xD83D;&#xDE00;") == "😀")
  }

  @Test("Utils.interpretNumericEntities - hex boundaries; invalid syntax stays literal")
  func testInterpretNumericEntitiesHexBoundariesAndInvalid() async throws {
    // Highest valid scalar decodes
    let maxScalar = String(UnicodeScalar(0x10FFFF)!)
    #expect(Utils.interpretNumericEntities("&#x10FFFF;") == maxScalar)
    // One past max is not a code point: U+FFFD (qs 6.17.2)
    #expect(Utils.interpretNumericEntities("&#x110000;") == "\u{FFFD}")
    // Missing digits and bad hex stay literal
    #expect(Utils.interpretNumericEntities("&#x;") == "&#x;")
    #expect(Utils.interpretNumericEntities("&#xZZ;") == "&#xZZ;")
  }

  @Test("Utils.interpretNumericEntities - hex entities in context")
  func testInterpretNumericEntitiesHexInContext() async throws {
    // '=' is 0x3D
    #expect(Utils.interpretNumericEntities("x&#x3D;y") == "x=y")
    // mixed case and multiple
    #expect(Utils.interpretNumericEntities("&#x65;&#88;&#x63;") == "eXc")
    // boundaries
    #expect(Utils.interpretNumericEntities("&#x41;BC") == "ABC")
    #expect(Utils.interpretNumericEntities("ABC&#x21;") == "ABC!")
  }

  @Test("Utils.interpretNumericEntities - mixed base surrogate halves")
  func testInterpretNumericEntitiesMixedSurrogates() async throws {
    // High surrogate decimal, low surrogate hex
    #expect(Utils.interpretNumericEntities("&#55357;&#xDCA9;") == "💩")
    // High surrogate hex, low surrogate decimal
    #expect(Utils.interpretNumericEntities("&#xD83D;&#56489;") == "💩")
  }

  // MARK: - Utils.apply tests

  @Test("Utils.apply - apply on scalar and list")
  func testApplyScalarAndList() async throws {
    let scalarResult = Utils.apply(3) { (x: Int) in x * 2 } as? Int
    #expect(scalarResult == 6)

    let listResult = Utils.apply([1, 2]) { (x: Int) in x + 1 } as? [Int]
    #expect(listResult == [2, 3])
  }

  // MARK: - Utils.isNonNullishPrimitive and isEmpty tests

  @Test(
    "Utils.isNonNullishPrimitive - treats URL as primitive, honors skipNulls for empty string"
  )
  func testIsNonNullishPrimitiveUrlAndEmptyString() async throws {
    #expect(Utils.isNonNullishPrimitive(URL(string: "https://example.com")!) == true)
    #expect(Utils.isNonNullishPrimitive(URL(string: "https://example.com")!, skipNulls: true) == true)
    #expect(Utils.isNonNullishPrimitive("", skipNulls: true) == false)
  }

  @Test("Utils.isNonNullishPrimitive - generic arrays and dictionaries are not primitives")
  func testIsNonNullishPrimitive_GenericContainersFallback() async throws {
    let intArray = [1, 2, 3]
    let intDict = [1: "one", 2: "two"]

    #expect(Utils.isNonNullishPrimitive(intArray) == false)
    #expect(Utils.isNonNullishPrimitive(intDict) == false)
    // Repeat to exercise cached lookup path.
    #expect(Utils.isNonNullishPrimitive(intArray) == false)
    #expect(Utils.isNonNullishPrimitive(intDict) == false)
  }

  @Test("Utils.isEmpty - empty collections and maps")
  func testIsEmptyCollectionsAndMaps() async throws {
    let emptyDict: [String: Any?] = [:]
    let emptyOrderedStrings: OrderedDictionary<String, Any> = [:]
    var emptyOrderedHashable: OrderedDictionary<AnyHashable, Any> = [:]
    #expect(Utils.isEmpty(nil as Any?) == true)
    #expect(Utils.isEmpty(emptyDict) == true)
    #expect(Utils.isEmpty(emptyOrderedStrings) == true)
    #expect(Utils.isEmpty(emptyOrderedHashable) == true)
    emptyOrderedHashable[AnyHashable("filled")] = 1
    #expect(Utils.isEmpty(emptyOrderedHashable) == false)

    let dict: [AnyHashable: Any] = [1: "value"]
    #expect(Utils.isEmpty(dict) == false)
  }

  @Test("Utils.decode - decodes ISO-8859-1 percent bytes via regex branch")
  func testDecodeIsoLatin1RegexPath() async throws {
    let input = "%E4%F6%FC+encoded"
    let decoded = Utils.decode(input, charset: .isoLatin1)
    #expect(decoded == "äöü encoded")
  }

  @Test("Utils.apply returns nil when the value cannot be cast to generic type")
  func utils_apply_typeMismatchReturnsNil() {
    let transformed = Utils.apply("not-an-int") { (value: Int) -> Int in value * 2 }
    #expect(transformed == nil)
  }
}
