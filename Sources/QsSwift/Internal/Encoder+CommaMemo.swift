import Foundation

extension CommaList {
  /// Lists already found free of dates during one COMMA preparation, so a shared list is walked
  /// once.
  ///
  /// Only built-in Foundation arrays on Apple platforms are recorded. Swift arrays have no
  /// identity, and on Linux nothing is reused (see ``knownKinds``).
  ///
  /// Reuse stops for the rest of the pass before user code may run, because that can change any
  /// list. User code is a callback, or an override called by a cast or by reading a list.
  internal struct DateMemo {
    /// The work (see `Frame.work`) below which walking a list again is cheap enough.
    static let minWork = 16

    /// The recorded lists, kept alive, with their heights (see `Frame.height`).
    private var recorded: [ObjectIdentifier: (list: NSArray, height: Int)] = [:]
    private var isOn = true

    mutating func turnOff() {
      isOn = false
      recorded = [:]
    }

    /// Records `list` if walking it again is worth avoiding. Returns whether it did.
    mutating func record(_ list: NSArray, _ work: Int, _ height: Int) -> Bool {
      guard isOn, work >= Self.minWork else { return false }
      recorded[ObjectIdentifier(list)] = (list, height)
      return true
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
      if type == Substring.self, let part = value as? Substring {
        return knownKinds[ObjectIdentifier(exactType(of: part.base as NSString))]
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
  /// number and array types, and Foundation's other classes. Long arrays can have such a class: on
  /// macOS 27, a `copy` of a mutable array with more than 5 elements and an `NSArray(array:)` with
  /// more than 256. It also includes the classes of Objective-C number and array literals (`@1`,
  /// `@[ @"a" ]`), which no public API gives a sample of: lists that hold such literals are walked
  /// each time. Methods replaced on a built-in class itself are not detected.
  private static let knownKinds: [ObjectIdentifier: KnownKind] = {
    var kinds: [ObjectIdentifier: KnownKind] = [
      ObjectIdentifier([Any].self): .swiftArray,
      ObjectIdentifier([String].self): .swiftArray,
    ]
    let scalars: [Any.Type] = [
      Bool.self, Double.self, Float.self,
      Int.self, Int8.self, Int16.self, Int32.self, Int64.self,
      UInt.self, UInt8.self, UInt16.self, UInt32.self, UInt64.self,
    ]
    for scalar in scalars { kinds[ObjectIdentifier(scalar)] = .leaf }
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

      // A string constant of a system library has the class of an Objective-C `@"a"`.
      let constant = CFRunLoopMode.defaultMode.rawValue as NSString
      kinds[ObjectIdentifier(exactType(of: constant))] = .leaf
    #else
      // An `NSArray` is not trusted here: reading it converts custom elements, which runs their
      // code and hides their type.
      kinds[ObjectIdentifier(String.self)] = .leaf
      kinds[ObjectIdentifier(Substring.self)] = .leaf
    #endif
    return kinds
  }()
}
