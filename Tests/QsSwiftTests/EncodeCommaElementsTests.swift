import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// `ListFormat.comma` encodes each element on its own and joins them with a literal `,`, so a
/// comma inside an element stays distinguishable from the separator (qs 6.17.2, decision B of
/// the sync programme). Expected values come from Node `qs@6.17.2`.
struct EncodeCommaElementsTests {
  private let comma = EncodeOptions(listFormat: .comma)

  final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Any?] = []
    func add(_ value: Any?) {
      lock.lock()
      storage.append(value)
      lock.unlock()
    }
    var values: [Any?] {
      lock.lock()
      defer { lock.unlock() }
      return storage
    }
  }

  // MARK: - separator and formats

  @Test("the separator is a literal comma; commas inside elements are encoded")
  func literalSeparator() throws {
    #expect(try Qs.encode(["a": ["b", "c", "d"]], options: comma) == "a=b,c,d")
    #expect(try Qs.encode(["a": ["c,d", "e"]], options: comma) == "a=c%2Cd,e")
    #expect(try Qs.encode(["a": [",", "", "c,d%"]], options: comma) == "a=%2C,,c%2Cd%25")
    #expect(try Qs.encode(["a": ["c,d", "e"]], options: comma.copy(encode: false)) == "a=c,d,e")
    #expect(try Qs.encode(["a": ["c,d", "e"]], options: comma.copy(encodeValuesOnly: true)) == "a=c%2Cd,e")
  }

  @Test("RFC 3986, RFC 1738 and WHATWG format each element")
  func formats() throws {
    let value: [String: Any] = ["a": ["a b", "c+d", "e,f"]]
    #expect(try Qs.encode(value, options: comma) == "a=a%20b,c%2Bd,e%2Cf")
    #expect(try Qs.encode(value, options: comma.copy(format: .rfc1738)) == "a=a+b,c%2Bd,e%2Cf")
    #expect(try Qs.encode(["a b": ["c d", 1, true]], options: comma.copy(format: .whatwg)) == "a+b=c+d,1,true")
    #expect(try Qs.encode(["a": ["~ x", "*"]], options: comma.copy(format: .whatwg)) == "a=%7E+x,*")
  }

  @Test("UTF-8 and ISO-8859-1 encode each element")
  func charsets() throws {
    #expect(try Qs.encode(["a": ["ä", "€"]], options: comma) == "a=%C3%A4,%E2%82%AC")
    #expect(try Qs.encode(["a": ["ä", "€"]], options: comma.copy(charset: .isoLatin1)) == "a=%E4,%26%238364%3B")
    #expect(try Qs.encode(["a": ["a b", "c+d"]], options: comma.copy(charset: .isoLatin1)) == "a=a%20b,c%2Bd")
  }

  // MARK: - nulls, empty strings and round-trip markers

  @Test("skipNulls preserves empty strings both inside and outside comma lists")
  func presentEmptyStrings() throws {
    for options in [EncodeOptions(skipNulls: true), comma.copy(skipNulls: true)] {
      #expect(try Qs.encode(["a": "", "b": "1", "c": NSNull()], options: options) == "a=&b=1")
      #expect(try Qs.encode(["a": ["x": ""]], options: options) == "a%5Bx%5D=")
    }
  }

  @Test("nulls and empty strings keep their slots")
  func nullsAndEmptyStrings() throws {
    #expect(try Qs.encode(["a": ["", ""]], options: comma) == "a=,")
    #expect(try Qs.encode(["a": [NSNull(), "x"]], options: comma) == "a=,x")
    #expect(try Qs.encode(["a": [NSNull(), NSNull()]], options: comma.copy(skipNulls: true)) == "a=,")
    // A single empty string is a value; a single null is null.
    for encode in [true, false] {
      let options = comma.copy(encode: encode, skipNulls: true, strictNullHandling: true)
      #expect(try Qs.encode(["a": [""]], options: options) == "a=")
      #expect(try Qs.encode(["a": [NSNull()]], options: options) == "")
    }
    #expect(try Qs.encode(["a": [""]], options: comma.copy(strictNullHandling: true)) == "a=")
    #expect(try Qs.encode(["a": [NSNull()]], options: comma.copy(strictNullHandling: true)) == "a")
    #expect(try Qs.encode(["a": [NSNull()]], options: comma.copy(skipNulls: true)) == "")
    #expect(try Qs.encode(["a": [NSNull()]], options: comma) == "a=")
    #expect(try Qs.encode(["a": [Any]()], options: comma) == "")
    #expect(try Qs.encode(["a": [Any]()], options: comma.copy(allowEmptyLists: true)) == "a[]")
  }

  @Test("a map is a single comma element even with a length or toString field")
  func commaMaps() throws {
    let map: [String: Any] = ["length": 0, "toString": "x"]
    let input: [String: Any] = ["a": [map, [1, map]]]
    for valuesOnly in [true, false] {
      #expect(
        try Qs.encode(input, options: comma.copy(encodeValuesOnly: valuesOnly))
          == "a=%5Bobject%20Object%5D,1%2C%5Bobject%20Object%5D"
      )
    }
    #expect(try Qs.encode(input, options: comma.copy(encode: false)) == "a=[object Object],1,[object Object]")
    let custom = comma.copy(encoder: { value, _, _ in
      if let map = value as? [String: Any] { return map["toString"] as? String ?? "missing" }
      return value as? String ?? ""
    })
    #expect(try Qs.encode(["a": [map]], options: custom) == "a=x")
  }

  @Test("commaRoundTrip marks one-element lists")
  func roundTripMarker() throws {
    let roundTrip = comma.copy(commaRoundTrip: true)
    #expect(try Qs.encode(["a": ["x"]], options: roundTrip) == "a%5B%5D=x")
    #expect(try Qs.encode(["a": ["x"]], options: roundTrip.copy(encodeValuesOnly: true)) == "a[]=x")
    #expect(try Qs.encode(["a": [""]], options: roundTrip) == "a%5B%5D=")
    #expect(try Qs.encode(["a": [NSNull()]], options: roundTrip) == "a%5B%5D=")
    #expect(try Qs.encode(["a": [["x", "y"]]], options: roundTrip) == "a%5B%5D=x%2Cy")
    #expect(try Qs.encode(["a": ["c,d", "e"]], options: roundTrip) == "a=c%2Cd,e")
  }

  @Test("the output decodes back to the same list with comma: true")
  func roundTripsThroughDecode() throws {
    for list in [["c,d", "e", ""], ["a b", "%", ","], ["x"], ["", ""]] {
      let encoded = try Qs.encode(["a": list], options: comma.copy(commaRoundTrip: true))
      #expect(deepEqual(try Qs.decode(encoded, options: .init(comma: true)), ["a": list]), "\(encoded)")
    }
    let iso = try Qs.encode(["a": ["é,", "x"]], options: comma.copy(charset: .isoLatin1))
    #expect(deepEqual(try Qs.decode(iso, options: .init(charset: .isoLatin1, comma: true)), ["a": ["é,", "x"]]))
  }

  // MARK: - nested lists (hazard 2)

  @Test("a nested list is joined as one element and its commas are encoded")
  func nestedLists() throws {
    #expect(try Qs.encode(["a": [["x", "y"], "z"]], options: comma) == "a=x%2Cy,z")
    #expect(
      try Qs.encode(["a": [["x", NSNull(), ["y"]], "z"]], options: comma.copy(encodeValuesOnly: true)) == "a=x%2C%2Cy,z"
    )
    #expect(try Qs.encode(["a": [[Any]()]], options: comma) == "a=")

    var deep: [Any] = ["z"]
    for index in 0..<5 { deep = [deep, "n\(index)"] }
    #expect(try Qs.encode(["a": deep], options: comma) == "a=z%2Cn0%2Cn1%2Cn2%2Cn3,n4")
  }

  @Test("nested comma elements respect depth before serializing a date or calling the encoder")
  func nestedDepth() throws {
    let recorder = Recorder()
    let options = comma.copy(
      dateSerializer: {
        recorder.add($0)
        return "epoch"
      },
      depth: 2
    )
    let input = ["a": [[[Date(timeIntervalSince1970: 0)]]]]
    #expect(throws: EncodeError.depthExceeded(maxDepth: 2)) { try Qs.encode(input, options: options) }
    #expect(recorder.values.isEmpty)
    #expect(try Qs.encode(input, options: options.copy(depth: 3)) == "a=epoch")
    #expect(recorder.values.count == 1)
    let custom = comma.copy(
      encoder: { value, _, _ in
        recorder.add(value)
        return "x"
      },
      depth: 1
    )
    #expect(throws: EncodeError.depthExceeded(maxDepth: 1)) { try Qs.encode(["a": [["x"]]], options: custom) }
    #expect(recorder.values.count == 1)
  }

  @Test("very deep nested lists are joined without recursion")
  func veryDeepNestedList() throws {
    // Swift itself releases nested arrays recursively, so the depth stays within what a
    // test thread's stack can free; the join walks it with an explicit stack.
    var deep: [Any] = ["z"]
    for _ in 0..<2_000 { deep = [deep] }
    #expect(try Qs.encode(["a": [deep, "y"]], options: comma) == "a=z,y")
  }

  @Test("a Foundation list that contains itself is cut at the back-reference")
  func selfContainingList() throws {
    // Accessor-backed cycle: runs on every platform.
    #expect(try Qs.encode(["a": [SelfReferencingArray.make(["x"]), "y"]], options: comma) == "a=x%2C,y")

    #if !os(Linux)
      // A stored cycle cannot be read on Linux: corelibs-foundation bridges the value it reads
      // and recurses into the same container (see SelfReferencingFoundation.swift).
      let cyclic = NSMutableArray(array: ["x"])
      cyclic.add(cyclic)
      defer { cyclic.removeAllObjects() }
      #expect(try Qs.encode(["a": [cyclic, "y"]], options: comma) == "a=x%2C,y")
    #endif
  }

  // MARK: - filters (hazard 1)

  @Test("a value a filter substitutes for the joined list is still encoded")
  func filterReplacementIsEncoded() throws {
    let replacing = FunctionFilter { _, value in value is String ? "new value&b=evil" : value }
    #expect(try Qs.encode(["a": ["x", "y"]], options: comma.copy(filter: replacing)) == "a=new%20value%26b%3Devil")
    // With encodeValuesOnly the joined value is never encoded again, as in qs.
    #expect(
      try Qs.encode(["a": ["x", "y"]], options: comma.copy(encodeValuesOnly: true, filter: replacing))
        == "a=new value&b=evil"
    )
    let identity = FunctionFilter { _, value in value }
    #expect(try Qs.encode(["a": ["x y", "z"]], options: comma.copy(filter: identity)) == "a=x%20y,z")
  }

  // MARK: - custom encoders (hazard 6)

  @Test("a custom encoder sees each element as given, then the key")
  func customEncoderSeesElements() throws {
    let recorder = Recorder()
    final class Marker: Sendable {}
    let marker = Marker()
    let options = comma.copy(
      encoder: { value, charset, format in
        recorder.add(value)
        if value as? Marker === marker { return "marker" }
        return Utils.encode(
          value is [Any] ? "list" : value,
          charset: charset ?? .utf8,
          format: format ?? .rfc3986
        )
      }
    )
    let nested: [Any] = ["x", "y"]
    let out = try Qs.encode(["a b": [1, true, nested, "c,d", marker]], options: options)
    #expect(out == "a%20b=1,true,list,c%2Cd,marker")

    let values = recorder.values
    #expect(values.count == 6)
    #expect(values[0] as? Int == 1)
    #expect(values[1] as? Bool == true)
    #expect(values[2] as? [String] == ["x", "y"])
    #expect(values[3] as? String == "c,d")
    #expect(values[4] as? Marker === marker)
    #expect(values[5] as? String == "a b")
  }

  @Test("with encodeValuesOnly a custom encoder sees only the elements")
  func customEncoderValuesOnly() throws {
    let recorder = Recorder()
    let options = comma.copy(
      encoder: { value, charset, format in
        recorder.add(value)
        return Utils.encode(value, charset: charset ?? .utf8, format: format ?? .rfc3986)
      },
      encodeValuesOnly: true
    )
    #expect(try Qs.encode(["a b": ["p q", "r"]], options: options) == "a b=p%20q,r")
    #expect(recorder.values.compactMap { $0 as? String } == ["p q", "r"])
  }

  @Test("dates in a comma list, nested or not, use the date serializer")
  func dates() throws {
    let date = Date(timeIntervalSince1970: 0)
    let options = comma.copy(dateSerializer: { _ in "epoch" })
    #expect(try Qs.encode(["a": [date, [date, "x"]]], options: options) == "a=epoch,epoch%2Cx")
  }
}
