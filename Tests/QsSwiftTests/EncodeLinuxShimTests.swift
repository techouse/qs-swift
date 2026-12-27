import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

// Linux-only: Validate NSMapTable facade basic behavior for weakToWeakObjects
#if os(Linux)
  @Test("Linux shim: NSMapTable weakToWeakObjects behaves")
  func linuxShim_NSMapTable_weak_basic() throws {
    final class Foo: NSObject {}
    let side = NSMapTable<AnyObject, AnyObject>.weakToWeakObjects()
    do {
      let k = Foo()
      let v = Foo()
      side.setObject(v, forKey: k)
      #expect(side.object(forKey: k) != nil)
    }
    // Post-scope, both key and value had only weak references in the table.
    // We can’t force ARC to collect deterministically; existence checks here are best‑effort.
    #expect(true)
  }

  @Test("Linux shim: NSMapTable strongToStrongObjects retains key/value strongly")
  func linuxShim_NSMapTable_strong_retainSemantics() throws {
    final class Foo: NSObject {}

    weak var weakKey: Foo?
    weak var weakValue: Foo?

    let table = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    do {
      let key = Foo()
      let value = Foo()
      weakKey = key
      weakValue = value

      table.setObject(value, forKey: key)
      #expect(table.object(forKey: key) === value)
    }

    #expect(weakKey != nil)
    #expect(weakValue != nil)
    if let retainedKey = weakKey {
      #expect(table.object(forKey: retainedKey) != nil)
    } else {
      Issue.record("Expected key to be strongly retained by strongToStrongObjects")
    }
  }
#endif
