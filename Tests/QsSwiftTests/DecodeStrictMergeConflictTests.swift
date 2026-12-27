import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Repeated `strictMerge` conflicts at one path, at parity with Node `qs` 6.17.1
/// (72e998d2, fc373c91).
struct DecodeStrictMergeConflictTests {
  private let strict = DecodeOptions(strictMerge: true)

  private func map(_ pairs: KeyValuePairs<String, Any>) -> DecodeMap {
    let map = DecodeMap()
    for (key, value) in pairs { map.set(value, for: key) }
    return map
  }

  /// The plain value of a merge result. This consumes the decode nodes it converts.
  private func finalized(_ value: Any) -> Any {
    let root = DecodeMap()
    root.set(value, for: "v")
    return DecodeFinalizer.finalize(root, allowSparseLists: false)["v"] as Any
  }

  private func depth(_ value: Any) -> Int {
    if let dict = value as? [String: Any] {
      return 1 + (dict.values.map(depth).max() ?? 0)
    }
    if let list = value as? [Any] {
      return 1 + (list.map(depth).max() ?? 0)
    }
    return 0
  }

  // MARK: - merge

  @Test("repeated conflicts append instead of nesting a new wrapper")
  func repeatedConflictsAppend() throws {
    // The finalizer consumes the nodes it converts, so each step rebuilds the chain.
    func merged(steps: Int) throws -> Any {
      var value = try DecodeMerge.merge(map(["foo": "bar"]), "baz", options: strict)
      let sources: [() -> Any] = [{ self.map(["qux": "quux"]) }, { "corge" }, { "grault" }]
      for source in sources.prefix(steps) {
        value = try DecodeMerge.merge(value, source(), options: strict)
      }
      return finalized(value)
    }

    #expect(deepEqual(try merged(steps: 0), [["foo": "bar"], "baz"]))
    #expect(deepEqual(try merged(steps: 1), ["0": ["foo": "bar"], "1": "baz", "qux": "quux"]))
    #expect(
      deepEqual(try merged(steps: 2), ["0": ["foo": "bar"], "1": "baz", "2": "corge", "qux": "quux"])
    )
    #expect(
      deepEqual(
        try merged(steps: 3),
        ["0": ["foo": "bar"], "1": "baz", "2": "corge", "3": "grault", "qux": "quux"]
      )
    )
  }

  @Test("a map with numeric keys that no conflict built is still wrapped")
  func unmarkedMapIsWrapped() throws {
    let merged = try DecodeMerge.merge(map(["0": "a", "1": "b"]), "c", options: strict)
    #expect(deepEqual(finalized(merged), [["0": "a", "1": "b"], "c"]))
  }

  @Test("an appended conflict honours listLimit with throwOnLimitExceeded")
  func appendedConflictHonoursLimit() throws {
    func appendConflict(_ options: DecodeOptions) throws -> Any {
      let wrapped = try DecodeMerge.merge(map(["foo": "bar"]), "baz", options: strict)
      let container = try DecodeMerge.merge(wrapped, map(["qux": "quux"]), options: strict)
      return try DecodeMerge.merge(container, "corge", options: options)
    }
    let expected: [String: Any] = ["0": ["foo": "bar"], "1": "baz", "2": "corge", "qux": "quux"]

    #expect(throws: DecodeError.listLimitExceeded(limit: 1)) {
      try appendConflict(.init(listLimit: 1, strictMerge: true, throwOnLimitExceeded: true))
    }
    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      try appendConflict(.init(listLimit: 2, strictMerge: true, throwOnLimitExceeded: true))
    }
    #expect(
      deepEqual(
        finalized(try appendConflict(.init(listLimit: 3, strictMerge: true, throwOnLimitExceeded: true))),
        expected
      )
    )
    // Without throwOnLimitExceeded the container is already a map, so it keeps appending.
    #expect(deepEqual(finalized(try appendConflict(.init(listLimit: 1, strictMerge: true))), expected))
  }

  @Test("a conflict appends after numeric keys already in its container")
  func conflictAppendsAfterExistingIndices() throws {
    let container = try DecodeMerge.merge(
      try DecodeMerge.merge(map(["foo": "bar"]), "baz", options: strict),
      map(["qux": "quux"]),
      options: strict
    )
    let withIndex = try DecodeMerge.merge(container, map(["2": "keep"]), options: strict)
    #expect(
      deepEqual(
        finalized(try DecodeMerge.merge(withIndex, "corge", options: strict)),
        ["0": ["foo": "bar"], "1": "baz", "2": "keep", "3": "corge", "qux": "quux"]
      )
    )

    func extendedContainer() throws -> Any {
      try DecodeMerge.merge(
        try DecodeMerge.merge(map(["foo": "bar"]), "baz", options: strict),
        DecodeList(index: 2, value: "keep"),
        options: strict
      )
    }
    #expect(deepEqual(finalized(try extendedContainer()), [["foo": "bar"], "baz", "keep"]))
    let extended = try extendedContainer()
    let converted = try DecodeMerge.merge(extended, map(["qux": "quux"]), options: strict)
    #expect(
      deepEqual(
        finalized(try DecodeMerge.merge(converted, "corge", options: strict)),
        ["0": ["foo": "bar"], "1": "baz", "2": "keep", "3": "corge", "qux": "quux"]
      )
    )
  }

  // MARK: - decode

  @Test("conflicts do not overwrite indexed values already at that path")
  func decodeKeepsIndexedValues() throws {
    let expected: [String: Any] = ["a": ["0": ["z": "o"], "1": "p", "2": "keep", "3": "r", "y": "q"]]
    #expect(deepEqual(try Qs.decode("a[z]=o&a=p&a[y]=q&a[2]=keep&[a]=r"), expected))
    #expect(deepEqual(try Qs.decode("a[z]=o&a=p&a[2]=keep&a[y]=q&[a]=r"), expected))
  }

  @Test("listLimit applies when a conflict appends to its container")
  func decodeAppendHonoursLimit() throws {
    let aliased = "a[z]=o&a=p&a[y]=q&[a]=r"
    let expected: [String: Any] = ["a": ["0": ["z": "o"], "1": "p", "2": "r", "y": "q"]]
    #expect(throws: DecodeError.listLimitExceeded(limit: 2)) {
      try Qs.decode(aliased, options: .init(listLimit: 2, throwOnLimitExceeded: true))
    }
    #expect(
      deepEqual(try Qs.decode(aliased, options: .init(listLimit: 3, throwOnLimitExceeded: true)), expected)
    )
    #expect(deepEqual(try Qs.decode(aliased, options: .init(listLimit: 2)), expected))
  }

  @Test("conflicts do not overwrite values once the container overflows")
  func decodeConflictAfterOverflow() throws {
    #expect(
      deepEqual(
        try Qs.decode(
          "a[z]=v0&a=v1&a[y]=v2&[a]=v3&[a]x=v4&a[2]=v5&[a]x1=v6",
          options: .init(listLimit: 2)
        ),
        ["a": ["0": ["z": "v0"], "1": "v1", "2": ["v3", "v5"], "3": "v4", "4": "v6", "y": "v2"]]
      )
    )
  }

  @Test("output depth stays constant however many conflicts one path has", arguments: [10, 100, 1000])
  func decodeDepthIsBounded(count: Int) throws {
    // "a[b]tN" keys all resolve to "a[b]", so each pair is one more object/scalar conflict.
    let query = (0..<count).map { "a[b][c\($0)]=x&a[b]t\($0)=p\($0)" }.joined(separator: "&")
    let decoded = try Qs.decode(
      query,
      options: .init(listLimit: 1_000_000, parameterLimit: 1_000_000)
    )
    #expect(depth(decoded) == 4)
    let b = try #require((decoded["a"] as? [String: Any])?["b"] as? [String: Any])
    #expect(b.count == 2 * count)
    #expect(b[String(count)] as? String == "p\(count - 1)")
  }
}
