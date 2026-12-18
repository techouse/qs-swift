import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Invalid option combinations are reported as thrown errors when decoding or encoding, never
/// as a crash when the options are built (sync decision C).
struct DecodeOptionsValidationTests {
  @Test("decodeDotInKeys with an explicit allowDots: false throws instead of crashing")
  func decodeDotInKeysWithoutAllowDots() async throws {
    let options = DecodeOptions(allowDots: false, decodeDotInKeys: true)
    #expect(throws: DecodeError.decodeDotInKeysRequiresAllowDots) {
      try Qs.decode("name%252Eobj.first=John", options: options)
    }
    // Every entry point reports it, whatever the input.
    #expect(throws: DecodeError.decodeDotInKeysRequiresAllowDots) { try Qs.decode("", options: options) }
    #expect(throws: DecodeError.decodeDotInKeysRequiresAllowDots) { try Qs.decode(["a": "b"], options: options) }
    await #expect(throws: DecodeError.decodeDotInKeysRequiresAllowDots) {
      try await Qs.decodeAsync("a=b", options: options)
    }
    #expect(Qs.decodeOrNil("a=b", options: options) == nil)
    // A copy that turns allowDots off keeps the combination invalid.
    let copied = DecodeOptions(decodeDotInKeys: true).copy(allowDots: false)
    #expect(throws: DecodeError.decodeDotInKeysRequiresAllowDots) { try Qs.decode("a=b", options: copied) }

    // Leaving allowDots unset lets it follow decodeDotInKeys.
    #expect(
      deepEqual(
        try Qs.decode("name%252Eobj.first=John", options: .init(decodeDotInKeys: true)),
        ["name.obj": ["first": "John"]]
      )
    )
  }

  @Test("the error has a stable NSError code and message")
  func errorBridging() {
    let error = DecodeError.decodeDotInKeysRequiresAllowDots as NSError
    #expect(error.domain == DecodeError.errorDomain)
    #expect(error.code == 6)
    #expect(
      DecodeError.decodeDotInKeysRequiresAllowDots.errorDescription
        == "decodeDotInKeys requires allowDots to be true."
    )
    #if canImport(Darwin)
      // corelibs-foundation does not consult LocalizedError when bridging to NSError.
      #expect(error.localizedDescription == "decodeDotInKeys requires allowDots to be true.")
    #endif
    #expect((DecodeError.unsupportedCharset as NSError).code == 7)
    #expect((EncodeError.unsupportedCharset as NSError).code == 3)
  }

  @Test("an unsupported charset throws when decoding or encoding")
  func unsupportedCharset() {
    #expect(throws: DecodeError.unsupportedCharset) { try Qs.decode("a=b", options: .init(charset: .utf16)) }
    #expect(throws: EncodeError.unsupportedCharset) { try Qs.encode(["a": "b"], options: .init(charset: .utf16)) }
    #expect(throws: EncodeError.unsupportedCharset) { try Qs.encode(nil, options: .init(charset: .ascii)) }
  }

  @Test("a parameterLimit that is not positive throws instead of crashing")
  func parameterLimitNotPositive() {
    for limit in [0, -1] {
      #expect(throws: DecodeError.parameterLimitNotPositive) {
        try Qs.decode("a=b", options: .init(parameterLimit: limit))
      }
      #expect(throws: DecodeError.parameterLimitNotPositive) {
        try Qs.decode(["a": "b"], options: .init(parameterLimit: limit))
      }
    }
  }

  @Test("a negative depth behaves like depth 0, as in qs")
  func negativeDepth() throws {
    #expect(deepEqual(try Qs.decode("a[b]=c", options: .init(depth: -1)), ["a[b]": "c"]))
    #expect(deepEqual(try Qs.decode("a[b]=c", options: .init(depth: -1, strictDepth: true)), ["a[b]": "c"]))
    #expect(deepEqual(try Qs.decode("a[b]=c", options: .init(depth: 0)), ["a[b]": "c"]))
  }
}
