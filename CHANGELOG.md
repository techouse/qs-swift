## 2.0.0

Aligns `QsSwift` and `QsObjC` with Node `qs` `6.17.1` and `6.17.2` (catching up from `6.16.0`), adds `Format.whatwg` / `QsFormatWhatwg`, replaces option-validation `precondition` traps with typed thrown errors, hardens watchOS `arm64_32` sparse-index and allocation sizing, and removes quadratic decode scaling. It also takes one `parse` change that Node `qs` made after `6.17.2` (input arrival order, see below). This is a major release because of new public enum cases (`Format`, `DecodeError`, `EncodeError`, and their Objective-C enums), the `ListFormat.comma` wire-format and custom-encoder change, ISO-8859-1 and numeric-entity `U+FFFD` changes, `a.[b]` dot-before-bracket parsing, nested `nil` encoding, and `6.17.1`/`6.17.2` merge/root-ordering decode changes.

- [BREAKING][FEAT] add `Format.whatwg` (Objective-C `QsFormatWhatwg`), which percent-encodes keys and values like the WHATWG `application/x-www-form-urlencoded` serializer used by `URLSearchParams` and HTML forms: a space becomes `+`, `*` stays unencoded, and `~`, `(` and `)` are percent-encoded (`["a": "b c~*()"]` → `a=b+c%7E*%28%29`), matching `qs@6.17.1`. **Source compatibility:** an exhaustive `switch` over `Format` without a `default` branch must now handle `.whatwg`.
- [BREAKING] building `DecodeOptions` or `EncodeOptions` never crashes: invalid settings that previously trapped with a `precondition` now throw on decode/encode — `decodeDotInKeys: true` with explicit `allowDots: false` throws `DecodeError.decodeDotInKeysRequiresAllowDots` (still rejected on purpose; leave `allowDots` unset and it follows `decodeDotInKeys`), a charset other than `.utf8`/`.isoLatin1` throws `DecodeError.unsupportedCharset` or `EncodeError.unsupportedCharset`, and `parameterLimit <= 0` throws `DecodeError.parameterLimitNotPositive`. A negative `depth` behaves like `0`. Objective-C gains `QsDecodeErrorCode.decodeDotInKeysRequiresAllowDots` (6), `QsDecodeErrorCode.unsupportedCharset` (7), and `QsEncodeErrorCode.unsupportedCharset` (3). **Source compatibility:** an exhaustive `switch` over `DecodeError` or `EncodeError` without a `default` branch must handle the new cases.
- [BREAKING] encode: **wire change (Decision B).** `ListFormat.comma` (Objective-C `QsListFormatComma`) now percent-encodes each element on its own and joins the elements with a literal `,`, as `qs@6.17.2` does, so a comma inside an element no longer looks like the separator: `["a": ["c,d", "e"]]` → `a=c%2Cd,e` (was `a=c%2Cd%2Ce`, which decodes as the single string `"c,d,e"`). This applies to every format (RFC 3986, RFC 1738, WHATWG), both charsets, and `commaRoundTrip`. A custom `encoder` is now called once per element with the element itself (an `Int` stays an `Int`) and then once for the key, instead of once with the joined text. With `encodeValuesOnly` the encoder sees only the elements. A nested list is one element, written as its own elements joined by `,` (`[["x", "y"], "z"]` → `x%2Cy,z`; before, its Swift description was encoded), and a Foundation list that contains itself is cut at the back-reference. A list of one empty string is now an empty value (`["a": [""]]` with `strictNullHandling` → `a=`, was `a`); a list of one `nil`/`NSNull` stays null. A value a `FunctionFilter` substitutes for the joined list is still encoded.
- [BREAKING] encode: in ISO-8859-1, a character above U+FFFF is written as one numeric entity of its code point, as in `qs@6.17.2` (`["a": "😀"]` → `a=%26%23128512%3B`, was `a=%26%2355357%3B%26%2356832%3B`), an unpaired surrogate becomes the entity of U+FFFD, and `(` / `)` are now percent-encoded in ISO-8859-1 with every format including `.rfc1738` (`foo(bar)` → `foo%28bar%29`). UTF-8 output is unchanged.
- [BREAKING] decode: with `interpretNumericEntities` in ISO-8859-1 (Decision A; entities are only interpreted when the effective charset is `.isoLatin1`), a lone surrogate-half entity (`&#55357;` with no low half after it) and any value above U+10FFFF (`&#1114112;`, `&#99999999999999999999;`) now decode to U+FFFD. Before, such entities stayed literal, or, when the digits overflowed 64-bit arithmetic, wrapped to an unrelated character (`&#18446744073709551681;` decoded to `A`). A surrogate pair written as two entities still combines into one character; digit runs of any length are parsed without overflow, and only ASCII digits form an entity.
- [BREAKING] decode: with `allowDots`, a dot right before a bracket stays in the parent key, as in `qs`: `a.[b]=x` → `["a.": ["b": "x"]]` (was `["a": ["b": "x"]]`), consistent with `a..b=x` → `["a.": ["b": "x"]]`. A dot after a closing bracket (`a[b].[c]`) still separates nothing.
- [BREAKING] encode: a `nil` value in `[String: Any?]` or `[Any?]` input is null at every depth, like `NSNull`: it is skipped by `skipNulls`, written key-only by `strictNullHandling`, and otherwise written as an empty value. Nested `nil`s used to be written as the text `nil` (`["a": ["b": nil] as [String: Any?]]` → `a%5Bb%5D=nil`), and a top-level `nil` with `strictNullHandling` and a custom encoder wrote `enc(a)=` instead of `enc(a)`.
- [BREAKING] decode: merges and root numeric-key ordering follow `qs@6.17.2`. Canonical array-index root keys (`0 ..< 2^32 - 1`) enumerate in ascending numeric order before non-index keys (matching JavaScript `Object.keys`, e.g., `[]=x&0=y` → `["0": ["y", "x"]]`), falsy/empty/null values colliding with objects or lists are kept (`m[a]=1&m=` → `["m": [["a": "1"], ""]]`), overflowed arrays append flatly after their highest index while indices past `listLimit` keep their number (`m=x&m[20]=y` → `["m": ["0": "x", "20": "y"]]`), and `strictMerge` conflicts starting with a scalar append later conflicts too.
- [BREAKING] decode: a dictionary or array that a custom decoder returns is copied into the result, as `[String: Any]` or `[Any]` (except under `.isoLatin1` with `interpretNumericEntities: true`, where returned dictionaries become text and returned lists can contain stringified containers). 1.5.1 handed it back unchanged at a plain key, so an `OrderedDictionary` returned there no longer keeps its type or order, and an `NSMutableDictionary` is no longer the same instance.
- [PERF] decode: repeated keys, `a[]` appends, and sparse indexed keys grow iteratively and sparsely in linear time; strict limits and overflow maps keep their existing behavior.
- [PERF] encode: with `ListFormat.comma` on Apple platforms, a built-in `NSArray` that occurs many times in one list is searched for dates once, until the encoder meets a date or a type it does not know (such as `Data`, a dictionary, a custom class, or an Objective-C number or array literal). An array that contains itself is searched each time, and a native Swift array is searched at every occurrence. This matters for custom encoders: the default encoder still writes every occurrence, so its time grows with its output.
- [FIX] decode: harden 32-bit watchOS (`arm64_32`) builds and runtime safety by storing canonical index classification, overflow metadata, and sparse `DecodeList` positions/lengths in checked `Int64`, and guarding sparse array materialization in `DecodeFinalizer` against header-adjusted contiguous storage byte-size overflow (`DecodeError.listLimitExceeded` instead of trapping).
- [FIX] encode: `Data` is written as its text in every list format. In UTF-8 this matches a `Buffer` in `qs`; with `.isoLatin1` the bytes are still read as ISO-8859-1, where `qs` reads UTF-8. Malformed UTF-8 becomes U+FFFD (`["a": Data([0xC3, 0x28])]` → `a=%EF%BF%BD%28`, was `a=`), and a leading byte order mark is kept. This also holds inside a nested comma list and for `NSData` in Objective-C.
- [FIX] encode: `skipNulls` retains empty strings. In comma lists the default encoder writes dictionary elements as `[object Object]`, and nested lists respect the configured encode depth. Use indexed lists to preserve dictionary fields.
- [FIX] decode: a literal bracket delimiter also recognizes its percent escape before counting parameters.
- [FIX] decode: a separator is recognized whatever character stands next to it. A combining mark, a line feed after a carriage return, or a prepended mark such as U+0600 used to join with the separator, which dropped text or missed the split (`a[b]=\u{0301}x` → `["a": ["b": "\u{0301}x"]]`, was `["a": ["b": ""]]`). This covers `?`, brackets, dots, `=`, delimiters, commas, `+`, percent escapes and numeric entities. Matches `qs`.
- [FIX] decode: `%5B` and `%5D` are brackets also in a key or value with a malformed escape (`a%5Bb%zz%5D=1` → `["a": ["b%zz": "1"]]`, was `["a%5Bb%zz%5D": "1"]`), and `+` is a space there (`a=b+%zz` → `["a": "b %zz"]`). Matches `qs`.
- [FIX] encode: `encodeDotInKeys` finds a dot, and RFC 1738 and WHATWG find `%20` in text that is not encoded, whatever character stands next to it (`["a.\u{0301}b": 1]` → `a%252E%CC%81b=1`, was `a.%CC%81b=1`). Neighbouring keys that differ only in Unicode normalization keep their own spelling with `allowDots`, `ListFormat.brackets` or `ListFormat.repeatKey`; the second one used to be written like the first. Matches `qs`.
- [FIX] errors: on Linux, the `localizedDescription` of a `DecodeError` is its message, as for `EncodeError` and as on Apple platforms, instead of a generic text.
- [FIX] decode: cap canonical numeric bracket, overflow, and conflict indices at `2^53 - 1` (`9007199254740991`, Decision D9), aligning with sibling ports instead of reproducing JavaScript IEEE-754 precision-loss overwrites at `2^53` (`9007199254740992` / `9007199254740994`). Keys `>= 2^53` stay ordinary string dictionary keys and are never rejected by `throwOnLimitExceeded`; overflow appends and scalar-first shifts use checked integer arithmetic, track generated indices `> 2^53 - 1` lazily for monotonic shifting, and skip occupied explicit string keys.
- [FIX] encode: `options.sort` now applies to nested keys selected by an `IterableFilter` (without mutating the caller's filter) and to nested array indices using their string representations (`"0"`, `"1"`, `"10"`, `"2"`, …), matching `qs`.
- [FIX] encode: an `OrderedDictionary` of any key and value type is written, in its own order. Below the root only `OrderedDictionary<String, Any>` was (the `NSString` and `AnyHashable` key types were written at the root). Another one, such as `OrderedDictionary<String, String>`, gave an empty string at the root, lost its key when nested, and was written as its Swift description in a comma list, where it is now `[object Object]` like other dictionaries. A `FunctionFilter` may return one, and, as with a plain dictionary, it is not taken in place of a single value.
- [FIX] encode: an `OrderedDictionary` that comes out of an `NSArray` or `NSDictionary` is written as a dictionary. It used to be written as its Swift description, and a graph that referred to itself through one crashed instead of throwing `EncodeError.cyclicObject`.
- [FIX] decode: structured object input with a canonical numeric root and trailing `[]` (`["0[]": ["ab"]]`) counts both nested `List` length and UTF-16 `String` length against `listLimit` when `throwOnLimitExceeded` is enabled, while ignoring non-canonical keys (`"00"`, `"+0"`) and map-owned `"length"` keys (Decision D10).
- [FIX] decode: `a[]` with no value is an empty list when both `allowEmptyLists` and `strictNullHandling` are set (`testEmptyArray[]` → `["testEmptyArray": []]`); it used to give `[NSNull]`. Matches `qs`.
- [FIX] decode: a `[]` key written without `=` always combines with earlier values, whatever `duplicates` says (`b[]=1&b[]` with `duplicates: .first` → `["b": ["1", ""]]`), and with `decodeDotInKeys`, keys that differ only in the hex case of `%2e`/`%2E` are one key for `duplicates` (`a%252eb=x&a%252Eb=y` with `.last` → `["a.b": "y"]`). Matches `qs@6.17.2`.
- [FIX] decode: keep input arrival order when plain and trailing-`[]` spellings share a key under `duplicates: .combine` and `parseLists: true` (`a=1&a[]=2&a=3` → `["a": ["1", "2", "3"]]`, `5[]=x&b=1&5=y` → `["5": ["x", "y"], "b": "1"]`), ported from upstream Node `qs` `0ca5fa89`, a change made after `6.17.2` (release `6.17.2` returns `["1", "3", "2"]` for the first example), with `__proto__` folded as ordinary data in Swift/Objective-C dictionaries.
- [FIX] decode: with `charsetSentinel`, the first `utf8=` parameter is always dropped, as in `qs`; a value that is not a known sentinel keeps the configured charset instead of appearing in the result (`utf8=foo&%C3%B8=%C3%B8` → `["ø": "ø"]`). Lowercase-hex sentinels (`utf8=%e2%9c%93`) are recognised.
- [FIX] decode: an encoded `]=` (`%5D=`) after the first `=` no longer moves the key/value split into the value, so a URL from `encodeURI` survives as a value (`next=/search?filter%5Bname%5D=x` → `["next": "/search?filter[name]=x"]`), and an encoded bracket group that opens before the first `=` may contain `=` (`a%5B>=%5D=23` → `["a": [">=": "23"]]`). A literal `]=` still ends the key wherever it is. Matches `qs@6.17.2` (#658).
- [FIX] encode: with `allowEmptyLists`, the key of an empty list is encoded and formatted like any other key, so it round-trips (`["a b": []]` → `a%20b[]`, or `a+b[]` with RFC 1738; `["a": ["b": []]]` → `a%5Bb%5D[]`). `encodeValuesOnly` and `encode: false` leave it unencoded. Matches `qs@6.17.1` (#561).
- [FIX] encode: with `allowDots` and `encodeDotInKeys`, the structural `.` written between nested keys is no longer percent-encoded; only literal dots inside a key are, so the output round-trips through `decodeDotInKeys` (`["a": ["b": ["c": "d"]]]` → `a.b.c=d`, was `a%252Eb.c=d`). With `allowDots: false`, a dotted nested key with a map value keeps its dot literal, like a scalar value does (`a%5Bb.c%5D%5Bd%5D=e`). The path a `FunctionFilter` receives now has plain `.` separators too. Matches `qs@6.17.1` (#564).
- [FIX] encode: in ISO-8859-1 a literal `+` in a key or value is written as `%2B`, so it no longer decodes back to a space (`["a": "b+c"]` → `a=b%2Bc`), matching `qs@6.17.1` and the UTF-8 path.
- [FIX] decode: under `strictMerge` (the default), repeated object/scalar conflicts at one path append to the container the first conflict built instead of nesting it one level deeper each time, so output depth stays constant however many conflicts the input holds, matching `qs@6.17.1`. A conflict is appended after every numeric key the container already holds, and with `throwOnLimitExceeded` throws once the container would exceed `listLimit`.
- [FIX] decode: the two-element list built when values collide (`[a]=x&a=y`, or `a[b]=x&a=y` under `strictMerge`) is subject to `listLimit` like any other list, matching `qs@6.17.1`: it throws with `throwOnLimitExceeded`, or otherwise becomes an indexed map (`{"0": "x", "1": "y"}` at `listLimit: 1`).
- [FIX] decode: when an overflowed list merges into a map, the next appended value continues after the highest numeric key either side holds, so it no longer overwrites a value the map already had, matching `qs@6.17.1`.
- [FIX] decode: merging into a sparse list counts its present elements against `listLimit`, not its holes, matching `qs@6.17.1`.
- [FIX] decode: with `interpretNumericEntities` in ISO-8859-1, a comma list stays a list and each element is interpreted on its own, matching `qs@6.17.1` (#629). Falsy custom-decoder results (`nil`, `0`, `false`) inside the list are kept.
- [FIX] decode: a scalar never exceeds a zero or negative `listLimit`, even with `throwOnLimitExceeded` (`a=b&c[d]=e` with `listLimit: 0` no longer throws); only building or growing a list does, matching `qs@6.17.0` (#627). A comma list that `duplicates: .first`/`.last` keeps or replaces no longer counts toward the limit of the next value.
- [FIX] decode: `DecodeOptions.decodeKey` detects and iteratively formats self-referential Foundation containers (`NSDictionary`, `NSArray`, `NSSet`/`NSCountedSet`, and on Apple platforms `NSOrderedSet`) across keys, values, Swift containers (`Dictionary`, `OrderedDictionary`, `Array`, `Set`), `Optional`, and `AnyHashable` wrappers with `<null>` at back-references instead of crashing; on Linux (`swift-corelibs-foundation`), non-empty `NSOrderedSet` values fail closed to a finite placeholder because `swift-corelibs-foundation` has no non-bridging element accessor.
- [FIX] decode: bare parts whose decoded key is empty (such as between consecutive delimiters like `&&` or `a=1&&`, or when a custom key decoder returns `""`) are skipped before duplicate combining instead of accumulating under `""` and throwing `DecodeError.listLimitExceeded` with strict `listLimit`, while still counting toward `parameterLimit`, matching `qs`.
- [CHORE] decode: build results from internal reference-typed list/map containers and merge them with an iterative port of Node `qs`'s `utils.merge`/`utils.combine`; caller-supplied object input is copied first, so it is never mutated, and a Foundation dictionary or array that contains itself is cut at the back-reference (`NSNull`) on Apple platforms (on Linux, accessor-backed Foundation cycles and `DecodeOptions.decodeKey` are cut, while stored Foundation cycles inside ordinary structured object input still trigger `swift-corelibs-foundation`'s recursive bridging before traversal). Note: `UndefinedObjC` remains an encode-only sentinel (`UndefinedObjC.swift`) and is not translated during `QsBridge.decode`.
- [CHORE] pin Node `qs` comparison fixture to `6.17.2` and expand Swift, Objective-C bridge, Objective-C E2E, and scaling regression coverage.

### Migration Guide (`1.x` → `2.0.0`)

- **Exhaustive `switch` over `Format`, `DecodeError`, or `EncodeError`:** Add branches (or a `default` arm) for `Format.whatwg` (`QsFormatWhatwg`), `DecodeError.decodeDotInKeysRequiresAllowDots` (`QsDecodeErrorCodeDecodeDotInKeysRequiresAllowDots`), `DecodeError.unsupportedCharset` (`QsDecodeErrorCodeUnsupportedCharset`), and `EncodeError.unsupportedCharset` (`QsEncodeErrorCodeUnsupportedCharset`).
- **Invalid option handling:** Invalid `DecodeOptions`/`EncodeOptions` combinations no longer trap at initialization; handle the thrown `DecodeError`/`EncodeError` (or `NSError` in Objective-C) at `decode`/`encode` call sites.
- **Comma lists on the wire (`ListFormat.comma` / `QsListFormatComma`):** Output changes from `a=b%2Cc` to `a=b,c` (`["c,d", "e"]` → `a=c%2Cd,e`). Servers that split *after* percent-decoding receive the same list when no element contains a comma; servers that split *before* decoding (including `Qs.decode(comma: true)` and Node `qs`) now round-trip commas inside elements. Custom `encoder` callbacks now receive each element individually with its native type before the key, rather than a single pre-joined string.
- **Numeric entities (`interpretNumericEntities`, ISO-8859-1 only):** Code points above U+10FFFF and lone surrogate halves now decode to U+FFFD instead of staying literal `&#…;` text (or, when the digits overflowed 64-bit arithmetic, wrapping to an unrelated character).
- **ISO-8859-1 encoding:** Characters above U+FFFF now write one numeric entity per code point, and `(` / `)` are percent-encoded (`%28`/`%29`) under all formats including `.rfc1738`.
- **Dot before bracket (`a.[b]` with `allowDots`):** The literal dot stays on the parent key (`["a.": ["b": "x"]]`), matching Node `qs` `6.17.2`.
- **Nested `nil` values:** Nested `nil`s inside `[String: Any?]` / `[Any?]` now encode as null (empty value, key-only with `strictNullHandling`, or omitted with `skipNulls`) instead of the literal string `"nil"`.
- **Merging, `listLimit`, and root numeric collisions:** Colliding root numeric keys (`[]=x&0=y`), falsy collisions (`m[a]=1&m=`), and overflowed-list merges now follow Node `qs` `6.17.2`; update expectations if you relied on `1.x` dropping empty strings or merging root collisions in insertion order.
- **Documented Swift numerical & dictionary behavior:** Unordered Swift `[String: Any]` outputs remain unordered unless sorted or passed as `OrderedDictionary`, and Swift `Decimal` / `Int` / `Double` serialization behavior remains as documented in `README.md`.

## 1.5.1

- [FIX] write `Double`, `Float`, `CGFloat` and floating-point `NSNumber` values like JavaScript `String(x)`, as Node `qs` does: `1e20` as `100000000000000000000`, `1e-6` as `0.000001`, `1e-7` as `1e-7` (not `1e-07`), `1e21` as `1e+21`, `2.0` as `2`, `-0.0` as `0`, and `nan`/`inf` as `NaN`/`Infinity`; this applies to values, comma lists and keys, including values passed through the Objective-C bridge.

## 1.5.0

- [FEAT] add Swift/Objective-C encode depth limits with unlimited defaults and stable depth-error metadata.
- [FIX] encode dotted top-level scalar/null keys before normal key encoding, matching `qs@6.16.0`.
- [FIX] enforce strict comma-group limits under `[]=` before splitting, while preserving non-throwing nested groups.
- [FIX] spread later array values one level when appending to soft-overflow maps, preserving bracketed inner groups and checked-index fallback values.
- [CHORE] align SwiftPM comparator exclusions with pnpm lock/workspace files, removing stale npm-lock warnings.
- [FIX][ObjC] expose encode-error maximum-depth metadata through the native `maxDepthFrom:` accessor as nullable `NSNumber`.
- [TEST][ObjC] align native comma-group coverage with qs 6.16 strict rejection, exact-limit acceptance, and non-throwing nested-array preservation.

## 1.4.2

- [CHORE] modify swift-lint and clang-format rules and apply them across the codebase

## 1.4.1

- [FIX] align list-limit behavior with `qs@6.15.3`: enforce `listLimit` cumulatively across duplicate keys, comma values, bracket/index notation, nested merges, and existing overflow maps; exact-limit values remain lists, while non-throwing overflow becomes a numeric-keyed dictionary.
- [FIX] treat negative `listLimit` values as immediate overflow whenever list-limit enforcement runs (or `DecodeError.listLimitExceeded` when `throwOnLimitExceeded` is enabled), preserve later overflow values as nested entries, and keep `[]=` comma groups as single outer list elements regardless of inner group size.
- [FIX] interpret ISO-8859-1 numeric entities before applying non-throwing comma-list overflow, preserving the qs-compatible scalar shape instead of producing a numeric-keyed dictionary.
- [FIX] keep list parsing enabled regardless of top-level parameter count; only `parseLists: false` disables bracket-list parsing.
- [TEST] add Swift, Objective-C bridge, Objective-C E2E, and qs comparison coverage for cumulative limits, mixed list notation, unbalanced bracket keys, UTF-16 chunk-boundary encoding, and multi-step Foundation cycles.
- [CHORE] update the JavaScript comparison fixture dependency from `qs@6.15.2` to `qs@6.15.3`.

## 1.4.0

- [FEAT] add Foundation `URLComponents` and `URL` helpers for appending QsSwift-encoded nested query strings without double-encoding bracket notation.

## 1.3.6

- [FEAT] add `DecodeOptions.strictMerge` and `QsDecodeOptions.strictMerge`, defaulting to `true`, so object/scalar parse conflicts now match Node `qs` by wrapping into arrays; set `strictMerge: false` to preserve the legacy map-merge behavior.
- [FIX] align decode semantics with `qs@6.15.2`: object/scalar conflict handling, `[]` duplicate combine behavior under `.first` / `.last`, dot normalization before `depth == 0`, list-limit equality overflow, balanced/literal bracket parsing, percent-encoded bracket regressions, and custom key decoder `nil` pair skipping.
- [FIX] align encode semantics with `qs@6.15.2`: charset sentinel uses the configured delimiter, strict-null key-only output applies RFC1738/RFC3986 formatting through custom encoder paths, comma-list null slots are preserved by default, all-empty comma output respects `skipNulls`, and null/undefined iterable filter entries are skipped.
- [TEST] expand Swift, ObjC bridge, ObjC E2E, and JS comparison fixtures for qs `6.15.2` parity edge cases.
- [DOCS] document Swift and ObjC `strictMerge` behavior and migration guidance for the new default object/scalar conflict shape.
- [CI] skip the known macos-26 / Swift `6.2` Address Sanitizer hang for the deep Swift encode regression while keeping normal Swift `6.2` coverage and ASan coverage on Swift `6.0` / `6.1`.
- [CHORE] update the JavaScript comparison fixture dependency from `qs@6.15.1` to `qs@6.15.2`.

## 1.3.5

- [FIX] harden deep direct-map decode paths for Swift `6.3`: replace broad recursive container casts with exact container classification plus iterative traversal for Swift, generic, and Foundation collections, preventing worker-thread stack overflows/crashes on long chains and tolerating self-referential `NSDictionary` / `NSArray` graphs.
- [FIX] restore shape-preserving decode/compaction semantics for typed and Foundation-backed containers: preserve string-key precedence during key stringification, compact nested `Undefined` consistently, keep explicit `nil` entries/elements as `NSNull()` where appropriate, and lower the deep-graph main-thread teardown threshold to `1_200`.
- [TEST] expand regression coverage for Swift `6.3` edge cases across `DecodeTests` and `UtilsTests`, including typed Swift containers, Foundation containers/cycles, boxed optionals, deep single-key chains, ordered-dictionary scheduling, and dense vs sparse compaction parity.
- [DOCS] clarify internal traversal/testing guidance around exact-container handling and deterministic-hashing order-sensitive regressions.

## 1.3.4

- [CHORE] broaden toolchain compatibility: lower `Package.swift` to `swift-tools-version: 6.0`, update `swift-collections` to `1.4.0` and `swift-docc-plugin` to `1.4.6`, and align `Package@swift-5.10.swift` with `QsTestSupport` plus 5.10-specific test target exclusions for perf guardrail files.
- [CI] expand compatibility coverage across macOS and Linux with Swift `5.10`/`6.0`/`6.1`/`6.2`; add a real Xcode `16.2` / Swift `6.0` lane, keep Swift `5.10` as an experimental build-only smoke check, and skip coverage upload on that lane.
- [FIX] restore Swift `6.0` compiler compatibility by removing a trailing comma in `Encoder` that newer toolchains accepted but Swift `6.0` rejected.

## 1.3.3

- [PERF] rewrite the decode hot path for flat query strings: add a byte-oriented fast path with structured-key scanning, allocation-light delimiter/token collection, cheaper scalar/comma-list decoding, and a fast flat finalize path; the ObjC bridge inherits the same shared-core decode speedups.
- [FIX] tighten decode parity and safety: empty-key segments still count for parameter/list-limit gating, empty string delimiters now throw `DecodeError.emptyDelimiter`, non-single-byte string delimiters and legacy decoders correctly bypass the fast path, encoded `[]`/dot structured-key cases stay on the fallback path, and comma/list-limit accounting is overflow-safe (including `Int.min`).
- [BENCH] add decode snapshot benchmarking (`perf-decode`) for C1/C2/C3, committed decode baselines, JSON compare support, and opt-in Swift/ObjC decode performance guardrail tests.
- [TEST] expand Swift + ObjC decode coverage for flat fast-path parity, mixed flat/structured collisions, sentinel and parameter-limit behavior, delimiter gating, list-limit overflow branches, async decode errors, and bridge helper edge cases.
- [DOCS] document the decode snapshot / compare workflow in `Bench/README.md`.
- [CHORE] update the JS comparison fixture to `qs@6.15.0`.

## 1.3.2

- [PERF] optimize Swift deep `encode=false` linear-chain handling in `Encoder`: accumulate chain segments and materialize the final path once, replace `NSDictionary.allKeys.first` with `keyEnumerator().nextObject()`, and keep cycle detection / scalar semantics unchanged.
- [TEST] add Swift linear-chain parity coverage for `[String: Any]`, `OrderedDictionary<String, Any>`, and `NSDictionary`, including cycle error propagation, terminal `nil`/`NSNull`/`Date`/`Data` behavior, and multi-key fallback assertions.
- [PERF][ObjC] add a narrow direct-encode fast path in `QsBridge.encode` for eligible single-key `NSDictionary` chains (strict `encode=false` safe subset for non-`nil` options, plus `options=nil` defaults for deep-chain safety), bypassing full bridge materialization on deep nesting.
- [PERF][ObjC] add a conservative sorted direct-encode bypass for `NSString`-keyed Foundation graphs when sorting is enabled and custom encoder/date/filter hooks are absent; fallback bridging remains unchanged for all ineligible graphs.
- [PERF][ObjC] refactor `_bridgeInputForEncode` hot loops to manual `NSDictionary` / `NSArray` iteration (with reserved capacities) and add faster key stringification paths for `NSString` / `NSNumber`.
- [PERF][ObjC] cache `EncodeOptionsObjC.swift` conversion with full dirty-bit invalidation across all mutable encode options to avoid repeated option materialization on repeated encode calls.
- [TEST][ObjC] extend bridge coverage for sorted-direct eligibility rules, `UndefinedObjC` / cycle / non-string-key fallback parity, and `EncodeOptionsObjC` cache invalidation scenarios.

## 1.3.1

- [PERF] refactor `Encoder` to a fully iterative traversal core with linked key-path caching (`KeyPathNode`), immutable per-traversal config (`EncodeConfig`), explicit traversal frames (`EncodeFrame`), and O(1) active-path cycle checks for class-backed containers.
- [PERF] add a guarded deep linear-chain encode fast path for simple `encode=false` map payloads and optimize iterative single-key frame completion/segment reuse to reduce per-depth overhead at `2000/5000/12000`.
- [PERF] reduce top-level `Qs.encode` overhead by hoisting encoder/date/list-format option derivations out of the per-key loop.
- [PERF][ObjC] make encode bridging one-pass (`bridgeInputForEncode(_:bridgeUndefined:)`) so `QsBridge.encode` no longer performs two full-tree conversions before calling the Swift core.
- [BENCH] add deep-encode snapshot mode to `QsSwiftBench` for parity matrix runs (`2000/5000/12000`, `20/20/8`, median-of-7) including ObjC bridge timings.
- [BENCH] add `Bench/scripts/perf_compare.sh` JSON summary/delta workflow and commit `Bench/baselines/encode_deep_snapshot_baseline.json`.
- [BENCH] refresh deep-encode baseline medians after encoder optimizations: Swift `0.321/0.799/2.344 ms/op`, ObjC bridge `2.261/5.518/12.924 ms/op` (`depth=2000/5000/12000`).
- [TEST] add encoder-internal regression tests (key-path cache behavior + iterative mixed payload traversal) and opt-in Swift/ObjC performance guardrail tests (`QS_ENABLE_PERF_GUARDRAILS=1`).
- [DOCS] document perf snapshot, compare, and guardrail commands in `Bench/README.md` and add Makefile helpers (`perf-snapshot`, `perf-compare`).

## 1.3.0

- [FIX] harden deep encoding paths with iterative fallback to prevent stack overflows on very deep nested payloads, while preserving cycle detection and deterministic traversal behavior.
- [FIX] improve scalar/optional encoding correctness: properly unwrap `Optional.some`, preserve `Data` stringification behavior (including malformed UTF-8 visibility), and keep set-like scalar values on the scalar encode path.
- [FIX] align comma-list decode overflow behavior with `qs@6.14.2`: non-throwing first-occurrence overflows now fall back to indexed overflow maps, preserve explicit `[]` list-of-lists semantics, and apply decoder/entity transforms without shape loss.
- [FIX] add overflow safety guards in decode materialization and list-length accounting (safe overflow arithmetic, bounded dense materialization floor, and metadata/key max-index reconciliation).
- [FIX] make deep dictionary merges iterative to avoid recursion blowups and preserve overflow metadata/max-index reconciliation in nested merge scenarios.
- [FIX][ObjC] normalize bridged decode/encode options (charset, depth, parameterLimit, dot flags) and preserve nested filter traversal when ObjC function filters return the original value object.
- [FIX][Linux] extend `NSMapTable` shim with strong-to-strong storage semantics and safer weak-mode behavior; bump ReerKit dependency to `1.2.5`.
- [TEST] expand Swift + ObjC regression coverage for deep encode/decode paths, comma overflow edge cases, merge overflow metadata behavior, ObjC async decode error delivery, and ObjC option/model bridging.
- [CI] add Address Sanitizer deep-regression checks for Swift and ObjC encode paths on macOS runners; enable previously experimental matrix entries for regular validation.
- [CHORE] update JS comparison fixture dependency to `qs@6.14.2` and refresh contributor/agent testing guidance docs.

## 1.2.1

- [FIX] enhance Utils with overflow handling and list limit enforcement

## 1.2.0

- [FEAT] add `EncodeOptions.commaCompactNulls` to drop `NSNull`/`nil` values when producing comma lists

## 1.1.6

- [FEAT] add support in `QsBridge._bridgeInputForEncode` for handling `OrderedDictionary<AnyHashable, Any>`, converting keys to deterministic string representations to ensure consistent bridging of heterogeneous key types
- [FIX] refine array handling in `Utils.compactValue` to better tolerate both [Any] and [Any?] array shapes, ensuring correct compaction and bridging of arrays with optional elements and nested containers
- [CHORE] increase test coverage

## 1.1.5

- [FEAT] add experimental Linux support

## 1.1.4

- [FIX] remove redundant imports
- [CHORE] add exclusion of unnecessary files in QsSwiftComparison target
- [CHORE] update build action entries and test action configurations for `QsSwiftComparison` scheme

## 1.1.3

- [CHORE] refactor code and improve variable naming for clarity and consistency
- [CHORE] add QsSwift <-> qs.js comparison tests

## 1.1.2

- [FEAT] Introduce `DecodeKind` to distinguish **key** vs **value** decoding; add Objective‑C mirror `QsDecodeKind`.
- [FEAT] Unify scalar decoding via `ScalarDecoder` (KEY/VALUE‑aware). Add `DecodeOptions.decodeKey` / `decodeValue` helpers.
- [DEPRECATION] Deprecate `ValueDecoder`, legacy decoder, and `getDecoder(_:charset:)`. The Obj‑C bridge provides a temporary `legacyDecoderBlock`, but `decoderBlock` now takes precedence.
- [FEAT][ObjC] Add KEY/VALUE‑aware `decoderBlock` to `QsDecodeOptions`; Swift bridging prefers it over `valueDecoderBlock`.
- [FIX] Dot‑in‑keys decoding: correct handling for top‑level encoded/literal dots, bracket depth limits, leading/trailing/double dots; safer key‑segment splitting; list‑parsing guardrails; preserve `depth=0` semantics.
- [FIX] Query parsing: only strip a leading `?`; normalize encoded brackets **only inside key slices**; correctly detect empty bracketed keys (including `%5B%5D`); treat empty bracket keys as `"0"` when list parsing is disabled; list‑limit checks consider current size and throw when exceeded.
- [FIX] Bridging & cycles: robust identity tracking for Foundation containers (maps & arrays); fix crashes with cyclic arrays; handle non‑`AnyHashable` dictionary keys; maintain path‑local `seen` sets.
- [FIX] Custom decoder: preserve element‑level `nil` as `NSNull` inside arrays; charset mock updated to `ScalarDecoder` signature.
- [TEST] Comprehensive Swift & Obj‑C tests for dot decoding, depth behavior, decoder precedence, key‑segment splitting, charset handling, async delivery, and convenience helpers; added parity tests.
- [DOCS] Clarify dot semantics, depth rules, decoder precedence, and ISO‑8859‑1 + `interpretNumericEntities` behavior with comma lists.
- [CI] Add Objective‑C end‑to‑end workflow with coverage upload; crash‑log collection script; faster, more reliable macOS builds (caching, signing/retry, safer symlink handling); streamlined permissions.

## 1.1.1

- [FEAT][ObjC] add Objective-C bridge
- [CHORE] various bug fixes and improvements

## 1.1.0

- [CHORE] Rename package to QsSwift

## 1.0.0

- [CHORE] Initial release of the project.

[ObjC]: https://developer.apple.com/documentation/objectivec
[Linux]: https://www.kernel.org/
