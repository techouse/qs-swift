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

  @Test("a literal ]= still ends the key wherever it is")
  func literalBracketEquals() throws {
    #expect(deepEqual(try Qs.decode("a=%5Bx]=1"), ["a=": ["x": "1"]]))
    #expect(deepEqual(try Qs.decode("a=b]=c"), ["a=b]": "c"]))
  }
}
