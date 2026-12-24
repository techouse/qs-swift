#if canImport(ObjectiveC) && (os(macOS) || os(iOS) || os(tvOS) || os(watchOS))
  import Foundation
  import OrderedCollections

  @testable import QsObjC

  #if canImport(Testing)
    import Testing
  #else
    #error("The swift-testing package is required to build tests on Swift 5.x")
  #endif

  /// A Swift caller can hand the Objective-C bridge any `OrderedDictionary`.
  struct ObjCOrderedDictionaryTests {
    @Test("objc-encode: a typed OrderedDictionary is written in its order")
    func typedOrderedDictionary() {
      let typed: OrderedDictionary<String, String> = ["z": "1", "a": "2"]
      let raw = EncodeOptionsObjC()
      raw.encode = false

      let cases: [(Any, String)] = [
        (typed, "z=1&a=2"),
        (["p": typed] as NSDictionary, "p[z]=1&p[a]=2"),
        ([typed] as NSArray, "0[z]=1&0[a]=2"),
      ]
      for (value, expected) in cases {
        var error: NSError?
        #expect(QsBridge.encode(value, options: raw, error: &error) == expected as NSString)
        #expect(error == nil)
      }

      let pair = ["p": typed, "q": "3"] as NSDictionary
      let encoded = QsBridge.encode(pair, options: raw, error: nil) as String?
      #expect(encoded?.contains("p[z]=1&p[a]=2") == true)
      #expect(QsBridge.encode(["p": typed] as NSDictionary) == "p%5Ba%5D=2&p%5Bz%5D=1")

      // Sorting takes another path through the bridge.
      raw.sortKeysCaseInsensitively = true
      #expect(QsBridge.encode(["p": typed] as NSDictionary, options: raw) == "p[a]=2&p[z]=1")
    }
  }
#endif
