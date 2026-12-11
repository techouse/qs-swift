import Foundation

/// Formats binary floating-point numbers like JavaScript `Number.prototype.toString()` (ECMAScript
/// `Number::toString`): the shortest digits that round-trip, plain notation for `1e-6 <= |x| < 1e21`,
/// otherwise an exponent with a lower-case `e` and an explicit sign (`1e+21`, `1e-7`), no trailing
/// `.0`, `0` for negative zero, and `NaN`, `Infinity`, `-Infinity`.
package enum JsNumber {
  /// Formats a `Double` like JavaScript `String(x)`.
  @usableFromInline
  static func format(_ value: Double) -> String {
    if value.isNaN { return "NaN" }
    if value.isInfinite { return value > 0 ? "Infinity" : "-Infinity" }
    if value == 0 { return "0" }
    // Swift's description is the shortest round-trip form closest to the value, e.g. `1e+20`, `1.5e-07`.
    let text = layout(abs(value).description)
    return value < 0 ? "-" + text : text
  }

  /// Formats a `Float` with the shortest digits that round-trip as a `Float` (so `0.1` stays `0.1`),
  /// laid out like JavaScript `String(x)`.
  @usableFromInline
  static func format(_ value: Float) -> String {
    if value.isNaN { return "NaN" }
    if value.isInfinite { return value > 0 ? "Infinity" : "-Infinity" }
    if value == 0 { return "0" }
    let text = layout(abs(value).description)
    return value < 0 ? "-" + text : text
  }

  /// The JavaScript form of a floating-point scalar, or `nil` for anything else.
  ///
  /// Covers native `Double`, `Float` and `CGFloat` values and `NSNumber`s created from a `double`
  /// or `float`, also inside an `AnyHashable` key. Booleans, integers and `NSDecimalNumber`s,
  /// including `NSNumber`s created from them, return `nil`. The Objective-C bridge uses it too.
  package static func string(for value: Any) -> String? {
    if type(of: value) == AnyHashable.self, let hashable = value as? AnyHashable {
      return string(for: hashable.base)
    }
    switch value {
    case let double as Double where type(of: value) == Double.self:
      return format(double)
    case let float as Float where type(of: value) == Float.self:
      return format(float)
    case let cgFloat as CGFloat where type(of: value) == CGFloat.self:
      return format(Double(cgFloat))
    default:
      break
    }
    // Swift bridges native numbers to NSNumber, so only accept genuine NSNumber instances here.
    // NSDecimalNumber also reports "d", but its decimal digits would be lost as a Double.
    guard type(of: value) is NSNumber.Type, !(type(of: value) is NSDecimalNumber.Type),
      let number = value as? NSNumber
    else { return nil }
    switch String(cString: number.objCType) {
    case "d": return format(number.doubleValue)
    case "f": return format(number.floatValue)
    default: return nil
    }
  }

  /// `String(describing:)`, with floating-point numbers written like JavaScript.
  @usableFromInline
  static func describe(_ value: Any) -> String {
    string(for: value) ?? String(describing: value)
  }

  /// Lays out a positive, finite description (`123.45`, `10000000.0`, `1e+20`, `1.5e-07`) by the
  /// ECMAScript `Number::toString` rules.
  private static func layout(_ description: String) -> String {
    var mantissa = Substring(description)
    var exponent = 0
    if let exponentIndex = description.firstIndex(where: { $0 == "e" || $0 == "E" }) {
      exponent = Int(description[description.index(after: exponentIndex)...]) ?? 0
      mantissa = description[..<exponentIndex]
    }

    let parts = mantissa.split(separator: ".", omittingEmptySubsequences: false)
    let integerPart = parts[0]
    let fraction = parts.count > 1 ? parts[1] : Substring()

    // value = 0.<digits> * 10^point, with no leading or trailing zeros (ECMAScript's s, k and n are
    // digits, digitCount and point).
    let allDigits = integerPart + fraction
    let leadingZeros = allDigits.prefix(while: { $0 == "0" }).count
    var digits = Substring(allDigits.dropFirst(leadingZeros))
    while digits.last == "0" { digits.removeLast() }
    let digitCount = digits.count
    let point = integerPart.count + exponent - leadingZeros

    if digitCount <= point && point <= 21 {
      return String(digits) + String(repeating: "0", count: point - digitCount)
    }
    if 0 < point && point <= 21 {
      let split = digits.index(digits.startIndex, offsetBy: point)
      return digits[..<split] + "." + digits[split...]
    }
    if -6 < point && point <= 0 {
      return "0." + String(repeating: "0", count: -point) + digits
    }

    let power = point - 1
    let significand = digitCount == 1 ? String(digits) : digits.prefix(1) + "." + digits.dropFirst()
    return significand + "e" + (power < 0 ? "-" : "+") + String(abs(power))
  }
}
