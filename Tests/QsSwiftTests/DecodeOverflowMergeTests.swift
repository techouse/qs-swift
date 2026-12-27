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

  @Test("containers at the same index past listLimit merge instead of being appended")
  func containersAtSameOverflowIndexMerge() throws {
    // `mergeIntoOverflow`: two objects at a taken index merge, at any depth; only a non-object
    // goes after the highest index. Expected values from Node qs 6.17.2.
    #expect(deepEqual(try Qs.decode("a[25][x]=1&a[25][y]=2"), ["a": ["25": ["x": "1", "y": "2"]]]))
    #expect(
      deepEqual(
        try Qs.decode("a[25][x]=1&a[25][y]=2&a[25]=3"),
        ["a": ["25": ["x": "1", "y": "2"], "26": "3"]]
      )
    )
    #expect(deepEqual(try Qs.decode("a[25][x][0]=1&a[25][x][1]=2"), ["a": ["25": ["x": ["1", "2"]]]]))
  }

  @Test("an opaque value at a taken index past listLimit is paired with the value there")
  func opaqueValueAtTakenOverflowIndex() throws {
    // A Date is an object in `qs`, so it merges with the object already at index 25 (a
    // `strictMerge` pair) rather than being appended at 26. Expected values from Node qs 6.17.2.
    let date = Date(timeIntervalSince1970: 0)
    let options = DecodeOptions(decoder: { value, charset, kind in
      if kind == .value, value == "D" { return date }
      return Utils.decode(value, charset: charset ?? .utf8)
    })
    for (query, dateIndex) in [("a[25][x]=1&a[25]=D", 1), ("a[25]=D&a[25][x]=1", 0)] {
      let overflow = try #require(try Qs.decode(query, options: options)["a"] as? [String: Any])
      #expect(overflow.count == 1, Comment(rawValue: query))
      let pair = try #require(overflow["25"] as? [Any], Comment(rawValue: query))
      #expect(pair.count == 2, Comment(rawValue: query))
      #expect(pair[dateIndex] as? Date == date, Comment(rawValue: query))
      #expect(deepEqual(pair[1 - dateIndex], ["x": "1"]), Comment(rawValue: query))
    }
  }

  @Test("a numeric key merged into a named overflow moves the next append past it")
  func numericKeyRaisesNamedOverflowIndex() throws {
    // `a` overflows as a plain duplicate, `a[b]` makes it a named overflow, and with
    // parseLists off `a[3]` is a plain object key, merged key by key. The later plain value
    // must go after index 3, not after 1. Expected values from Node qs 6.17.2.
    let options = DecodeOptions(listLimit: 1, parseLists: false)
    let expected: [String: Any] = ["a": ["0": "x", "1": "y", "3": "w", "4": "v", "b": "z"]]
    #expect(deepEqual(try Qs.decode("a=x&a=y&a[b]=z&a[3]=w&[a]=v", options: options), expected))
    #expect(
      deepEqual(
        try Qs.decode("a=x&a=y&a[b]=z&a[3]=w&[a]=v", options: options.copy(strictMerge: false)),
        expected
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

  @Test("an oversized comma group appended to an overflowed duplicate is appended after it")
  func oversizedCommaGroupAfterOverflowedDuplicate() throws {
    // Both duplicates of `a` overflow `listLimit`, so the second group's values continue after
    // the first group's highest index (qs 6.17.2 `appendOverflow`). Expected values from Node qs 6.17.2.
    let comma = DecodeOptions(listLimit: 2, comma: true)
    #expect(
      deepEqual(
        try Qs.decode("a=1,2,3&a=4,5,6", options: comma),
        ["a": ["0": "1", "1": "2", "2": "3", "3": "4", "4": "5", "5": "6"]]
      )
    )
    #expect(
      deepEqual(
        try Qs.decode("a=1,2,3&a=4&a=5,6,7", options: comma),
        ["a": ["0": "1", "1": "2", "2": "3", "3": "4", "4": "5", "5": "6", "6": "7"]]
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
    let input: [String: Any?] = ["a": "y", "a[1]": "x"]
    let expected = input.keys.first == "a" ? ["y", "x"] : ["x", "y"]
    let strict = DecodeOptions(listLimit: 2, throwOnLimitExceeded: true)
    #expect(deepEqual(try Qs.decode(input, options: strict), ["a": expected]))
    #expect(deepEqual(try Qs.decode("a[1]=x&a=y", options: strict), ["a": ["x", "y"]]))
  }

  // MARK: - item 19: an opaque value sharing a key with a bracket key

  @Test("object input: a Date that shares a key with a bracket key is a value")
  func opaqueValues() throws {
    let date = Date(timeIntervalSince1970: 0)
    // Dictionary traversal varies with the hash seed. Assert the exact order
    // encountered, then exercise both orders with a typed query decoder.
    let input: [String: Any?] = ["b": date, "b[c]": "x"]
    let first = try #require(try Qs.decode(input)["b"] as? [Any])
    let dateIndex = input.keys.first == "b" ? 0 : 1
    #expect(first.count == 2)
    #expect(first[dateIndex] as? Date == date)
    #expect((first[1 - dateIndex] as? [String: Any])?["c"] as? String == "x")

    let listInput: [String: Any?] = ["b": date, "b[]": "y"]
    let appended = try #require(try Qs.decode(listInput)["b"] as? [Any])
    let listIndex = listInput.keys.first == "b" ? 0 : 1
    #expect(appended.count == 2)
    #expect(appended[listIndex] as? Date == date)
    #expect(appended[1 - listIndex] as? String == "y")

    let url = try #require(URL(string: "https://example.com"))
    let urlInput: [String: Any?] = ["b[c]": "x", "b": url]
    let lenient = try #require(try Qs.decode(urlInput, options: .init(strictMerge: false))["b"] as? [Any])
    let urlIndex = urlInput.keys.first == "b" ? 0 : 1
    #expect(lenient.count == 2)
    #expect(lenient[urlIndex] as? URL == url)
    #expect((lenient[1 - urlIndex] as? [String: Any])?["c"] as? String == "x")

    let typed = DecodeOptions(decoder: { value, _, kind in
      if kind == .value && value == "date" { return date }
      return value
    })
    for (query, index) in [("b=date&b[c]=x", 0), ("b[c]=x&b=date", 1)] {
      let values = try #require(try Qs.decode(query, options: typed)["b"] as? [Any])
      #expect(values[index] as? Date == date)
      #expect((values[1 - index] as? [String: Any])?["c"] as? String == "x")
    }
  }

  // MARK: - historical: `a[]` with strictNullHandling and allowEmptyLists

  @Test("a[] with no value is an empty list under strictNullHandling and allowEmptyLists")
  func emptyListUnderStrictNull() throws {
    let options = DecodeOptions(allowEmptyLists: true, strictNullHandling: true)
    #expect(deepEqual(try Qs.decode("testEmptyArray[]", options: options), ["testEmptyArray": [Any]()]))
    let withValue = try #require(try Qs.decode("a[]=", options: options)["a"] as? [Any])
    #expect(withValue.isEmpty)
  }

  // MARK: - qs 6.17.2 `mergeIntoOverflow`: overflow maps `Qs.decode` does not build

  @Test("a named key of an overflow source makes an unnamed overflow target a map past listLimit")
  func namedKeyOfOverflowSourceNamesTheTarget() throws {
    // `Qs.decode` merges fragments of one key path, so an overflow source never holds a named key
    // there. Values from Node qs 6.17.2 `utils.merge` on the same marked objects:
    //   m = merge(markOverflow({0: 'p', 1: 'q'}, 1), markOverflow({0: 'r', 1: 's', b: 'y'}, 1), {arrayLimit: 1})
    //     -> {0: 'p', 1: 'q', 2: 'r', 3: 's', b: 'y'}
    //   merge(m, ['z'], {arrayLimit: 1}) -> {0: {0: 'p', 1: 'z'}, 1: 'q', 2: 'r', 3: 's', b: 'y'}
    let options = DecodeOptions(listLimit: 1)
    let unnamed = DecodeMap()
    unnamed.set("p", at: 0)
    unnamed.set("q", at: 1)
    unnamed.overflowMaxIndex = 1
    let named = DecodeMap()
    named.set("r", at: 0)
    named.set("s", at: 1)
    named.set("y", for: "b")
    named.overflowMaxIndex = 1
    named.isNamedOverflow = true

    let merged = try #require(try DecodeMerge.merge(unnamed, named, options: options) as? DecodeMap)
    #expect(merged === unnamed)
    #expect(merged.orderedKeys == ["0", "1", "2", "3", "b"])
    #expect(merged.orderedKeys.map { merged[$0] as? String } == ["p", "q", "r", "s", "y"])
    #expect(merged.overflowMaxIndex == 3)
    #expect(merged.isNamedOverflow)

    // Now a map past listLimit: a list merges into it key by key instead of going after index 3.
    let withList = try #require(
      try DecodeMerge.merge(merged, DecodeList(["z" as Any]), options: options) as? DecodeMap
    )
    #expect(withList.orderedKeys == ["0", "1", "2", "3", "b"])
    let first = try #require(withList["0"] as? DecodeMap)
    #expect(first.orderedKeys.map { first[$0] as? String } == ["p", "z"])
    #expect(withList.orderedKeys.dropFirst().map { withList[$0] as? String } == ["q", "r", "s", "y"])
    #expect(withList.overflowMaxIndex == 3)
  }
}
