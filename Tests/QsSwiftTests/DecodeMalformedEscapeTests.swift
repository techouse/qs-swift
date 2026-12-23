import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Text with an escape that cannot be decoded (`%zz`, or `%ff` in UTF-8) stays as it is, apart from
/// what qs replaces before it decodes. Expected values from Node qs 6.17.2.
struct DecodeMalformedEscapeTests {
  @Test("%5B and %5D are brackets next to a malformed escape")
  func brackets() throws {
    #expect(deepEqual(try Qs.decode("a%5Bb%zz%5D=1"), ["a": ["b%zz": "1"]]))
    #expect(deepEqual(try Qs.decode("a%5bb%ff%5d=1"), ["a": ["b%ff": "1"]]))
    #expect(deepEqual(try Qs.decode("a%5B%5D%zz=1"), ["a": ["1"]]))
    #expect(deepEqual(try Qs.decode("%zz%5B%5D=1&%zz=2"), ["%zz": ["1", "2"]]))
    #expect(deepEqual(try Qs.decode("%zz%5B%5D"), ["%zz": [""]]))
    #expect(deepEqual(try Qs.decode("a=%5Dx%zz"), ["a": "]x%zz"]))
    #expect(deepEqual(try Qs.decode("a%5Bb%5D=%5b%ff"), ["a": ["b": "[%ff"]]))
    #expect(deepEqual(try Qs.decode("a=x%5B,%zz%5D", options: .init(comma: true)), ["a": ["x[", "%zz]"]]))
    #expect(
      deepEqual(try Qs.decode("a.b%zz%5Bc%5D=1", options: .init(allowDots: true)), ["a": ["b%zz": ["c": "1"]]])
    )
  }

  @Test("%5B right after a % is a bracket")
  func percentBeforeBracket() throws {
    #expect(deepEqual(try Qs.decode("a%%5Bb%5D=1"), ["a%": ["b": "1"]]))
  }

  @Test("+ is a space next to a malformed escape")
  func plus() throws {
    #expect(deepEqual(try Qs.decode("a+b%zz=c+%ff"), ["a b%zz": "c %ff"]))
    #expect(deepEqual(try Qs.decode("a[b+%zz]=+,%zz+", options: .init(comma: true)), ["a": ["b %zz": [" ", "%zz "]]]))
  }

  @Test("other escapes stay next to a malformed one")
  func otherEscapes() throws {
    #expect(deepEqual(try Qs.decode("a%41%zz=%42%zz%255B"), ["a%41%zz": "%42%zz%255B"]))
    // In ISO-8859-1 each escape is decoded on its own.
    #expect(
      deepEqual(try Qs.decode("a%5Bb%zz%5D=%41%zz", options: .init(charset: .isoLatin1)), ["a": ["b%zz": "A%zz"]])
    )
  }
}
