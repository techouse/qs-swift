import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  @Test("encode - non-circular duplicated references do not crash")
  func testNonCircularDuplicatedReferences() async throws {
    let hourOfDay: [String: Any] = ["function": "hour_of_day"]
    let p1: [String: Any] = ["function": "gte", "arguments": [hourOfDay, 0]]
    let p2: [String: Any] = ["function": "lte", "arguments": [hourOfDay, 23]]

    // indices
    #expect(
      try Qs.encode(
        ["filters": ["$and": [p1, p2]]],
        options: EncodeOptions(listFormat: .indices, encodeValuesOnly: true)
      )
        == "filters[$and][0][function]=gte&filters[$and][0][arguments][0][function]=hour_of_day&filters[$and][0][arguments][1]=0&filters[$and][1][function]=lte&filters[$and][1][arguments][0][function]=hour_of_day&filters[$and][1][arguments][1]=23"
    )
    // brackets
    #expect(
      try Qs.encode(
        ["filters": ["$and": [p1, p2]]],
        options: EncodeOptions(listFormat: .brackets, encodeValuesOnly: true)
      )
        == "filters[$and][][function]=gte&filters[$and][][arguments][][function]=hour_of_day&filters[$and][][arguments][]=0&filters[$and][][function]=lte&filters[$and][][arguments][][function]=hour_of_day&filters[$and][][arguments][]=23"
    )
    // repeat
    #expect(
      try Qs.encode(
        ["filters": ["$and": [p1, p2]]],
        options: EncodeOptions(listFormat: .repeatKey, encodeValuesOnly: true)
      )
        == "filters[$and][function]=gte&filters[$and][arguments][function]=hour_of_day&filters[$and][arguments]=0&filters[$and][function]=lte&filters[$and][arguments][function]=hour_of_day&filters[$and][arguments]=23"
    )
  }

  // MARK: - Encoder cycle detection

  #if !os(Linux)
    @Test("Encoder cycle detection – self-referential map throws")
    func testCycleInMapThrows() async throws {
      let a = NSMutableDictionary()
      a["self"] = a  // true cycle

      #expect(throws: EncodeError.cyclicObject) {
        _ = try Qs.encode(["a": a], options: .init())
      }
    }
  #else
    @Test("encode: cycle in map throws (skipped on Linux)")
    func testCycleInMapThrows_skip() throws {
      try withKnownIssue(Comment("Linux: map self-cycle may segfault under corelibs-foundation")) {
        #expect(Bool(false), Comment("Cannot safely construct a dictionary that contains itself on Linux."))
      }
    }
  #endif

  @Test("encode: cycle in list throws EncodeError.cyclicObject")
  func testCycleInListThrows() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: NSArray self-reference may segfault")) {
        #expect(Bool(false), Comment("Cannot safely construct a list that contains itself on Linux."))
      }
    #else
      let a = NSMutableArray()
      a.add(a)
      #expect(throws: EncodeError.cyclicObject) { _ = try Qs.encode(["a": a]) }
    #endif
  }

  @Test("encodeOrNil: cycle dict returns nil")
  func testEncodeOrNilCycleDict() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: NSDictionary self-reference may segfault")) {
        #expect(Bool(false), Comment("Cannot safely evaluate encodeOrNil with cyclic dict on Linux."))
      }
    #else
      let d = NSMutableDictionary()
      d["self"] = d
      #expect(Qs.encodeOrNil(d) == nil)
    #endif
  }

  @Test("encodeOrNil: cycle array returns nil")
  func testEncodeOrNilCycleArray() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: NSArray self-reference may segfault")) {
        #expect(Bool(false), Comment("Cannot safely evaluate encodeOrNil with cyclic array on Linux."))
      }
    #else
      let a = NSMutableArray()
      a.add(a)
      #expect(Qs.encodeOrNil(a) == nil)
    #endif
  }

  @Test("encodeOrEmpty: cycle dict returns empty")
  func testEncodeOrEmptyCycleDict() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: NSDictionary self-reference may segfault")) {
        #expect(Bool(false), Comment("Cannot safely evaluate encodeOrEmpty with cyclic dict on Linux."))
      }
    #else
      let d = NSMutableDictionary()
      d["self"] = d
      let s = Qs.encodeOrEmpty(d)
      #expect(s.isEmpty)
    #endif
  }

  @Test("encodeOrEmpty: cycle array returns empty")
  func testEncodeOrEmptyCycleArray() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: NSArray self-reference may segfault")) {
        #expect(Bool(false), Comment("Cannot safely evaluate encodeOrEmpty with cyclic array on Linux."))
      }
    #else
      let a = NSMutableArray()
      a.add(a)
      let s = Qs.encodeOrEmpty(["a": a])
      #expect(s.isEmpty)
    #endif
  }

  @Test("Encoder.encode: NSDictionary cycle throws EncodeError.cyclicObject")
  func nsdictionary_cycle_throws() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: NSDictionary self-cycle may segfault under corelibs-foundation")) {
        #expect(
          Bool(false),
          Comment("Cannot safely construct NSDictionary self-cycle on Linux; tracked as known issue.")
        )
      }
    #else
      let m = NSMutableDictionary()
      m["self"] = m
      #expect(throws: EncodeError.cyclicObject) { _ = try Qs.encode(["outer": m]) }
    #endif
  }

  @Test("encode: cycle throws EncodeError.cyclicObject")
  func cycle_throws() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: self-referential Foundation containers can crash before encoder runs")) {
        #expect(
          Bool(false),
          Comment("Cannot safely build a generic self-cycle on Linux; tracked as known issue.")
        )
      }
    #else
      let a = NSMutableDictionary()
      a["a"] = a
      #expect(throws: EncodeError.cyclicObject) { _ = try Qs.encode(a) }
    #endif
  }

  @Test("encode: array cycle throws EncodeError.cyclicObject")
  func array_cycle_throws() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: corelibs-foundation segfault when constructing NSArray self-cycle")) {
        #expect(
          Bool(false),
          Comment("Cannot safely construct NSArray self-cycle on Linux; tracked as known issue.")
        )
      }
    #else
      let a = NSMutableArray()
      a.add(a)
      #expect(throws: EncodeError.cyclicObject) {
        _ = try Qs.encode(["root": a], options: .init())
      }
    #endif
  }

  @Test("encode: NSDictionary/Dictionary cycle throws EncodeError.cyclicObject")
  func cycle_dict_ref_throws() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: corelibs-foundation segfault when constructing NSDictionary self-cycle")) {
        #expect(
          Bool(false),
          Comment("Cannot safely construct NSDictionary self-cycle on Linux; tracked as known issue.")
        )
      }
    #else
      let d = NSMutableDictionary()
      d["self"] = d
      #expect(throws: EncodeError.cyclicObject) { _ = try Qs.encode(["root": d]) }
    #endif
  }

  @Test("encode: NSMutableArray self-cycle throws EncodeError.cyclicObject")
  func cycle_array_ref_throws() throws {
    #if os(Linux)
      try withKnownIssue(
        Comment("Linux: corelibs-foundation segfault when constructing NSMutableArray self-cycle")
      ) {
        #expect(
          Bool(false),
          Comment("Cannot safely construct NSMutableArray self-cycle on Linux; tracked as known issue.")
        )
      }
    #else
      let a = NSMutableArray()
      a.add(a)
      #expect(throws: EncodeError.cyclicObject) {
        _ = try Qs.encode(["root": a])
      }
    #endif
  }

  @Test("encode: cross-referenced containers throw EncodeError.cyclicObject")
  func cycle_cross_ref_throws() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: corelibs-foundation may segfault on cross-referential containers")) {
        #expect(
          Bool(false),
          Comment("Cannot safely construct cross-referential NSDictionary/NSArray graph on Linux.")
        )
      }
    #else
      let a = NSMutableArray()
      let b = NSMutableArray()
      a.add(b)
      b.add(a)
      #expect(throws: EncodeError.cyclicObject) { _ = try Qs.encode(["root": a]) }
    #endif
  }
}
