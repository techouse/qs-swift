import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `autoreleasepool` on Apple platforms, a plain call elsewhere.
private func autoreleasepoolIfAvailable(_ body: () -> Void) {
  #if canImport(ObjectiveC)
    autoreleasepool(invoking: body)
  #else
    body()
  #endif
}

/// Regression and invariant tests for Stage E SWIFT-M13 (Foundation shared-sublist COMMA
/// preprocessing with cross-runtime Darwin + Linux contract preservation).
struct StageECommaDagTests {
  private let comma = EncodeOptions(listFormat: .comma)

  final class MutableArrayBox: @unchecked Sendable {
    let array: NSMutableArray
    init(_ array: NSMutableArray) { self.array = array }
  }

  final class CounterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0
    private var _values: [Any?] = []

    func increment() -> Int {
      lock.lock()
      defer { lock.unlock() }
      _count += 1
      return _count
    }

    var count: Int {
      lock.lock()
      defer { lock.unlock() }
      return _count
    }

    func append(_ value: Any?) {
      lock.lock()
      _values.append(value)
      lock.unlock()
    }

    var values: [Any?] {
      lock.lock()
      defer { lock.unlock() }
      return _values
    }
  }

  final class CountingNSArray: NSArray {
    private var storage: [Any] = []
    private let lock = NSLock()
    private var _reads = 0

    static func make(_ items: [Any]) -> CountingNSArray {
      let arr = CountingNSArray()
      arr.storage = items
      return arr
    }

    var reads: Int {
      lock.lock()
      defer { lock.unlock() }
      return _reads
    }

    override var count: Int { storage.count }

    override func object(at index: Int) -> Any {
      lock.lock()
      _reads += 1
      lock.unlock()
      return storage[index]
    }
  }

  final class MutatingNSArray: NSArray {
    private var storage: [Any] = []
    private var onRead: (@Sendable () -> Void)?
    private let lock = NSLock()
    private var fired = false

    static func make(_ items: [Any], onRead: @escaping @Sendable () -> Void) -> MutatingNSArray {
      let arr = MutatingNSArray()
      arr.storage = items
      arr.onRead = onRead
      return arr
    }

    override var count: Int { storage.count }

    override func object(at index: Int) -> Any {
      var callback: (@Sendable () -> Void)?
      lock.lock()
      if !fired {
        fired = true
        callback = onRead
      }
      lock.unlock()
      callback?()
      return storage[index]
    }
  }

  private static func isSameObject(_ value: Any?, _ expected: AnyObject) -> Bool {
    guard let value, type(of: value) is AnyClass else { return false }
    return (value as AnyObject) === expected
  }

  private static func makeMutableDag(depth: Int, leaf: Any = "x" as NSString) -> NSMutableArray {
    var node = NSMutableArray(object: leaf)
    for _ in 0..<depth {
      let parent = NSMutableArray()
      parent.add(node)
      parent.add(node)
      node = parent
    }
    return node
  }

  #if !os(Linux)
    @Test("Darwin: clean NSMutableArray DAG stays linear at depth 40 and preserves root identity")
    func darwinCleanMutableDagDepth40() throws {
      // Fails instead of hanging if nothing is reused.
      try StageECommaReferenceTests.requireReuse(leaf: "x" as NSString) { [$0, $0] }
      // Depth 40 has 2^41 - 1 (~2.2 trillion) logical visits without memoisation.
      let dag = Self.makeMutableDag(depth: 40)
      let recorder = CounterBox()
      let options = comma.copy(
        encoder: { value, _, _ in
          recorder.append(value)
          return "."
        },
        encodeValuesOnly: true
      )
      let out = try Qs.encode(["a": [dag]], options: options)
      #expect(out == "a=.")
      #expect(recorder.values.count == 1)
      #expect(Self.isSameObject(recorder.values[0], dag))
    }

    @Test("Darwin: stored NSMutableArray self-cycle and indirect cycle are never cached")
    func darwinStoredCycles() throws {
      let selfCycle = NSMutableArray(array: ["x"])
      selfCycle.add(selfCycle)
      defer { selfCycle.removeAllObjects() }
      #expect(
        try Qs.encode(["a": [selfCycle, selfCycle]], options: comma.copy(encodeValuesOnly: true))
          == "a=x%2C,x%2C"
      )

      let a = NSMutableArray(array: ["a"])
      let b = NSMutableArray(array: ["b"])
      a.add(b)
      b.add(a)
      defer {
        a.removeAllObjects()
        b.removeAllObjects()
      }
      #expect(
        try Qs.encode(["a": [a, a]], options: comma.copy(encodeValuesOnly: true))
          == "a=a%2Cb%2C,a%2Cb%2C"
      )
    }
  #endif

  @Test("a wide shared child in a native Swift array keeps its identity")
  func wideSharedChild() throws {
    let child = NSMutableArray(array: Array(repeating: "x" as NSString, count: 40))
    let wide: [Any] = Array(repeating: child, count: 40)
    let recorder = CounterBox()
    let options = comma.copy(
      encoder: { value, _, _ in
        recorder.append(value)
        return "."
      },
      encodeValuesOnly: true
    )
    let out = try Qs.encode(["a": wide], options: options)
    #expect(out == "a=" + Array(repeating: ".", count: 40).joined(separator: ","))
    #expect(recorder.values.count == 40)
    for item in recorder.values {
      #expect(Self.isSameObject(item, child))
    }
  }

  @Test("depth boundary is enforced identically for cached shared children (shallow-then-deep and deep-then-shallow)")
  func depthBoundaryOnCachedSubgraph() throws {
    let bigLeaf = NSMutableArray(array: Array(repeating: "k" as NSString, count: 20))
    let shallowThenDeep = NSMutableArray(array: [
      NSMutableArray(array: [bigLeaf]),
      NSMutableArray(array: [NSMutableArray(array: [NSMutableArray(array: [bigLeaf])])]),
    ])
    let deepThenShallow = NSMutableArray(array: [
      NSMutableArray(array: [NSMutableArray(array: [NSMutableArray(array: [bigLeaf])])]),
      NSMutableArray(array: [bigLeaf]),
    ])

    for input in [shallowThenDeep, deepThenShallow] {
      #expect(throws: EncodeError.depthExceeded(maxDepth: 5)) {
        try Qs.encode(["a": [input]], options: comma.copy(depth: 5))
      }
      let ok = try Qs.encode(["a": [input]], options: comma.copy(depth: 6))
      #expect(ok.hasPrefix("a=k%2Ck"))
    }

    // Empty child does not add extra depth beyond its non-empty parent.
    let twentyEmpties = NSMutableArray(array: (0..<20).map { _ in NSMutableArray() })
    let emptyNested: [Any] = [
      [twentyEmpties],
      [[[twentyEmpties]]],
    ]
    #expect(throws: EncodeError.depthExceeded(maxDepth: 5)) {
      try Qs.encode(["a": [emptyNested]], options: comma.copy(depth: 5))
    }
    let okEmpty = try Qs.encode(["a": [emptyNested]], options: comma.copy(depth: 6))
    #expect(okEmpty.hasPrefix("a=%2C"))

    // Depth check precedes accessor self-cycle cutting.
    let selfRef = SelfReferencingArray.make(["x"])
    #expect(throws: EncodeError.depthExceeded(maxDepth: 1)) {
      try Qs.encode(["a": [selfRef]], options: comma.copy(depth: 1))
    }
    #expect(try Qs.encode(["a": [selfRef]], options: comma.copy(depth: 2)) == "a=x%2C")
  }

  @Test("NSDate and Date inside shared subgraph invoke serializer for every logical occurrence")
  func sharedDateAndNSDate() throws {
    let date = Date(timeIntervalSince1970: 0)
    let nsDate = NSDate(timeIntervalSince1970: 1_000)
    let shared = NSMutableArray(array: [date, nsDate])
    let counter = CounterBox()
    let options = comma.copy(
      encoder: { _, _, _ in "." },
      dateSerializer: { _ in "D\(counter.increment())" },
      encodeValuesOnly: true
    )
    let out = try Qs.encode(["a": [shared, shared]], options: options)
    #expect(out == "a=.,.")
    #expect(counter.count == 4)
  }

  @Test("Astra counterexample: mutating cached NSMutableArray sibling invalidates cache")
  func mutatingSiblingInvalidatesCache() throws {
    let d1 = Date(timeIntervalSince1970: 0)
    let d2 = Date(timeIntervalSince1970: 86_400)

    // Empty shared and 20-element shared (above minCacheSubtreeWork threshold)
    for initialCount in [0, 20] {
      let shared = NSMutableArray(array: Array(repeating: "k" as NSString, count: initialCount))
      let sharedBox = MutableArrayBox(shared)
      let counter = CounterBox()
      let captured = CounterBox()
      let options = comma.copy(
        encoder: { value, _, _ in
          captured.append(value)
          return "."
        },
        dateSerializer: { _ in
          let callIndex = counter.increment()
          if callIndex == 1 {
            sharedBox.array.add(d2)
          }
          return "T\(callIndex)"
        },
        encodeValuesOnly: true
      )
      let out = try Qs.encode(["a": [shared, d1, shared] as [Any]], options: options)
      #expect(out == "a=.,.,.")
      #expect(counter.count == 2)
      #expect(Self.isSameObject(captured.values[0], shared))
      #expect(captured.values[1] as? String == "T1")
      let second = try #require(captured.values[2] as? [Any])
      #expect(second.count == initialCount + 1)
      #expect(second.last as? String == "T2")
    }

    // Deepening previously cached sibling inside dateSerializer triggers depthExceeded on reuse!
    let sDeep = NSMutableArray(array: Array(repeating: "k" as NSString, count: 20))
    let sDeepBox = MutableArrayBox(sDeep)
    let deepOptions = comma.copy(
      dateSerializer: { _ in
        sDeepBox.array.add(NSMutableArray(array: [NSMutableArray(array: [NSMutableArray(object: "deep" as NSString)])]))
        return "D"
      },
      depth: 3
    )
    #expect(throws: EncodeError.depthExceeded(maxDepth: 3)) {
      try Qs.encode(["a": [sDeep, d1, sDeep] as [Any]], options: deepOptions)
    }
  }

  private final class WeakArray: @unchecked Sendable {
    weak var array: NSMutableArray?
  }

  @Test("a list that the date serializer removes from its parent is released during the callback")
  func removedListIsReleasedDuringCallback() throws {
    let removed = WeakArray()
    let released = CounterBox()
    let parent = NSMutableArray()
    autoreleasepoolIfAvailable {
      let child = NSMutableArray(array: Array(repeating: "k" as NSString, count: 300))
      parent.add(child)
      removed.array = child
    }
    let box = MutableArrayBox(parent)
    let options = comma.copy(dateSerializer: { _ in
      released.append(removed.array != nil)
      autoreleasepoolIfAvailable { box.array.removeAllObjects() }
      released.append(removed.array == nil)
      return "T"
    })
    // `parent` was searched, and could be remembered, before the date is met.
    let out = try Qs.encode(["a": [parent, Date(timeIntervalSince1970: 0)] as [Any]], options: options)
    #expect(out == "a=,T")
    #expect(released.values.map { $0 as? Bool } == [true, true])
  }

  @Test("an edit of the list being searched does not change what is written for it")
  func editAfterReplacedDate() throws {
    let edits: [(String, @Sendable (NSMutableArray) -> Void)] = [
      ("replace the tail", { $0.replaceObject(at: 2, with: "new") }),
      ("append a string", { $0.add("more") }),
      ("remove the last item", { $0.removeLastObject() }),
      ("append a date", { $0.add(Date(timeIntervalSince1970: 3)) }),
      ("insert at the head", { $0.insert("head", at: 0) }),
    ]
    for (name, edit) in edits {
      let list = NSMutableArray(array: [Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2), "tail"])
      let box = MutableArrayBox(list)
      let counter = CounterBox()
      let options = comma.copy(
        dateSerializer: { _ in
          let call = counter.increment()
          // The first date was already replaced by its text.
          if call == 2 { edit(box.array) }
          return "T\(call)"
        },
        encode: false
      )
      let out = try Qs.encode(["a": ["p", list] as [Any]], options: options)
      #expect(out == "a=p,T1,T2,tail", "\(name)")
      #expect(counter.count == 2, "\(name)")
    }
  }

  @Test("custom NSArray subclasses are never cached and invalidate sibling caches")
  func customNSArraySubclassesNotCached() throws {
    let counting = CountingNSArray.make(Array(repeating: "x", count: 20))
    let out = try Qs.encode(
      ["a": [counting, counting] as [Any]],
      options: comma.copy(encoder: { _, _, _ in "." }, encodeValuesOnly: true)
    )
    #expect(out == "a=.,.")
    #expect(counting.reads == 80)  // The reference walk reads each slot twice per occurrence.

    // Mutating custom NSArray subclass invalidates previously cached 20-element sibling without Date!
    let sib = NSMutableArray(array: Array(repeating: "k" as NSString, count: 20))
    let sibBox = MutableArrayBox(sib)
    let d2 = Date(timeIntervalSince1970: 86_400)
    let mutArray = MutatingNSArray.make(["m"]) {
      sibBox.array.add(d2)
    }
    let counter = CounterBox()
    let captured = CounterBox()
    let outMut = try Qs.encode(
      ["a": [sib, mutArray, sib] as [Any]],
      options: comma.copy(
        encoder: { value, _, _ in
          captured.append(value)
          return "."
        },
        dateSerializer: { _ in "M\(counter.increment())" },
        encodeValuesOnly: true
      )
    )
    #expect(outMut == "a=.,.,.")
    #expect(counter.count == 1)
    let rebuilt = try #require(captured.values[2] as? [Any])
    #expect(rebuilt.last as? String == "M1")
  }

  @Test("native Swift arrays, NSNull, Data, and equal non-identical arrays preserve exact semantics")
  func nativeSwiftAndSpecialValues() throws {
    let e1 = NSMutableArray(array: ["x", "y"])
    let e2 = NSMutableArray(array: ["x", "y"])
    let seen = CounterBox()
    let outEq = try Qs.encode(
      ["a": [e1, e2] as [Any]],
      options: comma.copy(
        encoder: { value, _, _ in
          seen.append(value)
          return "."
        },
        encodeValuesOnly: true
      )
    )
    #expect(outEq == "a=.,.")
    #expect(Self.isSameObject(seen.values[0], e1))
    #expect(Self.isSameObject(seen.values[1], e2))
    #expect(!Self.isSameObject(seen.values[0], e2))

    let payload = Data("hi".utf8)
    let specialItems: [Any] =
      Array(repeating: payload, count: 10) + [NSNull()] + Array(repeating: "z", count: 10)
    let special = NSMutableArray(array: specialItems)
    let control = NSMutableArray(array: specialItems)
    let outSpecial = try Qs.encode(
      ["a": [special, special] as [Any]],
      options: comma.copy(encodeValuesOnly: true)
    )
    let outControl = try Qs.encode(
      ["a": [control, NSMutableArray(array: specialItems)] as [Any]],
      options: comma.copy(encodeValuesOnly: true)
    )
    #expect(outSpecial == outControl)
    #expect(outSpecial.contains("%2C%2Cz"))

    // Native Swift [Any] control remains value-based.
    var native: [Any] = ["x"]
    for _ in 0..<6 { native = [native, native] }
    #expect(
      try Qs.encode(["a": [native]], options: comma.copy(encoder: { _, _, _ in "." }, encodeValuesOnly: true))
        == "a=."
    )
  }

  final class MutatingNSDate: NSDate, @unchecked Sendable {
    private let underlying: TimeInterval
    private var onRead: (@Sendable () -> Void)?
    private let lock = NSLock()
    private var fired = false

    #if os(Linux)
      required init(timeIntervalSinceReferenceDate ti: TimeInterval) {
        self.underlying = ti
        super.init(timeIntervalSinceReferenceDate: ti)
      }
    #else
      override init(timeIntervalSinceReferenceDate ti: TimeInterval) {
        self.underlying = ti
        super.init()
      }
    #endif

    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    static func make(
      timeIntervalSinceReferenceDate ti: TimeInterval,
      onRead: @escaping @Sendable () -> Void
    ) -> MutatingNSDate {
      let d = MutatingNSDate(timeIntervalSinceReferenceDate: ti)
      d.onRead = onRead
      return d
    }

    override var timeIntervalSinceReferenceDate: TimeInterval {
      var cb: (@Sendable () -> Void)?
      lock.lock()
      if !fired {
        fired = true
        cb = onRead
      }
      lock.unlock()
      cb?()
      return underlying
    }
  }

  @Test("custom NSDate subclass and boxed Optional<NSMutableArray> invalidate cache before bridging")
  func customNSDateAndBoxedOptional() throws {
    let d2 = Date(timeIntervalSince1970: 86_400)
    let sib = NSMutableArray(array: Array(repeating: "k" as NSString, count: 20))
    let sibBox = MutableArrayBox(sib)
    let evilDate = MutatingNSDate.make(timeIntervalSinceReferenceDate: 0) {
      sibBox.array.add(d2)
    }
    let counter = CounterBox()
    let captured = CounterBox()
    let outDate = try Qs.encode(
      ["a": [sib, [evilDate] as [Any], sib] as [Any]],
      options: comma.copy(
        encoder: { value, _, _ in
          captured.append(value)
          return "."
        },
        dateSerializer: { _ in "D\(counter.increment())" },
        encodeValuesOnly: true
      )
    )
    #expect(outDate == "a=.,.,.")
    #expect(counter.count == 2)
    let second = try #require(captured.values[2] as? [Any])
    #expect(second.last as? String == "D2")

    // Boxed Optional<MutatingNSArray> invalidates cache BEFORE reading elements
    let sibOpt = NSMutableArray(array: Array(repeating: "k" as NSString, count: 20))
    let sibOptBox = MutableArrayBox(sibOpt)
    let mutOpt: MutatingNSArray? = MutatingNSArray.make(["m"]) {
      sibOptBox.array.add(d2)
    }
    let counterOpt = CounterBox()
    let capturedOpt = CounterBox()
    let outOpt = try Qs.encode(
      ["a": [sibOpt, [mutOpt as Any] as [Any], sibOpt] as [Any]],
      options: comma.copy(
        encoder: { value, _, _ in
          capturedOpt.append(value)
          return "."
        },
        dateSerializer: { _ in "O\(counterOpt.increment())" },
        encodeValuesOnly: true
      )
    )
    #expect(outOpt == "a=.,.,.")
    #expect(counterOpt.count == 1)
    let secondOpt = try #require(capturedOpt.values[2] as? [Any])
    #expect(secondOpt.last as? String == "O1")
  }
}
