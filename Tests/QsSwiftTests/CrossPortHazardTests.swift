import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Regression tests for mistakes that reviews of other `qs` ports found while porting
/// `qs@6.17.2` (the sync programme's cross-port hazard list). Expected values come from
/// Node `qs@6.17.2`.
struct CrossPortHazardTests {
  // MARK: - helpers

  /// Every value reachable from `value` that is a decoder-internal type, or an optional,
  /// which callers must never see. Lists must come back as ordinary Swift arrays.
  private func leakedInternals(_ value: Any) -> [String] {
    var leaks: [String] = []
    var stack: [Any] = [value]
    while let node = stack.popLast() {
      switch node {
      case is DecodeList, is DecodeMap, is Undefined:
        leaks.append(String(describing: type(of: node)))
      case let list as [Any]:
        stack.append(contentsOf: list)
      case let map as [String: Any]:
        stack.append(contentsOf: map.values)
      default:
        if Mirror(reflecting: node).displayStyle == .optional {
          leaks.append("Optional")
        }
      }
    }
    return leaks
  }

  // MARK: - hazard 3: appending [] values to an overflowed list

  @Test("[] values after an index fill free slots in order once the list overflows")
  func overflowAppendOrdering() throws {
    let expected: [String: Any] = ["a": ["0": "A", "1": "x", "2": "B", "3": "C"]]
    #expect(deepEqual(try Qs.decode("a[1]=x&a[]=A&a[]=B&a[]=C", options: .init(listLimit: 2)), expected))
    #expect(
      deepEqual(
        try Qs.decode("a[1]=x&a[]=A&a[]=B&a[]=C", options: .init(listLimit: 2, strictMerge: false)),
        expected
      )
    )
    #expect(deepEqual(try Qs.decode("a[1]=x&a[]=A", options: .init(listLimit: 2)), ["a": ["A", "x"]]))
    #expect(
      deepEqual(
        try Qs.decode("a[1]=x&a[]=A&a[]=B", options: .init(listLimit: 2)),
        ["a": ["0": "A", "1": "x", "2": "B"]]
      )
    )
  }

  // MARK: - hazard 4: no internal helper types leak

  @Test(
    "string input returns only plain Swift containers",
    arguments: [
      "a[1]=x&a[]=A&a[]=B&a[]=C",
      "a[19]=x&a[2]=y",
      "a[0]=x&a[30]=y",
      "a[b]=1&a=2&a[c]=3&[a]=4",
      "a=x&a=y&a[]=z",
      "a[][b]=1&a[][c]=2&a[5][d]=3",
      "a[0][1]=x&a[0][3]=y&a[1][2]=z",
    ]
  )
  func stringInputLeaksNothing(query: String) throws {
    for options in [
      DecodeOptions(), DecodeOptions(allowSparseLists: true), DecodeOptions(listLimit: 1),
      DecodeOptions(strictMerge: false),
    ] {
      #expect(leakedInternals(try Qs.decode(query, options: options)).isEmpty)
    }
  }

  @Test("object input and custom-decoder values come back as given")
  func objectInputAndDecoderValuesLeakNothing() throws {
    let set: Set<String> = ["x", "y"]
    let decoded = try Qs.decode(
      ["s": set, "n": NSSet(array: ["z"]), "l[1]": "v", "l[3]": "w", "o": NSOrderedSet(array: ["p"])]
    )
    #expect(leakedInternals(decoded).isEmpty)
    #expect(decoded["s"] as? Set<String> == set)
    #expect(decoded["n"] as? NSSet == NSSet(array: ["z"]))
    #expect(deepEqual(decoded["l"] ?? "missing", ["v", "w"]))

    // A decoder that returns containers and absent values.
    let options = DecodeOptions(
      decoder: { value, _, kind in
        if kind == .key { return value }
        switch value {
        case "list": return ["p", "q"]
        case "map": return ["k": "v"]
        case "none": return nil
        default: return value
        }
      }
    )
    let custom = try Qs.decode("a[]=list&a[]=map&a[]=none&b[2]=list&b[5]=x&c=none", options: options)
    #expect(leakedInternals(custom).isEmpty)
    #expect(custom["c"] is NSNull)
    let a = try #require(custom["a"] as? [Any])
    try #require(a.count == 3)
    #expect(a[0] as? [String] == ["p", "q"])
    #expect(a[1] as? [String: String] == ["k": "v"])
    #expect(a[2] is NSNull)
  }

  @Test("returned lists are ordinary mutable Swift arrays")
  func returnedListsAreMutable() throws {
    var decoded = try Qs.decode("a[2]=x&a[0]=y")
    var list = try #require(decoded["a"] as? [String])
    list.append("z")
    decoded["a"] = list
    #expect(decoded["a"] as? [String] == ["y", "x", "z"])
  }

  // MARK: - hazard 5: caller-owned containers are never written

  @Test("object input is left untouched when nothing merges and when values merge")
  func callerContainersUntouched() throws {
    let list = NSMutableArray(array: ["a", NSNull(), "b"])
    let nested = NSMutableDictionary(dictionary: ["x": NSMutableArray(array: ["1"])])
    let input: [String: Any] = ["l": list, "m": nested, "m[x][]": "2", "l[]": "c"]
    let before = (list.copy() as? NSArray, nested.copy() as? NSDictionary)

    for options in [DecodeOptions(), DecodeOptions(allowSparseLists: true), DecodeOptions(listLimit: 0)] {
      _ = try Qs.decode(["l": list, "m": nested], options: options)
      _ = try Qs.decode(input, options: options)
    }

    #expect(list == before.0)
    #expect(nested == before.1)
    #expect((nested["x"] as? NSArray)?.count == 1)
  }

  // MARK: - hazard 7: an empty result emits nothing

  @Test("nothing written means no ? prefix and no charset sentinel")
  func emptyResultEmitsNothing() throws {
    let inputs: [([String: Any?], EncodeOptions)] = [
      ([:], EncodeOptions()),
      (["a": "b"], EncodeOptions(filter: IterableFilter(["x"]))),
      (["a": [Any]()], EncodeOptions()),
      (["a": [String: Any]()], EncodeOptions()),
      (["a": [NSNull()]], EncodeOptions(skipNulls: true)),
      (["a": [NSNull()]], EncodeOptions(listFormat: .comma, skipNulls: true)),
      (["a": ["b": nil]], EncodeOptions(skipNulls: true)),
      (["a": Undefined.instance], EncodeOptions()),
      (["a": "b"], EncodeOptions(filter: FunctionFilter { _, value in value is String ? Undefined.instance : value })),
    ]
    for (input, options) in inputs {
      for (prefix, sentinel, charset) in [
        (true, true, String.Encoding.utf8), (true, false, .utf8), (false, true, .isoLatin1), (true, true, .isoLatin1),
      ] {
        let configured = options.copy(addQueryPrefix: prefix, charset: charset, charsetSentinel: sentinel)
        #expect(try Qs.encode(input, options: configured) == "", "\(input)")
      }
    }
    #expect(
      try Qs.encode(["a": "b"], options: .init(addQueryPrefix: true, charsetSentinel: true)) == "?utf8=%E2%9C%93&a=b"
    )
  }

  // MARK: - item 20: cyclic object input that meets in a merge

  @Test("object input: cyclic values that meet in a merge terminate, cut at the back-reference")
  func cyclicValuesMeetingInAMerge() throws {
    // Accessor-backed cycles run on every platform.
    let first = SelfReferencingDictionary.make(["b": "c"])
    try assertCyclicValuesMeetInAMerge(first, SelfReferencingDictionary.make(["b": "c"]))

    #if !os(Linux)
      // A stored cycle cannot be read on Linux: corelibs-foundation bridges the value it reads
      // and recurses into the same container (see SelfReferencingFoundation.swift).
      let stored = NSMutableDictionary(dictionary: ["b": "c"])
      stored["self"] = stored
      let storedOther = NSMutableDictionary(dictionary: ["b": "c"])
      storedOther["self"] = storedOther
      defer {
        stored.removeAllObjects()
        storedOther.removeAllObjects()
      }
      try assertCyclicValuesMeetInAMerge(stored, storedOther)
    #endif
  }

  private func assertCyclicValuesMeetInAMerge(_ first: NSDictionary, _ second: NSDictionary) throws {
    // Put both cyclic values at the same index regardless of Dictionary traversal.
    for other in [first, second] {
      let decoded = try Qs.decode(["a[0]": first, "a": [other]])
      let a = try #require(decoded["a"] as? [Any])
      #expect(a.count == 1)
      let merged = try #require(a.first as? [String: Any])
      #expect(merged["b"] as? [String] == ["c", "c"])
      try expectTwoCutBackReferences(merged["self"])
      #expect(leakedInternals(decoded).isEmpty)

      // Force the original three-way collision in order: the first map is
      // appended after x and the following one merges into that new slot.
      let target = DecodeList(["x" as Any])
      let source = DecodeInput.value(from: [first, other])
      let result = try DecodeMerge.merge(target, source, options: .init())
      let list = try #require(DecodeFinalizer.uncompacted(result) as? [Any])
      #expect(list.count == 2)
      #expect(list.first as? String == "x")
      let last = try #require(list.last as? [String: Any])
      #expect(last["b"] as? [String] == ["c", "c"])
      try expectTwoCutBackReferences(last["self"])
      #expect(leakedInternals(list).isEmpty)
    }
  }

  /// Each map's reference to itself is cut to null, and the merge keeps both nulls.
  private func expectTwoCutBackReferences(_ value: Any?) throws {
    let cut = try #require(value as? [Any])
    #expect(cut.count == 2)
    #expect(cut.allSatisfy { $0 is NSNull })
  }
}

/// `nil` values in `[String: Any?]` / `[Any?]` input are null at every depth, never the text "nil".
struct EncodeOptionalNilTests {
  private let input: [String: Any?] = [
    "a": ["b": nil, "c": "d"] as [String: Any?],
    "l": [nil, "x"] as [Any?],
    "n": nil,
  ]
  private let sorted = EncodeOptions(sort: { lhs, rhs in "\(lhs ?? "")" < "\(rhs ?? "")" ? -1 : 1 })

  @Test("nil is an empty value by default")
  func nilIsEmpty() throws {
    #expect(try Qs.encode(input, options: sorted) == "a%5Bb%5D=&a%5Bc%5D=d&l%5B0%5D=&l%5B1%5D=x&n=")
  }

  @Test("nil is skipped with skipNulls")
  func nilIsSkipped() throws {
    #expect(try Qs.encode(input, options: sorted.copy(skipNulls: true)) == "a%5Bc%5D=d&l%5B1%5D=x")
  }

  @Test("nil writes only the key with strictNullHandling")
  func nilIsKeyOnly() throws {
    #expect(
      try Qs.encode(input, options: sorted.copy(strictNullHandling: true))
        == "a%5Bb%5D&a%5Bc%5D=d&l%5B0%5D&l%5B1%5D=x&n"
    )
  }
}
