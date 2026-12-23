import Dispatch
import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Keys that collide on the last index an overflowed list can hold. Each one is appended at a
/// generated index past 2^53 - 1.
struct DecodeOverflowScalingTests {
  private static let maxSafe = DecodeKeys.maximumSafeArrayIndex

  private func query(_ count: Int) -> String {
    let slot = "a[\(Self.maxSafe)]"
    return "\(slot)=v0" + (1..<count).map { "&\(slot)[k\($0)]=v\($0)" }.joined()
  }

  /// The best of three runs, in nanoseconds.
  private func time(_ count: Int) throws -> UInt64 {
    let input = query(count)
    let options = DecodeOptions(parameterLimit: count)
    var best = UInt64.max
    for _ in 0..<3 {
      let start = DispatchTime.now().uptimeNanoseconds
      let result = try Qs.decode(input, options: options)
      best = min(best, DispatchTime.now().uptimeNanoseconds - start)
      #expect((result["a"] as? [String: Any])?.count == count)
    }
    return best
  }

  @Test("keys that collide on the last index are kept, in order, up to the default parameterLimit")
  func collidingKeysKept() throws {
    let result = try #require(try Qs.decode(query(1000))["a"] as? [String: Any])
    #expect(result.count == 1000)
    #expect(result[String(Self.maxSafe)] as? String == "v0")
    for index in 1..<1000 {
      #expect((result[String(Self.maxSafe + Int64(index))] as? [String: Any])?["k\(index)"] as? String == "v\(index)")
    }
  }

  // No single step can be counted here, so this compares two sizes instead of using a time limit:
  // 8 times the keys took about 57 times as long when every merge rescanned the generated indices.
  @Test("decoding keys that collide on the last index takes linear time")
  func collidingKeysScaleLinearly() throws {
    _ = try time(500)
    let ratio = Double(try time(4000)) / Double(try time(500))
    #expect(ratio < 24, "4,000 keys took \(ratio) times as long as 500")
  }

  @Test("every generated index a merge records belongs to a stored key")
  func generatedIndicesAreStored() throws {
    let options = DecodeOptions(listLimit: 1)
    func overflow(_ value: String) -> DecodeMap {
      let map = DecodeMap()
      map.set(value, at: Self.maxSafe)
      map.overflowMaxIndex = Self.maxSafe
      return map
    }
    var merged: Any = overflow("v0")
    for index in 1..<6 {
      merged = try DecodeMerge.merge(merged, overflow("v\(index)"), options: options)
    }
    merged = try DecodeMerge.merge("lead", merged, options: options)
    let named = DecodeMap()
    named.set("n", for: "b")
    let map = try #require(try DecodeMerge.merge(named, merged, options: options) as? DecodeMap)
    let generated = try #require(map.generatedIndices)
    #expect(generated == Set((1...5).map { Self.maxSafe + $0 }))
    #expect(generated.allSatisfy { map.has(String($0)) })
    #expect(map.count == 8)
  }
}
