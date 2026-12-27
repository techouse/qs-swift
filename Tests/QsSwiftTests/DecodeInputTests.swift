import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

extension DecodeTests {
  @Test("decode - parses buffers correctly")
  func testDecode_Buffers() async throws {
    let b = "test".data(using: .utf8)!
    let r = try Qs.decode(["a": b])
    #expect((r["a"] as? Data) == b)
  }

  // MARK: - Map input

  @Test("decode - parses a map input")
  func testDecode_ParsesMapInput() async throws {
    let input: [String: Any?] = [
      "user[name]": ["pop[bob]": 3],
      "user[email]": nil,
    ]
    let r = try Qs.decode(input)
    let user = r["user"] as? [String: Any]
    let name = user?["name"] as? [String: Any]
    #expect((name?["pop[bob]"] as? Int) == 3)
    #expect(isNSNullValue(user?["email"]))
  }

  @Test("decode - compacts nested Foundation arrays in map input")
  func testDecode_MapInputCompactsNestedFoundationArrays() throws {
    let input: [String: Any] = [
      "a": NSArray(array: [Undefined.instance, "x"])
    ]

    let decoded = try Qs.decode(input)
    let array = arrayElements(decoded["a"])
    #expect(array?.count == 1)
    #expect(array?.first as? String == "x")
  }

  @Test("decode - bridges nested Foundation dictionaries to Swift string-keyed maps")
  func testDecode_MapInputBridgesNestedFoundationDictionaries() throws {
    let input: [String: Any] = [
      "a": NSDictionary(dictionary: [1: "x", "drop": Undefined.instance])
    ]

    let decoded = try Qs.decode(input)
    let nested = decoded["a"] as? [String: Any]
    #expect(nested?["1"] as? String == "x")
    #expect(nested?["drop"] == nil)
  }

  @Test("decode - nested Foundation key collisions prefer String keys")
  func testDecode_MapInputFoundationCollision_StringWins() throws {
    let input: [String: Any] = [
      "a": NSDictionary(dictionary: [1: "int", "1": "string"])
    ]

    let decoded = try Qs.decode(input)
    let nested = decoded["a"] as? [String: Any]
    #expect(nested?["1"] as? String == "string")
  }

  @Test("decode - nested Foundation key collisions prefer String keys after compaction")
  func testDecode_MapInputFoundationCollision_StringWinsAfterCompaction() throws {
    let input: [String: Any] = [
      "a": NSDictionary(dictionary: [1: "int", "1": "string", "drop": Undefined.instance])
    ]

    let decoded = try Qs.decode(input)
    let nested = decoded["a"] as? [String: Any]
    #expect(nested?["1"] as? String == "string")
    #expect(nested?["drop"] == nil)
  }

  @Test("decode - bridges typed Swift containers in map input")
  func testDecode_MapInputBridgesTypedSwiftContainers() throws {
    let input: [String: Any] = [
      "dict": [1: "x"] as [Int: String],
      "array": [nil, "y"] as [String?],
    ]

    let decoded = try Qs.decode(input)
    let nestedDict = decoded["dict"] as? [String: Any]
    let nestedArray = decoded["array"] as? [Any]
    #expect(nestedDict?["1"] as? String == "x")
    #expect(nestedArray?.count == 2)
    #expect(nestedArray?.first is NSNull)
    #expect(nestedArray?[1] as? String == "y")
  }

  @Test("decode - compacts typed Swift dictionaries in map input")
  func testDecode_MapInputCompactsTypedSwiftDictionaries() throws {
    let input: [String: Any] = [
      "a": ["drop": Undefined.instance] as [String: Undefined]
    ]

    let decoded = try Qs.decode(input)
    let nested = decoded["a"] as? [String: Any]
    #expect(nested?.isEmpty == true)
  }

  @Test("decode - preserves direct map inputs with nil placeholders")
  func testDecode_MapVariants() throws {
    let optionalMap = try Qs._decodeSyncCore(["a": nil, "b": "two"] as [String: Any?])
    #expect(optionalMap["a"] is NSNull)
    #expect(optionalMap["b"] as? String == "two")

    let anyMap = try Qs._decodeSyncCore(["a": "one", "b": 2] as [String: Any])
    #expect(anyMap["a"] as? String == "one")
    #expect(anyMap["b"] as? Int == 2)
  }

  @Test("decode - preserves explicit nil elements in dense direct-map optional arrays during compaction")
  func testDecode_DirectMapDenseOptionalArrayKeepsNil() throws {
    let input: [String: Any?] = [
      "list": [Optional<String>.none, Optional<String>.some("x")] as [String?],
      "drop": Undefined.instance,
    ]

    let decoded = try Qs.decode(input)
    let list = decoded["list"] as? [Any]
    #expect(list?.count == 2)
    #expect(list?.first is NSNull)
    #expect(list?.last as? String == "x")
    #expect(decoded["drop"] == nil)
  }

  @Test("decode - preserves explicit nil entries in typed direct-map dictionaries during compaction")
  func testDecode_DirectMapTypedDictionaryKeepsNil() throws {
    let input: [String: Any?] = [
      "typed": [1: Optional<String>.none] as [Int: String?],
      "drop": Undefined.instance,
    ]

    let decoded = try Qs.decode(input)
    let typed = decoded["typed"] as? [String: Any]
    #expect(typed?.keys.contains("1") == true)
    #expect(typed?["1"] is NSNull)
    #expect(decoded["drop"] == nil)
  }

  @Test("decode - preserves explicit nil entries in dense direct-map optional dictionaries during compaction")
  func testDecode_DirectMapDenseOptionalDictionaryKeepsNil() throws {
    let input: [String: Any?] = [
      "dict": [
        "keep": Optional<String>.some("x"),
        "nil": Optional<String>.none,
      ] as [String: String?],
      "drop": Undefined.instance,
    ]

    let decoded = try Qs.decode(input)
    let dict = decoded["dict"] as? [String: Any]
    #expect(dict?.keys.contains("keep") == true)
    #expect(dict?["keep"] as? String == "x")
    #expect(dict?.keys.contains("nil") == true)
    #expect(dict?["nil"] is NSNull)
    #expect(decoded["drop"] == nil)
  }

  @Test("decode - AnyHashable key collisions are deterministic (String wins)")
  func testDecode_AnyHashableKeyCollision_StringWins() throws {
    // Different literal orders, same outcome.
    do {
      let input1: [AnyHashable: Any] = [1: "int-one", "1": "string-one"]
      let r1 = try Qs.decode(input1)
      #expect(r1["1"] as? String == "string-one")
    }
    do {
      let input2: [AnyHashable: Any] = ["1": "string-one", 1: "int-one"]
      let r2 = try Qs.decode(input2)
      #expect(r2["1"] as? String == "string-one")
    }
  }

  // MARK: - Dot-notation on map inputs

  @Test("decode - parses a map in dot notation")
  func testDecode_MapDotNotation() async throws {
    let input: [String: Any?] = [
      "user.name": ["pop[bob]": 3],
      "user.email.": nil,
    ]
    let r = try Qs.decode(input, options: DecodeOptions(allowDots: true))
    let user = r["user"] as? [String: Any]
    let name = user?["name"] as? [String: Any]
    #expect((name?["pop[bob]"] as? Int) == 3)
    #expect(isNSNullValue(user?["email"]))
  }

  @Test("decode - parses a map and not child values")
  func testDecode_MapNotChildValues() async throws {
    let input: [String: Any?] = [
      "user[name]": ["pop[bob]": ["test": 3]],
      "user[email]": nil,
    ]
    let r = try Qs.decode(input)
    let user = r["user"] as? [String: Any]
    let name = user?["name"] as? [String: Any]
    let pop = name?["pop[bob]"] as? [String: Any]
    #expect((pop?["test"] as? Int) == 3)
    #expect(isNSNullValue(user?["email"]))
  }
}

// MARK: - Data / Date / Regex passthrough

@Suite("data date regex passthrough")
struct DataDateRegexTests {
  @Test("decode - parses Data correctly")
  func testDecode_Data() async throws {
    let data = Data("test".utf8)
    let r = try Qs.decode(["a": data])
    #expect((r["a"] as? Data) == data)
  }

  @Test("decode - parses Date correctly")
  func testDecode_Date() async throws {
    let now = Date()
    let r = try Qs.decode(["a": now])
    #expect((r["a"] as? Date) == now)
  }

  @Test("decode - parses regular expressions correctly")
  func testDecode_Regex() async throws {
    let re = try NSRegularExpression(pattern: "^test$")
    let r = try Qs.decode(["a": re])
    let out = r["a"] as? NSRegularExpression
    #expect(out?.pattern == "^test$")
  }

  @Test("async decode off-main")
  func testDecodeAsync_Background() async throws {
    let m = try await Qs.decodeAsync("a[b][c]=1&x=2").value
    #expect((m["a"] as? [String: Any])?["b"] != nil)
  }

  @Test("async decode propagates invalid input errors")
  func testDecodeAsync_ErrorBranches() async {
    await #expect(throws: Error.self) {
      _ = try await Qs.decodeAsync(123)
    }

    await #expect(throws: Error.self) {
      _ = try await Qs.decodeAsyncBoxed(
        _UnsafeSendable(123),
        options: _UnsafeSendable(.init())
      )
    }
  }

  @MainActor
  @Test("async decode returns on main")
  func testDecodeAsync_MainActor() async throws {
    let m = try await Qs.decodeAsyncOnMain("k=v").value

    #if os(Linux)
      // On Linux, the MainActor is not guaranteed to be backed by the OS main thread.
      // Record as a known issue instead of branching expectations.
      try withKnownIssue("Linux: MainActor is not guaranteed to be the OS main thread") {
        let isMain = Thread.isMainThread  // we're already on MainActor
        #expect(isMain)
      }
    #else
      let isMain = await MainActor.run { Thread.isMainThread }
      #expect(isMain)
    #endif

    #expect(m["k"] as? String == "v")
  }

  @Test("decodeAsync returns on MainActor")
  func testDecodeAsync_OnMain() async throws {
    let wrapped = try await Qs.decodeAsyncOnMain("k=v")  // OK: DecodedMap is Sendable
    let m = wrapped.value
    #expect(m["k"] as? String == "v")
  }

  @Test("decodeAsyncValue runs off-main")
  func testDecodeAsyncValue() async throws {
    let s = "a[b]=1"
    let result = try await Qs.decodeAsyncValue(s)
    // Not asserting thread here—just ensuring it works and returns a value.
    #expect((result["a"] as? [String: Any])?["b"] != nil)
  }
}
