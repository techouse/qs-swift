import Foundation

extension CommaList {
  /// Lists already found free of dates during one COMMA preparation, so a shared list is walked
  /// once.
  ///
  /// It is only used until user code may run: a callback, or an override called by a cast or by
  /// reading a list. From then on any list may change, so reuse stops for the rest of the pass.
  internal struct DateMemo {
    /// The work (see `Frame.work`) below which walking a list again is cheap enough.
    static let minWork = 16

    /// The recorded lists, kept alive, with their heights (see `Frame.height`).
    private var recorded: [ObjectIdentifier: (list: Any, height: Int)] = [:]
    private var isOn = true

    mutating func turnOff() {
      isOn = false
      recorded = [:]
    }

    mutating func record(_ list: Any, _ id: ObjectIdentifier, _ work: Int, _ height: Int) {
      if isOn, work >= Self.minWork { recorded[id] = (list, height) }
    }

    /// The height of a recorded built-in array. If `nil`, the array has to be read, so this also
    /// checks whether that would run user code.
    mutating func heightBeforeReading(_ array: NSArray) -> Int? {
      guard isOn else { return nil }
      if let known = recorded[ObjectIdentifier(array)] { return known.height }
      if !CommaList.hasOnlyKnownElements(array) { turnOff() }
      return nil
    }
  }

  internal enum KnownKind {
    /// A scalar whose casts run no user code.
    case leaf
    /// A Swift `[Any]` or `[String]`. It has no identity, so it is not recorded.
    case swiftArray
    /// A built-in `NSArray` or `NSMutableArray` class. Its elements may still be custom objects.
    case foundationArray
  }

  /// The kind of `value` if its exact type is a known built-in one. Runs no user code.
  static func knownKind(of value: Any) -> KnownKind? {
    let type = exactType(of: value)
    #if canImport(ObjectiveC)
      // A Swift string can wrap a custom `NSString`, which the casts would message.
      if type == String.self, let string = value as? String {
        return knownKinds[ObjectIdentifier(exactType(of: string as NSString))]
      }
    #endif
    return knownKinds[ObjectIdentifier(type)]
  }

  /// Whether all elements of a built-in array have a known kind. They must not be converted to
  /// `Any` for this, because that sends `-class` to each of them.
  static func hasOnlyKnownElements(_ array: NSArray) -> Bool {
    #if canImport(ObjectiveC)
      for index in 0..<CFArrayGetCount(array) {
        guard let pointer = CFArrayGetValueAtIndex(array, index) else { return false }
        let element = Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
        guard let type = object_getClass(element), knownKinds[ObjectIdentifier(type)] != nil else {
          return false
        }
      }
      return true
    #else
      return false
    #endif
  }

  #if canImport(ObjectiveC)
    /// The exact type of `value`. `type(of:)` is no use here: it asks an Objective-C object for
    /// its `-class`, which can be overridden. The type stored with an `Any` tells objects from
    /// Swift values, and `object_getClass` reads an object's real class.
    private static func exactType(of value: Any) -> Any.Type {
      func stored<T>(_ value: T) -> Any.Type {
        // `NSArray as? [Any]` stores its elements as `AnyObject`.
        guard T.self is AnyClass || T.self == AnyObject.self else { return T.self }
        return object_getClass(unsafeBitCast(value, to: AnyObject.self)) ?? T.self
      }
      return _openExistential(value, do: stored)
    }
  #else
    private static func exactType(of value: Any) -> Any.Type { type(of: value) }
  #endif

  /// The known types. Foundation classes are private, so they are taken from sample objects.
  ///
  /// Everything else counts as unknown and ends reuse for the rest of the pass, so later shared
  /// lists are walked each time they occur. That includes `Date`, `Data`, dictionaries, other
  /// number and array types, and Foundation's other classes. Methods replaced on a built-in class
  /// itself are not detected.
  private static let knownKinds: [ObjectIdentifier: KnownKind] = {
    var kinds: [ObjectIdentifier: KnownKind] = [
      ObjectIdentifier(Int.self): .leaf,
      ObjectIdentifier(Double.self): .leaf,
      ObjectIdentifier(Bool.self): .leaf,
      ObjectIdentifier([Any].self): .swiftArray,
      ObjectIdentifier([String].self): .swiftArray,
    ]
    var leaves: [Any] = [
      NSMutableString(string: "a"), NSNull(),
      NSNumber(value: 1), NSNumber(value: Int64.max), NSNumber(value: 1.5), NSNumber(value: true),
      1 as NSNumber, Int64.max as NSNumber, 1.5 as NSNumber, true as NSNumber,
    ]
    // Short, long and constant strings, with and without non-ASCII characters.
    let strings = [
      "a", "\u{e9}\u{1F600}", String(repeating: "x", count: 64), "a constant, longer than 15 bytes",
      "a constant that is not ASCII: \u{e9}",
    ]
    for string in strings { leaves += [NSString(string: string), string as NSString] }
    for leaf in leaves { kinds[ObjectIdentifier(exactType(of: leaf))] = .leaf }
    #if canImport(ObjectiveC)
      let text = NSString(string: "a")
      let arrays: [Any] = [
        NSArray(), NSArray(object: text), NSArray(array: [text, text]),
        NSMutableArray(), NSMutableArray(array: [text, text]),
      ]
      for array in arrays { kinds[ObjectIdentifier(exactType(of: array))] = .foundationArray }

      // Objective-C literals (`@"a"`, `@1`, `@1.5`, `@[ @1 ]`). Only the compiler can make these,
      // so the classes are looked up by name, where the system has them.
      let literals: [(String, KnownKind)] = [
        ("__NSCFConstantString", .leaf), ("NSConstantIntegerNumber", .leaf),
        ("NSConstantFloatNumber", .leaf), ("NSConstantDoubleNumber", .leaf),
        ("NSConstantArray", .foundationArray),
      ]
      for (name, kind) in literals {
        if let literal = objc_lookUpClass(name), isSystemClass(literal) {
          kinds[ObjectIdentifier(literal)] = kind
        }
      }
    #else
      // An `NSArray` is not trusted here: reading it converts custom elements, which runs their
      // code and hides their type.
      kinds[ObjectIdentifier(String.self)] = .leaf
    #endif
    return kinds
  }()

  #if canImport(ObjectiveC)
    /// Whether `type` comes from the libraries that define `NSArray` and `NSNumber`.
    private static func isSystemClass(_ type: AnyClass) -> Bool {
      guard let image = class_getImageName(type) else { return false }
      return [NSArray.self, NSNumber.self].contains { (known: AnyClass) in
        class_getImageName(known).map { strcmp($0, image) == 0 } ?? false
      }
    }
  #endif
}
