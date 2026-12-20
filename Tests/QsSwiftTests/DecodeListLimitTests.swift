import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `listLimit` parity with Node `qs` 6.17.x (`arrayLimit` there).
struct DecodeListLimitTests {
  private func decoded(_ input: Any, _ options: DecodeOptions) throws -> [String: Any] {
    try Qs.decode(input, options: options)
  }

  // MARK: - qs 6.17.0 #627: zero and negative limits

  @Test("zero and negative listLimit allow non-list values when throwing", arguments: [0, -1])
  func zeroAndNegativeLimitAllowScalars(limit: Int) throws {
    let strict = DecodeOptions(listLimit: limit, throwOnLimitExceeded: true)

    #expect(deepEqual(try decoded("a=b&c[d]=e", strict), ["a": "b", "c": ["d": "e"]]))
    #expect(
      deepEqual(
        try decoded("a=b", DecodeOptions(listLimit: limit, comma: true, throwOnLimitExceeded: true)),
        ["a": "b"]
      )
    )
    #expect(deepEqual(try decoded(["a": "b", "c[d]": "e"], strict), ["a": "b", "c": ["d": "e"]]))
    #expect(deepEqual(try decoded(["a": [Any]()], strict), ["a": [Any]()]))
    #expect(
      deepEqual(
        try decoded("a=b&a=c", DecodeOptions(listLimit: limit, duplicates: .last, throwOnLimitExceeded: true)),
        ["a": "c"]
      )
    )
    #expect(
      deepEqual(
        try decoded("a=b&a=c", DecodeOptions(listLimit: limit, duplicates: .first, throwOnLimitExceeded: true)),
        ["a": "b"]
      )
    )
    #expect(
      deepEqual(
        try decoded("a[]=", DecodeOptions(allowEmptyLists: true, listLimit: limit, throwOnLimitExceeded: true)),
        ["a": [Any]()]
      )
    )
    #expect(deepEqual(try decoded(["a": ["b"]], strict), ["a": ["b"]]))
    #expect(deepEqual(try decoded(["a[b]": ["x"]], strict), ["a": ["b": ["x"]]]))
    #expect(
      deepEqual(
        try decoded("a.b=c", DecodeOptions(allowDots: true, listLimit: limit, throwOnLimitExceeded: true)),
        ["a": ["b": "c"]]
      )
    )
    #expect(
      deepEqual(
        try decoded("a[]=b", DecodeOptions(listLimit: limit, parseLists: false, throwOnLimitExceeded: true)),
        ["a": ["0": "b"]]
      )
    )
  }

  @Test("zero and negative listLimit still reject building a list", arguments: [0, -1])
  func zeroAndNegativeLimitRejectLists(limit: Int) {
    let strict = DecodeOptions(listLimit: limit, throwOnLimitExceeded: true)
    for query in ["a[]=b", "a[0]=b", "a=b&a=c", "a[]="] {
      #expect(throws: DecodeError.listLimitExceeded(limit: limit), Comment(rawValue: query)) {
        _ = try Qs.decode(query, options: strict)
      }
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: limit)) {
      _ = try Qs.decode(["a[]": "b"], options: strict)
    }

    let comma = DecodeOptions(listLimit: limit, comma: true, throwOnLimitExceeded: true)
    for query in ["a=b,c", "a[]=b,c", "a[0]=b,c"] {
      #expect(throws: DecodeError.listLimitExceeded(limit: limit), Comment(rawValue: query)) {
        _ = try Qs.decode(query, options: comma)
      }
    }
  }

  @Test("zero and negative listLimit turn lists into indexed maps", arguments: [0, -1])
  func zeroAndNegativeLimitSoftOverflow(limit: Int) throws {
    let soft = DecodeOptions(listLimit: limit)
    #expect(deepEqual(try decoded("a=b&c[d]=e", soft), ["a": "b", "c": ["d": "e"]]))
    #expect(deepEqual(try decoded("a[]=b", soft), ["a": ["0": "b"]]))
    #expect(deepEqual(try decoded("a[]=b&a[]=c", soft), ["a": ["0": "b", "1": "c"]]))
    #expect(deepEqual(try decoded("a[0]=b", soft), ["a": ["0": "b"]]))
    #expect(deepEqual(try decoded("a=b&a=c", soft), ["a": ["0": "b", "1": "c"]]))
    #expect(deepEqual(try decoded("a[]=", soft), ["a": ["0": ""]]))
    #expect(
      deepEqual(try decoded("a[]=", DecodeOptions(allowEmptyLists: true, listLimit: limit)), ["a": [Any]()])
    )
    #expect(deepEqual(try decoded(["a[]": "b"], soft), ["a": ["0": "b"]]))
    #expect(deepEqual(try decoded(["a": ["b"]], soft), ["a": ["b"]]))

    let comma = DecodeOptions(listLimit: limit, comma: true)
    #expect(deepEqual(try decoded("a=b", comma), ["a": "b"]))
    #expect(deepEqual(try decoded("a=b,c", comma), ["a": ["0": "b", "1": "c"]]))
    #expect(deepEqual(try decoded("a[]=b,c", comma), ["a": ["0": ["b", "c"]]]))
    #expect(deepEqual(try decoded("a[0]=b,c", comma), ["a": ["0": ["0": "b", "1": "c"]]]))
  }

  // MARK: - qs 6.17.0: duplicates that discard or replace a comma list

  @Test("a full comma list kept or replaced by duplicates does not count toward the limit")
  func discardedCommaListDoesNotCount() throws {
    let first = DecodeOptions(listLimit: 2, comma: true, duplicates: .first, throwOnLimitExceeded: true)
    #expect(deepEqual(try decoded("a=x,y&a=z", first), ["a": ["x", "y"]]))

    let last = DecodeOptions(listLimit: 2, comma: true, duplicates: .last, throwOnLimitExceeded: true)
    #expect(deepEqual(try decoded("a=x,y&a=z", last), ["a": "z"]))

    let combine = DecodeOptions(listLimit: 2, comma: true, throwOnLimitExceeded: true)
    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      _ = try Qs.decode("a=x,y&a=z", options: combine)
    }
  }

  // MARK: - Structured decode numeric-root currentListLength

  @Test("structured numeric-root [] checks list length and UTF-16 string length, ignoring non-canonical roots")
  func structuredNumericRootCurrentListLength() throws {
    for parseLists in [true, false] {
      let limit1 = DecodeOptions(listLimit: 1, parseLists: parseLists, throwOnLimitExceeded: true)
      #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
        _ = try Qs.decode(["0[]": ["ab"]], options: limit1)
      }

      let limit2 = DecodeOptions(listLimit: 2, parseLists: parseLists, throwOnLimitExceeded: true)
      #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
        _ = try Qs.decode(["0[]": ["😀"]], options: limit2)
      }
    }

    let strict1 = DecodeOptions(listLimit: 1, throwOnLimitExceeded: true)
    #expect(deepEqual(try decoded(["00[]": [["a", "b"]]], strict1), ["00": [["a", "b"]]]))
    #expect(deepEqual(try decoded(["+0[]": [["a", "b"]]], strict1), ["+0": [["a", "b"]]]))
    // Decision D10: map-owned "length" keys are not duck-typed array lengths.
    #expect(deepEqual(try decoded(["0[]": [["length": 1]]], strict1), ["0": [["length": 1]]]))
  }
}
