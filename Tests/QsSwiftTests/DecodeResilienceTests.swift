import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

#if canImport(XCTest)
  import XCTest
#endif

// Default: skip on CI (GitHub Actions sets CI=1), run locally
private let defaultSkip = ProcessInfo.processInfo.environment["CI"] != nil
private let skipExpensive = envFlag("SKIP_EXPENSIVE_TESTS") ?? defaultSkip
private let runExpensive = !skipExpensive

// MARK: - “Does not crash” style checks

@Suite("does not crash")
struct DoesNotCrashTests {
  @Test("decode - does not crash on circular references")
  func testDecode_Circular_NoCrash() async throws {
    var a: [String: Any?] = [:]
    a["b"] = a  // self-reference

    let r = try Qs.decode(["foo[bar]": "baz", "foo[baz]": a])
    let foo = r["foo"] as? [String: Any]
    #expect(foo != nil)
    #expect((foo?.keys.contains("bar") ?? false))
    #expect((foo?.keys.contains("baz") ?? false))
    #expect((foo?["bar"] as? String) == "baz")
    // Just assert it’s there; identity-equality on recursive structures isn’t trivial to check here.
    #expect(foo?["baz"] != nil)
  }

  /// NOTE: This test uses a very conservative depth limit to avoid stack overflows.
  ///       It is not intended to test the maximum depth of bridging. The test below
  ///       `testDecode_DeepMaps_NoTimeout_Main` is designed for that purpose.
  @Test("decode - deep maps do not time out")
  func testDecode_DeepMaps_NoTimeout_Safe() async throws {
    let depth = Qs.MAIN_DROP_THRESHOLD
    var s = "foo"
    for _ in 0..<depth { s += "[p]" }
    s += "=bar"

    let r = try Qs.decode(s, options: DecodeOptions(depth: depth))
    #expect(r.keys.contains("foo"))

    var actual = 0
    var ref: Any? = r["foo"]
    while let dict = ref as? [String: Any], let next = dict["p"] {
      ref = next
      actual += 1
    }
    #expect(actual == depth)
  }

  @Test("decode - deep merge conflict does not overflow stack")
  func testDecode_DeepMergeConflict_NoStackOverflow() throws {
    let depth = Qs.MAIN_DROP_THRESHOLD
    var left = "root"
    var right = "root"
    for _ in 0..<depth {
      left += "[p]"
      right += "[p]"
    }
    left += "[left]=1"
    right += "[right]=2"

    let decoded = try Qs.decode(
      "\(left)&\(right)",
      options: .init(depth: depth + 2)
    )

    var node: Any? = decoded["root"]
    var traversed = 0
    while traversed < depth {
      guard let map = node as? [String: Any], let next = map["p"] else {
        Issue.record("Expected nested map at depth \(traversed)")
        return
      }
      node = next
      traversed += 1
    }

    let leaf = node as? [String: Any]
    #expect(leaf?["left"] as? String == "1")
    #expect(leaf?["right"] as? String == "2")
  }

  #if DEBUG && os(macOS)
    @MainActor
    @Test(
      "decode – deep maps (very deep, MainActor)",
      .enabled(if: runExpensive, "expensive: set SKIP_EXPENSIVE_TESTS=0 to run; 1 to skip")
    )
    func testDecode_DeepMaps_VeryDeep_Main() async throws {
      let depth = 5000
      var s = "foo"
      for _ in 0..<depth { s += "[p]" }
      s += "=bar"
      let r = try Qs.decode(s, options: DecodeOptions(depth: depth))
      #expect(r.keys.contains("foo"))
      var actual = 0
      var ref: Any? = r["foo"]
      while let dict = ref as? [String: Any], let next = dict["p"] {
        ref = next
        actual += 1
      }
      #expect(actual == depth)
    }
  #endif
}

@inline(__always)
private func skipOnCI(_ reason: String) throws {
  if ProcessInfo.processInfo.environment["CI"] != nil {
    throw XCTSkip(reason)
  }
}

private func envFlag(_ name: String) -> Bool? {
  guard let v = ProcessInfo.processInfo.environment[name] else { return nil }
  return ["1", "true", "yes", "y", "on"].contains(v.lowercased())
}
