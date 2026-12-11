import Foundation
import OrderedCollections

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

/// Floating-point values are written like JavaScript `String(x)`. Expected values come from Node
/// (`String(x)` and qs 6.17.1 `stringify`).
@Suite("js-number")
struct JsNumberTests {
  @Test(
    "formats Double like JavaScript",
    arguments: [
      (1e7, "10000000"),
      (1e16, "10000000000000000"),
      (1e20, "100000000000000000000"),
      (1e21, "1e+21"),
      (-1e21, "-1e+21"),
      (1e100, "1e+100"),
      (1.5e300, "1.5e+300"),
      (1.7976931348623157e308, "1.7976931348623157e+308"),
      (12_345_678_901_234_567_890.0, "12345678901234567000"),
      (18_446_744_073_709_551_616.0, "18446744073709552000"),
      (1e-6, "0.000001"),
      (0.000001234, "0.000001234"),
      (1e-7, "1e-7"),
      (1.2345e-7, "1.2345e-7"),
      (-1.5e-7, "-1.5e-7"),
      (5e-324, "5e-324"),
      // 2^-44: a power of two whose shortest form is not the nearest 16-digit decimal.
      (0x1p-44, "5.684341886080802e-14"),
      (2.0, "2"),
      (100.0, "100"),
      (0.1, "0.1"),
      (0.1 + 0.2, "0.30000000000000004"),
      (1.0 / 3, "0.3333333333333333"),
      (4.35, "4.35"),
      (123.456, "123.456"),
      (0.0, "0"),
      (-0.0, "0"),
      (Double.infinity, "Infinity"),
      (-Double.infinity, "-Infinity"),
    ] as [(Double, String)]
  )
  func formatsDouble(value: Double, expected: String) {
    #expect(JsNumber.format(value) == expected)
  }

  @Test("formats NaN like JavaScript")
  func formatsNaN() {
    #expect(JsNumber.format(Double.nan) == "NaN")
    #expect(JsNumber.format(Float.nan) == "NaN")
  }

  @Test(
    "formats Float with its own shortest digits",
    arguments: [
      (Float(0.1), "0.1"),
      (Float(2), "2"),
      (Float(1e20), "100000000000000000000"),
      (Float(3.4028235e38), "3.4028235e+38"),
      (Float(1e-7), "1e-7"),
      (Float(1.5e-6), "0.0000015"),
      // A tie between two shortest candidates goes to the even one.
      (Float(bitPattern: 0x3f80_8000), "1.0039062"),
      // 2^87: a power of two whose shortest form is not the nearest 8-digit decimal.
      (Float(bitPattern: 0x6b00_0000), "1.5474251e+26"),
      (Float(-0.0), "0"),
      (-Float.infinity, "-Infinity"),
    ] as [(Float, String)]
  )
  func formatsFloat(value: Float, expected: String) {
    #expect(JsNumber.format(value) == expected)
  }

  @Test("recognizes floating-point scalars, NSNumber included, and leaves other values alone")
  func recognizesFloatingPointScalars() {
    #expect(JsNumber.describe(2.0) == "2")
    #expect(JsNumber.describe(Float(0.1)) == "0.1")
    #expect(JsNumber.describe(CGFloat(1e21)) == "1e+21")
    #expect(JsNumber.describe(AnyHashable(1e20)) == "100000000000000000000")
    #expect(JsNumber.describe(7) == "7")
    #expect(JsNumber.describe(true) == "true")
    #expect(JsNumber.describe(Decimal(sign: .plus, exponent: -2, significand: 150)) == "1.5")
    #if canImport(ObjectiveC)
      #expect(JsNumber.describe(NSNumber(value: 1e20)) == "100000000000000000000")
      #expect(JsNumber.describe(NSNumber(value: Float(0.1))) == "0.1")
      #expect(JsNumber.describe(NSNumber(value: 2)) == "2")
      #expect(JsNumber.describe(NSNumber(value: true)) == "1")
    #endif
  }

  struct EncodeCase: Sendable, CustomTestStringConvertible {
    let value: Double
    let encoded: String
    let unencoded: String
    var testDescription: String { "\(value)" }
  }

  @Test(
    "encodes floats like qs",
    arguments: [
      EncodeCase(value: 1e20, encoded: "a=100000000000000000000", unencoded: "a=100000000000000000000"),
      EncodeCase(value: 1e21, encoded: "a=1e%2B21", unencoded: "a=1e+21"),
      EncodeCase(value: 1.5e300, encoded: "a=1.5e%2B300", unencoded: "a=1.5e+300"),
      EncodeCase(value: 1e-6, encoded: "a=0.000001", unencoded: "a=0.000001"),
      EncodeCase(value: 1e-7, encoded: "a=1e-7", unencoded: "a=1e-7"),
      EncodeCase(value: -1.5e-7, encoded: "a=-1.5e-7", unencoded: "a=-1.5e-7"),
      EncodeCase(value: 2.0, encoded: "a=2", unencoded: "a=2"),
      EncodeCase(value: -0.0, encoded: "a=0", unencoded: "a=0"),
      EncodeCase(value: Double.nan, encoded: "a=NaN", unencoded: "a=NaN"),
      EncodeCase(value: -Double.infinity, encoded: "a=-Infinity", unencoded: "a=-Infinity"),
    ]
  )
  func encodesFloats(_ testCase: EncodeCase) throws {
    #expect(try Qs.encode(["a": testCase.value]) == testCase.encoded)
    #expect(
      try Qs.encode(["a": testCase.value], options: EncodeOptions(encode: false)) == testCase.unencoded
    )
  }

  @Test("encodes nested and list floats like qs")
  func encodesNestedAndListFloats() throws {
    var data: OrderedDictionary<String, Any> = [:]
    data["a"] = ["b": 1e20]
    data["c"] = [1e-7, 2.5]
    let expected = "a[b]=100000000000000000000&c[0]=1e-7&c[1]=2.5"
    #expect(try Qs.encode(data, options: EncodeOptions(encode: false)) == expected)
    #expect(try Qs.encode(data, options: EncodeOptions(encodeValuesOnly: true)) == expected)
  }

  @Test("encodes comma lists of floats like qs")
  func encodesCommaListsOfFloats() throws {
    let data: [String: Any] = ["a": [1e20, 1e-7, 2.5]]
    #expect(
      try Qs.encode(data, options: EncodeOptions(listFormat: .comma, encode: false))
        == "a=100000000000000000000,1e-7,2.5"
    )
    #expect(
      try Qs.encode(data, options: EncodeOptions(listFormat: .comma))
        == "a=100000000000000000000%2C1e-7%2C2.5"
    )
  }

  @Test("formats float map keys like JavaScript property keys")
  func formatsFloatKeys() throws {
    // JavaScript turns a numeric property key into String(key): { a: { [1e20]: 'x' } }.
    let nested: [AnyHashable: Any] = [AnyHashable(1e20): "x"]
    #expect(
      try Qs.encode(["a": nested], options: EncodeOptions(encode: false))
        == "a[100000000000000000000]=x"
    )
  }

  @Test("formats top-level float keys like JavaScript property keys")
  func formatsTopLevelFloatKeys() throws {
    let options = EncodeOptions(encode: false)
    let keyed: [AnyHashable: Any] = [AnyHashable(1e20): "x"]
    #expect(try Qs.encode(keyed, options: options) == "100000000000000000000=x")

    let ordered: OrderedDictionary<AnyHashable, Any> = [AnyHashable(2.0): "x"]
    #expect(try Qs.encode(ordered, options: options) == "2=x")

    #if canImport(ObjectiveC)
      let bridged = NSDictionary(dictionary: [NSNumber(value: 1e-7): "x"])
      #expect(try Qs.encode(bridged, options: options) == "1e-7=x")
    #endif

    // A root FunctionFilter may return a map with non-String keys.
    let filter = FunctionFilter { prefix, value in
      prefix.isEmpty ? ([AnyHashable(1e21): "x"] as [AnyHashable: Any]) : value
    }
    #expect(
      try Qs.encode(["a": "b"], options: EncodeOptions(encode: false, filter: filter)) == "1e+21=x"
    )
  }

  @Test("keeps NSDecimalNumber digits")
  func keepsNSDecimalNumberDigits() throws {
    // NSDecimalNumber reports objCType "d" but is not converted through Double.
    let decimal = NSDecimalNumber(string: "1.2345678901234567890")
    #expect(JsNumber.string(for: decimal) == nil)
    #expect(try Qs.encode(["a": decimal], options: EncodeOptions(encode: false)) == "a=1.234567890123456789")
  }

  @Test("formats integral floating-point NSNumber keys like JavaScript")
  func formatsIntegralNSNumberKeys() throws {
    #if canImport(ObjectiveC)
      // 1000000000000000128.0 also fits in an Int, but JavaScript writes its shortest digits.
      // setObject(_:forKey:) keeps the double; a Swift dictionary literal would make it an Int64.
      let nested = NSMutableDictionary()
      nested.setObject("x", forKey: NSNumber(value: 1_000_000_000_000_000_128.0))
      nested.setObject("y", forKey: NSNumber(value: 2.0))
      let encoded = try Qs.encode(["a": nested], options: EncodeOptions(encode: false))
      #expect(encoded.split(separator: "&").sorted() == ["a[1000000000000000100]=x", "a[2]=y"])
    #endif
  }

  @Test("encodes NSNumber floats like qs")
  func encodesNSNumberFloats() throws {
    #if canImport(ObjectiveC)
      let data: [String: Any] = ["a": NSNumber(value: 1e21)]
      #expect(try Qs.encode(data, options: EncodeOptions(encode: false)) == "a=1e+21")
    #endif
  }
}
