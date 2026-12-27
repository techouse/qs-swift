import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Compares the COMMA date pass with the walk it replaced: same result, same error, and the same
/// calls into user code in the same order.
@Suite(.serialized)
struct StageECommaReferenceTests {
  // MARK: - The reference

  /// The date pass of 476d2b8f, which has no memo.
  private enum Reference {
    struct Frame {
      let original: Any
      let items: [Any]
      let identity: ObjectIdentifier?
      var index = 0
      var mapped: [Any] = []
      var changed = false
    }

    static func frame(for list: Any) -> Frame {
      if type(of: list) is AnyClass, let array = list as? NSArray {
        return Frame(original: list, items: array.map { $0 }, identity: ObjectIdentifier(array))
      }
      return Frame(original: list, items: list as? [Any] ?? [], identity: nil)
    }

    static func serializingDates(
      _ value: Any, depth: Int, maxDepth: Int, _ serialize: (Date) -> String
    ) throws -> Any {
      guard depth <= maxDepth else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
      if let date = value as? Date { return serialize(date) }
      guard CommaList.isList(value) else { return value }
      var active = Set<ObjectIdentifier>()
      var stack = [frame(for: value)]
      if let id = stack[0].identity { active.insert(id) }
      while true {
        let top = stack.count - 1
        if stack[top].index == stack[top].items.count {
          let done = stack.removeLast()
          if let id = done.identity { active.remove(id) }
          let result: Any = done.changed ? done.mapped : done.original
          if stack.isEmpty { return result }
          stack[top - 1].mapped.append(result)
          if done.changed { stack[top - 1].changed = true }
          continue
        }
        guard stack.count <= maxDepth - depth else { throw EncodeError.depthExceeded(maxDepth: maxDepth) }
        let item = stack[top].items[stack[top].index]
        stack[top].index += 1
        if CommaList.isList(item) {
          let child = frame(for: item)
          if let id = child.identity, active.contains(id) {
            stack[top].mapped.append("")
            stack[top].changed = true
            continue
          }
          if let id = child.identity { active.insert(id) }
          stack.append(child)
          continue
        }
        let mapped: Any = (item as? Date).map(serialize) ?? item
        if !(item is String), mapped is String { stack[top].changed = true }
        stack[top].mapped.append(mapped)
      }
    }
  }

  // MARK: - Comparison

  /// What user code sees. `onCall` runs at each call into it.
  final class Probe: @unchecked Sendable {
    var log: [String] = []
    var onCall: ((Int) -> Void)?
    var isOn = false

    func call(_ name: String) {
      guard isOn else { return }
      log.append(name)
      onCall?(log.count)
    }
  }

  /// `S` for the shared array itself, `A` for any other array object, `R[...]` for a Swift array.
  private static func describe(_ value: Any, _ shared: NSMutableArray) -> String {
    if type(of: value) is AnyClass {
      if (value as AnyObject) === shared { return "S" }
      return value is NSArray ? "A" : "o"
    }
    // A stored `Optional` (see `rebuiltValues`). Its value may be an object whose class was replaced,
    // which must not be printed: a number then calls itself without end.
    if "\(type(of: value))".hasPrefix("Optional<"), let inner = Utils.eraseOptionalLike(value) {
      return "?" + describe(inner, shared)
    }
    guard let array = value as? [Any] else { return "\(value)" }
    return "R[" + array.map { describe($0, shared) }.joined(separator: " ") + "]"
  }

  private static func strings(_ count: Int = 20) -> NSMutableArray {
    NSMutableArray(array: Array(repeating: "x" as NSString, count: count))
  }

  /// A list that holds `child` and is long enough to be recorded itself.
  private static func longList(holding child: Any) -> NSMutableArray {
    let list = strings()
    list.add(child)
    return list
  }

  /// Runs `build`'s list through one of the walks. `build` gets a shared array of 20 strings.
  private static func trace(
    reference: Bool, maxDepth: Int, _ build: (NSMutableArray, Probe) -> [Any]
  ) -> String {
    let shared = strings()
    let probe = Probe()
    let items = build(shared, probe)
    let serialize: (Date) -> String = {
      probe.call("date \(Int($0.timeIntervalSince1970))")
      return "D"
    }
    var memo = CommaList.DateMemo()
    var values: [Any] = []
    var error = ""
    probe.isOn = true
    do {
      for item in items {
        values.append(
          reference
            ? try Reference.serializingDates(item, depth: 1, maxDepth: maxDepth, serialize)
            : try CommaList.serializingDates(item, depth: 1, maxDepth: maxDepth, memo: &memo, serialize)
        )
      }
    } catch let thrown {
      error = "\(thrown)"
    }
    probe.isOn = false
    let result = values.map { describe($0, shared) }.joined(separator: " ")
    shared.removeAllObjects()
    return "\(result) \(error) | \(probe.log.joined(separator: " "))"
  }

  /// Both walks must agree. Returns the common trace, so that a test can check it is not trivial.
  @discardableResult
  private static func expectSame(
    maxDepth: Int = 1000, _ comment: Comment = "", _ build: (NSMutableArray, Probe) -> [Any]
  ) -> String {
    let expected = trace(reference: true, maxDepth: maxDepth, build)
    #expect(trace(reference: false, maxDepth: maxDepth, build) == expected, comment)
    return expected
  }

  /// Encodes a list whose nodes hold the same child twice, 20 and then 200 levels deep. Without
  /// reuse, 20 levels already take seconds, so this fails there and never starts on 200. If a
  /// reused list added its full count of steps again, the count would double at each level and
  /// overflow before level 200, which ends the test process.
  static func requireReuse(leaf: Any, _ list: (NSMutableArray) -> Any) throws {
    for depth in [20, 200] {
      var node = NSMutableArray(object: leaf)
      for _ in 0..<depth { node = NSMutableArray(array: [node, node]) }
      let options = EncodeOptions(encoder: { _, _, _ in "." }, listFormat: .comma, encodeValuesOnly: true)
      let start = DispatchTime.now().uptimeNanoseconds
      #expect(try Qs.encode(["a": list(node)], options: options) == "a=.,.")
      let seconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
      try #require(seconds < 1, "\(depth) levels of \(type(of: leaf)) took \(seconds) s")
    }
  }

  private static let date = Date(timeIntervalSince1970: 7)

  // MARK: - Values

  @Test("a rebuilt list holds the same values, whatever their position")
  func rebuiltValues() {
    // Swift 6.1 and older store them as `Optional`, which `describe` shows.
    let unknown = Data("d".utf8)
    let items: [Any] = ["x", unknown, 1, Self.strings(1), ["y", unknown] as [Any]]
    for index in 0...items.count {
      var list = items
      list.insert(Self.date, at: index)
      Self.expectSame("date at \(index)") { _, _ in [list, [list, "z", unknown] as [Any]] }
    }
  }

  // MARK: - Depth

  @Test("a reused list has the depth it had when it was walked")
  func recordedDepth() {
    for maxDepth in 0...9 {
      // The height of a list includes the lists inside it.
      Self.expectSame(maxDepth: maxDepth, "walked, depth \(maxDepth)") { shared, _ in
        let outer = Self.longList(holding: NSMutableArray(object: shared))
        return [outer, [[outer] as [Any]] as [Any]]
      }
      // Also when a list inside it was itself reused.
      Self.expectSame(maxDepth: maxDepth, "reused, depth \(maxDepth)") { shared, _ in
        let outer = Self.longList(holding: shared)
        return [shared, outer, [[outer] as [Any]] as [Any]]
      }
      // An empty list adds nothing.
      Self.expectSame(maxDepth: maxDepth, "empty, depth \(maxDepth)") { shared, _ in
        for _ in 0..<20 { shared.add(NSMutableArray()) }
        return [shared, [[shared] as [Any]] as [Any]]
      }
    }
  }

  @Test("a list reused as a whole is checked against the depth of that call")
  func recordedDepthOfWholeList() throws {
    let list = Self.longList(holding: Self.strings())
    var memo = CommaList.DateMemo()
    _ = try CommaList.serializingDates(list, depth: 1, maxDepth: 4, memo: &memo) { _ in "" }
    _ = try CommaList.serializingDates(list, depth: 2, maxDepth: 4, memo: &memo) { _ in "" }
    #expect(throws: EncodeError.depthExceeded(maxDepth: 4)) {
      try CommaList.serializingDates(list, depth: 3, maxDepth: 4, memo: &memo) { _ in "" }
    }
  }

  #if canImport(ObjectiveC)
    // MARK: - Changed lists

    @Test("a cyclic list is rebuilt at each occurrence")
    func cyclicListIsNotRecorded() {
      let trace = Self.expectSame { shared, _ in
        shared.add(shared)
        return [shared, shared, NSMutableArray(object: shared)]
      }
      #expect(!trace.contains("S"))
    }

    // MARK: - Custom Objective-C classes

    nonisolated(unsafe) private static var probeKey: UInt8 = 0

    private static func report(_ object: AnyObject, _ name: String) {
      (objc_getAssociatedObject(object, &probeKey) as? Probe)?.call(name)
    }

    /// Replaces the class of `object` with a subclass whose `-class` still names the original, as
    /// key-value observing does. It reports `-class`, `-isKindOfClass:`, `-count` and fast
    /// enumeration.
    private static func hook(_ object: AnyObject, _ probe: Probe) -> AnyObject {
      let original: AnyClass = object_getClass(object)!
      let name = "QsStageEHooked_\(NSStringFromClass(original))"
      objc_setAssociatedObject(object, &probeKey, probe, .OBJC_ASSOCIATION_RETAIN)
      if let known = objc_lookUpClass(name) {
        object_setClass(object, known)
        return object
      }
      let hooked: AnyClass = objc_allocateClassPair(original, name, 0)!
      let classBlock: @convention(block) (AnyObject) -> AnyClass = {
        report($0, "class")
        return original
      }
      class_addMethod(hooked, NSSelectorFromString("class"), imp_implementationWithBlock(classBlock), "#@:")

      typealias Kind = @convention(c) (AnyObject, Selector, AnyClass) -> Bool
      let kindSelector = NSSelectorFromString("isKindOfClass:")
      let kind = unsafeBitCast(class_getMethodImplementation(original, kindSelector)!, to: Kind.self)
      let kindBlock: @convention(block) (AnyObject, AnyClass) -> Bool = {
        report($0, "kind")
        return kind($0, kindSelector, $1)
      }
      class_addMethod(hooked, kindSelector, imp_implementationWithBlock(kindBlock), "B@:#")

      if object is NSArray {
        typealias Enumerate = @convention(c) (AnyObject, Selector, OpaquePointer, OpaquePointer, Int) -> Int
        let selector = NSSelectorFromString("countByEnumeratingWithState:objects:count:")
        let enumerate = unsafeBitCast(
          class_getMethodImplementation(original, selector)!, to: Enumerate.self)
        let block: @convention(block) (AnyObject, OpaquePointer, OpaquePointer, Int) -> Int = {
          report($0, "enumerate")
          return enumerate($0, selector, $1, $2, $3)
        }
        class_addMethod(hooked, selector, imp_implementationWithBlock(block), "Q@:^v^@Q")

        typealias Count = @convention(c) (AnyObject, Selector) -> Int
        let countSelector = NSSelectorFromString("count")
        let count = unsafeBitCast(
          class_getMethodImplementation(original, countSelector)!, to: Count.self)
        let countBlock: @convention(block) (AnyObject) -> Int = {
          report($0, "count")
          return count($0, countSelector)
        }
        class_addMethod(hooked, countSelector, imp_implementationWithBlock(countBlock), "Q@:")
      }
      objc_registerClassPair(hooked)
      object_setClass(object, hooked)
      return object
    }

    /// Objects of built-in classes that are not tagged pointers, so their class can be replaced.
    private static let hookable: [(String, @Sendable () -> AnyObject)] = [
      ("array", { NSMutableArray(array: ["h"]) }),
      ("string", { NSMutableString(string: "h") }),
      ("number", { NSNumber(value: Double.pi * 1e200) }),
      ("date", { NSDate(timeIntervalSinceReferenceDate: -1.0e-300) }),
      ("object", { NSObject() }),
    ]

    @Test("an object with a replaced class is not taken for a built-in one")
    func replacedClass() {
      for (name, make) in Self.hookable {
        // Changing the shared array at any one of the calls must be seen by the later reads.
        for changeAt in 1...12 {
          let places: [(NSMutableArray, AnyObject) -> [Any]] = [
            { [$0, $1, $0] },
            { [$0, NSMutableArray(array: [$1]), $0] },
            { [$0, NSMutableArray(array: [$0, $1, $0])] },
            { [$0, ["y", $1, $0] as [Any], $0] },
          ]
          for (index, place) in places.enumerated() {
            let trace = Self.expectSame("\(name) in place \(index), change at \(changeAt)") { shared, probe in
              probe.onCall = { if $0 == changeAt { shared.add(Self.date) } }
              return place(shared, Self.hook(make(), probe))
            }
            #expect(trace.contains("class"))
          }
        }
      }
    }

    @Test("a list whose class is replaced after it was walked is then read as before")
    func classReplacedDuringTheWalk() {
      let places: [(NSMutableArray) -> [Any]] = [
        { [$0, Self.date, $0] },
        { [[$0, Self.date, $0] as [Any], $0] },
        { [NSMutableArray(array: [$0, Self.date, $0])] },
        { [[$0, $0, Self.date, $0] as [Any]] },
      ]
      for (index, place) in places.enumerated() {
        let trace = Self.expectSame("place \(index)") { shared, probe in
          probe.onCall = {
            guard $0 == 1 else { return }
            // Whether casting an array this short sends `-count` depends on an earlier cast, made
            // when it had at least 6 elements.
            while shared.count > 5 { shared.removeLastObject() }
            _ = Self.hook(shared, probe)
          }
          return place(shared)
        }
        #expect(trace.contains("enumerate"))
      }
    }

    @Test("a list inside itself is read again before it is cut off")
    func cycleReadsCustomElements() {
      let trace = Self.expectSame { shared, probe in
        shared.add(Self.hook(NSObject(), probe))
        shared.add(shared)
        return [shared]
      }
      #expect(trace.contains("class"))
    }

    @Test("a Swift string that wraps a custom NSString keeps its calls")
    func wrappedCustomString() {
      for changeAt in 1...6 {
        let trace = Self.expectSame("change at \(changeAt)") { shared, probe in
          probe.onCall = { if $0 == changeAt { shared.add(Self.date) } }
          let wrapped = Self.customString(probe) as String
          return [shared, [wrapped, "y"] as [Any], shared, [wrapped] as [String], shared, wrapped, shared]
        }
        #expect(trace.contains("kind"))
        // So does a part of it.
        let partTrace = Self.expectSame("part, change at \(changeAt)") { shared, probe in
          probe.onCall = { if $0 == changeAt { shared.add(Self.date) } }
          return [shared, [Self.customString(probe) as String].map { $0[...] } as [Any], shared]
        }
        #expect(partTrace.contains("kind"))
      }
    }

    private static func customString(_ probe: Probe) -> NSString {
      let name = "QsStageEKindString"
      if objc_lookUpClass(name) == nil {
        let custom: AnyClass = objc_allocateClassPair(NSString.self, name, 0)!
        let length: @convention(block) (AnyObject) -> Int = { _ in 1 }
        let character: @convention(block) (AnyObject, Int) -> unichar = { _, _ in 0x71 }
        let copy: @convention(block) (AnyObject, OpaquePointer?) -> Unmanaged<AnyObject> = { object, _ in
          Unmanaged.passRetained(object)
        }
        let kind: @convention(block) (AnyObject, AnyClass) -> Bool = {
          report($0, "kind")
          return $1 == NSString.self || $1 == NSObject.self
        }
        class_addMethod(custom, NSSelectorFromString("length"), imp_implementationWithBlock(length), "Q@:")
        class_addMethod(
          custom, NSSelectorFromString("characterAtIndex:"), imp_implementationWithBlock(character), "S@:Q")
        class_addMethod(custom, NSSelectorFromString("copyWithZone:"), imp_implementationWithBlock(copy), "@@:^v")
        class_addMethod(custom, NSSelectorFromString("isKindOfClass:"), imp_implementationWithBlock(kind), "B@:#")
        objc_registerClassPair(custom)
      }
      let object = class_createInstance(objc_lookUpClass(name), 0)! as AnyObject
      objc_setAssociatedObject(object, &probeKey, probe, .OBJC_ASSOCIATION_RETAIN)
      return unsafeDowncast(object, to: NSString.self)
    }

    // MARK: - The outer list

    /// Adds a date to an array it holds on the fifth read of an element.
    final class ReadCountingArray: NSArray {
      var reads = 0
      let inner = NSMutableArray(object: "s")
      override var count: Int { 2 }
      override func copy(with zone: NSZone? = nil) -> Any { self }
      override func object(at index: Int) -> Any {
        reads += 1
        if reads == 5 { inner.add(Date(timeIntervalSince1970: 0)) }
        return index == 0 ? "k" as NSString : inner
      }
    }

    @Test("the outer list is converted once")
    func outerListIsConvertedOnce() throws {
      let custom = ReadCountingArray()
      // This Swift array still reads its elements from `custom`.
      let list = (custom as NSArray) as [AnyObject]
      let out = try Qs.encode(["a": list], options: EncodeOptions(listFormat: .comma, encodeValuesOnly: true))
      #expect(out == "a=k,s")
      #expect(custom.reads == 4)
    }

    // MARK: - Built-in leaves

    @Test("lists of built-in objects are reused")
    func builtInLeavesAreReused() throws {
      // Has the class of an Objective-C string literal.
      let constant: AnyObject = kCFErrorLocalizedDescriptionKey
      let leaves: [Any] = [
        "x", "a literal of more than fifteen characters", "a literal that is not ASCII: \u{e9}",
        String(repeating: "\u{e9}", count: 30), 1, 1.5, true,
        "x" as NSString, constant, constant as! NSString as String,  // swiftlint:disable:this force_cast
        Substring("part"), Float(1.5), Int8(1), Int64.max, UInt.max,
        NSNumber(value: 1), NSNumber(value: 1e200), NSNull(),
      ]
      for leaf in leaves {
        try #require(CommaList.knownKind(of: leaf) == .leaf, "\(type(of: leaf)): \(leaf)")
        let converted = try #require(NSArray(object: leaf) as Any as? [Any])
        try #require(CommaList.knownKind(of: converted[0]) == .leaf, "\(type(of: leaf)): \(leaf)")
        try Self.requireReuse(leaf: leaf) { [$0, $0] }
        try Self.requireReuse(leaf: leaf) { NSMutableArray(array: [$0, $0]) }
      }
    }
  #else
    /// Reading a Foundation array on Linux converts this to a Swift string, which reads `length`.
    final class CustomString: NSString, @unchecked Sendable {
      var probe: Probe?

      init(_ probe: Probe) {
        self.probe = probe
        super.init(characters: [0x71], length: 1)
      }
      required init(string: String) { super.init(characters: [0x71], length: 1) }
      required init?(coder: NSCoder) { nil }
      required init(stringLiteral: StaticString) { super.init(characters: [0x71], length: 1) }
      required init(extendedGraphemeClusterLiteral: StaticString) { super.init(characters: [0x71], length: 1) }
      required init(unicodeScalarLiteral: StaticString) { super.init(characters: [0x71], length: 1) }

      override var length: Int {
        probe?.call("length")
        return 1
      }
      override func character(at index: Int) -> unichar { 0x71 }
    }

    @Test("a custom string in a Foundation array keeps its calls")
    func customStringInFoundationArray() {
      for changeAt in 1...6 {
        let trace = Self.expectSame("change at \(changeAt)") { shared, probe in
          probe.onCall = { if $0 == changeAt { shared.add(Self.date) } }
          return [shared, NSMutableArray(object: CustomString(probe)), shared]
        }
        #expect(trace.contains("length"))
      }
    }
  #endif
}
