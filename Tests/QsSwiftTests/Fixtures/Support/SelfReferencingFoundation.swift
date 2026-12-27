import Foundation

// Foundation containers that contain themselves, built without a stored reference cycle.
//
// An `NSMutableDictionary` or `NSMutableArray` that stores itself cannot be read on Linux:
// swift-corelibs-foundation bridges each value it reads to a Swift collection, which recurses
// into the same container until the stack overflows. These subclasses return themselves from
// the overridden primitive accessors instead, so every platform can run the same cycle tests.
// Darwin tests also keep the stored-cycle fixtures.

/// An `NSDictionary` with fixed string entries plus a `selfKey` entry that is the dictionary
/// itself.
final class SelfReferencingDictionary: NSDictionary, @unchecked Sendable {
  private var entries: [String: String] = [:]
  private var selfKey = "self"

  static func make(_ entries: [String: String], selfKey: String = "self") -> SelfReferencingDictionary {
    let dictionary = SelfReferencingDictionary()
    dictionary.entries = entries
    dictionary.selfKey = selfKey
    return dictionary
  }

  override var count: Int { entries.count + 1 }

  override func object(forKey key: Any) -> Any? {
    guard let key = key as? String else { return nil }
    return key == selfKey ? self : entries[key]
  }

  override func keyEnumerator() -> NSEnumerator {
    (Array(entries.keys).sorted() + [selfKey] as NSArray).objectEnumerator()
  }
}

/// An `NSArray` with fixed leading elements followed by the array itself.
final class SelfReferencingArray: NSArray, @unchecked Sendable {
  private var head: [Any] = []

  static func make(_ head: [Any]) -> SelfReferencingArray {
    let array = SelfReferencingArray()
    array.head = head
    return array
  }

  override var count: Int { head.count + 1 }

  override func object(at index: Int) -> Any { index < head.count ? head[index] : self }
}
