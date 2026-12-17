import Foundation

extension Utils {
  internal struct OverflowKey: Hashable, Sendable {}

  @usableFromInline
  internal static let overflowKey = OverflowKey()

  #if _pointerBitWidth(_32)
    @usableFromInline
    internal static let maximumSafeJavaScriptInteger = Int.max
  #else
    @usableFromInline
    internal static let maximumSafeJavaScriptInteger = 9_007_199_254_740_991
  #endif

  @inline(__always)
  @usableFromInline
  internal static func intIndex(_ key: AnyHashable) -> Int? {
    if let intValue = key.base as? Int { return intValue }
    if let number = key.base as? NSNumber { return number.intValue }
    return nil
  }

  @usableFromInline
  internal static func isOverflow(_ value: Any?) -> Bool {
    guard let dict = value as? [AnyHashable: Any] else { return false }
    return dict[overflowKey] is Int
  }

  @usableFromInline
  internal static func overflowMaxIndex(_ dict: [AnyHashable: Any]) -> Int? {
    dict[overflowKey] as? Int
  }

  @usableFromInline
  internal static func setOverflowMaxIndex(_ dict: inout [AnyHashable: Any], _ maxIndex: Int) {
    dict[overflowKey] = maxIndex
  }

  @usableFromInline
  internal static func markOverflow(
    _ dict: [AnyHashable: Any],
    maxIndex: Int
  ) -> [AnyHashable: Any] {
    var copy = dict
    copy[overflowKey] = maxIndex
    return copy
  }

  @usableFromInline
  internal static func isOverflowKey(_ key: AnyHashable) -> Bool {
    key.base is OverflowKey
  }

  @inline(__always)
  @usableFromInline
  internal static func nextOverflowIndex(after index: Int) -> Int? {
    // Decision D9: advance overflow keys with exact checked integer arithmetic
    // instead of JavaScript IEEE-754 floating-point rounding above 2^53 - 1.
    let (next, overflow) = index.addingReportingOverflow(1)
    return overflow ? nil : next
  }

  @usableFromInline
  internal static func removingOverflowMetadata(
    from dict: [AnyHashable: Any]
  ) -> [AnyHashable: Any] {
    var copy = dict
    copy.removeValue(forKey: overflowKey)
    return copy
  }

  @usableFromInline
  /// Scans non-overflow keys to compute the maximum integer index and stores it.
  /// Sets -1 if no integer keys are present.
  internal static func refreshOverflowMaxIndex(_ dict: inout [AnyHashable: Any]) {
    var maxIndex = -1
    for key in dict.keys where !isOverflowKey(key) {
      if let idx = intIndex(key), idx > maxIndex {
        maxIndex = idx
      }
    }
    setOverflowMaxIndex(&dict, maxIndex)
  }
}
