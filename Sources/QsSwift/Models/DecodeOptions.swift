import Foundation

// MARK: - Supporting Types

/// Unified scalar decoder used for **both keys and values**.
///
/// - You receive the raw token (`value`) and, when known, a `charset` (either `.utf8` or `.isoLatin1`).
/// - `kind` tells you whether the token originated from a **key** or a **value** (`.key` / `.value`).
/// - Return `nil` to represent an *absent* value; this is honored (the library does **not** fall back).
/// - When both are provided, this takes **precedence** over `legacyDecoder`.
public typealias ScalarDecoder =
  @Sendable (
    _ value: String?, _ charset: String.Encoding?, _ kind: DecodeKind?
  ) -> Any?

/// Back‑compat adapter for `(value, charset) -> Any?` decoders.
///
/// Prefer `ScalarDecoder` which also receives the `DecodeKind`. If both
/// `decoder` and `legacyDecoder` are supplied in `DecodeOptions`, the
/// `decoder` wins. This alias remains only for interop with older callers
/// and other ports.
///
/// `Qs.decode` applies `legacyDecoder` to keys only; values are decoded by the
/// default decoder. Adapting it as `{ v, c, _ in legacy(v, c) }` also applies it
/// to values.
@available(*, deprecated, message: "Keys only in Qs.decode. Use ScalarDecoder; adapt as { v, c, _ in legacy(v, c) }")
public typealias LegacyDecoder = @Sendable (_ value: String?, _ charset: String.Encoding?) -> Any?

// Legacy note: some ports exposed a ValueDecoder(value, charset) shape.
// In this Swift port, use `ScalarDecoder` instead; it also provides the DecodeKind.

/// Options that configure how query strings are *decoded* into a `[String: Any]`.
///
/// This mirrors the behavior of popular `qs` libraries while fitting Swift’s type system.
///
/// ### Highlights
/// - **Depth control:** `depth` limits how many `[]` segments become nested dictionaries.
///   With `strictDepth = false` (default), extra segments collapse into a single literal
///   path (safe, non-throwing). With `strictDepth = true`, overshoot *throws*.
/// - **List behavior:** Tune list parsing with `parseLists`, `listLimit`, `allowEmptyLists`,
///   and `allowSparseLists`.
/// - **Charset:** Use `.utf8` or `.isoLatin1`. When `charsetSentinel = true`, a leading
///   `utf8=✓` or its numeric-entity variant flips the charset automatically.
/// - **Limits:** `parameterLimit` and `listLimit` guard against pathological inputs.
/// - **Duplicates:** Choose how duplicate keys merge via `duplicates`.
/// - **Merge behavior:** `strictMerge` matches `qs` object/scalar conflict handling by default.
///
/// ### Safety & Performance Notes
/// - Keep `depth` small for untrusted input. Extremely deep chains create large nested
///   structures; on some Swift runtimes, ARC teardown of ultra-deep maps is best done on
///   the main actor (the decoder handles that internally for very deep shapes).
/// - `parameterLimit` must be positive (decoding throws `.parameterLimitNotPositive` otherwise);
///   a negative `depth` behaves like `0`.
///
/// ### Examples
/// ```swift
/// // Basic:
/// let m = try Qs.decode("a[b]=c")
/// // ["a": ["b": "c"]]
///
/// // Dot notation:
/// let m2 = try Qs.decode("a.b=c", options: .init(allowDots: true))
/// // ["a": ["b": "c"]]
/// ```
public struct DecodeOptions: @unchecked Sendable {
  // MARK: Feature toggles (private booleans with computed accessors)

  /// Set to `true` to decode dot notation in keys (e.g. `a.b=c` ⇒ `["a": ["b": "c"]]`).
  ///
  /// Prefer accessing `getAllowDots` which also considers `decodeDotInKeys`.
  private let allowDots: Bool?

  @usableFromInline
  internal let decoder: ScalarDecoder?
  @available(
    *,
    deprecated,
    message: "Use `decoder` (ScalarDecoder); this will be removed in a future major release."
  )
  @usableFromInline
  internal let legacyDecoder: LegacyDecoder?
  @usableFromInline
  internal let hasLegacyDecoder: Bool

  /// When `true`, encoded dot sequences (`%2E`/`%2e`) **inside key segments** are treated as
  /// literal dots for the purposes of naming (after splitting). This option **implies**
  /// dot notation (`allowDots`).
  ///
  /// Notes:
  /// - Top‑level splitting is controlled by `allowDots`. Since percent‑decoding occurs before
  ///   splitting, a top‑level `%2E` becomes a literal `.` and will split when `allowDots == true`.
  /// - Percent‑decoding in bracket segments (e.g. `a[%2E]`) happens during key decoding; the
  ///   resulting `.` participates like any other literal dot.
  private let decodeDotInKeys: Bool?

  // MARK: Public toggles

  /// Allow empty lists in the input to become `[]` in the result (instead of omitting the key).
  public let allowEmptyLists: Bool

  /// Allow sparse lists (holes); missing indices are represented as `nil`.
  /// When compacted, holes may be removed unless `allowSparseLists` is true.
  public let allowSparseLists: Bool

  /// Maximum list size and numeric-index threshold used while decoding.
  ///
  /// The limit is cumulative across duplicate keys, flat comma-separated values, and
  /// list merges. A result with exactly `listLimit` elements remains a list; growing
  /// past it becomes a numeric-keyed dictionary, or throws when
  /// `throwOnLimitExceeded` is `true`. A negative limit treats every list construction
  /// or merge that reaches limit enforcement as exceeded. Parser-recognized empty lists
  /// can still be preserved by `allowEmptyLists` because they bypass list construction.
  ///
  /// Comma values written with `[]=` are nested groups: each complete group counts
  /// as one outer list element. With `throwOnLimitExceeded`, each group's inner element
  /// count is also checked before splitting; without throwing, oversized groups stay nested.
  /// Numeric bracket indices at or above the limit are represented as dictionary keys.
  public let listLimit: Int

  /// Character encoding to use (`.utf8` or `.isoLatin1`). May be overridden by the charset sentinel.
  public let charset: String.Encoding

  /// Enable detection of `utf8=✓` (or its numeric-entity form) to override `charset`.
  public let charsetSentinel: Bool

  /// Treat commas as list separators in scalar positions (e.g., `a=b,c` ⇒ `["a": ["b","c"]]`).
  public let comma: Bool

  /// Delimiter used to split top-level pairs (default `&`). Can be `StringDelimiter` or `RegexDelimiter`.
  public let delimiter: Delimiter

  /// Maximum nesting depth for bracketed keys (e.g. `"a[b][c]"`).
  ///
  /// - Default: `5`.
  /// - When `strictDepth == false` (default): extra segments are collapsed into one literal key,
  ///   so parsing doesn’t produce unbounded depth.
  /// - When `strictDepth == true`: decoding *throws* if the limit is exceeded.
  ///
  /// WARNING: If you *must* raise this into the thousands, be aware of memory/teardown costs.
  public let depth: Int

  /// Maximum number of top-level parameters to parse. Must be positive; decoding throws
  /// `DecodeError.parameterLimitNotPositive` otherwise.
  public let parameterLimit: Int

  /// How to merge duplicate keys at the same level (`.combine`, `.first`, `.last`).
  public let duplicates: Duplicates

  /// Ignore a leading `?` (common when passing `URL.query` directly).
  public let ignoreQueryPrefix: Bool

  /// Interpret HTML numeric entities (`&#...;`) when `charset == .isoLatin1`.
  public let interpretNumericEntities: Bool

  /// Enable bracket-list parsing. Set to `false` for strict “map only” modes.
  /// This is the only option that disables bracket-list parsing; parameter count does not.
  public let parseLists: Bool

  /// If `true`, exceeding `depth` throws instead of collapsing the remainder.
  public let strictDepth: Bool

  /// If `true`, object/scalar conflicts are wrapped into arrays instead of merging the scalar
  /// as a property name. This matches Node `qs`'s `strictMerge` default.
  public let strictMerge: Bool

  /// If `true`, values without `=` decode to `nil` (vs `""` by default).
  public let strictNullHandling: Bool

  /// If `true`, exceeding `parameterLimit` or `listLimit` throws. Otherwise parameter
  /// parsing truncates and list overflow falls back to a numeric-keyed dictionary.
  public let throwOnLimitExceeded: Bool

  // MARK: - Computed Properties

  /// Effective dot‑notation flag: `true` when `allowDots == true` **or** when `decodeDotInKeys == true`.
  /// This matches other ports where requesting encoded‑dot handling implicitly enables dot paths.
  public var getAllowDots: Bool {
    allowDots ?? (decodeDotInKeys == true)
  }

  /// Effective `decodeDotInKeys` value (defaults to `false`). See the property docs for behavior details.
  public var getDecodeDotInKeys: Bool {
    decodeDotInKeys ?? false
  }

  // MARK: - Initializer

  /// Create a `DecodeOptions` value.
  ///
  /// Construction never fails. Decoding with these options throws a `DecodeError` when:
  ///   - `charset` is not `.utf8` or `.isoLatin1` (`.unsupportedCharset`);
  ///   - `parameterLimit` is ≤ 0 (`.parameterLimitNotPositive`);
  ///   - `decodeDotInKeys == true` while `allowDots == false` (`.decodeDotInKeysRequiresAllowDots`);
  ///     leave `allowDots` unset and it follows `decodeDotInKeys`.
  ///
  /// A negative `depth` behaves like `0`, as in Node `qs`. If both `decoder` and
  /// `legacyDecoder` are supplied, `decoder` wins.
  public init(
    allowDots: Bool? = nil,
    decoder: ScalarDecoder? = nil,
    legacyDecoder: LegacyDecoder? = nil,
    decodeDotInKeys: Bool? = nil,
    allowEmptyLists: Bool = false,
    allowSparseLists: Bool = false,
    listLimit: Int = 20,
    charset: String.Encoding = .utf8,
    charsetSentinel: Bool = false,
    comma: Bool = false,
    delimiter: Delimiter = StringDelimiter("&"),
    depth: Int = 5,
    parameterLimit: Int = 1000,
    duplicates: Duplicates = .combine,
    ignoreQueryPrefix: Bool = false,
    interpretNumericEntities: Bool = false,
    parseLists: Bool = true,
    strictDepth: Bool = false,
    strictMerge: Bool = true,
    strictNullHandling: Bool = false,
    throwOnLimitExceeded: Bool = false
  ) {
    self.allowDots = allowDots
    self.decoder = decoder
    self.legacyDecoder = legacyDecoder
    self.hasLegacyDecoder = legacyDecoder != nil
    self.decodeDotInKeys = decodeDotInKeys
    self.allowEmptyLists = allowEmptyLists
    self.allowSparseLists = allowSparseLists
    self.listLimit = listLimit
    self.charset = charset
    self.charsetSentinel = charsetSentinel
    self.comma = comma
    self.delimiter = delimiter
    self.depth = depth
    self.parameterLimit = parameterLimit
    self.duplicates = duplicates
    self.ignoreQueryPrefix = ignoreQueryPrefix
    self.interpretNumericEntities = interpretNumericEntities
    self.parseLists = parseLists
    self.strictDepth = strictDepth
    self.strictMerge = strictMerge
    self.strictNullHandling = strictNullHandling
    self.throwOnLimitExceeded = throwOnLimitExceeded
  }

  /// Checks option combinations that decoding rejects. Called by every decode entry point
  /// before any input is read, so an invalid configuration is a thrown `DecodeError` instead
  /// of a crash at construction.
  ///
  /// - Throws: `.unsupportedCharset`, `.parameterLimitNotPositive`, or
  ///   `.decodeDotInKeysRequiresAllowDots`.
  internal func validate() throws {
    guard charset == .utf8 || charset == .isoLatin1 else { throw DecodeError.unsupportedCharset }
    guard parameterLimit > 0 else { throw DecodeError.parameterLimitNotPositive }
    if decodeDotInKeys == true, allowDots == false { throw DecodeError.decodeDotInKeysRequiresAllowDots }
  }

  // MARK: - Methods

  /// Convenience back‑compat entry point (treat as VALUE decoding).
  /// Prefer `decodeValue(_:charset:)` in new code. Custom decoders still receive `kind = .value`.
  /// Without a `decoder` this method calls `legacyDecoder`, which `Qs.decode` does not do for values.
  @available(
    *,
    deprecated,
    message: "Use decodeValue(_:charset:) or decodeKey(_:charset:) instead"
  )
  public func getDecoder(_ value: String?, charset: String.Encoding? = nil) -> Any? {
    // Back‑compat: treat this as a VALUE decode.
    decode(value, charset ?? self.charset, .value)
  }

  /// Unified scalar decode with key/value context.
  ///
  /// Dispatch rules:
  /// 1) If `decoder` is set, it is called first and its return (including `nil`) is honored.
  /// 2) Else if `legacyDecoder` is set, it is used.
  /// 3) Else the library default `defaultDecode` runs (keys and values decode identically).
  ///
  /// `Qs.decode` uses this method for keys only. For a value it calls `decoder` or the default
  /// decoder directly, so it never calls `legacyDecoder` for a value.
  @inlinable
  internal func decode(
    _ value: String?,
    _ charset: String.Encoding? = nil,
    _ kind: DecodeKind = .value
  ) -> Any? {
    if let dec = decoder {
      return dec(value, charset ?? self.charset, kind)
    }
    if let legacy = legacyDecoder {
      return legacy(value, charset ?? self.charset)
    }
    return defaultDecode(value, charset ?? self.charset)
  }

  /// Default library decode (keys and values are percent‑decoded the same way).
  /// Whether a `.` participates in key splitting is decided later by the parser/splitter.
  @usableFromInline
  internal func defaultDecode(_ value: String?, _ charset: String.Encoding) -> Any? {
    guard value != nil else { return nil }
    return Utils.decode(value, charset: charset)
  }

  /// Decode a key (or key segment). Always coerces the result to `String?` (mirrors Kotlin’s `toString()`).
  /// Custom decoders receive `kind = .key`.
  @inlinable
  public func decodeKey(_ value: String?, charset: String.Encoding? = nil) -> String? {
    guard let out = decode(value, charset ?? self.charset, .key) else { return nil }
    if Swift.type(of: out) == String.self, let string = out as? String { return string }
    return DecodeInput.keyText(from: out)
  }

  /// Decode a value token (scalar). Custom decoders receive `kind = .value`.
  /// Without a `decoder` this method calls `legacyDecoder`, which `Qs.decode` does not do for values.
  @inlinable
  public func decodeValue(_ value: String?, charset: String.Encoding? = nil) -> Any? {
    decode(value, charset ?? self.charset, .value)
  }

  @inline(__always)
  internal var _decoder: ScalarDecoder? { decoder }

  /// Returns a copy of these options with any provided overrides.
  ///
  /// Only the parameters you pass are changed; everything else is carried over.
  /// Like the initializer, it never fails; decoding validates the copy.
  ///
  /// Decoder precedence is preserved: if you don’t override them, an existing
  /// `decoder` continues to win over `legacyDecoder` in the copy.
  ///
  /// - Note:
  ///   If you set `decodeDotInKeys == true` but don’t pass `allowDots`,
  ///   this will automatically force `allowDots = true`, so the copy stays valid.
  public func copy(
    allowDots: Bool? = nil,
    decoder: ScalarDecoder? = nil,
    legacyDecoder: LegacyDecoder? = nil,
    decodeDotInKeys: Bool? = nil,
    allowEmptyLists: Bool? = nil,
    allowSparseLists: Bool? = nil,
    listLimit: Int? = nil,
    charset: String.Encoding? = nil,
    charsetSentinel: Bool? = nil,
    comma: Bool? = nil,
    delimiter: Delimiter? = nil,
    depth: Int? = nil,
    parameterLimit: Int? = nil,
    duplicates: Duplicates? = nil,
    ignoreQueryPrefix: Bool? = nil,
    interpretNumericEntities: Bool? = nil,
    parseLists: Bool? = nil,
    strictDepth: Bool? = nil,
    strictMerge: Bool? = nil,
    strictNullHandling: Bool? = nil,
    throwOnLimitExceeded: Bool? = nil
  ) -> DecodeOptions {
    // Resolve the dots flags while maintaining the invariant:
    // decodeDotInKeys => allowDots
    let newDecodeDot = decodeDotInKeys ?? self.getDecodeDotInKeys
    let newAllowDots = allowDots ?? (self.getAllowDots || newDecodeDot)

    return DecodeOptions(
      allowDots: newAllowDots,
      decoder: decoder ?? self._decoder,
      legacyDecoder: legacyDecoder ?? self.legacyDecoder,
      decodeDotInKeys: newDecodeDot,
      allowEmptyLists: allowEmptyLists ?? self.allowEmptyLists,
      allowSparseLists: allowSparseLists ?? self.allowSparseLists,
      listLimit: listLimit ?? self.listLimit,
      charset: charset ?? self.charset,
      charsetSentinel: charsetSentinel ?? self.charsetSentinel,
      comma: comma ?? self.comma,
      delimiter: delimiter ?? self.delimiter,
      depth: depth ?? self.depth,
      parameterLimit: parameterLimit ?? self.parameterLimit,
      duplicates: duplicates ?? self.duplicates,
      ignoreQueryPrefix: ignoreQueryPrefix ?? self.ignoreQueryPrefix,
      interpretNumericEntities: interpretNumericEntities ?? self.interpretNumericEntities,
      parseLists: parseLists ?? self.parseLists,
      strictDepth: strictDepth ?? self.strictDepth,
      strictMerge: strictMerge ?? self.strictMerge,
      strictNullHandling: strictNullHandling ?? self.strictNullHandling,
      throwOnLimitExceeded: throwOnLimitExceeded ?? self.throwOnLimitExceeded
    )
  }
}
