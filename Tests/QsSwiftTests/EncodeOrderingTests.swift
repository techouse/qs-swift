import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension EncodeTests {
  @Test("encode - can sort the keys")
  func testCanSortKeys() async throws {
    let sort: Sorter = { a, b in
      let as_ = String(describing: a ?? "")
      let bs_ = String(describing: b ?? "")
      if as_ == bs_ { return 0 }
      return as_ < bs_ ? -1 : 1
    }

    #expect(
      try Qs.encode(["a": "c", "z": "y", "b": "f"], options: EncodeOptions(sort: sort))
        == "a=c&b=f&z=y"
    )

    #expect(
      try Qs.encode(
        ["a": "c", "z": ["j": "a", "i": "b"], "b": "f"],
        options: EncodeOptions(sort: sort)
      ) == "a=c&b=f&z%5Bi%5D=b&z%5Bj%5D=a"
    )

    // Nested keys selected by IterableFilter inherit the sorted filter order without mutating it.
    let filter = IterableFilter(["z", "a", "c", "b"])
    #expect(
      try Qs.encode(
        ["a": ["c": 1, "b": 2], "z": 3],
        options: EncodeOptions(encode: false, filter: filter, sort: sort)
      ) == "a[b]=2&a[c]=1&z=3"
    )
    #expect(filter.iterable.compactMap { $0 as? String } == ["z", "a", "c", "b"])

    // Array indices are sorted by their string representation like Node qs.
    let eleven = (0...10).map { "v\($0)" }
    #expect(
      try Qs.encode(
        ["a": eleven],
        options: EncodeOptions(encode: false, sort: sort)
      ) == "a[0]=v0&a[1]=v1&a[10]=v10&a[2]=v2&a[3]=v3&a[4]=v4&a[5]=v5&a[6]=v6&a[7]=v7&a[8]=v8&a[9]=v9"
    )
  }

  @Test("Encoder.encode: NSDictionary + custom Sorter (mixed key types)")
  func nsdictionary_mixed_keys_custom_sort() throws {
    // Mix NSString and NSNumber keys so it cannot bridge to [String: Any]
    let nd: NSDictionary = [
      3: "three",
      "b": "2",
      "a": "1",
    ]

    // Sort by String(describing:) ascending
    let sorter: Sorter = { a, b in
      let sa = a.map { String(describing: $0) } ?? ""
      let sb = b.map { String(describing: $0) } ?? ""
      return sa.compare(sb).rawValue
    }

    // encode=false to keep brackets readable (no %5B/%5D)
    let out = try Qs.encode(["outer": nd], options: .init(encode: false, sort: sorter))

    // "3" < "a" < "b"
    #expect(out == "outer[3]=three&outer[a]=1&outer[b]=2")
  }

  @Test(
    "Encoder.encode: NSDictionary depth>0 (encoder != nil) partitions primitives before containers"
  )
  func nsdictionary_depth_encoder_partitions() throws {
    // 'a' and 'd' are primitives; 'b' and 'c' are containers
    let nd: NSDictionary = [
      "d": 0,
      "b": ["x": 1],
      "a": 1,
      "c": ["y": 2],
    ]

    // encode=true → encoder != nil so the partitioning path runs
    let out = try Qs.encode(["outer": nd], options: .init(encode: true))

    // Expect primitives ("a","d") sorted A..Z first, then containers ("b","c") sorted A..Z
    // (Percent-encoded brackets because encode=true)
    #expect(out == "outer%5Ba%5D=1&outer%5Bd%5D=0&outer%5Bb%5D%5Bx%5D=1&outer%5Bc%5D%5By%5D=2")
  }

  @Test(
    "Encoder.encode: NSDictionary depth>0 (encoder == nil) uses lexicographic fallback (order-insensitive)"
  )
  func nsdictionary_depth_no_encoder_lex_fallback() throws {
    // Force NSDictionary path (include a non-String key)
    let nd: NSDictionary = [
      "": [2, 3],  // empty key → produces "[]"
      "a": 2,
      1: 9,  // NSNumber key → will serialize as "[1]" at this depth
    ]

    let side = NSMapTable<AnyObject, AnyObject>.weakToWeakObjects()

    let any = try Encoder.encode(
      data: nd,
      undefined: false,
      sideChannel: side,
      prefix: "",  // depth>0 with empty prefix
      generateArrayPrefix: ListFormat.indices.generator,
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: nil,  // encoder == nil → lexicographic fallback path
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

    let s =
      (any as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
      ?? String(describing: any)

    // Order-insensitive check (we just care that lexicographic fallback ran)
    let parts = Set(s.split(separator: "&").map(String.init))
    let expected: Set<String> = ["[][0]=2", "[][1]=3", "[a]=2", "[1]=9"]
    #expect(parts == expected)
  }

  @Test("encode preserves OrderedDictionary insertion order (nested)")
  func encode_preservesOrderedDictionaryOrder_nested() throws {
    // Build nested ordered maps
    var zj: OrderedDictionary<String, Any> = [:]
    zj["zjb"] = "zjb"
    zj["zja"] = "zja"

    var zi: OrderedDictionary<String, Any> = [:]
    zi["zib"] = "zib"
    zi["zia"] = "zia"

    var z: OrderedDictionary<String, Any> = [:]
    z["zj"] = zj
    z["zi"] = zi

    var input: OrderedDictionary<String, Any> = [:]
    input["a"] = "a"
    input["z"] = z
    input["b"] = "b"

    // encode=false ⇒ no sorting; should respect insertion order
    let s = try Qs.encode(input, options: .init(encode: false))
    #expect(s == "a=a&z[zj][zjb]=zjb&z[zj][zja]=zja&z[zi][zib]=zib&z[zi][zia]=zia&b=b")
  }

  @Test("encode preserves nested OrderedDictionary order even with plain top-level map")
  func encode_preservesNestedOrder_withPlainTopLevel() throws {
    var zj: OrderedDictionary<String, Any> = [:]
    zj["zjb"] = "zjb"
    zj["zja"] = "zja"

    var zi: OrderedDictionary<String, Any> = [:]
    zi["zib"] = "zib"
    zi["zia"] = "zia"

    var z: OrderedDictionary<String, Any> = [:]
    z["zj"] = zj
    z["zi"] = zi

    // Top-level is a plain Dictionary; inner levels are OrderedDictionary
    let input: [String: Any] = ["a": "a", "z": z, "b": "b"]

    let s = try Qs.encode(input, options: .init(encode: false))
    // Top-level order may vary since Dictionary is unordered; but nested order must hold.
    // So just assert the nested segments are in order:
    #expect(s.contains("z[zj][zjb]=zjb&z[zj][zja]=zja"))
    #expect(s.contains("z[zi][zib]=zib&z[zi][zia]=zia"))
  }

  // MARK: - NSDictionary

  @Test("encode: NSDictionary behaves like [String:Any] (order-insensitive across keys)")
  func nsdictionary_encodes_like_swift_dict_order_insensitive() throws {
    let inner: NSDictionary = ["": [2, 3], "a": 2]
    let out = try Qs.encode(["": inner], options: EncodeOptions(encode: false))

    let parts = out.split(separator: "&").map(String.init)
    // All required pairs must be present
    #expect(Set(parts) == Set(["[][0]=2", "[][1]=3", "[a]=2"]))

    // Still enforce array element ordering (0 before 1)
    let i0 = parts.firstIndex(of: "[][0]=2")
    let i1 = parts.firstIndex(of: "[][1]=3")
    #expect(i0 != nil && i1 != nil && i0! < i1!)
  }

  // MARK: - Edge cases

  @Test(
    "encode: OrderedDictionary<String,Any> partitions containers and sorts both halves at nested depth"
  )
  func sort_orderedDict_string_keys_nestedPartition() throws {
    // Parent dict (depth 0) has a nested dict so children encode at depth 1.
    let child: OrderedDictionary<String, Any> = [
      "zContainer": ["k": "v"],  // container → should be sorted after primitives
      "aPrim": "1",
      "bPrim": "2",
    ]
    let root: OrderedDictionary<String, Any> = [
      "child": child
    ]

    // Force `encoder != nil` so the nested block sorts both primitive and container halves.
    let opts = EncodeOptions(
      encoder: { v, _, _ in String(describing: v ?? "") }
    )

    let out = try Qs.encode(root, options: opts)
    // child’s primitive keys aPrim,bPrim should come before zContainer; each group A..Z
    #expect(out == "child[aPrim]=1&child[bPrim]=2&child[zContainer][k]=v")
  }

  @Test(
    "encode: OrderedDictionary<String,Any> nested depth partitions primitives before containers with encoder=nil (stable)"
  )
  func sort_orderedDict_string_keys_nestedPartition_encoderNilStable() throws {
    let child: OrderedDictionary<String, Any> = [
      "zContainer": ["k": "v"],
      "bPrim": "2",
      "aPrim": "1",
      "yContainer": ["m": "n"],
    ]
    let root: OrderedDictionary<String, Any> = [
      "child": child
    ]

    let out = try Qs.encode(root, options: .init(encode: false))
    #expect(out == "child[bPrim]=2&child[aPrim]=1&child[zContainer][k]=v&child[yContainer][m]=n")
  }

  // MARK: - NSDictionary-specific tests

  // 1) NSDictionary + explicit Sorter → hits the `if let sort = sort` branch
  @Test("encode: NSDictionary uses provided Sorter for key order")
  func nsdictionary_sorted_by_sorter() throws {
    // Unordered NSDictionary on purpose
    let nd: NSDictionary = ["b": "2", "a": "1", "c": "3"]

    // Sort by String(describing:) ascending
    let sorter: Sorter = { a, b in
      let sa = a.map { String(describing: $0) } ?? ""
      let sb = b.map { String(describing: $0) } ?? ""
      return sa.compare(sb).rawValue
    }

    // Turn off percent-encoding so expectations are easier to read
    let out = try Qs.encode(["wrap": nd], options: .init(encode: false, sort: sorter))
    #expect(out == "wrap[a]=1&wrap[b]=2&wrap[c]=3")
  }

  // 2) NSDictionary at depth > 0 + encoder != nil → partition primitives first, containers last
  @Test("encode: NSDictionary depth>0 partitions prims before containers when encoder is non-nil")
  func nsdictionary_partition_with_encoder() throws {
    // "a" → primitive; "B" → container
    let inner: NSDictionary = ["B": ["x": 1], "a": 1]

    // Default options.percent-encode => encoder is non-nil in the recursive call
    // Expect prim "a" before container "B"
    let out = try Qs.encode(["wrap": inner])  // encode=true by default

    // Percent-encoded brackets:
    // wrap[a]=1           → "wrap%5Ba%5D=1"
    // wrap[B][x]=1        → "wrap%5BB%5D%5Bx%5D=1"
    #expect(out == "wrap%5Ba%5D=1&wrap%5BB%5D%5Bx%5D=1")
  }

  // 3) NSDictionary at depth > 0 + encoder == nil → fallback lexicographic sort of keys
  @Test("encode: NSDictionary depth>0 (no encoder) produces expected pairs (order agnostic)")
  func nsdictionary_depth_no_encoder_pairs() throws {
    // Empty key "" and normal key "a"
    let inner: NSDictionary = ["": [2, 3], "a": 2]

    // encode=false ⇒ recursive encoder has encoder == nil (hits the NSDictionary depth>0 path)
    let out = try Qs.encode(["": inner], options: .init(encode: false))

    // Compare as sets of pairs to avoid dependence on NSDictionary enumeration order
    let got = Set(out.split(separator: "&").map(String.init))
    let expected: Set<String> = ["[][0]=2", "[][1]=3", "[a]=2"]

    #expect(got == expected)
  }

  @Test("Encoder.encode: NSDictionary + custom Sorter (direct)")
  func enc_nsdict_custom_sorter_direct() throws {
    let nd: NSDictionary = ["b": 2, "a": 1, "c": 3]

    // Sort descending by string form so the order is obvious: c > b > a
    let sorter: Sorter = { a, b in
      let sa = a.map { String(describing: $0) } ?? ""
      let sb = b.map { String(describing: $0) } ?? ""
      return sb.compare(sa).rawValue
    }

    let side = NSMapTable<AnyObject, AnyObject>.weakToWeakObjects()

    let any = try Encoder.encode(
      data: nd,
      undefined: false,
      sideChannel: side,
      prefix: "outer",
      generateArrayPrefix: ListFormat.indices.generator,
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: nil,  // keep brackets unencoded
      serializeDate: nil,
      sort: sorter,  // <-- hits the "if let sort" path
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 1  // ensure depth > 0
    )

    let s =
      (any as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
      ?? String(describing: any)
    #expect(s == "outer[c]=3&outer[b]=2&outer[a]=1")
  }

  @Test(
    "Encoder.encode: NSDictionary depth>0 (encoder != nil) partitions primitives before containers"
  )
  func enc_nsdict_depth_encoder_partitions() throws {
    // primitives: "a"=1, "d"=0; containers: "b"={x:1}, "c"={y:2}
    let nd: NSDictionary = [
      "b": ["x": 1],
      "a": 1,
      "c": ["y": 2],
      "d": 0,
    ]

    // Non-nil encoder to trigger the partition branch; identity is fine.
    let identity: ValueEncoder = { v, _, _ in String(describing: v ?? "") }

    let side = NSMapTable<AnyObject, AnyObject>.weakToWeakObjects()

    let any = try Encoder.encode(
      data: nd,
      undefined: false,
      sideChannel: side,
      prefix: "outer",
      generateArrayPrefix: ListFormat.indices.generator,
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: identity,  // <-- encoder != nil triggers partition+sort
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

    let s =
      (any as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
      ?? String(describing: any)
    // primitives ("a","d") A..Z first, then containers ("b","c") A..Z
    #expect(s == "outer[a]=1&outer[d]=0&outer[b][x]=1&outer[c][y]=2")
  }

  @Test("Encoder.encode: NSDictionary depth>0 (encoder == nil) uses lexicographic fallback")
  func enc_nsdict_depth_no_encoder_lex_sort() throws {
    // Empty key "" and normal key "a"
    let nd: NSDictionary = ["": [2, 3], "a": 2]

    let any = try Encoder.encode(
      data: nd,
      undefined: false,
      sideChannel: NSMapTable.weakToWeakObjects(),
      prefix: "",
      generateArrayPrefix: ListFormat.indices.generator,
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: nil,  // <- encoder == nil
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

    let s =
      (any as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
      ?? String(describing: any)

    // Order-insensitive assertion
    let expected = "[][0]=2&[][1]=3&[a]=2"
    #expect(multisetParts(s) == multisetParts(expected))
  }

  @Test("NSDictionary lex path is used at depth>0 with encoder=nil")
  func nsdict_lex_path_hits() throws {
    let nd: NSDictionary = ["": [2, 3], "a": 2]
    let side = NSMapTable<AnyObject, AnyObject>.weakToWeakObjects()

    let any = try Encoder.encode(
      data: nd,
      undefined: false,
      sideChannel: side,
      prefix: "",
      generateArrayPrefix: ListFormat.indices.generator,
      listFormat: .indices,
      encoder: nil,
      depth: 1
    )

    let s =
      (any as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
      ?? String(describing: any)

    // Order-insensitive assertion
    let expected = "[][0]=2&[][1]=3&[a]=2"
    #expect(multisetParts(s) == multisetParts(expected))
  }

  @Test(
    "Encoder.encode: NSDictionary depth>0 (encoder != nil) partitions primitives before containers (NSDictionary path)"
  )
  func enc_nsdict_depth_encoder_partitioning() throws {
    // Mix of primitive and container values
    let nd: NSDictionary = [
      "b": ["x": 1],  // container
      "a": 1,  // primitive
      "c": ["y": 2],  // container
      "d": 0,  // primitive
    ]

    // Non-nil encoder to trigger the partition branch; identity is fine
    let idEnc: ValueEncoder = { value, _, _ in
      if let s = value as? String { return s }
      return String(describing: value ?? "")
    }

    let any = try Encoder.encode(
      data: nd,
      undefined: false,
      sideChannel: NSMapTable<AnyObject, AnyObject>.weakToWeakObjects(),
      prefix: "outer",
      generateArrayPrefix: ListFormat.indices.generator,
      listFormat: .indices,
      commaRoundTrip: false,
      allowEmptyLists: false,
      strictNullHandling: false,
      skipNulls: false,
      encodeDotInKeys: false,
      encoder: idEnc,  // <- encoder != nil
      serializeDate: nil,
      sort: nil,  // <- no external sort
      filter: nil,
      allowDots: false,
      format: .rfc3986,
      formatter: nil,
      encodeValuesOnly: false,
      charset: .utf8,
      addQueryPrefix: false,
      depth: 1  // <- depth > 0
    )

    let s =
      (any as? [Any])?.map { String(describing: $0) }.joined(separator: "&")
      ?? String(describing: any)

    // primitives ("a","d") A..Z first, then containers ("b","c") A..Z
    #expect(s == "outer[a]=1&outer[d]=0&outer[b][x]=1&outer[c][y]=2")
  }

  @Test(
    "Qs.encode: NSDictionary nested – partitions primitives before containers (encoder != nil)"
  )
  func qs_nsdict_partitioning_percentEncoded() throws {
    // Same payload nested under a single top-level key (stable)
    let nd: NSDictionary = ["b": ["x": 1], "a": 1, "c": ["y": 2], "d": 0]

    // Qs.encode will pass a non-nil percent-encoder to the recursive call
    let out = try Qs.encode(["outer": nd])

    // outer[a]=1&outer[d]=0&outer[b][x]=1&outer[c][y]=2 (percent-encoded brackets)
    #expect(out == "outer%5Ba%5D=1&outer%5Bd%5D=0&outer%5Bb%5D%5Bx%5D=1&outer%5Bc%5D%5By%5D=2")
  }

  @Test("encode - nested OrderedDictionary<AnyHashable, Any> preserves Double.nan keys")
  func nestedOrderedDictionaryAnyHashable_preservesNaNKey() throws {
    var nestedAnyHashable = OrderedDictionary<AnyHashable, Any>()
    nestedAnyHashable[Double.nan] = "1"
    nestedAnyHashable["k"] = "2"

    var nestedTyped = OrderedDictionary<Double, String>()
    nestedTyped[Double.nan] = "1"

    let raw = EncodeOptions(encode: false)
    #expect(try Qs.encode(["p": nestedAnyHashable], options: raw) == "p[NaN]=1&p[k]=2")
    #expect(try Qs.encode(["p": nestedTyped], options: raw) == "p[NaN]=1")
  }
}

// Put this test helper somewhere in your test target.
private func multisetParts(_ qs: String) -> [String: Int] {
  var bag: [String: Int] = [:]
  for p in qs.split(separator: "&") {
    let s = String(p)
    bag[s, default: 0] += 1
  }
  return bag
}
