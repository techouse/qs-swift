import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  @Test("Encoder.encode deep fallback handles list traversal")
  func encoder_iterativeFallback_listTraversal() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let result = try Encoder.encode(
      data: [1, 2],
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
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
      depth: 512
    )
    let s = (result as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
    #expect(s == "a[0]=1&a[1]=2")
  }

  @Test("Encoder.encode deep fallback does not flag large acyclic input as cyclic")
  func encoder_iterativeFallback_largeAcyclic_noFalseCycle() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let large: [Any] = Array(repeating: [Any](), count: 250_001)

    let result = try Encoder.encode(
      data: large,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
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
      depth: 512
    )

    if let array = result as? [Any] {
      #expect(array.isEmpty)
    } else {
      Issue.record("Expected empty encoded parts for acyclic empty children")
    }
  }

  #if canImport(Darwin)
    @Test("Encoder.encode deep fallback detects NSDictionary cycles")
    func encoder_iterativeFallback_detectsNSDictionaryCycle() throws {
      let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
      let cyclic = NSMutableDictionary()
      cyclic["self"] = cyclic

      #expect(throws: EncodeError.cyclicObject) {
        _ = try Encoder.encode(
          data: cyclic,
          undefined: false,
          sideChannel: sideChannel,
          prefix: "a",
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
          depth: 512
        )
      }
    }
  #endif

  @Test("Encoder.encode deep fallback handles NSDictionary traversal")
  func encoder_iterativeFallback_nsdictionaryTraversal() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let result = try Encoder.encode(
      data: NSDictionary(dictionary: ["b": 2]),
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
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
      depth: 512
    )
    let s = (result as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
    #expect(s == "a[b]=2")
  }

  @Test("Encoder.encode deep fallback handles scalar edge cases")
  func encoder_iterativeFallback_scalarEdges() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()

    let nilResult = try Encoder.encode(
      data: nil,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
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
      depth: 512
    )
    #expect(nilResult as? String == "a=")

    let nullResult = try Encoder.encode(
      data: NSNull(),
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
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
      depth: 512
    )
    #expect(nullResult as? String == "a=")
  }

  @Test("Encoder.encode deep fallback NSNull path uses custom encoder")
  func encoder_iterativeFallback_nsnullCustomEncoder() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let custom: ValueEncoder = { value, _, _ in
      if let key = value as? String { return "k_\(key)" }
      guard let value else { return "null_token" }
      return "v_\(String(describing: value))"
    }

    let result = try Encoder.encode(
      data: NSNull(),
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: custom,
      serializeDate: nil,
      sort: nil,
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 512
    )
    #expect(result as? String == "k_a=k_")
  }

  @Test("Encoder.encode deep fallback tracks NSArray roots for cycle identity")
  func encoder_iterativeFallback_nsarrayRootUsesContainerIdentity() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let result = try Encoder.encode(
      data: NSArray(array: [1, 2]),
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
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
      depth: 512
    )
    let s = (result as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
    #expect(s == "a[0]=1&a[1]=2")
  }

  @Test("Encoder.encode deep fallback orders OrderedDictionary primitives before containers")
  func encoder_iterativeFallback_orderedDictionaryPartition_withEncoder() throws {
    var data = OrderedDictionary<String, Any>()
    data["b"] = ["x": 1]
    data["a"] = 1
    data["c"] = 2

    let identity: ValueEncoder = { value, _, _ in String(describing: value ?? "") }
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let result = try Encoder.encode(
      data: data,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: identity,
      serializeDate: nil,
      sort: nil,
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 512
    )
    let s = (result as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
    #expect(s == "a[a]=1&a[c]=2&a[b][x]=1")
  }

  @Test("Encoder.encode deep fallback orders NSDictionary primitives before containers with encoder")
  func encoder_iterativeFallback_nsdictionaryPartition_withEncoder_depth512() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let data = NSDictionary(
      dictionary: [
        NSNumber(value: 2): NSDictionary(dictionary: ["x": 1]),
        NSNumber(value: 1): 1,
        NSNumber(value: 3): 3,
      ])
    let identity: ValueEncoder = { value, _, _ in String(describing: value ?? "") }

    let result = try Encoder.encode(
      data: data,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: identity,
      serializeDate: nil,
      sort: nil,
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 512
    )
    let s = (result as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
    #expect(s == "a[1]=1&a[3]=3&a[2][x]=1")
  }

  @Test("Encoder.encode deep fallback default-entry path returns empty parts for Undefined")
  func encoder_iterativeFallback_defaultEntryPath_undefined() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let result = try Encoder.encode(
      data: Undefined.instance,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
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
      depth: 512
    )
    if let parts = result as? [Any] {
      #expect(parts.isEmpty)
    } else {
      Issue.record("Expected [Any] output for deep fallback Undefined path")
    }
  }

  @Test("Encoder.encode drops top-level NSNull when skipNulls is true")
  func encoder_skipNulls_topLevelNSNull() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let result = try Encoder.encode(
      data: NSNull(),
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: true,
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
      Issue.record("Expected empty array for top-level NSNull + skipNulls, got: \(String(describing: result))")
    }
  }

  @Test("Encoder.encode deep fallback covers date and custom encoder branches")
  func encoder_iterativeFallback_dateAndCustomEncoder() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let epoch = Date(timeIntervalSince1970: 0)

    let dateResult = try Encoder.encode(
      data: epoch,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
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
      depth: 512
    )
    let dateString = dateResult as? String
    #expect(dateString == "a=1970-01-01T00:00:00.000Z")

    let custom: ValueEncoder = { value, _, _ in
      "[\(String(describing: value ?? ""))]"
    }
    let customResult = try Encoder.encode(
      data: 7,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: custom,
      serializeDate: nil,
      sort: nil,
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 512
    )
    #expect(customResult as? String == "[a]=[7]")
  }

  @Test("encode linear-chain parity for [String: Any], OrderedDictionary, and NSDictionary")
  func encode_linearChain_parity_supportedContainers() throws {
    func expectedChain(depth: Int) -> String {
      var out = "a"
      if depth > 1 {
        for _ in 1..<depth {
          out.append("[a]")
        }
      }
      out.append("[leaf]=x")
      return out
    }

    let depth = 24
    let expected = expectedChain(depth: depth)
    let options = EncodeOptions(encode: false)

    var swiftChain: [String: Any] = ["leaf": "x"]
    for _ in 0..<depth {
      swiftChain = ["a": swiftChain]
    }
    let swiftOut = try Qs.encode(swiftChain, options: options)
    #expect(swiftOut == expected)

    var orderedChain = OrderedDictionary<String, Any>(uniqueKeysWithValues: [("leaf", "x")])
    for _ in 0..<depth {
      var next = OrderedDictionary<String, Any>()
      next["a"] = orderedChain
      orderedChain = next
    }
    let orderedOut = try Qs.encode(orderedChain, options: options)
    #expect(orderedOut == expected)

    var nsChain: NSDictionary = NSDictionary(dictionary: ["leaf": "x"])
    for _ in 0..<depth {
      nsChain = NSDictionary(object: nsChain, forKey: "a" as NSString)
    }
    let nsOut = try Qs.encode(nsChain, options: options)
    #expect(nsOut == expected)
  }

  @Test("encode linear-chain terminal nil and NSNull preserve behavior")
  func encode_linearChain_terminalNilAndNSNull() throws {
    let nilLeaf: [String: Any] = ["a": ["leaf": Optional<String>.none as Any]]
    let nilOut = try Qs.encode(nilLeaf, options: .init(encode: false))
    #expect(nilOut == "a[leaf]=")

    let nullLeaf: [String: Any] = ["a": ["leaf": NSNull()]]
    let nullOut = try Qs.encode(nullLeaf, options: .init(encode: false))
    #expect(nullOut == "a[leaf]=")
  }

  @Test("encode linear-chain terminal Date and Data preserve behavior")
  func encode_linearChain_terminalDateAndData() throws {
    let dateOut = try Qs.encode(
      ["a": ["leaf": Date(timeIntervalSince1970: 0)]],
      options: .init(
        dateSerializer: { _ in "DATE_TOKEN" },
        encode: false
      )
    )
    #expect(dateOut == "a[leaf]=DATE_TOKEN")

    let dataOut = try Qs.encode(
      ["a": ["leaf": Data("abc".utf8)]],
      options: .init(encode: false)
    )
    #expect(dataOut == "a[leaf]=abc")
  }

  @Test("encode linear-chain detects NSDictionary cycle")
  func encode_linearChain_detectsNSDictionaryCycle() throws {
    #if os(Linux)
      try withKnownIssue(Comment("Linux: corelibs-foundation segfault when constructing NSDictionary self-cycle")) {
        #expect(
          Bool(false),
          Comment("Cannot safely construct NSDictionary self-cycle on Linux; tracked as known issue.")
        )
      }
    #else
      let cyclic = NSMutableDictionary()
      cyclic["self"] = cyclic

      #expect(throws: EncodeError.cyclicObject) {
        _ = try Qs.encode(cyclic, options: .init(encode: false))
      }
    #endif
  }

  @Test("Encoder.encode nested NSDictionary branch partitions primitive and container keys")
  func encoder_nsdictionaryPartition_withEncoder() throws {
    let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
    let data = NSDictionary(
      dictionary: [
        NSNumber(value: 2): NSDictionary(dictionary: ["x": 1]),
        NSNumber(value: 1): 1,
      ])
    let identity: ValueEncoder = { value, _, _ in String(describing: value ?? "") }

    let result = try Encoder.encode(
      data: data,
      undefined: false,
      sideChannel: sideChannel,
      prefix: "a",
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: identity,
      serializeDate: nil,
      sort: nil,
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 1
    )
    let s = (result as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
    #expect(s == "a[1]=1&a[2][x]=1")
  }

  @Test("Encoder.encode deep fallback preserves [String: Any] ordering parity")
  func encoder_iterativeFallback_preservesDictionaryOrderingParity() throws {
    let identity: ValueEncoder = { value, _, _ in String(describing: value ?? "") }
    let data: [String: Any] = [
      "b": ["x": 1],
      "a": 1,
      "c": 2,
    ]

    func encodeParts(depth: Int) throws -> [String] {
      let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
      let result = try Encoder.encode(
        data: data,
        undefined: false,
        sideChannel: sideChannel,
        prefix: "a",
        listFormat: .indices,
        commaRoundTrip: false,
        allowEmptyLists: false,
        strictNullHandling: false,
        skipNulls: false,
        encodeDotInKeys: false,
        encoder: identity,
        serializeDate: nil,
        sort: nil,
        filter: nil,
        allowDots: false,
        format: .rfc3986,
        formatter: nil,
        encodeValuesOnly: false,
        charset: .utf8,
        addQueryPrefix: false,
        depth: depth
      )
      return (result as? [Any])?.map { String(describing: $0) } ?? []
    }

    let recursiveParts = try encodeParts(depth: 255)
    let fallbackParts = try encodeParts(depth: 256)
    let expected = ["a[a]=1", "a[c]=2", "a[b][x]=1"]
    #expect(recursiveParts == expected)
    #expect(fallbackParts == expected)
    #expect(recursiveParts == fallbackParts)
  }

  @Test("Encoder.encode deep fallback preserves NSDictionary ordering parity")
  func encoder_iterativeFallback_preservesNSDictionaryOrderingParity() throws {
    let data = NSDictionary(
      dictionary: [
        NSNumber(value: 2): NSDictionary(dictionary: ["x": 1]),
        NSNumber(value: 1): 1,
        NSNumber(value: 3): 3,
      ])

    func encodeParts(depth: Int) throws -> [String] {
      let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
      let result = try Encoder.encode(
        data: data,
        undefined: false,
        sideChannel: sideChannel,
        prefix: "a",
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
        depth: depth
      )
      return (result as? [Any])?.map { String(describing: $0) } ?? []
    }

    let recursiveParts = try encodeParts(depth: 255)
    let fallbackParts = try encodeParts(depth: 256)
    #expect(recursiveParts == fallbackParts)
  }

  #if canImport(Darwin)
    @Test("Encoder.encode emits empty list shell when allowEmptyLists is true")
    func encoder_allowEmptyLists_emitsBracket() throws {
      let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
      let result = try Encoder.encode(
        data: [Any](),
        undefined: false,
        sideChannel: sideChannel,
        prefix: "items",
        listFormat: .indices,
        commaRoundTrip: false,
        allowEmptyLists: true,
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

      if let string = result as? String {
        #expect(string == "items[]")
      } else {
        Issue.record("Expected string output for empty list, got: \(String(describing: result))")
      }
    }
  #endif

  #if DEBUG && os(macOS)
    @MainActor
    @Test("encode: very deep nested maps do not overflow stack")
    func encode_veryDeepMaps_noStackOverflow() throws {
      let depth = 1_700

      var leaf: Any? = ["v": "x"] as [String: Any]
      for _ in 0..<depth {
        leaf = ["p": leaf as Any]
      }

      let encoded = try Qs.encode(["root": leaf as Any], options: .init(encode: false))
      #expect(encoded.hasPrefix("root"))
      #expect(encoded.hasSuffix("=x"))
    }
  #endif

  #if canImport(Darwin)
    @Test("Encoder.encode handles comma list format round-tripping single-element arrays")
    func encoder_commaRoundTrip_adjustsPrefix() throws {
      let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
      let result = try Encoder.encode(
        data: ["only"],
        undefined: false,
        sideChannel: sideChannel,
        prefix: "flags",
        listFormat: .comma,
        commaRoundTrip: true,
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

      if let string = result as? String {
        #expect(string == "flags[]=only")
      } else if let parts = result as? [Any], let first = parts.first as? String {
        #expect(first == "flags[]=only")
      } else {
        Issue.record("Unexpected type for comma round-trip branch: \(String(describing: result))")
      }
    }

    @Test("Encoder.encode ignores commaRoundTrip when list format is not comma")
    func encoder_nonCommaFormat_doesNotAppendRoundTripMarker() throws {
      let sideChannel = NSMapTable<AnyObject, AnyObject>.strongToStrongObjects()
      let result = try Encoder.encode(
        data: ["only"],
        undefined: false,
        sideChannel: sideChannel,
        prefix: "flags",
        listFormat: .indices,
        commaRoundTrip: true,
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

      if let string = result as? String {
        #expect(string == "flags[0]=only")
      } else if let parts = result as? [Any], let first = parts.first as? String {
        #expect(first == "flags[0]=only")
      } else {
        Issue.record("Unexpected type for non-comma round-trip branch: \(String(describing: result))")
      }
    }
  #endif
}
