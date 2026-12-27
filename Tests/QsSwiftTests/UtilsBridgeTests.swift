import Foundation
import OrderedCollections

@_spi(Testing) @testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

private let deterministicHashing = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"

extension UtilsTests {
  // MARK: - Utils.deepBridgeToAnyIterative

  // We keep TWO tests on purpose:
  //
  // 1) `testDecode_DeepMaps_NoTimeout_Safe`
  //    - Runs on a worker thread (no @MainActor), with a conservative depth.
  //    - Goal: cover normal decode + bridge path without tripping ARC’s recursive deinit.
  //    - If this ever fails with EXC_BAD_ACCESS in `Swift._DictionaryStorage.deinit`,
  //      reduce `depth` or investigate changes that reintroduced recursion.
  //
  // 2) `testDecode_DeepMaps_VeryDeep_Main` (@MainActor, DEBUG-only)
  //    - Stress test for extremely deep single-key chains (e.g. > 3k).
  //    - We run it on the main thread because the main thread typically has a larger stack.
  //      Even though `deepBridgeToAnyIterative` is iterative, ARC can still deallocate
  //      long linear dictionary chains recursively, which can blow the smaller stacks
  //      of worker threads.
  //    - Sanitizers (ASan/TSan/UBSan), Guard Malloc, or Malloc Stack Logging reduce headroom
  //      and may cause this test to fail at lower depths—adjust `depth` accordingly.
  //
  // Notes:
  // - Typical crash signature when stack headroom is exhausted:
  //     EXC_BAD_ACCESS in `Swift._DictionaryStorage.deinit` with a long repeating backtrace.
  // - If the stress test flakes in CI, either lower `depth`, make it @MainActor,
  //   or disable sanitizers for this test target.
  // - Search terms if you’re curious: “Swift recursive deallocation dictionary stack overflow”.
  //
  // These tests ensure the bridging code stays non-recursive and robust for deep chains,
  // while keeping CI stable.
  @Test("deep maps do not time out (safe depth)")
  func testDecode_DeepMaps_NoTimeout_Safe() throws {
    /// Keep the worker-thread safety test aligned with production's main-drop heuristic.
    let depth = Qs.MAIN_DROP_THRESHOLD
    var s = "foo"
    for _ in 0..<depth { s += "[p]" }
    s += "=bar"

    let r = try Qs.decode(s, options: .init(depth: depth))
    #expect(r.keys.contains("foo"))
  }

  @Test("Utils.estimateSingleKeyChainDepth traverses AnyHashable optional chains")
  func utils_estimateSingleKeyChainDepth_optionalChain() {
    let level2: [AnyHashable: Any?] = [AnyHashable("c"): nil]
    let level1: [AnyHashable: Any?] = [AnyHashable("b"): level2]
    let root: [AnyHashable: Any?] = [AnyHashable("a"): level1]
    #expect(Utils.estimateSingleKeyChainDepth(root, cap: 10) == 3)
  }

  @Test("Utils.estimateSingleKeyChainDepth traverses AnyHashable non-optional chains")
  func utils_estimateSingleKeyChainDepth_nonOptionalChain() {
    let child: [AnyHashable: Any] = [AnyHashable(2): "end"]
    let root: [AnyHashable: Any] = [AnyHashable(1): child]
    #expect(Utils.estimateSingleKeyChainDepth(root, cap: 10) == 2)
  }

  @Test("Utils.estimateSingleKeyChainDepth traverses typed Swift dictionary chains")
  func utils_estimateSingleKeyChainDepth_typedSwiftChain() {
    let child: [Int: String] = [2: "end"]
    let root: [Int: [Int: String]] = [1: child]
    #expect(Utils.estimateSingleKeyChainDepth(root, cap: 10) == 2)
  }

  @Test("Utils.estimateSingleKeyChainDepth ignores overflow bookkeeping in AnyHashable dictionaries")
  func utils_estimateSingleKeyChainDepth_ignoresOverflowMetadata() {
    let child: [AnyHashable: Any] = [
      AnyHashable("b"): "end",
      AnyHashable(Utils.overflowKey): 9,
    ]
    let root: [AnyHashable: Any] = [
      AnyHashable("a"): child,
      AnyHashable(Utils.overflowKey): 3,
    ]

    #expect(Utils.estimateSingleKeyChainDepth(root, cap: 10) == 2)
  }

  @Test("Utils.estimateSingleKeyChainDepth ignores overflow bookkeeping in OrderedDictionary chains")
  func utils_estimateSingleKeyChainDepth_ignoresOverflowMetadataInOrderedDictionary() {
    var child = OrderedDictionary<AnyHashable, Any>()
    child[AnyHashable("b")] = "end"
    child[AnyHashable(Utils.overflowKey)] = 9

    var root = OrderedDictionary<AnyHashable, Any>()
    root[AnyHashable("a")] = child
    root[AnyHashable(Utils.overflowKey)] = 3

    #expect(Utils.estimateSingleKeyChainDepth(root, cap: 10) == 2)
  }

  @Test("Utils.estimateSingleKeyChainDepth unwraps boxed optional dictionary links")
  func utils_estimateSingleKeyChainDepth_boxedOptionalChain() {
    let level2: [String: Any] = ["c": "end"]
    let level1: [String: Any] = ["b": Optional<[String: Any]>.some(level2) as Any]
    let root: [String: Any] = ["a": Optional<[String: Any]>.some(level1) as Any]
    #expect(Utils.estimateSingleKeyChainDepth(root, cap: 10) == 3)
  }

  @Test("Utils.deepBridgeToAnyIterative handles nil roots and AnyHashable dictionaries")
  func utils_deepBridge_nilAndHashable() {
    let bridgedNil = Utils.deepBridgeToAnyIterative(nil)
    #expect(bridgedNil is NSNull)

    let boxedRoot = Optional<[String: Any]>.some(["leaf": "value"]) as Any
    let bridgedBoxedRoot = Utils.deepBridgeToAnyIterative(boxedRoot)
    #expect((bridgedBoxedRoot as? [String: Any])?["leaf"] as? String == "value")

    let boxedNilRoot = Optional<[String: Any]>.none as Any
    let bridgedBoxedNilRoot = Utils.deepBridgeToAnyIterative(boxedNilRoot)
    #expect(bridgedBoxedNilRoot is NSNull)

    let dict: [AnyHashable: Any] = [
      1: ["nested": NSNull()],
      "two": 2,
    ]
    let bridged = Utils.deepBridgeToAnyIterative(dict)
    if let map = bridged as? [String: Any] {
      #expect(map["1"] is [String: Any])
      #expect(map["two"] as? Int == 2)
    } else {
      Issue.record("Expected bridged dictionary, got: \(type(of: bridged))")
    }

    let optionalArray: [Any?] = [nil, "value"]
    let bridgedArray = Utils.deepBridgeToAnyIterative(optionalArray)
    if Swift.type(of: bridgedArray) == [Any?].self, let arrOpt = bridgedArray as? [Any?] {
      let firstElementIsNone: Bool
      if case .some(.none) = arrOpt.first {
        firstElementIsNone = true
      } else {
        firstElementIsNone = false
      }
      if !firstElementIsNone {
        Issue.record("Expected first element to be .none")
      }

      switch arrOpt.last {
      case .some(.some(let value)):
        #expect(value as? String == "value")
      default:
        Issue.record("Expected last element to unwrap to String")
      }
    } else if let arr = bridgedArray as? [Any] {
      let first = arr.first
      let firstMirror = first.map { Mirror(reflecting: $0) }
      let firstValue = firstMirror?.displayStyle == .optional ? firstMirror?.children.first?.value : first
      #expect(firstValue is NSNull)

      let last = arr.last
      let lastMirror = last.map { Mirror(reflecting: $0) }
      let lastValue = lastMirror?.displayStyle == .optional ? lastMirror?.children.first?.value : last
      #expect(lastValue as? String == "value")
    } else {
      Issue.record("Optional array branch not exercised")
    }
  }

  @Test("Utils.deepBridgeToAnyIterative bridges Foundation containers")
  func utils_deepBridge_foundationContainers() {
    let foundation: NSDictionary = [
      1: "x",
      "nested": NSArray(array: ["y"]),
    ]

    let bridged = Utils.deepBridgeToAnyIterative(foundation)
    let dict = bridged as? [String: Any]
    #expect(dict?["1"] as? String == "x")
    #expect((dict?["nested"] as? [Any])?.first as? String == "y")
  }

  @Test("Utils.deepBridgeToAnyIterative unwraps boxed optionals in raw array containers")
  func utils_deepBridge_unwrapsBoxedOptionalsInRawArrays() {
    func expectNormalizedArray(_ bridged: Any, expectedValues: [Any?], label: String) {
      guard let array = bridged as? [Any] else {
        Issue.record("Expected bridged array for \(label), got: \(type(of: bridged))")
        return
      }

      #expect(array.count == expectedValues.count)
      for (index, expected) in expectedValues.enumerated() {
        let actual = array[index]
        if let expected {
          switch expected {
          case let string as String:
            #expect(actual as? String == string)
          case let int as Int:
            #expect(actual as? Int == int)
          default:
            Issue.record("Unhandled expected value for \(label) at index \(index): \(expected)")
          }
        } else {
          #expect(actual is NSNull)
        }
      }
    }

    let boxedNil: Any = Optional<String>.none as Any
    let boxedSome: Any = Optional<String>.some("x") as Any
    let boxedInt: Any = Optional<Int>.some(42) as Any

    expectNormalizedArray(
      Utils.deepBridgeToAnyIterative([boxedNil, boxedSome, boxedInt] as [Any]),
      expectedValues: [nil, "x", 42],
      label: "[Any]"
    )

    expectNormalizedArray(
      Utils.deepBridgeToAnyIterative([boxedNil, boxedSome, nil, boxedInt] as [Any?]),
      expectedValues: [nil, "x", nil, 42],
      label: "[Any?]"
    )
  }

  @Test(
    "Utils.deepBridgeToAnyIterative preserves OrderedDictionary entry order",
    .enabled(if: deterministicHashing, "requires SWIFT_DETERMINISTIC_HASHING=1 for stable dictionary iteration")
  )
  func utils_deepBridge_preservesOrderedDictionaryOrder() {
    let entries: [(AnyHashable, Any)] = [
      (AnyHashable("first"), 1),
      (AnyHashable(2), "two"),
      (AnyHashable("third"), 3),
    ]
    let ordered = OrderedDictionary<AnyHashable, Any>(uniqueKeysWithValues: entries)

    let bridged = Utils.deepBridgeToAnyIterative(ordered)
    if let dict = bridged as? [String: Any] {
      // This is intentionally implementation-sensitive: it guards against reversing
      // OrderedDictionary scheduling in deepBridgeToAnyIterative when hashing is deterministic.
      #expect(Array(dict.keys) == ["first", "2", "third"])
      #expect(dict["2"] as? String == "two")
    } else {
      Issue.record("Expected bridged ordered dictionary, got: \(type(of: bridged))")
    }
  }

  @Test("Utils.deepBridgeToAnyIterative tolerates Foundation self-cycles")
  func utils_deepBridge_foundationSelfCycles() throws {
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

      let bridgedDict = Utils.deepBridgeToAnyIterative(cyclicDict)
      if let dict = bridgedDict as? [String: Any] {
        #expect(dict["leaf"] as? String == "x")
        #expect(dict["self"] is NSNull)
      } else {
        Issue.record("Expected bridged cyclic dictionary, got: \(type(of: bridgedDict))")
      }

      let cyclicArray = NSMutableArray()
      cyclicArray.add(cyclicArray)
      cyclicArray.add("y")

      let bridgedArray = Utils.deepBridgeToAnyIterative(cyclicArray)
      if let array = bridgedArray as? [Any] {
        #expect(array.count == 2)
        #expect(array[0] is NSNull)
        #expect(array[1] as? String == "y")
      } else {
        Issue.record("Expected bridged cyclic array, got: \(type(of: bridgedArray))")
      }
    #endif
  }

  @Test("Utils.deepBridgeToAnyIterative bridges typed Swift containers")
  func utils_deepBridge_typedSwiftContainers() {
    let typed: [String: Any] = [
      "dict": [1: "x"] as [Int: String],
      "array": [nil, "y"] as [String?],
    ]

    let bridged = Utils.deepBridgeToAnyIterative(typed)
    let dict = bridged as? [String: Any]
    let nestedDict = dict?["dict"] as? [String: Any]
    let nestedArray = dict?["array"] as? [Any]
    #expect(nestedDict?["1"] as? String == "x")
    #expect(nestedArray?.count == 2)
    #expect(nestedArray?.first is NSNull)
    #expect(nestedArray?[1] as? String == "y")
  }

  @Test("Utils.needsMainDrop short-circuits when threshold is non-positive")
  func utils_needsMainDrop_thresholdShortCircuit() {
    let root: [String: Any?] = ["k": nil]
    #expect(!Utils.needsMainDrop(root, threshold: 0))
    #expect(!Utils.needsMainDrop(root, threshold: -3))
  }

  @Test("Utils.needsMainDrop sees boxed optional single-key chains")
  func utils_needsMainDrop_boxedOptionalChain() {
    let level2: [String: Any] = ["c": "end"]
    let level1: [String: Any] = ["b": Optional<[String: Any]>.some(level2) as Any]
    let root: [String: Any?] = ["a": Optional<[String: Any]>.some(level1) as Any]
    #expect(Utils.needsMainDrop(root, threshold: 2))
  }

  @Test("Utils.dropOnMainThread tolerates nil payloads")
  func utils_dropOnMainThread_nilPayload() {
    Utils.dropOnMainThread(nil as Any?)
    Utils.dropOnMainThread(nil as AnyObject?)
  }

  #if DEBUG && os(macOS)
    @MainActor
    @Test("bridge tolerates very deep single-key maps on MainActor")
    func testDecode_DeepMaps_VeryDeep_Main() {
      let depth = 6000
      var leaf: Any? = "bar"
      for _ in 0..<depth { leaf = ["p": leaf] }

      let root: [String: Any?] = ["foo": leaf]
      let bridged = Utils.deepBridgeToAnyIterative(root) as! [String: Any]

      #expect(bridged["foo"] != nil)
    }
  #endif

  @Test("dropOnMainThread eventually releases")
  func DropOnMain_Releases() async {
    weak var weakRef: AnyObject?
    do {
      let deep = [
        "k": (0..<6000).reduce(into: ["p": Any?("x")]) { acc, _ in acc = ["p": acc] }
      ]
      let box = Holder(deep)
      weakRef = box
      Utils.dropOnMainThread(box)  // schedule last release on main
    }

    // Pump the main runloop a few times so the async release runs.
    for _ in 0..<4 {
      await MainActor.run {
        RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))
      }
    }

    #expect(weakRef == nil)
  }
}

private final class Holder: CustomStringConvertible {
  var payload: Any?
  init(_ p: Any?) { payload = p }
  var description: String { "Holder(payload: …)" }  // prevents recursive dictionary dump
}
