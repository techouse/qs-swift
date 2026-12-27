import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  @Test("qs 6.16: dotted top-level leaves respect key encoding modes")
  func qs6160_dottedRootLeaves() throws {
    let input = ["a.b": "c"]
    for allowDots in [nil, false, true] as [Bool?] {
      #expect(
        try Qs.encode(input, options: EncodeOptions(allowDots: allowDots, encodeDotInKeys: true))
          == "a%252Eb=c"
      )
    }
    #expect(
      try Qs.encode(input, options: EncodeOptions(encodeDotInKeys: true, encodeValuesOnly: true))
        == "a%2Eb=c"
    )
    #expect(
      try Qs.encode(input, options: EncodeOptions(encode: false, encodeDotInKeys: true)) == "a%2Eb=c"
    )
    #expect(
      try Qs.encode(["a.b": NSNull()], options: EncodeOptions(encodeDotInKeys: true, strictNullHandling: true))
        == "a%252Eb"
    )
    #expect(
      try Qs.encode(["a.b": NSNull()], options: EncodeOptions(encodeDotInKeys: true, skipNulls: true)) == ""
    )
    let encoded = try Qs.encode(input, options: EncodeOptions(encodeDotInKeys: true))
    #expect(try Qs.decode(encoded, options: DecodeOptions(decodeDotInKeys: true))["a.b"] as? String == "c")
    let valuesOnly = try Qs.decode("a%2Eb=c", options: DecodeOptions(decodeDotInKeys: true))
    #expect((valuesOnly["a"] as? [String: Any])?["b"] as? String == "c")
  }

  @Test("qs 6.16: dotted root prefixes affect filter and encoder transformations")
  func qs6160_dottedRootTransforms() throws {
    let filter = FunctionFilter { prefix, value in
      prefix == "a%2Eb" ? "changed" : value
    }
    #expect(
      try Qs.encode(["a.b": "c"], options: EncodeOptions(encodeDotInKeys: true, filter: filter))
        == "a%252Eb=changed"
    )
    let encoder: ValueEncoder = { value, _, _ in
      let token = value as? String ?? ""
      return token == "a%2Eb" ? "literal-dot" : token
    }
    #expect(
      try Qs.encode(["a.b": "c"], options: EncodeOptions(encoder: encoder, encodeDotInKeys: true))
        == "literal-dot=c"
    )
  }

  @Test("qs 6.16: encode depth boundaries and option copies")
  func qs6160_depthBoundaries() throws {
    let nested = ["a": ["b": "c"]]
    let deep = ["a": ["b": ["c": ["d": "e"]]]]
    let bounded = EncodeOptions(depth: 0)

    #expect(try Qs.encode(["a": "b"], options: bounded) == "a=b")
    #expect(throws: EncodeError.depthExceeded(maxDepth: 0)) {
      try Qs.encode(nested, options: bounded)
    }
    #expect(throws: EncodeError.depthExceeded(maxDepth: 0)) {
      try Qs.encode(nested, options: bounded.copy(encode: false))
    }
    #expect(try Qs.encode(nested, options: bounded.copy(depth: 1)) == "a%5Bb%5D=c")
    #expect(throws: EncodeError.depthExceeded(maxDepth: 2)) {
      try Qs.encode(deep, options: EncodeOptions(depth: 2))
    }
    #expect(try Qs.encode(deep, options: EncodeOptions(depth: 3)) == "a%5Bb%5D%5Bc%5D%5Bd%5D=e")
    #expect(try Qs.encode(deep, options: bounded.copy(depth: .max)) == "a%5Bb%5D%5Bc%5D%5Bd%5D=e")
    #expect(try Qs.encode(deep) == "a%5Bb%5D%5Bc%5D%5Bd%5D=e")
  }

  @Test("qs 6.16: arrays, empty frames, and negative encode depth")
  func qs6160_depthArraysAndEmptyFrames() throws {
    for format in [ListFormat.comma, .indices] {
      #expect(throws: EncodeError.depthExceeded(maxDepth: 0)) {
        try Qs.encode(["a": ["x", "y"]], options: EncodeOptions(listFormat: format, depth: 0))
      }
    }
    #expect(
      try Qs.encode(["a": ["x", "y"]], options: EncodeOptions(listFormat: .comma, depth: 1))
        == "a=x,y"
    )
    #expect(
      try Qs.encode(["a": ["x", "y"]], options: EncodeOptions(depth: 1))
        == "a%5B0%5D=x&a%5B1%5D=y"
    )
    let empty: [String: Any] = [:]
    #expect(try Qs.encode(empty, options: EncodeOptions(depth: 0)) == "")
    #expect(try Qs.encode(["a": empty], options: EncodeOptions(depth: 0)) == "")
    #expect(throws: EncodeError.depthExceeded(maxDepth: 0)) {
      try Qs.encode(["a": ["b": empty]], options: EncodeOptions(depth: 0))
    }
    #expect(throws: EncodeError.depthExceeded(maxDepth: -1)) {
      try Qs.encode(["a": "b"], options: EncodeOptions(depth: -1))
    }
    #expect(try Qs.encode(nil, options: EncodeOptions(depth: -1)) == "")
  }

  @Test("qs 6.16: over-depth leaves fail before filtering or null handling")
  func qs6160_depthBeforeLeafFilter() throws {
    let omitLeaf = FunctionFilter { prefix, value in
      if prefix == "a[b]" { return Undefined() }
      return value
    }
    let nested = ["a": ["b": "c"]]
    #expect(throws: EncodeError.depthExceeded(maxDepth: 0)) {
      try Qs.encode(nested, options: EncodeOptions(filter: omitLeaf, depth: 0))
    }
    #expect(try Qs.encode(nested, options: EncodeOptions(filter: omitLeaf, depth: 1)) == "")
    #expect(throws: EncodeError.depthExceeded(maxDepth: 0)) {
      try Qs.encode(["a": ["b": NSNull()]], options: EncodeOptions(depth: 0))
    }
    let replaceContainer = FunctionFilter { prefix, value in
      prefix == "a" ? "replacement" : value
    }
    #expect(
      try Qs.encode(nested, options: EncodeOptions(filter: replaceContainer, depth: 0))
        == "a=replacement"
    )
  }

  @Test("encode - dot in key with allowDots/encodeDotInKeys combinations")
  func testEncodeDotInKeyCombinations() async throws {
    // allowDots=false, encodeDotInKeys=false
    #expect(
      try Qs.encode(
        ["name.obj": ["first": "John", "last": "Doe"]],
        options: EncodeOptions(allowDots: false, encodeDotInKeys: false)
      ) == "name.obj%5Bfirst%5D=John&name.obj%5Blast%5D=Doe"
    )

    // allowDots=true, encodeDotInKeys=false
    #expect(
      try Qs.encode(
        ["name.obj": ["first": "John", "last": "Doe"]],
        options: EncodeOptions(allowDots: true, encodeDotInKeys: false)
      ) == "name.obj.first=John&name.obj.last=Doe"
    )

    // allowDots=false, encodeDotInKeys=true
    #expect(
      try Qs.encode(
        ["name.obj": ["first": "John", "last": "Doe"]],
        options: EncodeOptions(allowDots: false, encodeDotInKeys: true)
      ) == "name%252Eobj%5Bfirst%5D=John&name%252Eobj%5Blast%5D=Doe"
    )

    // allowDots=true, encodeDotInKeys=true
    #expect(
      try Qs.encode(
        ["name.obj": ["first": "John", "last": "Doe"]],
        options: EncodeOptions(allowDots: true, encodeDotInKeys: true)
      ) == "name%252Eobj.first=John&name%252Eobj.last=Doe"
    )

    // nested with allowDots=true, encodeDotInKeys=false
    #expect(
      try Qs.encode(
        ["name.obj.subobject": ["first.godly.name": "John", "last": "Doe"]],
        options: EncodeOptions(allowDots: true, encodeDotInKeys: false)
      ) == "name.obj.subobject.first.godly.name=John&name.obj.subobject.last=Doe"
    )

    // nested with allowDots=false, encodeDotInKeys=true
    #expect(
      try Qs.encode(
        ["name.obj.subobject": ["first.godly.name": "John", "last": "Doe"]],
        options: EncodeOptions(allowDots: false, encodeDotInKeys: true)
      )
        == "name%252Eobj%252Esubobject%5Bfirst.godly.name%5D=John&name%252Eobj%252Esubobject%5Blast%5D=Doe"
    )

    // nested with allowDots=true, encodeDotInKeys=true
    #expect(
      try Qs.encode(
        ["name.obj.subobject": ["first.godly.name": "John", "last": "Doe"]],
        options: EncodeOptions(allowDots: true, encodeDotInKeys: true)
      )
        == "name%252Eobj%252Esubobject.first%252Egodly%252Ename=John&name%252Eobj%252Esubobject.last=Doe"
    )
  }

  @Test("encode - encodeDotInKeys=true auto-sets allowDots when unspecified")
  func testEncodeDotInKeysAutoAllowDots() async throws {
    #expect(
      try Qs.encode(
        ["name.obj.subobject": ["first.godly.name": "John", "last": "Doe"]],
        options: EncodeOptions(encodeDotInKeys: true)
      )
        == "name%252Eobj%252Esubobject.first%252Egodly%252Ename=John&name%252Eobj%252Esubobject.last=Doe"
    )
  }

  @Test("encode - encodeDotInKeys with allowDots and encodeValuesOnly")
  func testEncodeDotInKeysWithEncodeValuesOnly() async throws {
    #expect(
      try Qs.encode(
        ["name.obj": ["first": "John", "last": "Doe"]],
        options: EncodeOptions(
          allowDots: true,
          encodeDotInKeys: true,
          encodeValuesOnly: true
        )
      ) == "name%2Eobj.first=John&name%2Eobj.last=Doe"
    )

    #expect(
      try Qs.encode(
        ["name.obj.subobject": ["first.godly.name": "John", "last": "Doe"]],
        options: EncodeOptions(
          allowDots: true,
          encodeDotInKeys: true,
          encodeValuesOnly: true
        )
      ) == "name%2Eobj%2Esubobject.first%2Egodly%2Ename=John&name%2Eobj%2Esubobject.last=Doe"
    )
  }

  @Test("encode - encodes empty keys: simple cases")
  func testEncodesEmptyKeys_SimpleCases() async throws {
    // primitive under empty key
    #expect(try Qs.encode(["": "v"], options: EncodeOptions(encode: false)) == "=v")

    // list under empty key
    #expect(
      try Qs.encode(
        ["": ["a", "b"]],
        options: EncodeOptions(listFormat: .indices, encode: false)
      )
        == "[0]=a&[1]=b"
    )
    #expect(
      try Qs.encode(
        ["": ["a", "b"]],
        options: EncodeOptions(listFormat: .brackets, encode: false)
      )
        == "[]=a&[]=b"
    )
    #expect(
      try Qs.encode(
        ["": ["a", "b"]],
        options: EncodeOptions(listFormat: .repeatKey, encode: false)
      )
        == "=a&=b"
    )
  }

  @Test("encode - encodes empty keys: edge case with map/lists")
  func testEncodesEmptyKeys_EdgeCaseWithMapLists() async throws {
    #expect(
      try Qs.encode(["": ["": [2, 3]]], options: EncodeOptions(encode: false))
        == "[][0]=2&[][1]=3"
    )
    #expect(
      sortedPairs(try Qs.encode(["": ["": [2, 3], "a": 2]], options: EncodeOptions(encode: false)))
        == sortedPairs("[][0]=2&[][1]=3&[a]=2")
    )
    #expect(
      try Qs.encode(
        ["": ["": [2, 3]]],
        options: EncodeOptions(listFormat: .indices, encode: false)
      )
        == "[][0]=2&[][1]=3"
    )
    #expect(
      sortedPairs(
        try Qs.encode(
          ["": ["": [2, 3], "a": 2]],
          options: EncodeOptions(listFormat: .indices, encode: false)
        )
      ) == sortedPairs("[][0]=2&[][1]=3&[a]=2")
    )
  }

  // MARK: fixed ljharb/qs issues

  @Test("encode - ljharb/qs#493 preserves bracketed key when encode=false")
  func testFixedIssue_qs493() async throws {
    #expect(
      try Qs.encode(
        ["search": ["withbracket[]": "foobar"]],
        options: EncodeOptions(encode: false)
      ) == "search[withbracket[]]=foobar"
    )
  }

  @Test("allowDots + encodeDotInKeys (default encode) matches qs.js")
  func dots_and_percent2e_default_encoder() throws {
    let payload = ["a": ["b.c": "v"]]
    let opts = EncodeOptions(allowDots: true, encodeDotInKeys: true)  // encode = true (default)
    let out = try Qs.encode(payload, options: opts)
    // qs.js: "a.b%252Ec=v"
    #expect(out == "a.b%252Ec=v")
  }

  @Test("allowDots + encodeDotInKeys with encode=false keeps single %2E")
  func dots_and_percent2e_no_encode() throws {
    let payload = ["a": ["b.c": "v"]]
    let opts = EncodeOptions(allowDots: true, encode: false, encodeDotInKeys: true)
    let out = try Qs.encode(payload, options: opts)
    // No second pass encoder -> single-encoded
    #expect(out == "a.b%2Ec=v")
  }

  // MARK: - Empty keys across list formats

  @Test("encode: map with empty-string key across list formats (parametrized)")
  func encodes_empty_key_across_list_formats() throws {
    for (i, element) in emptyTestCases().enumerated() {
      let label = (element["input"] as? String) ?? "case \(i)"

      let withEmptyKeys = element["withEmptyKeys"] as! [String: Any]
      let stringifyOutput = element["stringifyOutput"] as! [String: String]

      // indices
      let outIndices = try Qs.encode(
        withEmptyKeys,
        options: EncodeOptions(listFormat: .indices, encode: false)
      )
      #expect(
        sortedPairs(outIndices) == sortedPairs(stringifyOutput["indices"] ?? ""),
        "\(label) (indices)"
      )

      // brackets
      let outBrackets = try Qs.encode(
        withEmptyKeys,
        options: EncodeOptions(listFormat: .brackets, encode: false)
      )
      #expect(
        sortedPairs(outBrackets) == sortedPairs(stringifyOutput["brackets"] ?? ""),
        "\(label) (brackets)"
      )

      // repeat
      let outRepeat = try Qs.encode(
        withEmptyKeys,
        options: EncodeOptions(listFormat: .repeatKey, encode: false)
      )
      #expect(
        sortedPairs(outRepeat) == sortedPairs(stringifyOutput["repeat"] ?? ""),
        "\(label) (repeat)"
      )
    }
  }

  #if canImport(Darwin)
    @Test("Encoder.encode drops NSNull entries inside containers when skipNulls is true")
    func encoder_skipNulls_dropsNSNull() throws {
      let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
      let result = try Encoder.encode(
        data: ["a": NSNull()],
        undefined: false,
        sideChannel: sideChannel,
        prefix: nil,
        listFormat: .indices,
        commaRoundTrip: false,
        allowEmptyLists: false,
        strictNullHandling: false,
        skipNulls: true,
        encodeDotInKeys: false,
        encoder: nil,
        serializeDate: nil,
        sort: nil,
        filter: nil,
        allowDots: false,
        format: .rfc3986,
        formatter: nil,
        encodeValuesOnly: false,
        charset: .utf8,
        addQueryPrefix: false,
        depth: 0
      )

      if let array = result as? [Any] {
        #expect(array.isEmpty)
      } else {
        Issue.record("Expected empty array from skipNulls branch, got: \(String(describing: result))")
      }
    }
  #endif

  #if canImport(Darwin)
    @Test("Encoder.encode short-circuits when undefined flag is true")
    func encoder_undefined_flag_returnsEmpty() throws {
      let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
      let result = try Encoder.encode(
        data: ["k": "v"],
        undefined: true,
        sideChannel: sideChannel,
        prefix: "k",
        listFormat: .indices,
        commaRoundTrip: false,
        allowEmptyLists: false,
        strictNullHandling: false,
        skipNulls: false,
        encodeDotInKeys: false,
        encoder: nil,
        serializeDate: nil,
        sort: nil,
        filter: nil,
        allowDots: false,
        format: .rfc3986,
        formatter: nil,
        encodeValuesOnly: false,
        charset: .utf8,
        addQueryPrefix: false,
        depth: 0
      )

      if let array = result as? [Any] {
        #expect(array.isEmpty)
      } else {
        Issue.record("Expected empty array from undefined branch, got: \(String(describing: result))")
      }
    }
  #endif
}
