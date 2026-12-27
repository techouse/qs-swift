/// A helper for decoding query strings into structured data.
///
/// Pipeline overview:
/// 1. `parseQueryStringValues` splits and decodes the raw string into an ordered
///    flat view of `key → value` pairs (values may be `String`, lists when `comma`,
///    or `NSNull` for strict nulls).
/// 2. For each pair, `parseKeys` turns a bracket/dot path into segments (with
///    depth handling and **remainder wrapping**). If the key contains more bracket
///    groups than `depth` allows and `strictDepth == false`, the unprocessed
///    remainder is collapsed into **one synthetic trailing segment**; if an
///    unterminated bracket group is encountered, the raw remainder is wrapped
///    the same way. With `strictDepth == true`, only *well‑formed* overflow throws.
/// 3. The caller merges fragments into the final object with `DecodeMerge`.
///
/// Values, fragments and the result under construction are the decoder's own reference-typed
/// containers (`DecodeList`, `DecodeMap`); `DecodeFinalizer` turns the result into plain
/// `[String: Any]` / `[Any]` values at the end.
@usableFromInline
internal enum Decoder {}
