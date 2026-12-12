import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Merge semantics changed in Node `qs` 6.17.2 (items 2–6, 8, 9 and 19 of the sync brief).
struct DecodeOverflowMergeTests {
  // MARK: - item 2 (#670): lists merged into an overflowed list are appended

  @Test("a [] value after plain duplicates that overflowed is appended, not merged into index 0")
  func appendIntoOverflow() throws {
    #expect(
      deepEqual(try Qs.decode("a=x&a=y&a[]=z", options: .init(listLimit: 1)), ["a": ["0": "x", "1": "y", "2": "z"]])
    )
    let query = (0..<21).map { "a=v\($0)" }.joined(separator: "&") + "&a[]=z"
    let decoded = try #require(try Qs.decode(query)["a"] as? [String: Any])
    #expect(decoded.count == 22)
    #expect(decoded["20"] as? String == "v20")
    #expect(decoded["21"] as? String == "z")
  }

  @Test("a plain value goes after the highest index an overflowed map holds")
  func plainValueAfterHighestIndex() throws {
    #expect(
      deepEqual(
        try Qs.decode("a[x]=v0&a[25]=v1&a[30]=v2&a=v3"),
        ["a": ["25": "v1", "30": "v2", "31": "v3", "x": "v0"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a[x]=v0&a[25]=v1&a[40x]=v2&a=v3"),
        ["a": ["25": "v1", "26": "v3", "x": "v0", "40x": "v2"]]
      )
    )
  }

  // MARK: - item 3: an index past listLimit keeps its key when a plain value comes first

  @Test("a plain value before an index past listLimit keeps the index as the key")
  func indexKeptAfterPlainValue() throws {
    #expect(deepEqual(try Qs.decode("m=x&m[20]=y"), ["m": ["0": "x", "20": "y"]]))
    #expect(deepEqual(try Qs.decode("m=x&m[20]=y&m[21]=z"), ["m": ["0": "x", "20": "y", "21": "z"]]))
    #expect(deepEqual(try Qs.decode("a=x&a[1]=y", options: .init(listLimit: 1)), ["a": ["0": "x", "1": "y"]]))
  }

  // MARK: - item 4: an oversized comma group appended to an existing value is flattened

  @Test("an oversized comma group appended after a value is flattened")
  func oversizedCommaGroupFlattened() throws {
    let comma = DecodeOptions(comma: true)
    #expect(
      deepEqual(
        try Qs.decode("a=x&a=y,z,w", options: comma.copy(listLimit: 2)),
        ["a": ["0": "x", "1": "y", "2": "z", "3": "w"]]
      )
    )
    #expect(
      deepEqual(try Qs.decode("a=x&a=y,z", options: comma.copy(listLimit: 1)), ["a": ["0": "x", "1": "y", "2": "z"]])
    )
    #expect(
      deepEqual(
        try Qs.decode("a=x&a=y&a=1,2,3,4", options: comma.copy(listLimit: 3)),
        ["a": ["0": "x", "1": "y", "2": "1", "3": "2", "4": "3", "5": "4"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a=x&a=y,z,w&a=v", options: comma.copy(listLimit: 2)),
        ["a": ["0": "x", "1": "y", "2": "z", "3": "w", "4": "v"]]
      )
    )
  }

  // MARK: - item 5: object input comma split past listLimit

  @Test("object-input comma values overflow past listLimit like string input")
  func objectInputCommaOverflow() throws {
    let comma = DecodeOptions(comma: true)
    #expect(deepEqual(try Qs.decode(["a": "y,z"], options: comma.copy(listLimit: 0)), ["a": ["0": "y", "1": "z"]]))
    #expect(
      deepEqual(
        try Qs.decode(["a": "y,z,w"], options: comma.copy(listLimit: 2)),
        ["a": ["0": "y", "1": "z", "2": "w"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode(["a[b]": "y,z,w"], options: comma.copy(listLimit: 2)),
        ["a": ["b": ["0": "y", "1": "z", "2": "w"]]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode(["a[0]": "y,z,w"], options: comma.copy(listLimit: 2)),
        ["a": [["0": "y", "1": "z", "2": "w"]]]
      )
    )
    // A list that is already a list in the input is not a comma split.
    #expect(
      deepEqual(try Qs.decode(["a": ["y", "z", "w"]], options: comma.copy(listLimit: 2)), ["a": ["y", "z", "w"]])
    )
  }

  // MARK: - item 6: a strictMerge conflict that starts with the scalar

  @Test("a conflict that starts with the scalar also appends later conflicts")
  func conflictStartingWithScalar() throws {
    #expect(
      deepEqual(try Qs.decode("a=x&a[b]=1&a[c]=2&[a]=y"), ["a": ["0": "x", "1": ["b": "1"], "2": "y", "c": "2"]])
    )
    #expect(
      deepEqual(
        try Qs.decode("a=x&a[b]=1&a[2]=keep&a[c]=2&[a]=y"),
        ["a": ["0": "x", "1": ["b": "1"], "2": "keep", "3": "y", "c": "2"]]
      )
    )
    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      try Qs.decode("a=x&a[b]=1&a[c]=2&[a]=y", options: .init(listLimit: 2, throwOnLimitExceeded: true))
    }
  }

  // MARK: - item 8 (#651): a falsy value colliding with an object is kept

  @Test("an empty value is kept when it collides with an object")
  func emptyValueCollidingWithObject() throws {
    #expect(deepEqual(try Qs.decode("m[a]=1&m="), ["m": [["a": "1"], ""]]))
    #expect(deepEqual(try Qs.decode("m=&m[a]=1"), ["m": ["", ["a": "1"]]]))
    #expect(deepEqual(try Qs.decode("a[b][c]=1&a[b]="), ["a": ["b": [["c": "1"], ""]]]))
    #expect(deepEqual(try Qs.decode("a[a]=x&a.a=", options: .init(allowDots: true)), ["a": ["a": ["x", ""]]]))
    let null = try #require(
      try Qs.decode("m[a]=1&m", options: .init(strictNullHandling: true))["m"] as? [Any]
    )
    #expect(null.count == 2)
    #expect(null.last is NSNull)
  }

  // MARK: - item 9 (#649): sparse elements after a scalar

  @Test("counts sparse elements when an indexed list follows a scalar")
  func sparseAfterScalar() throws {
    #expect(deepEqual(try Qs.decode("a=y&a[19]=x"), ["a": ["y", "x"]]))
    #expect(deepEqual(try Qs.decode("a=y&a[19]=x", options: .init(throwOnLimitExceeded: true)), ["a": ["y", "x"]]))
    #expect(deepEqual(try Qs.decode("a=y&a[1]=x", options: .init(listLimit: 2)), ["a": ["y", "x"]]))
    #expect(
      deepEqual(
        try Qs.decode(["a": "y", "a[1]": "x"], options: .init(listLimit: 2, throwOnLimitExceeded: true)),
        ["a": ["y", "x"]]
      )
    )
  }

  // MARK: - item 19: an opaque value sharing a key with a bracket key

  @Test("object input: a Date that shares a key with a bracket key is a value")
  func opaqueValues() throws {
    let date = Date(timeIntervalSince1970: 0)
    let first = try #require(try Qs.decode(["b": date, "b[c]": "x"])["b"] as? [Any])
    #expect(first.count == 2)
    #expect(first.first as? Date == date)
    #expect((first.last as? [String: Any])?["c"] as? String == "x")

    let appended = try #require(try Qs.decode(["b": date, "b[]": "y"])["b"] as? [Any])
    #expect(appended.count == 2)
    #expect(appended.first as? Date == date)
    #expect(appended.last as? String == "y")

    let url = try #require(URL(string: "https://example.com"))
    let lenient = try #require(
      try Qs.decode(["b[c]": "x", "b": url], options: .init(strictMerge: false))["b"] as? [Any]
    )
    #expect(lenient.count == 2)
    #expect(lenient.last as? URL == url)
  }

  // MARK: - historical: `a[]` with strictNullHandling and allowEmptyLists

  @Test("a[] with no value is an empty list under strictNullHandling and allowEmptyLists")
  func emptyListUnderStrictNull() throws {
    let options = DecodeOptions(allowEmptyLists: true, strictNullHandling: true)
    #expect(deepEqual(try Qs.decode("testEmptyArray[]", options: options), ["testEmptyArray": [Any]()]))
    let withValue = try #require(try Qs.decode("a[]=", options: options)["a"] as? [Any])
    #expect(withValue.isEmpty)
  }
}
