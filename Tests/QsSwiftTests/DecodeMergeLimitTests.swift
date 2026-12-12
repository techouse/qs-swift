import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `listLimit` checks inside the decode merge, at parity with Node `qs` 6.17.x.
struct DecodeMergeLimitTests {
  // MARK: - qs 6.17.1: count present elements, not holes

  @Test("counts the elements of a sparse indexed list on merge, not its holes")
  func sparseListCountsElements() throws {
    let strict = DecodeOptions(throwOnLimitExceeded: true)
    #expect(deepEqual(try Qs.decode("a[]=new&a[19]=19&a[0]=0"), ["a": ["new", "19", "0"]]))
    #expect(
      deepEqual(try Qs.decode("a[]=new&a[19]=19&a[0]=0", options: strict), ["a": ["new", "19", "0"]])
    )
    #expect(deepEqual(try Qs.decode("a[0]=w&a[19]=x&a[]=y"), ["a": ["w", "x", "y"]]))
    #expect(deepEqual(try Qs.decode("a[19]=x&a=y"), ["a": ["x", "y"]]))
    #expect(deepEqual(try Qs.decode("a[19]=x&a=y", options: strict), ["a": ["x", "y"]]))
  }

  @Test("more present elements than listLimit still overflow when the list has holes")
  func sparseListStillOverflows() throws {
    #expect(
      deepEqual(
        try Qs.decode("a[1]=x&a[]=y&a[]=z", options: .init(listLimit: 2)),
        ["a": ["0": "y", "1": "x", "2": "z"]]
      )
    )
    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      try Qs.decode("a[1]=x&a[]=y&a[]=z", options: .init(listLimit: 2, throwOnLimitExceeded: true))
    }
  }
}
