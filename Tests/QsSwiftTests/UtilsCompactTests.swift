import Foundation
import OrderedCollections

@_spi(Testing) @testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension UtilsTests {
  @Test("Utils.compact removes Undefined entries and normalizes nested containers")
  func utils_compact_removesUndefined() {
    let undefined = Undefined.instance

    // Dictionary branch: drop undefined keys, keep others intact
    var dictRoot: [String: Any?] = [
      "dict": ["keep": "value", "drop": undefined] as [String: Any?]
    ]
    let dictCompacted = Utils.compact(&dictRoot, allowSparseLists: false)
    if let dict = dictCompacted["dict"] as? [String: Any?] {
      #expect(dict["drop"] == nil)
      #expect(dict["keep"] as? String == "value")
    } else {
      Issue.record("Expected dictionary branch result")
    }

    // Array branch: remove Undefined, recurse into dictionaries and arrays
    var arrayRoot: [String: Any?] = [
      "array": [
        undefined,
        ["nestedDrop": undefined, "nestedKeep": "ok"] as [String: Any?],
        [undefined, "leaf"] as [Any],
        "end",
      ] as [Any]
    ]
    let arrayCompacted = Utils.compact(&arrayRoot, allowSparseLists: false)
    if let array = arrayCompacted["array"] as? [Any] {
      #expect(array.count == 3)
      #expect(!array.contains { $0 is Undefined })
      let nestedDict = array.first { $0 is [String: Any?] } as? [String: Any?]
      #expect(nestedDict?["nestedDrop"] == nil)
      #expect(nestedDict?["nestedKeep"] as? String == "ok")
    } else {
      Issue.record("Expected array branch result")
    }

    // Optional-array branch: nil → NSNull, Undefined removed
    var optionalRoot: [String: Any?] = [
      "optional": [Optional<Any>.none, Optional<Any>.some(undefined), Optional<Any>.some("tail")] as [Any?]
    ]
    let optionalCompacted = Utils.compact(&optionalRoot, allowSparseLists: false)
    if let optional = optionalCompacted["optional"] as? [Any] {
      #expect(!Utils.containsUndefined(optional))
      #expect(optional.count == 2)
      #expect(optional.first is NSNull)
      #expect(optional.last as? String == "tail")
    } else {
      Issue.record("Expected optional array branch result")
    }
  }

  @Test("Utils.compact preserves nil entries in typed dictionaries while dropping Undefined")
  func utils_compact_preservesNilInTypedDictionaries() {
    var root: [String: Any?] = [
      "typed": [1: Optional<String>.none] as [Int: String?],
      "drop": Undefined.instance,
    ]

    let compacted = Utils.compact(&root, allowSparseLists: false)
    #expect(compacted.keys.contains("drop") == false)

    if let typed = compacted["typed"] as? [String: Any?] {
      #expect(typed.keys.contains("1"))
      let preservesNilEntry: Bool
      if case .some(.none) = typed["1"] {
        preservesNilEntry = true
      } else {
        preservesNilEntry = false
      }
      if !preservesNilEntry {
        Issue.record("Expected typed dictionary nil entry to be preserved")
      }
    } else {
      Issue.record("Expected compacted typed dictionary")
    }
  }

  @Test("Utils.compact preserves sparse lists when requested")
  func utils_compact_allowSparseKeepsPlaceholders() {
    let undefined = Undefined.instance
    var root: [String: Any?] = [
      "list": [undefined, "x"],
      "optionalList": [Optional<Any>.some(undefined), Optional<Any>.some("y")],
    ]

    let compacted = Utils.compact(&root, allowSparseLists: true)

    if let list = compacted["list"] as? [Any] {
      #expect(list.first is NSNull)
      #expect(list.last as? String == "x")
    }

    if let optionalList = compacted["optionalList"] as? [Any] {
      #expect(optionalList.first is NSNull)
      #expect(optionalList.last as? String == "y")
    }
  }

  @Test("Utils.compactToAny drops Undefined and normalizes optionals")
  func utils_compactToAny_normalizes() {
    let undefined = Undefined.instance
    let input: [String: Any?] = [
      "drop": undefined,
      "dict": ["inner": undefined, "keep": "value"],
      "array": [Optional<Any>.some(undefined), Optional<Any>.none, Optional<Any>.some("z")],
    ]

    let out = Utils.compactToAny(input, allowSparseLists: true)

    #expect(out["drop"] == nil)

    if let dict = out["dict"] as? [String: Any] {
      #expect(dict["inner"] == nil)
      #expect(dict["keep"] as? String == "value")
    } else {
      Issue.record("dict missing after compactToAny")
    }

    if let array = out["array"] as? [Any] {
      #expect(array.first is NSNull)
      #expect(array[1] is NSNull)
      #expect(array.last as? String == "z")
    } else {
      Issue.record("array missing after compactToAny")
    }
  }

  @Test("Utils.compactToAny normalizes nested optional arrays")
  func utils_compactToAny_nestedOptionals() {
    let input: [String: Any?] = [
      "array": [Optional<Any>.none, [Optional<Any>.none, Optional<Any>.some("value")]]
    ]

    let out = Utils.compactToAny(input, allowSparseLists: true)
    if let array = out["array"] as? [Any] {
      #expect(array.first is NSNull)
      if let nested = array.dropFirst().first.flatMap(anyArray) {
        #expect(nested.first is NSNull)
        #expect(nested.last as? String == "value")
      } else {
        Issue.record("Expected nested array after normalization")
      }
    } else {
      Issue.record("array missing after compactToAny nested normalization")
    }
  }

  @Test("Utils.compact handles optional arrays when allowSparse=true")
  func utils_compact_optionalArrays() async throws {
    let undefined = Undefined.instance
    let optionalArray: [Any?] = ["first", nil, undefined]
    var root: [String: Any?] = ["opt": optionalArray]

    let compacted = Utils.compact(&root, allowSparseLists: true)
    if let arr = compacted["opt"] as? [Any] {
      #expect(arr.count == 3)
      #expect(arr[0] as? String == "first")
      #expect(arr[1] is NSNull)
      #expect(arr[2] is NSNull)
    } else {
      Issue.record("optional array branch missing")
    }
  }

  @Test("Utils.compact normalizes nested optional arrays with allowSparse=true")
  func utils_compact_nestedOptionalArrays() {
    let undefined = Undefined.instance
    let nested: [Any?] = ["inner", nil, undefined]
    var root: [String: Any?] = ["opt": [nested, nil, undefined]]

    let compacted = Utils.compact(&root, allowSparseLists: true)
    if let arr = compacted["opt"] as? [Any] {
      #expect(arr.count == 3)
      let inner = anyArray(arr[0])
      #expect(inner?.count == 3)
      #expect(inner?[0] as? String == "inner")
      #expect(inner?[1] is NSNull)
      #expect(inner?[2] is NSNull)
      #expect(arr[1] is NSNull)
      #expect(arr[2] is NSNull)
    } else {
      Issue.record("nested optional array not bridged")
    }
  }

  @Test("Utils.compact visits Swift [Any] arrays and preserves NSNull placeholders")
  func utils_compact_swiftArrayBranch() {
    let undefined = Undefined.instance
    var root: [String: Any?] = [
      "list": [Any](arrayLiteral: "value", undefined, ["drop": undefined])
    ]

    let compacted = Utils.compact(&root, allowSparseLists: true)
    if let list = compacted["list"] as? [Any] {
      #expect(list.count == 3)
      #expect(list[0] as? String == "value")
      #expect(list[1] is NSNull)
      let dict = list[2] as? [String: Any?]
      #expect(dict?.isEmpty == true)
    } else {
      Issue.record("Swift [Any] branch not exercised")
    }
  }

  @Test("Utils.compact prunes Undefined in Swift [Any] when allowSparse=false")
  func utils_compact_swiftArrayDropsUndefined_noSparse() {
    let undefined = Undefined.instance
    var root: [String: Any?] = [
      "list": [Any](arrayLiteral: "keep", undefined, ["inner": undefined])
    ]

    let compacted = Utils.compact(&root)
    if let list = compacted["list"] as? [Any] {
      #expect(list.count == 2)
      #expect(list[0] as? String == "keep")
      let nested = list[1] as? [String: Any?]
      #expect(nested?.isEmpty == true)
    } else {
      Issue.record("Swift [Any] allowSparse=false branch not exercised")
    }
  }

  @Test("Utils.compact handles Swift [Any] containing nested [Any?]")
  func utils_compact_swiftArrayNestedOptionals() {
    let nested: [Any?] = ["inner", nil]
    var root: [String: Any?] = ["list": [Any](arrayLiteral: nested)]

    let compacted = Utils.compact(&root, allowSparseLists: true)
    if let list = compacted["list"] as? [Any], let inner = anyArray(list[0]) {
      #expect(inner.count == 2)
      #expect(inner[0] as? String == "inner")
      #expect(inner[1] is NSNull)
    } else {
      Issue.record("Nested optional arrays not compacted as expected")
    }
  }

  @Test("Utils.compact normalizes optional elements that wrap [Any?] payloads")
  func utils_compact_optionalElementsWrappingOptionalArrays() {
    let undefined = Undefined.instance
    let inner: [Any?] = [undefined, "leaf", nil]
    var root: [String: Any?] = ["list": [Any?](arrayLiteral: inner, nil)]

    let compacted = Utils.compact(&root, allowSparseLists: true)
    if let list = compacted["list"] as? [Any] {
      #expect(list.count == 2)
      let nested = anyArray(list[0])
      #expect(nested?.contains { ($0 as? String) == "leaf" } == true)
      #expect(nested?.contains { $0 is NSNull } == true)
      #expect(list.last is NSNull)
    } else {
      Issue.record("Expected compacted list for nested optional arrays")
    }
  }

  @Test("Utils.compact handles Swift [Any] arrays without sparse placeholders")
  func utils_compact_swiftAnyDense() {
    let undefined = Undefined.instance
    let nested: [String: Any?] = ["child": undefined]
    var root: [String: Any?] = [
      "list": [Any]([undefined, nested, "tail"])
    ]

    let compacted = Utils.compact(&root)
    if let list = compacted["list"] as? [Any] {
      #expect(list.count == 2)
      #expect((list[0] as? [String: Any?])?.isEmpty == true)
      #expect(list[1] as? String == "tail")
    } else {
      Issue.record("Dense Swift [Any] branch not compacted as expected")
    }
  }

  @Test("Utils.compact preserves Undefined placeholders in Swift [Any] when allowSparse=true")
  func utils_compact_swiftAnySparse() {
    let undefined = Undefined.instance
    var root: [String: Any?] = ["list": [Any]([undefined, "keep"])]

    let compacted = Utils.compact(&root, allowSparseLists: true)
    if let list = compacted["list"] as? [Any] {
      #expect(list.count == 2)
      #expect(list.first is NSNull)
      #expect(list.last as? String == "keep")
    } else {
      Issue.record("Sparse Swift [Any] branch not compacted as expected")
    }
  }

  @Test("Utils.compact recurses optional arrays nested inside optional elements")
  func utils_compact_optionalArraysNestedOptionalElements() {
    let undefined = Undefined.instance
    let inner: [Any?] = [undefined, "leaf", nil]
    let optionalInner: [Any?]? = inner
    var root: [String: Any?] = ["list": [Any?](arrayLiteral: optionalInner, nil)]

    let compacted = Utils.compact(&root, allowSparseLists: true)
    if let list = compacted["list"] as? [Any], let nested = anyArray(list[0]) {
      #expect(nested.count == 3)
      #expect(nested.first is NSNull)
      #expect(nested[1] as? String == "leaf")
      #expect(nested.last is NSNull)
      #expect(list.last is NSNull)
    } else {
      Issue.record("Nested optional arrays branch not exercised")
    }
  }

  @Test("Utils.compact handles Foundation arrays and nested optionals across sparse modes")
  func utils_compact_foundationAndNestedBranches() {
    let undefined = Undefined.instance
    let nestedOptional: [Any?] = [
      undefined,
      ["deep": undefined, "keep": "value"] as [String: Any?],
      nil,
      "leaf",
    ]
    let optionalList: [Any?] = [undefined, nestedOptional, undefined]
    let foundationArray: NSArray = [undefined, ["inner": undefined], nestedOptional, "scalar"]
    let plainArray: [Any] = [undefined, ["inner": undefined], "plain"]

    var sparseRoot: [String: Any?] = [
      "drop": undefined,
      "foundation": foundationArray,
      "optional": optionalList,
      "plain": plainArray,
    ]

    let sparse = Utils.compact(&sparseRoot, allowSparseLists: true)
    #expect(sparse["drop"] == nil)

    if let foundation = sparse["foundation"] as? [Any] {
      #expect(foundation.first is NSNull)
      let emptied = foundation.compactMap(compactDict).first
      #expect(emptied?.isEmpty == true)
      let nested = foundation.compactMap(anyArray).first
      #expect(nested?.first is NSNull)
    } else {
      Issue.record("Foundation-backed array branch not exercised")
    }

    if let optional = sparse["optional"] as? [Any] {
      #expect(optional.first is NSNull)
      if let nested: [Any] = optional.dropFirst().first.flatMap(anyArray) {
        #expect(nested.first is NSNull)
        let nestedDict = nested.compactMap(compactDict).first
        #expect(nestedDict?.keys.contains("keep") == true)
        #expect(nested.last as? String == "leaf")
      } else {
        Issue.record("Nested optional array not normalized")
      }
      #expect(optional.last is NSNull)
    } else {
      Issue.record("Optional array branch not exercised")
    }

    if let plain = sparse["plain"] as? [Any] {
      #expect(plain.first is NSNull)
      #expect(plain.contains { ($0 as? String) == "plain" })
    } else {
      Issue.record("Swift [Any] branch not exercised")
    }

    var denseRoot: [String: Any?] = [
      "foundation": foundationArray,
      "optional": optionalList,
      "plain": plainArray,
    ]

    let dense = Utils.compact(&denseRoot)
    if let foundationDense = dense["foundation"] as? [Any] {
      #expect(!foundationDense.contains { $0 is NSNull })
    } else {
      Issue.record("Foundation array (no sparse) not exercised")
    }

    if let optionalDense = dense["optional"] as? [Any] {
      #expect(optionalDense.contains { $0 is NSNull } == false)
    } else {
      Issue.record("Optional array (no sparse) not exercised")
    }

    if let plainDense = dense["plain"] as? [Any] {
      #expect(plainDense.contains { $0 is NSNull } == false)
    } else {
      Issue.record("Swift [Any] (no sparse) not exercised")
    }
  }

  @Test("Utils.compactToAny normalizes dictionary elements in arrays and explicit nil roots")
  func utils_compactToAny_dictElementsAndNilRoots() {
    let undefined = Undefined.instance
    let nestedDict: [String: Any?] = [
      "inner": undefined,
      "value": 9,
    ]
    let nestedOptional: [Any?] = [undefined, ["deep": undefined, "keep": "leaf"] as [String: Any?]]
    let input: [String: Any?] = [
      "list": [undefined, nestedDict, nestedOptional, nil],
      "noneRoot": nil,
    ]

    let sparse = Utils.compactToAny(input, allowSparseLists: true)
    if let list = sparse["list"] as? [Any] {
      #expect(list.count == 4)
      #expect(list[0] is NSNull)

      let dict = list[1] as? [String: Any]
      #expect(dict?["inner"] == nil)
      #expect(dict?["value"] as? Int == 9)

      if let nested = list[2] as? [Any] {
        #expect(nested.first is NSNull)
        let tail = nested.last as? [String: Any]
        #expect(tail?["keep"] as? String == "leaf")
        #expect(tail?["deep"] == nil)
      } else {
        Issue.record("Expected nested optional array normalization")
      }

      #expect(list[3] is NSNull)
    } else {
      Issue.record("Sparse list normalization failed")
    }

    #expect(sparse["noneRoot"] is NSNull)

    let dense = Utils.compactToAny(input, allowSparseLists: false)
    if let denseList = dense["list"] as? [Any] {
      #expect(!denseList.contains { $0 is Undefined })
      #expect(denseList.contains { $0 is NSNull })
    } else {
      Issue.record("Dense list normalization failed")
    }
  }

  @Test("Utils.compactToAny normalizes Foundation and AnyHashable containers inside arrays")
  func utils_compactToAny_arrayElementsBridgeFoundationAndHashableContainers() {
    let input: [String: Any?] = [
      "list": [
        NSDictionary(dictionary: [1: "x", "drop": Undefined.instance]),
        [AnyHashable(2): "y"] as [AnyHashable: Any],
        NSArray(array: [Undefined.instance, "z"]),
      ]
    ]

    let sparse = Utils.compactToAny(input, allowSparseLists: true)
    if let list = sparse["list"] as? [Any] {
      #expect(list.count == 3)

      let foundationDict = list.first as? [String: Any]
      #expect(foundationDict?["1"] as? String == "x")
      #expect(foundationDict?["drop"] == nil)

      let hashableDict = list.dropFirst().first as? [String: Any]
      #expect(hashableDict?["2"] as? String == "y")

      let foundationArray = list.dropFirst(2).first as? [Any]
      #expect(foundationArray?.count == 2)
      #expect(foundationArray?.first is NSNull)
      #expect(foundationArray?.dropFirst().first as? String == "z")
    } else {
      Issue.record("Expected normalized list from compactToAny")
    }

    let dense = Utils.compactToAny(input, allowSparseLists: false)
    if let list = dense["list"] as? [Any] {
      #expect(list.count == 3)

      let foundationArray = list.dropFirst(2).first as? [Any]
      #expect(foundationArray?.count == 1)
      #expect(foundationArray?.first as? String == "z")
    } else {
      Issue.record("Expected dense normalized list from compactToAny")
    }
  }

  @Test("Utils.compact and compactToAny normalize deep Foundation and pure-Swift containers consistently")
  func utils_compact_deepFoundationMatchesPureSwift() {
    let undefined = Undefined.instance
    let swiftNested: [Any] = [
      [1: [undefined, "x"]] as [Int: [Any]],
      ["inner": [undefined, ["deep": undefined, "keep": "leaf"] as [String: Any?], nil] as [Any?]]
        as [String: [Any?]],
    ]
    let foundationNested = NSArray(array: [
      NSDictionary(dictionary: [1: NSArray(array: [undefined, "x"])]),
      NSDictionary(dictionary: [
        "inner": NSArray(array: [
          undefined,
          NSDictionary(dictionary: ["deep": undefined, "keep": "leaf"]),
          NSNull(),
        ])
      ]),
    ])

    func expectDeepNormalizedShape(_ value: Any?, label: String) {
      guard let array = value as? [Any] else {
        Issue.record("Expected normalized array for \(label), got: \(String(describing: value))")
        return
      }

      guard array.count == 2 else {
        Issue.record("Expected 2 elements for \(label), got \(array.count)")
        return
      }

      guard let first = anyDict(array.first) else {
        Issue.record("Expected first dictionary for \(label)")
        return
      }
      guard let firstInner = anyArray(first["1"]) else {
        Issue.record("Expected first inner array for \(label)")
        return
      }
      guard firstInner.count == 2 else {
        Issue.record("Expected first inner array count 2 for \(label), got \(firstInner.count)")
        return
      }
      #expect(firstInner.first is NSNull)
      #expect(firstInner.dropFirst().first as? String == "x")

      guard let second = anyDict(array.dropFirst().first) else {
        Issue.record("Expected second dictionary for \(label)")
        return
      }
      guard let secondInner = anyArray(second["inner"]) else {
        Issue.record("Expected second inner array for \(label)")
        return
      }
      guard secondInner.count == 3 else {
        Issue.record("Expected second inner array count 3 for \(label), got \(secondInner.count)")
        return
      }
      #expect(secondInner.first is NSNull)
      guard let deepDict = anyDict(secondInner.dropFirst().first) else {
        Issue.record("Expected deep dictionary for \(label)")
        return
      }
      #expect(deepDict["deep"] == nil)
      #expect(deepDict["keep"] as? String == "leaf")
      #expect(secondInner.dropFirst(2).first is NSNull)
    }

    var compactRoot: [String: Any?] = [
      "swift": swiftNested,
      "foundation": foundationNested,
    ]
    let compacted = Utils.compact(&compactRoot, allowSparseLists: true)
    expectDeepNormalizedShape(compacted["swift"] ?? nil, label: "compact swift")
    expectDeepNormalizedShape(compacted["foundation"] ?? nil, label: "compact foundation")

    let compactedAny = Utils.compactToAny(
      [
        "swift": swiftNested,
        "foundation": foundationNested,
      ],
      allowSparseLists: true
    )
    expectDeepNormalizedShape(compactedAny["swift"], label: "compactToAny swift")
    expectDeepNormalizedShape(compactedAny["foundation"], label: "compactToAny foundation")
  }

  @Test("Utils.compact and compactToAny handle deep typed and Foundation chains")
  func utils_compact_deepExactContainerChains() {
    let depth = Qs.MAIN_DROP_THRESHOLD + 50
    let undefined = Undefined.instance

    func buildTypedChain(depth: Int, leaf: Any) -> Any {
      var current: Any = leaf
      for _ in 0..<depth {
        current = [1: current] as [Int: Any]
      }
      return current
    }

    func buildFoundationChain(depth: Int, leaf: Any) -> Any {
      var current: Any = leaf
      for _ in 0..<depth {
        current = NSDictionary(dictionary: [1: current])
      }
      return current
    }

    func descendStringifiedChain(_ value: Any?, depth: Int) -> [String: Any]? {
      var current = value
      for _ in 0..<depth {
        current = anyDict(current)?["1"]
      }
      return anyDict(current)
    }

    let typedChain = buildTypedChain(
      depth: depth,
      leaf: ["keep": "typed", "drop": undefined] as [String: Any?]
    )
    let foundationChain = buildFoundationChain(
      depth: depth,
      leaf: NSDictionary(dictionary: ["keep": "foundation", "drop": undefined])
    )

    var compactRoot: [String: Any?] = [
      "typed": typedChain,
      "foundation": foundationChain,
    ]
    let compacted = Utils.compact(&compactRoot, allowSparseLists: false)

    let compactedTypedLeaf = descendStringifiedChain(compacted["typed"] ?? nil, depth: depth)
    #expect(compactedTypedLeaf?["keep"] as? String == "typed")
    #expect(compactedTypedLeaf?["drop"] == nil)

    let compactedFoundationLeaf = descendStringifiedChain(compacted["foundation"] ?? nil, depth: depth)
    #expect(compactedFoundationLeaf?["keep"] as? String == "foundation")
    #expect(compactedFoundationLeaf?["drop"] == nil)

    let compactedAny = Utils.compactToAny(
      [
        "typed": typedChain,
        "foundation": foundationChain,
      ],
      allowSparseLists: false
    )

    let compactedAnyTypedLeaf = descendStringifiedChain(compactedAny["typed"], depth: depth)
    #expect(compactedAnyTypedLeaf?["keep"] as? String == "typed")
    #expect(compactedAnyTypedLeaf?["drop"] == nil)

    let compactedAnyFoundationLeaf = descendStringifiedChain(compactedAny["foundation"], depth: depth)
    #expect(compactedAnyFoundationLeaf?["keep"] as? String == "foundation")
    #expect(compactedAnyFoundationLeaf?["drop"] == nil)
  }

  @Test("Utils.compact and compactToAny tolerate Foundation self-cycles")
  func utils_compact_foundationSelfCycles() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: corelibs-foundation segfault constructing NSDictionary self-cycle")) {
        #expect(
          Bool(false),
          Comment("Skipped: cannot safely build a cyclic Foundation container on Linux")
        )
      }
    #else
      let cyclicDict = NSMutableDictionary()
      cyclicDict["self"] = cyclicDict
      cyclicDict["leaf"] = "x"

      var compactRoot: [String: Any?] = ["dict": cyclicDict]
      let compacted = Utils.compact(&compactRoot, allowSparseLists: true)
      if let dict = compacted["dict"] as? [String: Any?] {
        #expect(dict["leaf"] as? String == "x")
        #expect((dict["self"] ?? nil) is NSNull)
      } else {
        Issue.record("Expected compacted cyclic dictionary")
      }

      let compactedAny = Utils.compactToAny(["dict": cyclicDict], allowSparseLists: true)
      if let dict = compactedAny["dict"] as? [String: Any] {
        #expect(dict["leaf"] as? String == "x")
        #expect(dict["self"] is NSNull)
      } else {
        Issue.record("Expected compactToAny cyclic dictionary")
      }

      let cyclicArray = NSMutableArray()
      cyclicArray.add(cyclicArray)
      cyclicArray.add("y")

      var compactArrayRoot: [String: Any?] = ["array": cyclicArray]
      let compactedArray = Utils.compact(&compactArrayRoot, allowSparseLists: true)
      if let array = compactedArray["array"] as? [Any] {
        #expect(array.count == 2)
        #expect(array[0] is NSNull)
        #expect(array[1] as? String == "y")
      } else {
        Issue.record("Expected compacted cyclic array")
      }

      let compactedAnyArray = Utils.compactToAny(["array": cyclicArray], allowSparseLists: true)
      if let array = compactedAnyArray["array"] as? [Any] {
        #expect(array.count == 2)
        #expect(array[0] is NSNull)
        #expect(array[1] as? String == "y")
      } else {
        Issue.record("Expected compactToAny cyclic array")
      }
    #endif
  }

  @Test("Utils.compact and compactToAny replace multi-step Foundation cycle back-edges with NSNull")
  func utils_compact_foundationMultiStepCycle() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: corelibs-foundation segfault constructing NSDictionary cycles")) {
        #expect(
          Bool(false),
          Comment("Skipped: cannot safely build cyclic Foundation containers on Linux")
        )
      }
    #else
      let root = NSMutableDictionary()
      let middle = NSMutableDictionary()
      let leaf = NSMutableDictionary()
      root["b"] = middle
      middle["c"] = leaf
      leaf["d"] = root
      leaf["keep"] = "x"

      var compactRoot: [String: Any?] = ["root": root]
      let compacted = Utils.compact(&compactRoot, allowSparseLists: true)
      let compactedRoot = compacted["root"] as? [String: Any?]
      let compactedMiddle = compactedRoot?["b"] as? [String: Any?]
      let compactedLeaf = compactedMiddle?["c"] as? [String: Any?]
      #expect(compactedLeaf?["keep"] as? String == "x")
      #expect((compactedLeaf?["d"] ?? nil) is NSNull)

      let compactedAny = Utils.compactToAny(["root": root], allowSparseLists: true)
      let anyRoot = compactedAny["root"] as? [String: Any]
      let anyMiddle = anyRoot?["b"] as? [String: Any]
      let anyLeaf = anyMiddle?["c"] as? [String: Any]
      #expect(anyLeaf?["keep"] as? String == "x")
      #expect(anyLeaf?["d"] is NSNull)
    #endif
  }

  @Test("Utils.containsUndefined detects sentinel in nested structures")
  func utils_containsUndefined_detects() {
    let undefined = Undefined.instance
    let sample: [String: Any?] = [
      "array": [undefined, "x"],
      "dict": ["inner": undefined],
    ]

    #expect(Utils.containsUndefined(sample))

    var compacted = sample
    _ = Utils.compact(&compacted)
    #expect(!Utils.containsUndefined(compacted))
  }

  @Test("Utils.containsUndefined inspects Swift [Any] roots")
  func utils_containsUndefined_swiftArrayRoot() {
    let payload: [Any] = ["value", Undefined.instance]
    #expect(Utils.containsUndefined(payload))
  }

  @Test("Utils.containsUndefined detects boxed optional sentinels in Swift [Any]")
  func utils_containsUndefined_boxedOptionalSwiftArrayRoot() {
    let payload: [Any] = [Optional<Undefined>.some(Undefined.instance) as Any, "value"]
    #expect(Utils.containsUndefined(payload))
  }

  @Test("Utils.containsUndefined inspects Foundation containers")
  func utils_containsUndefined_foundationContainers() {
    let payload = NSDictionary(dictionary: [
      "array": NSArray(array: [Undefined.instance, "x"])
    ])
    #expect(Utils.containsUndefined(payload))
  }

  @Test("Utils.containsUndefined detects boxed optional sentinels in Foundation containers")
  func utils_containsUndefined_boxedOptionalFoundationContainers() {
    let payload = NSDictionary(dictionary: [
      "array": NSArray(array: [Optional<Undefined>.some(Undefined.instance) as Any, "x"])
    ])
    #expect(Utils.containsUndefined(payload))
  }

  @Test("Utils.containsUndefined tolerates Foundation self-cycles")
  func utils_containsUndefined_foundationSelfCycles() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: corelibs-foundation segfault constructing NSDictionary self-cycle")) {
        #expect(
          Bool(false),
          Comment("Skipped: cannot safely build a cyclic Foundation container on Linux")
        )
      }
    #else
      let cyclic = NSMutableDictionary()
      cyclic["self"] = cyclic
      #expect(!Utils.containsUndefined(cyclic))

      cyclic["sentinel"] = Undefined.instance
      #expect(Utils.containsUndefined(cyclic))
    #endif
  }

  @Test("Utils.containsUndefined inspects typed Swift containers")
  func utils_containsUndefined_typedSwiftContainers() {
    let payload: [Int: [String: Undefined]] = [
      1: ["drop": Undefined.instance]
    ]
    #expect(Utils.containsUndefined(payload))
  }

  @Test("Utils.containsUndefined reports true for direct sentinel input")
  func utils_containsUndefined_directSentinel() {
    #expect(Utils.containsUndefined(Undefined.instance))
  }
}

// MARK: - Helpers

private func compactDict(_ value: Any) -> [String: Any?]? {
  value as? [String: Any?]
}

private func anyArray(_ value: Any?) -> [Any]? {
  if let array = value as? [Any] {
    return array
  }
  if let array = value as? [Any?] {
    return array.map { $0 ?? NSNull() }
  }
  if let array = value as? NSArray {
    return array.map { $0 }
  }
  return nil
}

private func anyDict(_ value: Any?) -> [String: Any]? {
  if let dict = value as? [String: Any] {
    return dict
  }
  if let dict = value as? [String: Any?] {
    var bridged: [String: Any] = [:]
    bridged.reserveCapacity(dict.count)
    for (key, child) in dict {
      bridged[key] = child ?? NSNull()
    }
    return bridged
  }
  return nil
}
