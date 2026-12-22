import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Accessor-trace and callback-trace regressions for the SWIFT-M13 COMMA date preparation memo.
///
/// Every expected value here was recorded from the Stage E reference walker (476d2b8f), which
/// has no memo. The memo must never change what user code observes: the custom encoder's
/// arguments, how often and in which order the date serializer runs, how often a custom
/// Foundation subclass is read, or which error is thrown.
struct StageECommaBridgeTraceTests {
  /// Mutable test state shared with `@Sendable` callbacks.
  final class Box: @unchecked Sendable {
    var target = NSMutableArray()
    var calls = 0
    var log: [String] = []
    var hook: (() -> Void)?
  }

  #if !os(Linux)
    /// An Objective-C `NSString` subclass, built with the runtime so no Swift initializer
    /// rules apply, whose `length` getter runs the attached ``Box`` hook. A Swift `is String`
    /// test on an instance reads `length`, so a walker that classifies it with a bridging cast
    /// runs user code.
    nonisolated(unsafe) private static var boxKey: UInt8 = 0
    private static let hookStringClass: AnyClass = {
      let cls: AnyClass = objc_allocateClassPair(NSString.self, "QsStageELengthHookString", 0)!
      let length: @convention(block) (AnyObject) -> Int = { object in
        (objc_getAssociatedObject(object, &StageECommaBridgeTraceTests.boxKey) as? Box)?.hook?()
        return 1
      }
      let character: @convention(block) (AnyObject, Int) -> unichar = { _, _ in 0x78 }
      class_addMethod(cls, NSSelectorFromString("length"), imp_implementationWithBlock(length), "Q@:")
      class_addMethod(
        cls,
        NSSelectorFromString("characterAtIndex:"),
        imp_implementationWithBlock(character),
        "S@:Q"
      )
      objc_registerClassPair(cls)
      return cls
    }()

    private static func makeHookString(_ box: Box) -> AnyObject {
      let object = class_createInstance(hookStringClass, 0)! as AnyObject
      objc_setAssociatedObject(object, &boxKey, box, .OBJC_ASSOCIATION_RETAIN)
      return object
    }

    @Test("High 1: a custom NSString bridge that mutates a cached sibling is not hidden by the memo")
    func customStringBridgeMutatesCachedSibling() throws {
      let box = Box()
      box.target = NSMutableArray(array: Array(repeating: "x", count: 20))
      let sibling = box.target
      box.hook = {
        if box.target.count == 20 { box.target.add(Date(timeIntervalSince1970: 0)) }
      }
      let str = Self.makeHookString(box)
      let other = NSMutableArray(array: Array(repeating: "x", count: 20))
      other.add(str)
      let options = EncodeOptions(
        encoder: { value, _, _ in
          let marker: String
          if let value, type(of: value) is AnyClass, (value as AnyObject) === box.target {
            marker = "S"
          } else if let value, type(of: value) is AnyClass {
            marker = "A"
          } else {
            marker = "R"
          }
          box.log.append(marker)
          return marker
        },
        dateSerializer: { _ in
          box.calls += 1
          return "D"
        },
        listFormat: .comma,
        encodeValuesOnly: true
      )
      let out = try Qs.encode(["a": [sibling, other, sibling, other]], options: options)
      #expect(out == "a=S,A,R,A")
      #expect(box.log == ["S", "A", "R", "A"])
      #expect(sibling.count == 21)
      #expect(box.calls == 1)
    }

    @Test("High 1: unknown string leaves keep the reference conversions and their count")
    func customStringLeafConversionCount() throws {
      let box = Box()
      var lengthReads = 0
      box.hook = { lengthReads += 1 }
      let str = Self.makeHookString(box)
      let child = NSMutableArray(array: Array(repeating: "x", count: 20))
      child.add(str)
      let out = try Qs.encode(
        ["a": [child, child]],
        options: EncodeOptions(encoder: { _, _, _ in "." }, listFormat: .comma, encodeValuesOnly: true)
      )
      #expect(out == "a=.,.")
      #expect(lengthReads == 8)
    }
  #endif

  /// An `NSArray` subclass that counts its accessor calls and can run code on a given read.
  final class Reader: NSArray {
    let sibling = NSMutableArray(object: "x")
    var reads = 0
    var counts = 0
    var returnsSelf = false
    var mutateOnCount = false

    override var count: Int {
      counts += 1
      if mutateOnCount, counts == 2 { sibling.add(Date(timeIntervalSince1970: 0)) }
      return 1
    }

    override func object(at index: Int) -> Any {
      reads += 1
      if !mutateOnCount, reads == 2 { sibling.add(Date(timeIntervalSince1970: 0)) }
      return returnsSelf ? self : "k"
    }
  }

  /// The `NSMutableArray` family of ``Reader``.
  final class MutableReader: NSMutableArray {
    let sibling = NSMutableArray(object: "x")
    var reads = 0
    var counts = 0
    var returnsSelf = false
    var mutateOnCount = false

    override var count: Int {
      counts += 1
      if mutateOnCount, counts == 2 { sibling.add(Date(timeIntervalSince1970: 0)) }
      return 1
    }

    override func object(at index: Int) -> Any {
      reads += 1
      if !mutateOnCount, reads == 2 { sibling.add(Date(timeIntervalSince1970: 0)) }
      return returnsSelf ? self : "k"
    }
  }

  private static func classMarker(_ value: Any?) -> String {
    guard let value else { return "N" }
    return type(of: value) is AnyClass ? "A" : "R"
  }

  /// Encodes `[reader, reader.sibling]` and reports output (or error), reads and counts.
  private static func trace(
    reader: NSArray,
    sibling: NSMutableArray,
    reads: () -> Int,
    counts: () -> Int,
    depth: Int,
    customEncoder: Bool
  ) -> String {
    let marker: ValueEncoder = { value, _, _ in classMarker(value) }
    let options = EncodeOptions(
      encoder: customEncoder ? marker : nil,
      dateSerializer: { _ in "D" },
      listFormat: .comma,
      encodeValuesOnly: true,
      depth: depth
    )
    let result: String
    do {
      result = try Qs.encode(["a": [reader, sibling] as [Any]], options: options)
    } catch {
      result = "\(error)"
    }
    return "\(result) reads=\(reads()) counts=\(counts())"
  }

  private static func readerTraces(returnsSelf: Bool, mutateOnCount: Bool, customEncoder: Bool) -> [String] {
    var out: [String] = []
    for depth in 1...4 {
      let r = Reader()
      r.returnsSelf = returnsSelf
      r.mutateOnCount = mutateOnCount
      out.append(
        "NSArray d\(depth) "
          + trace(
            reader: r,
            sibling: r.sibling,
            reads: { r.reads },
            counts: { r.counts },
            depth: depth,
            customEncoder: customEncoder
          )
      )
      let m = MutableReader()
      m.returnsSelf = returnsSelf
      m.mutateOnCount = mutateOnCount
      out.append(
        "NSMutableArray d\(depth) "
          + trace(
            reader: m,
            sibling: m.sibling,
            reads: { m.reads },
            counts: { m.counts },
            depth: depth,
            customEncoder: customEncoder
          )
      )
    }
    return out
  }

  /// Reference traces for depths 1 through 4, both subclass families.
  private static func expectedTraces(_ shallower: String, _ rest: String) -> [String] {
    let error = "\(EncodeError.depthExceeded(maxDepth: 1))"
    var out: [String] = []
    for depth in 1...4 {
      let line = depth == 1 ? "\(error) \(shallower)" : rest
      out.append("NSArray d\(depth) \(line)")
      out.append("NSMutableArray d\(depth) \(line)")
    }
    return out
  }

  #if !os(Linux)
    @Test("High 2: custom array subclasses keep the reference reads, mutating on the second object read")
    func subclassSecondReadMutation() {
      #expect(
        Self.readerTraces(returnsSelf: false, mutateOnCount: false, customEncoder: true)
          == Self.expectedTraces("reads=2 counts=6", "a=A,R reads=2 counts=6")
      )
      #expect(
        Self.readerTraces(returnsSelf: false, mutateOnCount: false, customEncoder: false)
          == Self.expectedTraces("reads=2 counts=6", "a=k,x%2CD reads=5 counts=15")
      )
    }

    @Test("High 2: custom array subclasses keep the reference reads, mutating in count")
    func subclassCountMutation() {
      #expect(
        Self.readerTraces(returnsSelf: false, mutateOnCount: true, customEncoder: true)
          == Self.expectedTraces("reads=2 counts=6", "a=A,R reads=2 counts=6")
      )
      #expect(
        Self.readerTraces(returnsSelf: false, mutateOnCount: true, customEncoder: false)
          == Self.expectedTraces("reads=2 counts=6", "a=k,x%2CD reads=5 counts=15")
      )
    }

    @Test("High 2: a self-referencing subclass keeps the reference back-edge snapshot reads")
    func subclassSelfReferenceBackEdge() {
      #expect(
        Self.readerTraces(returnsSelf: true, mutateOnCount: false, customEncoder: false)
          == Self.expectedTraces("reads=2 counts=6", "a=,x%2CD reads=4 counts=12")
      )
      #expect(
        Self.readerTraces(returnsSelf: true, mutateOnCount: false, customEncoder: true)
          == Self.expectedTraces("reads=2 counts=6", "a=R,R reads=4 counts=12")
      )
      #expect(
        Self.readerTraces(returnsSelf: true, mutateOnCount: true, customEncoder: false)
          == Self.expectedTraces("reads=2 counts=6", "a=,x%2CD reads=4 counts=12")
      )
    }

    /// Counts object reads on a 20-item custom `NSArray` repeated twice.
    final class CountingArray: NSArray {
      var reads = 0
      override var count: Int { 20 }
      override func object(at index: Int) -> Any {
        reads += 1
        return "x"
      }
    }

    @Test("High 2: a repeated custom NSArray keeps the reference object read count")
    func repeatedCustomArrayReads() throws {
      let counting = CountingArray()
      let out = try Qs.encode(
        ["a": [counting, counting] as [Any]],
        options: EncodeOptions(encoder: { _, _, _ in "." }, listFormat: .comma, encodeValuesOnly: true)
      )
      #expect(out == "a=.,.")
      #expect(counting.reads == 80)
    }
  #endif

  // MARK: - Mutation matrix (Medium 4)

  /// Describes a custom-encoder argument: `S` for the shared array itself, `A<n>` for another
  /// Foundation array, `R[...]` for a rebuilt Swift array, plain text for scalars.
  private static func describe(_ value: Any?, shared: NSMutableArray) -> String {
    guard let value else { return "nil" }
    if type(of: value) is AnyClass {
      let object = value as AnyObject
      if object === shared { return "S" }
      if let array = object as? NSArray { return "A\(array.count)" }
      if let date = object as? Date { return "T\(Int(date.timeIntervalSince1970))" }
      return "\(object)"
    }
    if let array = value as? [Any] {
      return "R[" + array.map { describe($0, shared: shared) }.joined(separator: " ") + "]"
    }
    if let date = value as? Date { return "T\(Int(date.timeIntervalSince1970))" }
    return "\(value)"
  }

  /// Runs one mutation case: 20 strings in `shared`, input `[shared, date(10), shared]` unless
  /// `input` is given; the date serializer logs its argument and runs `mutate` on call `n`.
  private static func runMatrixCase(
    depth: Int = 1000,
    input: ((NSMutableArray) -> [Any])? = nil,
    mutate: @escaping @Sendable (Int, NSMutableArray) -> Void
  ) -> String {
    let shared = NSMutableArray(array: Array(repeating: "x", count: 20))
    let box = Box()
    box.target = shared
    let options = EncodeOptions(
      encoder: { value, _, _ in
        box.log.append(describe(value, shared: box.target))
        return "."
      },
      dateSerializer: { date in
        box.calls += 1
        box.log.append("D\(Int(date.timeIntervalSince1970))")
        mutate(box.calls, box.target)
        return "T\(box.calls)"
      },
      listFormat: .comma,
      encodeValuesOnly: true,
      depth: depth
    )
    let items = input?(shared) ?? [shared, Date(timeIntervalSince1970: 10), shared]
    let result: String
    do {
      result = try Qs.encode(["a": items], options: options)
    } catch {
      result = "\(error)"
    }
    return "\(result) | " + box.log.joined(separator: " ")
  }

  @Test("Medium 4: mutation matrix keeps the reference callbacks, captures and errors")
  func mutationMatrix() {
    let d20 = Date(timeIntervalSince1970: 20)
    let d30 = Date(timeIntervalSince1970: 30)
    var traces: [String] = []
    // Append 20 more strings, then a date.
    traces.append(
      Self.runMatrixCase { n, s in
        if n == 1 {
          for _ in 0..<20 { s.add("y") }
          s.add(d20)
        }
      }
    )
    // Remove everything.
    traces.append(Self.runMatrixCase { n, s in if n == 1 { s.removeAllObjects() } })
    // Replace the first value with a nested array holding a date.
    traces.append(
      Self.runMatrixCase { n, s in if n == 1 { s.replaceObject(at: 0, with: NSMutableArray(object: d20)) } }
    )
    // Callback-created cycle. Linux corelibs-foundation crashes on a stored self-edge in the
    // reference walk too, so this case is Darwin-only.
    #if !os(Linux)
      traces.append(Self.runMatrixCase { n, s in if n == 1 { s.add(s) } })
    #endif
    // Deepen beyond the depth limit: the traversal after the callback fails.
    traces.append(
      Self.runMatrixCase(depth: 3) { n, s in
        if n == 1 {
          s.add(NSMutableArray(object: NSMutableArray(object: "deep")))
          s.add(NSMutableArray(object: NSMutableArray(object: "deep")))
        }
      }
    )
    // Append two dates.
    traces.append(
      Self.runMatrixCase { n, s in
        if n == 1 {
          s.add(d20)
          s.add(d30)
        }
      }
    )
    // Mutate an active ancestor's prefix: [[s, s]] where s ends in a date and a tail.
    traces.append(
      Self.runMatrixCase(input: { s in
        s.add(Date(timeIntervalSince1970: 10))
        s.add("tail")
        return [NSMutableArray(array: [s, s])]
      }) { n, s in
        if n == 1 {
          s.removeAllObjects()
          s.add(d20)
        }
      }
    )
    // Re-enter Qs.encode from the serializer after adding a date.
    traces.append(
      Self.runMatrixCase { n, s in
        if n == 1 {
          s.add(d20)
          let nested = try? Qs.encode(
            ["b": [s, s]],
            options: EncodeOptions(dateSerializer: { _ in "N" }, listFormat: .comma, encodeValuesOnly: true)
          )
          s.add(nested ?? "failed")
        }
      }
    )
    // An error after a clean, cacheable visit: the shared array reused one level deeper.
    traces.append(
      Self.runMatrixCase(depth: 2, input: { s in [s, NSMutableArray(object: s)] }) { _, _ in }
    )
    let reference = [
      "a=.,.,. | D10 D20 S T1 R[x x x x x x x x x x x x x x x x x x x x y y y y y y y y y y y y y y y y y y y y T2]",
      "a=.,.,. | D10 S T1 S",
      "a=.,.,. | D10 D20 S T1 R[R[T2] x x x x x x x x x x x x x x x x x x x]",
      "a=.,.,. | D10 S T1 R[x x x x x x x x x x x x x x x x x x x x ]",
      "\(EncodeError.depthExceeded(maxDepth: 3)) | D10",
      "a=.,.,. | D10 D20 D30 S T1 R[x x x x x x x x x x x x x x x x x x x x T2 T3]",
      "a=. | D10 D20 R[R[x x x x x x x x x x x x x x x x x x x x T1 tail] R[T2]]",
      "a=.,.,. | D10 D20 S T1 R[x x x x x x x x x x x x x x x x x x x x T2 b=x%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2CN,x%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2Cx%2CN]",
      "\(EncodeError.depthExceeded(maxDepth: 2)) | ",
    ]
    #if os(Linux)
      // Linux reference traces (476d2b8f on swift:6.1-noble): Swift 6.1 boxes rebuilt leaves as
      // `Optional`, corelibs-foundation bridging changes the active-ancestor case, and the
      // callback-created cycle case is skipped because corelibs-foundation crashes on it.
      func opt(_ text: String) -> String { "Optional(\"\(text)\")" }
      let ox = Array(repeating: opt("x"), count: 20).joined(separator: " ")
      let oy = Array(repeating: opt("y"), count: 20).joined(separator: " ")
      let ox19 = Array(repeating: opt("x"), count: 19).joined(separator: " ")
      let nested = Array(repeating: "x", count: 20).joined(separator: "%2C") + "%2CN"
      let expected = [
        "a=.,.,. | D10 D20 S T1 R[\(ox) \(oy) \(opt("T2"))]",
        "a=.,.,. | D10 S T1 S",
        "a=.,.,. | D10 D20 S T1 R[R[\(opt("T2"))] \(ox19)]",
        "\(EncodeError.depthExceeded(maxDepth: 3)) | D10",
        "a=.,.,. | D10 D20 D30 S T1 R[\(ox) \(opt("T2")) \(opt("T3"))]",
        "a=. | D10 D10 R[R[\(ox) \(opt("T1")) \(opt("tail"))] R[\(ox) \(opt("T2")) \(opt("tail"))]]",
        "a=.,.,. | D10 D20 S T1 R[\(ox) \(opt("T2")) \(opt("b=\(nested),\(nested)"))]",
        "\(EncodeError.depthExceeded(maxDepth: 2)) | ",
      ]
    #else
      let expected = reference
    #endif
    #expect(traces == expected)
  }
}
