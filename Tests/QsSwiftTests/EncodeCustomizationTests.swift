import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  @Test("encode - function filter adopts OrderedDictionary root")
  func encode_functionFilterOrdersDictionary() async throws {
    let options = EncodeOptions(
      encode: false,
      filter: FunctionFilter { key, _ in
        guard key.isEmpty else { return nil }
        var ordered = OrderedDictionary<String, Any>()
        ordered["z"] = 1
        ordered["a"] = 2
        return ordered
      }
    )

    let result = try Qs.encode(["ignored": "value"], options: options)
    // Root adoption keeps OrderedDictionary ordering; values remain blank because NSNumber-backed Ints
    // stringify to "" when `encode` is disabled for this filter.
    #expect(result == "z=&a=")
  }

  @Test("encode - function filter adopts NSDictionary root")
  func encode_functionFilterNSDictionary() async throws {
    let options = EncodeOptions(
      encode: false,
      filter: FunctionFilter { key, _ in
        guard key.isEmpty else { return nil }
        return NSDictionary(dictionary: ["foo": "bar", "baz": 3])
      }
    )

    let result = try Qs.encode(["placeholder": 0], options: options)
    let parts = Set(result.split(separator: "&"))
    #expect(parts.contains { $0.hasPrefix("foo=") })
    #expect(parts.contains { $0.hasPrefix("baz=") })
  }

  @Test("encode - function filter adopts root array")
  func encode_functionFilterArrayReplacement() async throws {
    let options = EncodeOptions(
      encode: false,
      filter: FunctionFilter { key, _ in
        guard key.isEmpty else { return nil }
        return ["first", "second"]
      }
    )

    let result = try Qs.encode(["ignored": "x"], options: options)
    let parts = Set(result.split(separator: "&"))
    #expect(parts == Set(["0=", "1="]))
  }

  @Test("encode - iterable filter skips non-string keys safely")
  func encode_iterableFilterDropsNonStringKeys() async throws {
    let output = try Qs.encode(
      ["items": ["a", "b", "c"]],
      options: EncodeOptions(
        encode: false,
        filter: IterableFilter.indices(2, 0)
      )
    )

    #expect(output.isEmpty)
  }

  @Test("encode - function filter stringifies AnyHashable keys")
  func encode_functionFilterAnyHashableMap() async throws {
    let options = EncodeOptions(
      encode: false,
      filter: FunctionFilter { key, _ in
        guard key.isEmpty else { return nil }
        return [AnyHashable(1): "one", AnyHashable("two"): 2]
      }
    )

    let result = try Qs.encode(["placeholder": true], options: options)
    let parts = Set(result.split(separator: "&"))
    #expect(parts.contains { $0.hasPrefix("1=") })
    #expect(parts.contains { $0.hasPrefix("two=") })
  }

  @Test("encode - applies filters, ordering, and sentinel options")
  func encode_filtersOrderingAndSentinel() async throws {
    let data: [String: Any] = [
      "beta.key": ["list": ["x"]],
      "alpha": "A",
      "drop": "ignored",
      "nullish": NSNull(),
    ]

    let functionFilter = FunctionFilter { key, value in
      guard key.isEmpty, var dict = value as? [String: Any] else { return value }
      dict.removeValue(forKey: "drop")
      dict["gamma"] = "3"
      return dict
    }

    let opts = EncodeOptions(
      listFormat: .comma,
      allowDots: true,
      addQueryPrefix: true,
      allowEmptyLists: true,
      charset: .isoLatin1,
      charsetSentinel: true,
      delimiter: ";",
      encode: true,
      encodeDotInKeys: true,
      format: .rfc1738,
      filter: functionFilter,
      skipNulls: true,
      strictNullHandling: true,
      commaRoundTrip: true,
      sort: { lhs, rhs in
        let la = String(describing: lhs ?? "")
        let lb = String(describing: rhs ?? "")
        return la.compare(lb).rawValue
      }
    )

    let encoded = try Qs.encode(data, options: opts)
    #expect(encoded.hasPrefix("?utf8=%26%2310003%3B"))
    let printable = encoded.removingPercentEncoding ?? encoded
    #expect(printable.contains("alpha=A"))
    // The literal dot in "beta.key" is encoded; the structural separator before "list" is
    // not (qs 6.17.1).
    #expect(printable.contains("beta%2Ekey.list[]=x"))
    #expect(printable.contains("gamma=3"))

    let iterableOutput = try Qs.encode(
      ["alpha": 1, "beta": 2, "gamma": 3],
      options: EncodeOptions(
        encode: false,
        filter: IterableFilter.mixed("gamma", "alpha"),
        skipNulls: true
      )
    )
    #expect(iterableOutput == "gamma=3&alpha=1")
  }

  @Test("encode - Access property of non-Map, non-Iterable object")
  func testAccessPropertyOfNonMapNonIterableObject() async throws {
    // Custom object that's neither a Map nor an Iterable
    let customObj = CustomObject("test")

    // Sanity check for the helper
    #expect((customObj["prop"] as? String) == "test")

    // Encoding a non-Map/Array object should produce an empty result (no crash)
    let result = try Qs.encode(customObj, options: EncodeOptions(encode: false))
    #expect(result.isEmpty)

    // Use a custom filter to access properties on non-Map values
    let filtered = try Qs.encode(
      ["obj": customObj],
      options: EncodeOptions(
        encode: false,
        filter: FunctionFilter { _, map in
          guard let dict = map as? [String: Any] else { return map }
          var out: [String: Any] = [:]
          for (k, v) in dict {
            if let c = v as? CustomObject {
              out[k] = c["prop"]  // "test"
            } else {
              out[k] = v
            }
          }
          return out
        }
      )
    )
    #expect(filtered.contains("obj=test"))
  }

  @Test("encode - selects properties when filter = IterableFilter")
  func testIterableFilterSelection() async throws {
    // Only "a"
    #expect(
      try Qs.encode(["a": "b"], options: EncodeOptions(filter: IterableFilter(["a"])))
        == "a=b"
    )
    // Empty iterable -> nothing
    #expect(
      try Qs.encode(["a": 1], options: EncodeOptions(filter: IterableFilter([Any]())))
        == ""
    )

    // Nested, pick a.b[0] and a.b[2]
    let data: [String: Any] = ["a": ["b": [1, 2, 3, 4], "c": "d"], "c": "f"]
    #expect(
      try Qs.encode(
        data,
        options: EncodeOptions(
          listFormat: .indices,
          filter: IterableFilter(["a", "b", 0, 2])
        )
      ) == "a%5Bb%5D%5B0%5D=1&a%5Bb%5D%5B2%5D=3"
    )
    #expect(
      try Qs.encode(
        data,
        options: EncodeOptions(
          listFormat: .brackets,
          filter: IterableFilter(["a", "b", 0, 2])
        )
      ) == "a%5Bb%5D%5B%5D=1&a%5Bb%5D%5B%5D=3"
    )
    #expect(
      try Qs.encode(
        data,
        options: EncodeOptions(filter: IterableFilter(["a", "b", 0, 2]))
      ) == "a%5Bb%5D%5B0%5D=1&a%5Bb%5D%5B2%5D=3"
    )
  }

  @Test("encode - IterableFilter keeps array indices type-strict")
  func encode_iterableFilterArrayIndicesAreTypeStrict() async throws {
    let result = try Qs.encode(
      ["a": [1, 2, 3]],
      options: EncodeOptions(
        encode: false,
        filter: IterableFilter(["a", "0", 2])
      )
    )

    #expect(result == "a[2]=3")
  }

  @Test("encode - supports custom representations when filter = FunctionFilter")
  func testFunctionFilterCustomRepresentations() async throws {
    var calls = 0
    // e.f = 2009-11-10T23:00:00Z
    var dateComponents = DateComponents()
    dateComponents.calendar = Calendar(identifier: .gregorian)
    dateComponents.timeZone = TimeZone(secondsFromGMT: 0)
    dateComponents.year = 2009
    dateComponents.month = 11
    dateComponents.day = 10
    dateComponents.hour = 23
    dateComponents.minute = 0
    dateComponents.second = 0
    let date = dateComponents.date!
    let obj: [String: Any] = ["a": "b", "c": "d", "e": ["f": date]]

    let filter = FunctionFilter { prefix, value in
      calls += 1
      if prefix == "c" {
        return nil  // drop key "c"
      }
      if let d = value as? Date {
        // epoch millis
        return Int64(d.timeIntervalSince1970 * 1000.0)
      }
      return value
    }

    let out = try Qs.encode(obj, options: EncodeOptions(filter: filter))
    #expect(out == "a=b&c=&e%5Bf%5D=1257894000000")
    #expect(calls > 0)
  }

  @Test("encode - can encode with custom encoding (Shift_JIS)")
  func testCanEncodeWithCustomEncoding_ShiftJIS() async throws {
    let custom: ValueEncoder = { value, _, _ in
      guard let s = value.map({ String(describing: $0) }), !s.isEmpty else { return "" }
      // Shift_JIS bytes -> %hh (lowercase)
      if let data = s.data(using: .shiftJIS) {
        return data.map { String(format: "%%%02x", $0) }.joined()
      }
      return ""
    }

    #if os(Linux)
      let supportsShiftJIS = "大阪府".data(using: .shiftJIS) != nil
      if supportsShiftJIS {
        #expect(
          try Qs.encode(["県": "大阪府", "": ""], options: EncodeOptions(encoder: custom))
            == "%8c%a7=%91%e5%8d%e3%95%7b&="
        )
      } else {
        try withKnownIssue {
          let produced =
            (try? Qs.encode(
              ["県": "大阪府", "": ""],
              options: EncodeOptions(encoder: custom)
            )) ?? ""
          #expect(produced == "%8c%a7=%91%e5%8d%e3%95%7b&=")
        }
      }
    #else
      #expect(
        try Qs.encode(["県": "大阪府", "": ""], options: EncodeOptions(encoder: custom))
          == "%8c%a7=%91%e5%8d%e3%95%7b&="
      )
    #endif
  }

  @Test("encode - receives the default encoder as a second argument")
  func testReceivesDefaultEncoderAsSecondArgument() throws {
    let obj: [String: Any] = ["a": 1, "b": Date(), "c": true, "d": [1]]

    let recorder = _Recorder()

    let enc: ValueEncoder = { value, _, _ in
      switch value {
      case is String, is Int, is Bool:
        break  // allowed
      default:
        if let v = value {
          recorder.add(String(describing: type(of: v)))
        } else {
          recorder.add("nil")
        }
      }
      return ""
    }

    _ = try Qs.encode(obj, options: EncodeOptions(encoder: enc))

    // Fail the test if the encoder ever saw an unexpected type.
    #expect(recorder.isEmpty)
  }

  @Test("encode - can use custom encoder for a buffer map")
  func testCustomEncoderForBufferMap() async throws {
    // a single byte -> 'b'
    let buf = Data([1])
    let encode1: ValueEncoder = { buffer, _, _ in
      if let s = buffer as? String { return s }
      if let data = buffer as? Data {
        let first = data.first ?? 0
        return String(UnicodeScalar(97 + Int(first))!)
      }
      return buffer.map { String(describing: $0) } ?? ""
    }
    #expect(try Qs.encode(["a": buf], options: EncodeOptions(encoder: encode1)) == "a=b")

    // bytes -> UTF-8 text "a b"
    let bufferWithText = "a b".data(using: .utf8)!
    let encode2: ValueEncoder = { buffer, _, _ in
      if let data = buffer as? Data { return String(data: data, encoding: .utf8) ?? "" }
      return buffer.map { String(describing: $0) } ?? ""
    }
    #expect(
      try Qs.encode(["a": bufferWithText], options: EncodeOptions(encoder: encode2))
        == "a=a b"
    )
  }

  @Test("encode - strictNullHandling works with custom filter")
  func testStrictNullHandlingWithCustomFilter() async throws {
    let options = EncodeOptions(
      filter: FunctionFilter { _, value in value },
      strictNullHandling: true
    )
    #expect(try Qs.encode(["key": NSNull()], options: options) == "key")
  }

  @Test("encode - encodes non-String keys with IterableFilter")
  func testEncodesNonStringKeysWithIterableFilter() async throws {
    // Only the "a" key should be emitted; false and null/NSNull are ignored by the filter
    let options = EncodeOptions(
      allowDots: true,
      encodeDotInKeys: true,
      filter: IterableFilter(["a", false, NSNull()])
    )
    #expect(try Qs.encode(["a": "b", "false": [String: Any]()], options: options) == "a=b")
  }

  @Test("encode: IterableFilter supplies custom key iteration order")
  func iterable_filter_orders_keys() throws {
    let payload: [String: Any] = ["b": "2", "a": "1", "c": "3"]
    let filter = IterableFilter(["c", "a", "b"])  // desired order
    let out = try Qs.encode(payload, options: .init(filter: filter))
    #expect(out == "c=3&a=1&b=2")
  }

  @Test("encode: IterableFilter skips null entries")
  func iterable_filter_skips_null_entries() throws {
    let payload: [String: Any] = ["a": ["b": "c", "d": "e"]]
    let filter = IterableFilter(["a", "b", NSNull(), "d"])
    let out = try Qs.encode(payload, options: .init(filter: filter))
    #expect(out == "a%5Bb%5D=c&a%5Bd%5D=e")
  }

  @Test("encode: FunctionFilter adopts container only when original was a container")
  func function_filter_adoption_rules() throws {
    // For a primitive leaf, filter returns a container → should NOT adopt (keeps primitive).
    let f1 = FunctionFilter { key, value in
      // Leave the root alone; only return a container at leaves.
      if key.isEmpty { return value }
      return ["x": "y"] as [String: Any]
    }
    let out1 = try Qs.encode(["a": "1"], options: .init(filter: f1))
    #expect(out1 == "a=1")

    // For a container leaf, filter returns scalar → should adopt.
    let f2 = FunctionFilter { key, value in
      if key.isEmpty { return value }  // don't touch the root
      if value is [String: Any] { return "ZZ" }  // replace container leaf with scalar
      return value
    }
    let out2 = try Qs.encode(["a": ["b": "1"]], options: .init(filter: f2))
    #expect(out2 == "a=ZZ")
  }
}

// MARK: - Helpers

// Helper used by tests in this file
private struct CustomObject {
  let prop: String
  init(_ prop: String) { self.prop = prop }
  subscript(_ key: String) -> Any? { key == "prop" ? prop : nil }
}
