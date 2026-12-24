import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Every `OrderedDictionary` is written, in its own order, whatever its key and value types are,
/// like `OrderedDictionary<String, Any>`.
struct EncodeOrderedDictionaryTests {
  private typealias Typed = OrderedDictionary<String, String>

  private let typed: Typed = ["z": "1", "a": "2"]

  private final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []
    func add(_ call: String) {
      lock.lock()
      storage.append(call)
      lock.unlock()
    }
    var all: [String] {
      lock.lock()
      defer { lock.unlock() }
      return storage
    }
  }

  private func encode(_ value: Any, _ options: EncodeOptions = EncodeOptions(encode: false)) throws -> String {
    try Qs.encode(value, options: options)
  }

  private static let descending: Sorter = { first, second in
    let lhs = String(describing: first ?? "")
    let rhs = String(describing: second ?? "")
    return lhs == rhs ? 0 : (lhs > rhs ? -1 : 1)
  }

  @Test("at the root, nested and in a list the order is kept")
  func keepsOrder() throws {
    #expect(try encode(typed) == "z=1&a=2")
    #expect(try encode(["p": typed]) == "p[z]=1&p[a]=2")
    #expect(try encode(["p": [typed]]) == "p[0][z]=1&p[0][a]=2")
    #expect(try encode([typed]) == "0[z]=1&0[a]=2")
    // The default encoding sorts, as for `OrderedDictionary<String, Any>`.
    #expect(try encode(typed, EncodeOptions()) == "a=2&z=1")
    #expect(try encode(["p": typed], EncodeOptions()) == "p%5Ba%5D=2&p%5Bz%5D=1")
  }

  @Test("options give the same output as for OrderedDictionary<String, Any>")
  func matchesStringAnyValues() throws {
    var expected = OrderedDictionary<String, Any>()
    var other = OrderedDictionary<String, Any?>()
    let child: Typed = ["k.k": "b c", "j": "~(1)"]
    for (key, value) in [("z", "1 2" as Any), ("m.m", child), ("e", ""), ("a", "é")] {
      expected[key] = value
      other.updateValue(value, forKey: key)
    }

    let options: [EncodeOptions] = [
      EncodeOptions(),
      EncodeOptions(encode: false),
      EncodeOptions(encodeValuesOnly: true),
      EncodeOptions(listFormat: .brackets),
      EncodeOptions(listFormat: .repeatKey),
      EncodeOptions(listFormat: .comma),
      EncodeOptions(listFormat: .comma, encode: false),
      EncodeOptions(allowDots: true),
      EncodeOptions(allowDots: true, encodeDotInKeys: true),
      EncodeOptions(addQueryPrefix: true, format: .rfc1738),
      EncodeOptions(format: .whatwg),
      EncodeOptions(charset: .isoLatin1, charsetSentinel: true),
      EncodeOptions(skipNulls: true),
      EncodeOptions(strictNullHandling: true),
      EncodeOptions(sort: Self.descending),
      EncodeOptions(encode: false, sort: Self.descending),
    ]
    for option in options {
      // The root is compared sorted or percent-encoded: both give a defined order.
      #expect(try encode(other, option) == encode(expected, option))
      #expect(try encode(["p": other], option) == encode(["p": expected], option))
      #expect(try encode(["p": [other]], option) == encode(["p": [expected]], option))
    }
    #expect(
      try encode(["p": other], EncodeOptions(encode: false, format: .rfc1738))
        == "p[z]=1 2&p[e]=&p[a]=é&p[m.m][k.k]=b c&p[m.m][j]=~(1)"
    )
    #expect(try encode(["p": typed], EncodeOptions(format: .whatwg)) == "p%5Ba%5D=2&p%5Bz%5D=1")
  }

  @Test("in a comma list a dictionary is one slot")
  func commaList() throws {
    let comma = EncodeOptions(listFormat: .comma, encode: false)
    #expect(try encode(["p": [typed, "x"] as [Any]], comma) == "p=[object Object],x")
    #expect(
      try encode(["p": [typed] as [Any]], EncodeOptions(listFormat: .comma))
        == "p=%5Bobject%20Object%5D"
    )
    #expect(try encode(["p": [["x", typed] as [Any]] as [Any]], comma) == "p=x,[object Object]")
    // Outside a list the format does not matter.
    #expect(try encode(["p": typed], comma) == "p[z]=1&p[a]=2")
  }

  @Test("a function filter sees the dictionary and its entries")
  func functionFilter() throws {
    let calls = Calls()
    let filter = FunctionFilter { key, value in
      calls.add("\(key):\(value is Typed)")
      return value
    }
    #expect(try encode(["p": typed], EncodeOptions(encode: false, filter: filter)) == "p[z]=1&p[a]=2")
    #expect(calls.all == [":false", "p:true", "p[z]:false", "p[a]:false"])

    let change = FunctionFilter { key, value in key == "p[z]" ? "9" : value }
    #expect(try encode(["p": typed], EncodeOptions(encode: false, filter: change)) == "p[z]=9&p[a]=2")
  }

  @Test("a function filter may return one")
  func functionFilterReturns() throws {
    let replacement = typed
    let atRoot = FunctionFilter { key, value in key.isEmpty ? replacement : value }
    #expect(try encode(["x": "y"], EncodeOptions(encode: false, filter: atRoot)) == "z=1&a=2")

    let atKey = FunctionFilter { key, value in key == "p" ? replacement : value }
    #expect(
      try encode(["p": ["x": "y"]], EncodeOptions(encode: false, filter: atKey)) == "p[z]=1&p[a]=2"
    )
    // A primitive is not promoted to a container.
    #expect(try encode(["p": "s"], EncodeOptions(encode: false, filter: atKey)) == "p=s")
  }

  @Test("an iterable filter picks and orders the keys")
  func iterableFilter() throws {
    let filter = IterableFilter(["p", "a", "missing", "z"])
    #expect(try encode(["p": typed], EncodeOptions(encode: false, filter: filter)) == "p[a]=2&p[z]=1")
    #expect(try encode(typed, EncodeOptions(encode: false, filter: IterableFilter(["a"]))) == "a=2")
  }

  @Test("sort and dots apply")
  func sortAndDots() throws {
    let ascending: Sorter = { first, second in Self.descending(second, first) }
    #expect(try encode(["p": typed], EncodeOptions(encode: false, sort: ascending)) == "p[a]=2&p[z]=1")
    #expect(
      try encode(["p": typed], EncodeOptions(encode: false, sort: Self.descending)) == "p[z]=1&p[a]=2"
    )
    #expect(try encode(["p": typed], EncodeOptions(allowDots: true, encode: false)) == "p.z=1&p.a=2")
    let dotted: Typed = ["a.b": "1"]
    #expect(
      try encode(["p": dotted], EncodeOptions(encodeDotInKeys: true, encodeValuesOnly: true))
        == "p.a%2Eb=1"
    )
  }

  @Test("nil and NSNull values are nulls")
  func nullValues() throws {
    let nulls: OrderedDictionary<String, String?> = ["b": "1", "n": nil, "c": "2"]
    #expect(try encode(nulls) == "b=1&n=&c=2")
    #expect(try encode(["p": nulls]) == "p[b]=1&p[n]=&p[c]=2")
    #expect(try encode(["p": nulls], EncodeOptions(encode: false, skipNulls: true)) == "p[b]=1&p[c]=2")
    #expect(try encode(nulls, EncodeOptions(encode: false, skipNulls: true)) == "b=1&c=2")
    #expect(
      try encode(["p": nulls], EncodeOptions(encode: false, strictNullHandling: true))
        == "p[b]=1&p[n]&p[c]=2"
    )
    let null: OrderedDictionary<String, NSNull> = ["n": NSNull()]
    #expect(try encode(["p": null]) == "p[n]=")
    #expect(try encode(["p": null], EncodeOptions(encode: false, skipNulls: true)).isEmpty)
    let optional: Typed? = typed
    #expect(try encode(["p": optional as Any]) == "p[z]=1&p[a]=2")
    #expect(try encode(["p": [typed, nil] as [Typed?]]) == "p[0][z]=1&p[0][a]=2&p[1]=")
  }

  @Test("an empty one writes nothing")
  func empty() throws {
    #expect(try encode(Typed()).isEmpty)
    #expect(try encode(["p": Typed()]).isEmpty)
    #expect(try encode(["p": [Typed()]]).isEmpty)
    #expect(try encode(["p": Typed(), "q": Typed()], EncodeOptions(allowEmptyLists: true)).isEmpty)
    #expect(
      try encode(["p": [Typed()]], EncodeOptions(listFormat: .comma, encode: false))
        == "p=[object Object]"
    )
  }

  @Test("one that a Foundation container hands back is written too")
  func insideFoundationContainers() throws {
    var any = OrderedDictionary<String, Any>()
    any["z"] = "1"
    any["a"] = "2"
    for value in [typed as Any, any as Any] {
      #expect(try encode(["p": [value] as NSArray]) == "p[0][z]=1&p[0][a]=2")
      #expect(try encode(["p": ["q": value] as NSDictionary]) == "p[q][z]=1&p[q][a]=2")
      #expect(try encode(["p": value] as NSDictionary) == "p[z]=1&p[a]=2")
      #expect(try encode([value] as NSArray) == "0[z]=1&0[a]=2")
      #expect(
        try encode(["p": [value] as NSArray], EncodeOptions(listFormat: .comma, encode: false))
          == "p=[object Object]"
      )
    }
  }

  @Test("dictionaries inside one another")
  func nestedDictionaries() throws {
    let deep: OrderedDictionary<String, Typed> = ["o": typed, "b": ["y": "3"]]
    #expect(try encode(deep) == "o[z]=1&o[a]=2&b[y]=3")
    #expect(try encode(["p": deep]) == "p[o][z]=1&p[o][a]=2&p[b][y]=3")
    let plain: OrderedDictionary<String, [String: String]> = ["o": ["k": "v"]]
    #expect(try encode(["p": plain]) == "p[o][k]=v")
    // Below the root, plain values come before containers, as with `OrderedDictionary<String, Any>`.
    let mixed: OrderedDictionary<String, Any?> = ["o": typed, "s": "3"]
    #expect(try encode(["p": mixed]) == "p[s]=3&p[o][z]=1&p[o][a]=2")
  }

  @Test("a custom encoder sees keys and leaves, and a comma element as it is")
  func customEncoder() throws {
    let calls = Calls()
    let encoder: ValueEncoder = { value, _, _ in
      let text = value is Typed ? "typed" : String(describing: value ?? "nil")
      calls.add(text)
      return text
    }
    #expect(try encode(["p": typed], EncodeOptions(encoder: encoder)) == "p[a]=2&p[z]=1")
    #expect(calls.all == ["p[a]", "2", "p[z]", "1"])
    #expect(
      try encode(["p": [typed] as [Any]], EncodeOptions(encoder: encoder, listFormat: .comma))
        == "p=typed"
    )
  }

  @Test("keys that are not String are written as text")
  func otherKeys() throws {
    let numbers: OrderedDictionary<Int, String> = [2: "b", 1: "a"]
    #expect(try encode(numbers) == "2=b&1=a")
    #expect(try encode(["p": numbers]) == "p[2]=b&p[1]=a")
    let doubles: OrderedDictionary<Double, String> = [2: "b", 1.5: "a"]
    #expect(try encode(["p": doubles]) == "p[2]=b&p[1.5]=a")
    var foundation = OrderedDictionary<NSString, Any>()
    foundation["z"] = "1"
    foundation["a"] = "2"
    #expect(try encode(["p": foundation]) == "p[z]=1&p[a]=2")
    var mixed = OrderedDictionary<AnyHashable, Any>()
    mixed["z"] = "1"
    mixed[7] = "2"
    #expect(try encode(["p": mixed]) == "p[z]=1&p[7]=2")
  }

  @Test("two keys with the same text act as in a plain dictionary")
  func keysWithTheSameText() throws {
    let same: OrderedDictionary<AnyHashable, String> = [1: "int", "x": "mid", "1": "string"]
    // At the root the last one wins, in the place of the first.
    #expect(try encode(same) == "1=string&x=mid")
    // Below the root both are written.
    #expect(try encode(["p": same]) == "p[1]=int&p[x]=mid&p[1]=string")
    #expect(try encode(["p": [same]]) == "p[0][1]=int&p[0][x]=mid&p[0][1]=string")
  }

  @Test("optional keys are all written")
  func optionalKeys() throws {
    let optional: OrderedDictionary<String?, String> = ["z": "1", nil: "2", "a": "3"]
    #expect(try encode(optional) == "z=1&nil=2&a=3")
    #expect(try encode(["p": optional]) == "p[z]=1&p[nil]=2&p[a]=3")
    #expect(try encode(["p": [optional] as NSArray]) == "p[0][z]=1&p[0][nil]=2&p[0][a]=3")
    // The sorter gets the optional itself, described as `Optional("z")`.
    #expect(
      try encode(["p": optional], EncodeOptions(encode: false, sort: Self.descending))
        == "p[nil]=2&p[z]=1&p[a]=3"
    )
    // An optional key and its plain form are two keys with the same text.
    let both: OrderedDictionary<AnyHashable, String> = [AnyHashable(Optional("z")): "1", "z": "2"]
    #expect(try encode(["p": both]) == "p[z]=1&p[z]=2")
    let numbers: OrderedDictionary<Int?, String> = [1: "a", nil: "b"]
    #expect(try encode(["p": numbers]) == "p[1]=a&p[nil]=b")
    let flags: OrderedDictionary<Bool, String> = [true: "1", false: "0"]
    #expect(try encode(["p": flags]) == "p[true]=1&p[false]=0")
  }

  @Test("one inside an AnyHashable is written too")
  func insideAnyHashable() throws {
    let any: OrderedDictionary<String, AnyHashable> = ["z": "1", "a": "2"]
    for value in [typed as AnyHashable, any as AnyHashable] {
      #expect(try encode(["p": value] as [String: AnyHashable]) == "p[z]=1&p[a]=2")
      #expect(try encode(["p": [value]] as [String: [AnyHashable]]) == "p[0][z]=1&p[0][a]=2")
      #expect(try encode([value]) == "0[z]=1&0[a]=2")
      #expect(
        try encode(["p": value] as [String: AnyHashable], EncodeOptions(encode: false, skipNulls: true))
          == "p[z]=1&p[a]=2"
      )
    }
  }

  @Test("a function filter at the root sees the values themselves")
  func functionFilterSeesPlainValues() throws {
    let types = FunctionFilter { key, value in
      guard key.isEmpty, let root = value as? [String: Any] else { return value }
      return root.mapValues { String(describing: type(of: $0)) }
    }
    let options = EncodeOptions(encode: false, filter: types)
    let foundation: OrderedDictionary<NSString, Any> = ["a": 1]
    let mixed: OrderedDictionary<AnyHashable, Any> = ["a": 1]
    #expect(try encode(foundation, options) == "a=Int")
    #expect(try encode(mixed, options) == "a=Int")
    #expect(try encode(["a": 1] as OrderedDictionary<String, Int>, options) == "a=Int")
    // An `Optional` that the caller stored stays one, as in a plain dictionary.
    let stored: OrderedDictionary<AnyHashable, Any> = ["a": Optional(1) as Any]
    #expect(try encode(stored, options) == "a=Optional<Int>")
  }

  @Test("a nil value reaches a filter as nil")
  func nilReachesFilter() throws {
    let nulls: OrderedDictionary<String, String?> = ["n": nil]
    let filter = FunctionFilter { key, value in key == "p[n]" ? "\(value == nil)" : value }
    #expect(try encode(["p": nulls], EncodeOptions(encode: false, filter: filter)) == "p[n]=true")
  }

  @Test("a NaN key is written")
  func nanKey() throws {
    var nans = OrderedDictionary<Double, String>()
    nans.updateValue("a", forKey: .nan)
    #expect(try encode(nans) == "NaN=a")
    #expect(try encode(["p": nans]) == "p[NaN]=a")
    // Two of them share their text, so the last one is kept.
    nans.updateValue("b", forKey: .nan)
    #expect(try encode(nans) == "NaN=b")
    #expect(try encode(["p": nans]) == "p[NaN]=b")
  }

  @Test("the depth limit and cycle detection apply")
  func depthAndCycles() throws {
    let deep: OrderedDictionary<String, Typed> = ["o": typed]
    #expect(throws: EncodeError.depthExceeded(maxDepth: 1)) {
      try encode(["p": deep], EncodeOptions(depth: 1))
    }
    #expect(try encode(["p": deep], EncodeOptions(encode: false, depth: 2)) == "p[o][z]=1&p[o][a]=2")

    let inner = NSMutableDictionary()
    let ordered: OrderedDictionary<String, NSMutableDictionary> = ["k": inner]
    inner["back"] = ordered
    #expect(throws: EncodeError.cyclicObject) { try encode(["p": ordered]) }
    #expect(throws: EncodeError.cyclicObject) { try encode(ordered) }
    #expect(throws: EncodeError.cyclicObject) { try encode(["p": inner], EncodeOptions()) }
  }
}
