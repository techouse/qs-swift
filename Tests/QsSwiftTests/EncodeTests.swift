import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

struct EncodeTests {
  /// Splits an `&`-delimited query string into sorted segments, preserving duplicate counts,
  /// for tests that pass unordered Swift `Dictionary` literals with `encode: false`.
  func sortedPairs(_ query: String) -> [Substring] {
    query.split(separator: "&", omittingEmptySubsequences: false).sorted()
  }

  @Test("encode - encodes a simple Map to a query string")
  func testEncodeSimpleMapToQueryString() async throws {
    #expect(try Qs.encode(["a": "c"]) == "a=c")
  }

  @Test("encode - normalizes heterogeneous root containers")
  func encode_rootNormalizationVariants() async throws {
    var odNSString = OrderedDictionary<NSString, Any>()
    odNSString["one"] = 1
    odNSString["two"] = 2
    let orderedOutput = try Qs.encode(odNSString, options: EncodeOptions(encode: false))
    #expect(orderedOutput == "one=1&two=2")

    let dictAnyHashable: [AnyHashable: Any] = [1: "one", "two": 2]
    let sortedOutput = try Qs.encode(
      dictAnyHashable,
      options: EncodeOptions(
        encode: false,
        sort: { lhs, rhs in
          let la = String(describing: lhs ?? "")
          let lb = String(describing: rhs ?? "")
          return la.compare(lb).rawValue
        }
      )
    )
    #expect(sortedOutput == "1=one&two=2")

    let nsDict: NSDictionary = ["gamma": "g", 5: "five"]
    let nsOutput = try Qs.encode(
      nsDict,
      options: EncodeOptions(
        encode: false,
        sort: { lhs, rhs in
          let la = String(describing: lhs ?? "")
          let lb = String(describing: rhs ?? "")
          return la.compare(lb).rawValue
        }
      )
    )
    #expect(nsOutput == "5=five&gamma=g")

    let arrayOutput = try Qs.encode(["first", "second"], options: EncodeOptions(encode: false))
    #expect(arrayOutput == "0=first&1=second")
  }

  @Test("encode - Default parameter initializations in _encode method")
  func testDefaultParameterInitializations() async throws {
    // This test targets default initializations
    let result = try Qs.encode(
      ["a": "b"],
      options: EncodeOptions(
        // Force the code to use the default initializations
        listFormat: nil,
        format: .rfc3986,
        commaRoundTrip: nil
      )
    )
    #expect(result == "a=b")

    // Try another approach with a list to trigger the generateArrayPrefix default
    let result2 = try Qs.encode(
      ["a": ["b", "c"]],
      options: EncodeOptions(
        // Force the code to use the default initializations
        listFormat: nil,
        commaRoundTrip: nil
      )
    )
    #expect(result2 == "a%5B0%5D=b&a%5B1%5D=c")

    // Try with comma format to trigger the commaRoundTrip default
    let result3 = try Qs.encode(
      ["a": ["b", "c"]],
      options: EncodeOptions(
        listFormat: .comma,
        commaRoundTrip: nil
      )
    )
    #expect(result3 == "a=b,c")
  }

  @Test("encode - encodes a query string map")
  func testEncodeQueryStringMap() async throws {
    #expect(try Qs.encode(["a": "b"]) == "a=b")
    #expect(try Qs.encode(["a": 1]) == "a=1")
    #expect(try Qs.encode(["a": 1, "b": 2]) == "a=1&b=2")
    #expect(try Qs.encode(["a": "A_Z"]) == "a=A_Z")
    #expect(try Qs.encode(["a": "€"]) == "a=%E2%82%AC")
    #expect(try Qs.encode(["a": ""]) == "a=%EE%80%80")
    #expect(try Qs.encode(["a": "א"]) == "a=%D7%90")
    #expect(try Qs.encode(["a": "𐐷"]) == "a=%F0%90%90%B7")
  }

  @Test("encode - encodes with default parameter values")
  func testEncodeWithDefaultParameterValues() async throws {
    // ListFormat.COMMA, commaRoundTrip default (false), encode=false
    let opts1 = EncodeOptions(listFormat: .comma, encode: false)
    #expect(try Qs.encode(["a": ["b"]], options: opts1) == "a=b")

    // Explicit commaRoundTrip = true appends [] to single-item lists
    let opts2 = EncodeOptions(listFormat: .comma, encode: false, commaRoundTrip: true)
    #expect(try Qs.encode(["a": ["b"]], options: opts2) == "a[]=b")
  }

  @Test("encode - encodes a list")
  func testEncodeList() async throws {
    #expect(try Qs.encode([1234]) == "0=1234")
    #expect(try Qs.encode(["lorem", 1234, "ipsum"]) == "0=lorem&1=1234&2=ipsum")
  }

  @Test("encode - encodes falsy values")
  func testEncodeFalsyValues() async throws {
    #expect(try Qs.encode([String: Any]()) == "")
    #expect(try Qs.encode(nil as Any?) == "")
    #expect(try Qs.encode(nil as Any?, options: EncodeOptions(strictNullHandling: true)) == "")
    #expect(try Qs.encode(false) == "")
    #expect(try Qs.encode(0) == "")
  }

  @Test("encode - adds query prefix")
  func testAddsQueryPrefix() async throws {
    #expect(try Qs.encode(["a": "b"], options: EncodeOptions(addQueryPrefix: true)) == "?a=b")
  }

  @Test("encode - with query prefix, outputs blank string for empty map")
  func testQueryPrefixWithEmptyMap() async throws {
    #expect(try Qs.encode([String: Any](), options: EncodeOptions(addQueryPrefix: true)) == "")
  }

  @Test("encode - encodes nested falsy values")
  func testEncodesNestedFalsyValues() async throws {
    // null represented as NSNull()
    #expect(
      try Qs.encode(["a": ["b": ["c": NSNull()]]]) == "a%5Bb%5D%5Bc%5D="
    )
    #expect(
      try Qs.encode(
        ["a": ["b": ["c": NSNull()]]],
        options: EncodeOptions(strictNullHandling: true)
      ) == "a%5Bb%5D%5Bc%5D"
    )
    #expect(
      try Qs.encode(["a": ["b": ["c": false]]]) == "a%5Bb%5D%5Bc%5D=false"
    )
  }

  @Test("encode - encodes a nested map")
  func testEncodesNestedMap() async throws {
    #expect(try Qs.encode(["a": ["b": "c"]]) == "a%5Bb%5D=c")
    #expect(
      try Qs.encode(["a": ["b": ["c": ["d": "e"]]]])
        == "a%5Bb%5D%5Bc%5D%5Bd%5D=e"
    )
  }

  @Test("encode - encodes a nested map with dots notation")
  func testEncodesNestedMapWithDots() async throws {
    #expect(
      try Qs.encode(["a": ["b": "c"]], options: EncodeOptions(allowDots: true)) == "a.b=c"
    )
    #expect(
      try Qs.encode(["a": ["b": ["c": ["d": "e"]]]], options: EncodeOptions(allowDots: true))
        == "a.b.c.d=e"
    )
  }

  @Test("encode - encodes a complicated map")
  func testEncodesComplicatedMap() async throws {
    #expect(
      try Qs.encode(["a": ["b": "c", "d": "e"]])
        == "a%5Bb%5D=c&a%5Bd%5D=e"
    )
  }

  @Test("encode - encodes an empty value")
  func testEncodesEmptyValue() async throws {
    #expect(try Qs.encode(["a": ""]) == "a=")

    #expect(
      try Qs.encode(["a": NSNull()], options: EncodeOptions(strictNullHandling: true))
        == "a"
    )

    #expect(
      try Qs.encode(["a": "", "b": ""])
        == "a=&b="
    )

    #expect(
      try Qs.encode(
        ["a": NSNull(), "b": ""],
        options: EncodeOptions(strictNullHandling: true)
      )
        == "a&b="
    )

    #expect(
      try Qs.encode(["a": ["b": ""]])
        == "a%5Bb%5D="
    )

    #expect(
      try Qs.encode(["a": ["b": NSNull()]], options: EncodeOptions(strictNullHandling: true))
        == "a%5Bb%5D"
    )

    #expect(
      try Qs.encode(["a": ["b": NSNull()]], options: EncodeOptions(strictNullHandling: false))
        == "a%5Bb%5D="
    )
  }

  @Test("encode - encodes a null map")
  func testEncodesNullMap() async throws {
    var obj: [String: Any?] = [:]
    obj["a"] = "b"
    #expect(try Qs.encode(obj) == "a=b")
  }

  @Test("encode - returns an empty string for invalid input")
  func testReturnsEmptyStringForInvalidInput() async throws {
    #expect(try Qs.encode(nil as Any?) == "")
    #expect(try Qs.encode(false) == "")
    #expect(try Qs.encode("") == "")
  }

  @Test("encode - encodes a map with a null map as a child")
  func testEncodesMapWithNullChildMap() async throws {
    var obj: [String: Any] = ["a": [String: Any]()]
    var child = obj["a"] as? [String: Any] ?? [:]
    child["b"] = "c"
    obj["a"] = child
    #expect(try Qs.encode(obj) == "a%5Bb%5D=c")
  }

  @Test("encode - encodes the weird map from qs")
  func testEncodesWeirdMapFromQs() async throws {
    #expect(
      try Qs.encode(["my weird field": "~q1!2\"'w$5&7/z8)?"])
        == "my%20weird%20field=~q1%212%22%27w%245%267%2Fz8%29%3F"
    )
  }

  @Test("encode - encodes a map using an alternative delimiter")
  func testEncodesMapUsingAlternativeDelimiter() async throws {
    #expect(
      try Qs.encode(["a": "b", "c": "d"], options: EncodeOptions(delimiter: ";"))
        == "a=b;c=d"
    )
  }

  @Test("encode - does not mutate the options argument")
  func testDoesNotMutateOptionsArgument() async throws {
    let options = EncodeOptions()
    _ = try Qs.encode([String: Any](), options: options)
    // If options mutated internally, subsequent encodes with the same instance would differ from a fresh one.
    let out1 = try Qs.encode(["x": "y"], options: options)
    let out2 = try Qs.encode(["x": "y"], options: EncodeOptions())
    #expect(out1 == out2)
  }

  @Test("encode - encodes Spatie map")
  func testEncodesSpatieMap() async throws {
    var filters = OrderedDictionary<String, Any>()
    filters["$or"] = [
      ["date": ["$eq": "2020-01-01"]],
      ["date": ["$eq": "2020-01-02"]],
    ]
    filters["author"] = ["name": ["$eq": "John doe"]]

    let spatie: [String: Any] = ["filters": filters]

    #expect(
      try Qs.encode(spatie, options: EncodeOptions(listFormat: .brackets, encode: false))
        == "filters[$or][][date][$eq]=2020-01-01&filters[$or][][date][$eq]=2020-01-02&filters[author][name][$eq]=John doe"
    )

    #expect(
      try Qs.encode(spatie, options: EncodeOptions(listFormat: .brackets))
        == "filters%5B%24or%5D%5B%5D%5Bdate%5D%5B%24eq%5D=2020-01-01&filters%5B%24or%5D%5B%5D%5Bdate%5D%5B%24eq%5D=2020-01-02&filters%5Bauthor%5D%5Bname%5D%5B%24eq%5D=John%20doe"
    )
  }
}

final class _Recorder: @unchecked Sendable {
  private var items: [String] = []
  private let lock = NSLock()

  func add(_ s: String) {
    lock.lock()
    items.append(s)
    lock.unlock()
  }
  var isEmpty: Bool {
    lock.lock()
    defer { lock.unlock() }
    return items.isEmpty
  }
}
