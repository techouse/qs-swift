import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Regression tests for the decoder's merge engine (`DecodeMerge` on `DecodeList` / `DecodeMap`).
struct DecodeMergeTests {
  @Test("decode - object input containing itself is cut at the back-reference")
  func cyclicFoundationInputIsCut() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: corelibs-foundation segfault constructing NSDictionary self-cycle")) {
        #expect(Bool(false), Comment("Skipped: cannot safely build a cyclic Foundation container on Linux"))
      }
    #else
      let cyclic = NSMutableDictionary()
      cyclic["name"] = "x"
      cyclic["self"] = cyclic
      defer { cyclic.removeAllObjects() }

      let decoded = try Qs.decode(["a": cyclic, "a[extra]": "y"])
      let a = try #require(decoded["a"] as? [String: Any])
      #expect(a["name"] as? String == "x")
      #expect(a["self"] is NSNull)
      #expect(a["extra"] as? String == "y")
    #endif
  }

  @Test("decode - object input is not mutated by merging")
  func objectInputIsNotMutated() throws {
    let list = NSMutableArray(array: ["b"])
    let nested = NSMutableDictionary(dictionary: ["c": "d"])
    let decoded = try Qs.decode(["a": list, "a[]": "x", "m": nested, "m[e]": "f"])

    // `[String: Any]` input is unordered, so either key may be merged first.
    #expect((decoded["a"] as? [String]).map(Set.init) == ["b", "x"])
    let m = try #require(decoded["m"] as? [String: Any])
    #expect(m["c"] as? String == "d")
    #expect(m["e"] as? String == "f")

    #expect(list.count == 1)
    #expect(list[0] as? String == "b")
    #expect(nested.count == 1)
    #expect(nested["e"] == nil)
  }

  @Test("decode - merging two deep key paths on a worker thread does not overflow its stack")
  func deepSharedPathOnWorkerThread() async throws {
    let depth = Qs.MAIN_DROP_THRESHOLD
    let path = String(repeating: "[p]", count: depth)
    let query = "root\(path)[left]=1&root\(path)[right]=2"

    let decoded = try await withCheckedThrowingContinuation { continuation in
      let thread = Thread {
        do {
          let value = try Qs.decode(query, options: .init(depth: depth + 2))
          continuation.resume(returning: DecodedMap(value))
        } catch {
          continuation.resume(throwing: error)
        }
      }
      thread.stackSize = 512 * 1024
      thread.start()
    }

    var node: Any? = decoded.value["root"]
    for _ in 0..<depth {
      node = (node as? [String: Any])?["p"]
    }
    let leaf = try #require(node as? [String: Any])
    #expect(leaf["left"] as? String == "1")
    #expect(leaf["right"] as? String == "2")
  }

  @Test("decode - an overflowed list seeds its next index from the keys the target already holds")
  func overflowAppendFollowsHighestIndex() throws {
    // The comma-free duplicates overflow at listLimit 1 ({0: v5, 1: v7}) and merge into the
    // earlier "a[2]" map; qs 6.17.1 continues after index 2, so "[a]x" (stored as "a") lands
    // at 3 and v1 survives. (qs 6.16.0 reused index 2 and dropped v1.)
    let decoded = try Qs.decode(
      "a[2]=v1&a=v5&a=v7&[a]x=v9",
      options: .init(listLimit: 1, parseLists: false)
    )
    let a = try #require(decoded["a"] as? [String: Any])
    #expect(a.count == 4)
    #expect(a["0"] as? String == "v5")
    #expect(a["1"] as? String == "v7")
    #expect(a["2"] as? String == "v1")
    #expect(a["3"] as? String == "v9")
  }
}
