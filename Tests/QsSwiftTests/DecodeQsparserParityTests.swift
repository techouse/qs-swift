import Foundation

@testable import QsSwift

#if canImport(Testing)
  import Testing
#else
  #error("The swift-testing package is required to build tests on Swift 5.x")
#endif

// MARK: - Ported from https://github.com/atek-software/qsparser

extension DecodeTests {

  // MARK: simple strings

  @Test("parse: simple strings")
  func parse_simpleStrings() throws {
    let opt = DecodeOptions()
    let optStrict = DecodeOptions(strictNullHandling: true)

    var r = try Qs.decode("0=foo", options: opt)
    #expect(r["0"] as? String == "foo")

    r = try Qs.decode("foo=c++", options: opt)
    #expect(r["foo"] as? String == "c  ")

    r = try Qs.decode("a[>=]=23", options: opt)
    #expect(((r["a"] as? [String: Any])?[">="] as? String) == "23")

    r = try Qs.decode("a[<=>]==23", options: opt)
    #expect(((r["a"] as? [String: Any])?["<=>"] as? String) == "=23")

    r = try Qs.decode("a[==]=23", options: opt)
    #expect(((r["a"] as? [String: Any])?["=="] as? String) == "23")

    r = try Qs.decode("foo", options: optStrict)
    #expect(r["foo"] is NSNull)

    r = try Qs.decode("foo", options: opt)
    #expect(r["foo"] as? String == "")

    r = try Qs.decode("foo=", options: opt)
    #expect(r["foo"] as? String == "")

    r = try Qs.decode("foo=bar", options: opt)
    #expect(r["foo"] as? String == "bar")

    r = try Qs.decode(" foo = bar = baz ", options: opt)
    #expect(r[" foo "] as? String == " bar = baz ")

    r = try Qs.decode("foo=bar=baz", options: opt)
    #expect(r["foo"] as? String == "bar=baz")

    r = try Qs.decode("foo=bar&bar=baz", options: opt)
    #expect(r["foo"] as? String == "bar")
    #expect(r["bar"] as? String == "baz")

    r = try Qs.decode("foo2=bar2&baz2=", options: opt)
    #expect(r["foo2"] as? String == "bar2")
    #expect(r["baz2"] as? String == "")

    r = try Qs.decode("foo=bar&baz", options: optStrict)
    #expect(r["foo"] as? String == "bar")
    #expect(r["baz"] is NSNull)

    r = try Qs.decode("foo=bar&baz", options: opt)
    #expect(r["foo"] as? String == "bar")
    #expect(r["baz"] as? String == "")

    r = try Qs.decode("cht=p3&chd=t:60,40&chs=250x100&chl=Hello|World", options: opt)
    #expect(r["cht"] as? String == "p3")
    #expect(r["chd"] as? String == "t:60,40")
    #expect(r["chs"] as? String == "250x100")
    #expect(r["chl"] as? String == "Hello|World")
  }

  // MARK: arrays on same key

  @Test("parse: arrays on the same key")
  func parse_arraysSameKey() throws {
    let opt = DecodeOptions()

    var r = try Qs.decode("a[]=b&a[]=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 2)
    #expect((r["a"] as? [Any])?[0] as? String == "b")
    #expect((r["a"] as? [Any])?[1] as? String == "c")

    r = try Qs.decode("a[0]=b&a[1]=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 2)
    #expect((r["a"] as? [Any])?[0] as? String == "b")
    #expect((r["a"] as? [Any])?[1] as? String == "c")

    r = try Qs.decode("a=b,c", options: opt)
    #expect(r["a"] as? String == "b,c")

    r = try Qs.decode("a=b&a=c", options: opt)
    let a = r["a"] as? [Any]
    #expect(a?.count == 2)
    #expect(a?[0] as? String == "b")
    #expect(a?[1] as? String == "c")
  }

  // MARK: dot notation

  @Test("parse: dot notation")
  func parse_allowDots() throws {
    let plain = DecodeOptions()
    let allow = DecodeOptions(allowDots: true)

    var r = try Qs.decode("a.b=c", options: plain)
    #expect(r["a.b"] as? String == "c")

    r = try Qs.decode("a.b=c", options: allow)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")
  }

  // MARK: depth parsing

  @Test("parse: depth parsing")
  func parse_depth() throws {
    let opt = DecodeOptions()
    let d1 = DecodeOptions(depth: 1)
    let d0 = DecodeOptions(depth: 0)

    var r = try Qs.decode("a[b]=c", options: opt)
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c")

    r = try Qs.decode("a[b][c]=d", options: opt)
    #expect((((r["a"] as? [String: Any])?["b"] as? [String: Any])?["c"] as? String) == "d")

    r = try Qs.decode("a[b][c][d][e][f][g][h]=i", options: opt)
    let longB = ((r["a"] as? [String: Any])?["b"] as? [String: Any])
    let longC = longB?["c"] as? [String: Any]
    let longD = longC?["d"] as? [String: Any]
    let longE = longD?["e"] as? [String: Any]
    let longF = longE?["f"] as? [String: Any]
    let tail = longF?["[g][h]"] as? String
    #expect(tail == "i")

    r = try Qs.decode("a[b][c]=d", options: d1)
    #expect(((r["a"] as? [String: Any])?["b"] as? [String: Any])?["[c]"] as? String == "d")

    r = try Qs.decode("a[b][c][d]=e", options: d1)
    #expect(((r["a"] as? [String: Any])?["b"] as? [String: Any])?["[c][d]"] as? String == "e")

    r = try Qs.decode("a[0]=b&a[1]=c", options: d0)
    #expect(r["a[0]"] as? String == "b")
    #expect(r["a[1]"] as? String == "c")

    r = try Qs.decode("a[0][0]=b&a[0][1]=c&a[1]=d&e=2", options: d0)
    #expect(r["a[0][0]"] as? String == "b")
    #expect(r["a[0][1]"] as? String == "c")
    #expect(r["a[1]"] as? String == "d")
    #expect(r["e"] as? String == "2")
  }

  // MARK: explicit arrays

  @Test("parse: explicit arrays")
  func parse_explicitArrays() throws {
    let opt = DecodeOptions()

    var r = try Qs.decode("a[]=b", options: opt)
    #expect((r["a"] as? [Any])?.count == 1)
    #expect((r["a"] as? [Any])?.first as? String == "b")

    r = try Qs.decode("a[]=b&a[]=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a[]=b&a[]=c&a[]=d", options: opt)
    #expect((r["a"] as? [Any])?.count == 3)
  }

  // MARK: mix of simple and explicit arrays

  @Test("parse: mix simple + explicit arrays")
  func parse_mixArrays() throws {
    let opt = DecodeOptions()
    let opt20 = DecodeOptions(listLimit: 20)
    let opt0 = DecodeOptions(listLimit: 0)

    var r = try Qs.decode("a=b&a[]=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a[]=b&a=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a[0]=b&a=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a=b&a[0]=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a[1]=b&a=c", options: opt20)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a[]=b&a=c", options: opt0)
    do {
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect((a?["1"] as? String) == "c")
      #expect(a?.count == 2)
    }

    r = try Qs.decode("a=b&a[1]=c", options: opt20)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a=b&a[]=c", options: opt0)
    do {
      let a = asDictString(r["a"])
      #expect((a?["0"] as? String) == "b")
      #expect((a?["1"] as? String) == "c")
      #expect(a?.count == 2)
    }
  }

  // MARK: nested arrays

  @Test("parse: nested arrays")
  func parse_nestedArrays() throws {
    let opt = DecodeOptions()

    var r = try Qs.decode("a[b][]=c&a[b][]=d", options: opt)
    let ab = (r["a"] as? [String: Any])?["b"] as? [Any]
    #expect((ab?[0] as? String) == "c")
    #expect((ab?[1] as? String) == "d")

    r = try Qs.decode("a[>=]=25", options: opt)
    #expect(((r["a"] as? [String: Any])?["\u{003E}="] as? String) == "25")
  }

  // MARK: array indices

  @Test("parse: allow specifying array indices")
  func parse_arrayIndices() throws {
    let opt = DecodeOptions()
    let opt20 = DecodeOptions(listLimit: 20)
    let opt0 = DecodeOptions(listLimit: 0)

    var r = try Qs.decode("a[1]=c&a[0]=b&a[2]=d", options: opt)
    let a = r["a"] as? [Any]
    #expect(a?.count == 3)
    #expect(a?[0] as? String == "b")
    #expect(a?[1] as? String == "c")
    #expect(a?[2] as? String == "d")

    r = try Qs.decode("a[1]=c&a[0]=b", options: opt)
    let a2 = r["a"] as? [Any]
    #expect(a2?.count == 2)
    #expect(a2?[0] as? String == "b")
    #expect(a2?[1] as? String == "c")

    r = try Qs.decode("a[1]=c", options: opt20)
    #expect((r["a"] as? [Any])?.count == 1)
    #expect((r["a"] as? [Any])?.first as? String == "c")

    r = try Qs.decode("a[1]=c", options: opt0)
    #expect(((r["a"] as? [String: Any])?["1"] as? String) == "c")

    r = try Qs.decode("a[1]=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 1)
  }

  // MARK: listLimit vs indices

  @Test("parse: limit specific array indices to listLimit")
  func parse_listLimitIndexing() throws {
    let optDefault = DecodeOptions()  // listLimit = 20
    let opt20 = DecodeOptions(listLimit: 20)

    // highest valid index is listLimit - 1
    var r = try Qs.decode("a[19]=a", options: opt20)
    #expect((r["a"] as? [Any])?.count == 1)
    #expect((r["a"] as? [Any])?.first as? String == "a")

    // index == listLimit ⇒ becomes a map keyed by the index
    r = try Qs.decode("a[20]=a", options: opt20)
    #expect(((r["a"] as? [String: Any])?["20"] as? String) == "a")

    // Same expectations with default options (listLimit defaults to 20)
    r = try Qs.decode("a[19]=a", options: optDefault)
    #expect((r["a"] as? [Any])?.count == 1)
    #expect((r["a"] as? [Any])?.first as? String == "a")

    r = try Qs.decode("a[20]=a", options: optDefault)
    #expect(((r["a"] as? [String: Any])?["20"] as? String) == "a")
  }

  // MARK: numeric-leading keys

  @Test("parse: keys that begin with a number")
  func parse_numericLeadingKeys() throws {
    let r = try Qs.decode("a[12b]=c")
    #expect(((r["a"] as? [String: Any])?["12b"] as? String) == "c")
  }

  // MARK: encoded equal signs

  @Test("parse: encoded equal signs")
  func parse_encodedEquals() throws {
    let r = try Qs.decode("he%3Dllo=th%3Dere")
    #expect(r["he=llo"] as? String == "th=ere")
  }

  // MARK: URL-encoded strings

  @Test("parse: URL-encoded strings")
  func parse_urlEncoded() throws {
    var r = try Qs.decode("a[b%20c]=d")
    #expect(((r["a"] as? [String: Any])?["b c"] as? String) == "d")

    r = try Qs.decode("a[b]=c%20d")
    #expect(((r["a"] as? [String: Any])?["b"] as? String) == "c d")
  }

  // MARK: brackets in value

  @Test("parse: allow brackets in value")
  func parse_bracketsInValue() throws {
    var r = try Qs.decode("pets=[\"tobi\"]")
    #expect(r["pets"] as? String == "[\"tobi\"]")

    r = try Qs.decode("operators=[\">=\", \"<=\"]")
    #expect(r["operators"] as? String == "[\">=\", \"<=\"]")
  }

  // MARK: empty values

  @Test("parse: empty values")
  func parse_emptyValues() throws {
    let r1 = try Qs.decode("")
    #expect(r1.isEmpty)

    let r2 = try Qs.decode(nil as Any?)
    #expect(r2.isEmpty)
  }

  // MARK: transform arrays to objects

  @Test("parse: transform arrays to objects")
  func parse_transformArraysToObjects() throws {
    var r = try Qs.decode("foo[0]=bar&foo[bad]=baz")
    var foo = r["foo"] as? [String: Any]
    #expect(foo?["0"] as? String == "bar")
    #expect(foo?["bad"] as? String == "baz")

    r = try Qs.decode("foo[bad]=baz&foo[0]=bar")
    foo = r["foo"] as? [String: Any]
    #expect(foo?["bad"] as? String == "baz")
    #expect(foo?["0"] as? String == "bar")

    r = try Qs.decode("foo[bad]=baz&foo[]=bar")
    foo = r["foo"] as? [String: Any]
    #expect(foo?["bad"] as? String == "baz")
    #expect(foo?["0"] as? String == "bar")

    r = try Qs.decode("foo[]=bar&foo[bad]=baz")
    foo = r["foo"] as? [String: Any]
    #expect(foo?["0"] as? String == "bar")
    #expect(foo?["bad"] as? String == "baz")

    r = try Qs.decode("foo[bad]=baz&foo[]=bar&foo[]=foo")
    foo = r["foo"] as? [String: Any]
    #expect(foo?["bad"] as? String == "baz")
    #expect(foo?["0"] as? String == "bar")
    #expect(foo?["1"] as? String == "foo")

    r = try Qs.decode("foo[0][a]=a&foo[0][b]=b&foo[1][a]=aa&foo[1][b]=bb")
    let arr = r["foo"] as? [Any]
    let m0 = arr?[0] as? [String: Any]
    let m1 = arr?[1] as? [String: Any]
    #expect(m0?["a"] as? String == "a")
    #expect(m0?["b"] as? String == "b")
    #expect(m1?["a"] as? String == "aa")
    #expect(m1?["b"] as? String == "bb")
  }

  // MARK: transform arrays to objects + allowDots

  @Test("parse: transform arrays to objects with dot notation")
  func parse_transformWithDots() throws {
    let allow = DecodeOptions(allowDots: true)

    var r = try Qs.decode("foo[0].baz=bar&fool.bad=baz", options: allow)
    var foo = r["foo"] as? [Any]
    var m0 = foo?.first as? [String: Any]
    #expect(m0?["baz"] as? String == "bar")
    #expect(((r["fool"] as? [String: Any])?["bad"] as? String) == "baz")

    r = try Qs.decode("foo[0].baz=bar&fool.bad.boo=baz", options: allow)
    foo = r["foo"] as? [Any]
    m0 = foo?.first as? [String: Any]
    #expect(m0?["baz"] as? String == "bar")
    let fool = r["fool"] as? [String: Any]
    #expect(((fool?["bad"] as? [String: Any])?["boo"] as? String) == "baz")

    r = try Qs.decode("foo[0][0].baz=bar&fool.bad=baz", options: allow)
    foo = r["foo"] as? [Any]
    let inner = foo?.first as? [Any]
    let innerMap = inner?.first as? [String: Any]
    #expect(innerMap?["baz"] as? String == "bar")
    #expect(((r["fool"] as? [String: Any])?["bad"] as? String) == "baz")

    r = try Qs.decode("foo[0].baz[0]=15&foo[0].bar=2", options: allow)
    foo = r["foo"] as? [Any]
    m0 = foo?.first as? [String: Any]
    let baz = m0?["baz"] as? [Any]
    #expect(baz?.first as? String == "15")
    #expect(m0?["bar"] as? String == "2")

    r = try Qs.decode("foo[0].baz[0]=15&foo[0].baz[1]=16&foo[0].bar=2", options: allow)
    foo = r["foo"] as? [Any]
    m0 = foo?.first as? [String: Any]
    let baz2 = m0?["baz"] as? [Any]
    #expect(baz2?.count == 2)
    #expect(baz2?[0] as? String == "15")
    #expect(baz2?[1] as? String == "16")
    #expect(m0?["bar"] as? String == "2")

    r = try Qs.decode("foo.bad=baz&foo[0]=bar", options: allow)
    let fooMixed = r["foo"] as? [String: Any]
    #expect(fooMixed?["bad"] as? String == "baz")
    #expect(fooMixed?["0"] as? String == "bar")

    r = try Qs.decode("foo.bad=baz&foo[]=bar", options: allow)
    let fooMixed2 = r["foo"] as? [String: Any]
    #expect(fooMixed2?["bad"] as? String == "baz")
    #expect(fooMixed2?["0"] as? String == "bar")

    r = try Qs.decode("foo[]=bar&foo.bad=baz", options: allow)
    let fooMixed3 = r["foo"] as? [String: Any]
    #expect(fooMixed3?["0"] as? String == "bar")
    #expect(fooMixed3?["bad"] as? String == "baz")

    r = try Qs.decode("foo.bad=baz&foo[]=bar&foo[]=foo", options: allow)
    let fooMixed4 = r["foo"] as? [String: Any]
    #expect(fooMixed4?["bad"] as? String == "baz")
    #expect(fooMixed4?["0"] as? String == "bar")
    #expect(fooMixed4?["1"] as? String == "foo")

    r = try Qs.decode("foo[0].a=a&foo[0].b=b&foo[1].a=aa&foo[1].b=bb", options: allow)
    let arr = r["foo"] as? [Any]
    let mA0 = arr?[0] as? [String: Any]
    let mA1 = arr?[1] as? [String: Any]
    #expect(mA0?["a"] as? String == "a")
    #expect(mA0?["b"] as? String == "b")
    #expect(mA1?["a"] as? String == "aa")
    #expect(mA1?["b"] as? String == "bb")
  }

  // MARK: prune undefined

  @Test("parse: correctly prune undefined values")
  func parse_pruneUndefined() throws {
    let r = try Qs.decode("a[2]=b&a[99999999]=c")
    let a = r["a"] as? [String: Any]
    #expect(a?["2"] as? String == "b")
    #expect(a?["99999999"] as? String == "c")
  }

  // MARK: malformed URI characters

  @Test("parse: support malformed URI characters")
  func parse_malformed() throws {
    var r = try Qs.decode("{%:%}", options: DecodeOptions(strictNullHandling: true))
    #expect(r["{%:%}"] is NSNull)

    r = try Qs.decode("{%:%}=")
    #expect(r["{%:%}"] as? String == "")

    r = try Qs.decode("foo=%:%}")
    #expect(r["foo"] as? String == "%:%}")
  }

  // MARK: no empty keys from trailing delimiter

  @Test("parse: no empty keys from trailing delimiter")
  func parse_noEmptyKeys() throws {
    let r = try Qs.decode("_r=1&")
    #expect(r.count == 1)
    #expect(r["_r"] as? String == "1")
  }

  // MARK: arrays of objects

  @Test("parse: arrays of objects")
  func parse_arraysOfObjects() throws {
    var r = try Qs.decode("a[][b]=c")
    var a = r["a"] as? [Any]
    #expect(((a?.first as? [String: Any])?["b"] as? String) == "c")

    r = try Qs.decode("a[0][b]=c")
    a = r["a"] as? [Any]
    #expect(((a?.first as? [String: Any])?["b"] as? String) == "c")
  }

  // MARK: empty strings in arrays

  @Test("parse: allow empty strings in arrays")
  func parse_emptyStringsInArrays() throws {
    let opt = DecodeOptions()
    let optStrict20 = DecodeOptions(listLimit: 20, strictNullHandling: true)
    let optStrict0 = DecodeOptions(listLimit: 0, strictNullHandling: true)

    var r = try Qs.decode("a[]=b&a[]=&a[]=c", options: opt)
    #expect((r["a"] as? [Any])?.count == 3)
    #expect((r["a"] as? [Any])?[1] as? String == "")

    r = try Qs.decode("a[0]=b&a[1]&a[2]=c&a[19]=", options: optStrict20)
    let a1 = r["a"] as? [Any]
    #expect(a1?[0] as? String == "b")
    #expect(a1?[1] is NSNull)
    #expect(a1?[2] as? String == "c")
    #expect(a1?.last as? String == "")

    r = try Qs.decode("a[]=b&a[]&a[]=c&a[]=", options: optStrict0)
    let a2 = asDictString(r["a"])
    #expect(a2?["0"] as? String == "b")
    #expect(isNSNullValue(a2?["1"]))
    #expect(a2?["2"] as? String == "c")
    #expect(a2?["3"] as? String == "")

    r = try Qs.decode("a[0]=b&a[1]=&a[2]=c&a[19]", options: optStrict20)
    let a3 = r["a"] as? [Any]
    #expect(a3?[0] as? String == "b")
    #expect(a3?[1] as? String == "")
    #expect(a3?[2] as? String == "c")
    #expect(a3?.last is NSNull)

    r = try Qs.decode("a[]=b&a[]=&a[]=c&a[]", options: optStrict0)
    let a4 = asDictString(r["a"])
    #expect(a4?["0"] as? String == "b")
    #expect(a4?["1"] as? String == "")
    #expect(a4?["2"] as? String == "c")
    #expect(isNSNullValue(a4?["3"]))

    r = try Qs.decode("a[]=&a[]=b&a[]=c", options: optStrict0)
    let a5 = asDictString(r["a"])
    #expect(a5?["0"] as? String == "")
    #expect(a5?["1"] as? String == "b")
    #expect(a5?["2"] as? String == "c")
  }

  // MARK: compact arrays (no sparse)

  @Test("parse: compact sparse arrays")
  func parse_compactSparse() throws {
    let opt = DecodeOptions(listLimit: 20)

    var r = try Qs.decode("a[10]=1&a[2]=2", options: opt)
    let a = r["a"] as? [Any]
    #expect(a?.count == 2)
    #expect(a?[0] as? String == "2")
    #expect(a?[1] as? String == "1")

    r = try Qs.decode("a[1][b][2][c]=1", options: opt)
    #expect(((r["a"] as? [Any])?.first as? [String: Any])?["b"] != nil)

    r = try Qs.decode("a[1][2][3][c]=1", options: opt)
    #expect(r["a"] is [Any])

    r = try Qs.decode("a[1][2][3][c][1]=1", options: opt)
    #expect(r["a"] is [Any])
  }

  // MARK: allowSparse

  @Test("parse: sparse arrays (allowSparseLists)")
  func parse_sparseArrays() throws {
    let allowSparse = DecodeOptions(allowSparseLists: true)

    var r = try Qs.decode("a[4]=1&a[1]=2", options: allowSparse)
    let a = r["a"] as? [Any]
    #expect(a?.count == 5)
    #expect(a?[0] is NSNull)
    #expect(a?[1] as? String == "2")
    #expect(a?[4] as? String == "1")

    r = try Qs.decode("a[1][b][2][c]=1", options: allowSparse)
    #expect(r["a"] is [Any])

    r = try Qs.decode("a[1][2][3][c]=1", options: allowSparse)
    #expect(r["a"] is [Any])

    r = try Qs.decode("a[1][2][3][c][1]=1", options: allowSparse)
    #expect(r["a"] is [Any])
  }

  // MARK: jQuery-style params

  @Test("parse: jQuery param strings")
  func parse_jquery() throws {
    let r = try Qs.decode(
      "filter%5B0%5D%5B%5D=int1&filter%5B0%5D%5B%5D=%3D&filter%5B0%5D%5B%5D=77&filter%5B%5D=and&filter%5B2%5D%5B%5D=int2&filter%5B2%5D%5B%5D=%3D&filter%5B2%5D%5B%5D=8"
    )
    let filter = r["filter"] as? [Any]
    #expect((filter?[0] as? [Any])?.count == 3)
    #expect(filter?[1] as? String == "and")
    #expect((filter?[2] as? [Any])?.count == 3)
  }

  // MARK: continue when no parent is found

  @Test("parse: continue when no parent is found")
  func parse_noParent() throws {
    let opt = DecodeOptions()
    let strict = DecodeOptions(strictNullHandling: true)

    var r = try Qs.decode("[]=&a=b", options: opt)
    #expect(r["0"] as? String == "")
    #expect(r["a"] as? String == "b")

    r = try Qs.decode("[]=&a=b", options: DecodeOptions(listLimit: 0))
    #expect(r["0"] as? String == "")
    #expect(r["a"] as? String == "b")

    r = try Qs.decode("[]&a=b", options: strict)
    #expect(r["0"] is NSNull)
    #expect(r["a"] as? String == "b")

    r = try Qs.decode("[foo]=bar", options: strict)
    #expect(r["foo"] as? String == "bar")
  }

  // MARK: very long array

  @Test("parse: does not crash on very long array")
  func parse_longArray() {
    var atom = "a[]=a"
    while atom.count < 120 * 1024 {
      atom += "&" + atom
    }
    #expect((try? Qs.decode(atom)) != nil)
  }

  // MARK: alternative delimiters

  @Test("parse: alternative string/regex delimiter")
  func parse_altDelimiter() throws {
    let semi = DecodeOptions(delimiter: StringDelimiter(";"))
    let both = DecodeOptions(delimiter: try RegexDelimiter("[;,] *"))

    var r = try Qs.decode("a=b;c=d", options: semi)
    #expect(r["a"] as? String == "b")
    #expect(r["c"] as? String == "d")

    r = try Qs.decode("a=b; c=d", options: both)  // <- needs `try` here too
    #expect(r["a"] as? String == "b")
    #expect(r["c"] as? String == "d")
  }

  // MARK: override parameter limit

  @Test("parse: override parameter limit")
  func parse_paramLimit() throws {
    let one = DecodeOptions(parameterLimit: 1)
    let max = DecodeOptions(parameterLimit: .max)  // Int.max

    var r = try Qs.decode("a=b&c=d", options: one)
    #expect(r["a"] as? String == "b")
    #expect(r["c"] == nil)

    r = try Qs.decode("a=b&c=d", options: max)
    #expect(r["a"] as? String == "b")
    #expect(r["c"] as? String == "d")
  }

  // MARK: override list limit (negative)

  @Test("parse: override list limit (negative)")
  func parse_listLimitNegative() throws {
    let neg = DecodeOptions(listLimit: -1)

    var r = try Qs.decode("a[0]=b", options: neg)
    #expect(((r["a"] as? [String: Any])?["0"] as? String) == "b")

    r = try Qs.decode("a[-1]=b", options: neg)
    #expect(((r["a"] as? [String: Any])?["-1"] as? String) == "b")

    r = try Qs.decode("a[0]=b&a[1]=c", options: neg)
    let a = r["a"] as? [String: Any]
    #expect(a?["0"] as? String == "b")
    #expect(a?["1"] as? String == "c")
  }

  // MARK: disable list parsing

  @Test("parse: disable list parsing")
  func parse_disableLists() throws {
    let opt = DecodeOptions(parseLists: false)

    var r = try Qs.decode("a[0]=b&a[1]=c", options: opt)
    let a = r["a"] as? [String: Any]
    #expect(a?["0"] as? String == "b")
    #expect(a?["1"] as? String == "c")

    r = try Qs.decode("a[]=b", options: opt)
    let a2 = r["a"] as? [String: Any]
    #expect(a2?["0"] as? String == "b")
  }

  // MARK: query prefix

  @Test("parse: query string prefix handling")
  func parse_queryPrefix() throws {
    let ignore = DecodeOptions(ignoreQueryPrefix: true)
    let keep = DecodeOptions(ignoreQueryPrefix: false)

    var r = try Qs.decode("?foo=bar", options: ignore)
    #expect(r["foo"] as? String == "bar")

    r = try Qs.decode("foo=bar", options: ignore)
    #expect(r["foo"] as? String == "bar")

    r = try Qs.decode("?foo=bar", options: keep)
    #expect(r["?foo"] as? String == "bar")
  }

  // MARK: comma as array divider

  @Test("parse: comma as array divider")
  func parse_commaArrays() throws {
    let simple = DecodeOptions()
    let comma = DecodeOptions(comma: true)
    let commaStrictNull = DecodeOptions(comma: true, strictNullHandling: true)

    var r = try Qs.decode("foo=bar,tee", options: comma)
    let a = r["foo"] as? [Any]
    #expect(a?.count == 2)
    #expect(a?[0] as? String == "bar")
    #expect(a?[1] as? String == "tee")

    r = try Qs.decode("foo[bar]=coffee,tee", options: comma)
    let nested = (r["foo"] as? [String: Any])?["bar"] as? [Any]
    #expect(nested?.count == 2)
    #expect(nested?[0] as? String == "coffee")
    #expect(nested?[1] as? String == "tee")

    r = try Qs.decode("foo=", options: comma)
    #expect(r["foo"] as? String == "")

    r = try Qs.decode("foo", options: comma)
    #expect(r["foo"] as? String == "")

    r = try Qs.decode("foo", options: commaStrictNull)
    #expect(r["foo"] is NSNull)

    r = try Qs.decode("a[0]=c", options: simple)
    #expect((r["a"] as? [Any])?.first as? String == "c")

    r = try Qs.decode("a[]=c", options: simple)
    #expect((r["a"] as? [Any])?.first as? String == "c")

    r = try Qs.decode("a[]=c", options: comma)
    #expect((r["a"] as? [Any])?.first as? String == "c")

    r = try Qs.decode("a[0]=c&a[1]=d", options: simple)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a[]=c&a[]=d", options: simple)
    #expect((r["a"] as? [Any])?.count == 2)

    r = try Qs.decode("a[]=c&a[]=d", options: comma)
    #expect((r["a"] as? [Any])?.count == 2)
  }

  // MARK: custom number decoder

  @Test("parse: number decoder")
  func parse_numberDecoder() throws {
    let numberDecoder: ScalarDecoder = { value, _, _ in
      if let v = value, let n = Int(v) { return "[\(n)]" }
      return value
    }
    let opt = DecodeOptions(decoder: numberDecoder)

    var r = try Qs.decode("foo=1", options: opt)
    #expect(r["foo"] as? String == "[1]")

    r = try Qs.decode("foo=1.0", options: opt)
    #expect(r["foo"] as? String == "1.0")

    r = try Qs.decode("foo=0", options: opt)
    #expect(r["foo"] as? String == "[0]")
  }

  // MARK: comma-delimited arrays with encoding

  @Test("parse: comma-delimited array with %2C")
  func parse_commaPercent() throws {
    let opt = DecodeOptions(comma: true)

    var r = try Qs.decode("foo=a%2Cb", options: opt)
    #expect(r["foo"] as? String == "a,b")

    r = try Qs.decode("foo=a%2C%20b,d", options: opt)
    let a = r["foo"] as? [Any]
    #expect(a?.count == 2)
    #expect(a?[0] as? String == "a, b")
    #expect(a?[1] as? String == "d")

    r = try Qs.decode("foo=a%2C%20b,c%2C%20d", options: opt)
    let b = r["foo"] as? [Any]
    #expect(b?.count == 2)
    #expect(b?[0] as? String == "a, b")
    #expect(b?[1] as? String == "c, d")
  }

  // MARK: deep objects not crash

  @Test("parse: deep objects do not crash (500)")
  func parse_deepObjects() {
    var s = "foo"
    for _ in 0..<500 { s += "[p]" }
    s += "=bar"

    let opt = DecodeOptions(depth: 500)
    let r = try? Qs.decode(s, options: opt)
    #expect(r != nil)

    var depth = 0
    var node: Any? = r?["foo"]
    while let d = node as? [String: Any], let next = d["p"] {
      node = next
      depth += 1
    }
    #expect(depth == 500)
  }

  // MARK: params starting with closing bracket

  @Test("parse: params starting with a closing bracket")
  func parse_startsWithCloseBracket() throws {
    var r = try Qs.decode("]=toString")
    #expect(r["]"] as? String == "toString")

    r = try Qs.decode("]]=toString")
    #expect(r["]]"] as? String == "toString")

    r = try Qs.decode("]hello]=toString")
    #expect(r["]hello]"] as? String == "toString")
  }

  // MARK: params starting with starting bracket

  @Test("parse: params starting with a starting bracket")
  func parse_startsWithOpenBracket() throws {
    var r = try Qs.decode("[=toString")
    #expect(r["["] as? String == "toString")

    r = try Qs.decode("[[=toString")
    #expect(r["[["] as? String == "toString")

    r = try Qs.decode("[hello[=toString")
    #expect(r["[hello["] as? String == "toString")
  }

  // MARK: add keys to objects

  @Test("parse: add keys to objects")
  func parse_addKeys() throws {
    let r = try Qs.decode("a[b]=c&a=d")
    let a = r["a"] as? [Any]
    let first = a?.first as? [String: Any]
    #expect(first?["b"] as? String == "c")
    #expect(a?[1] as? String == "d")

    let legacy = try Qs.decode("a[b]=c&a=d", options: .init(strictMerge: false))
    let legacyA = legacy["a"] as? [String: Any]
    #expect(legacyA?["b"] as? String == "c")
    #expect(legacyA?["d"] as? Bool == true)
  }

  // MARK: custom encoding (Shift_JIS)

  @Test("parse: custom encoding (Shift_JIS)")
  func parse_customShiftJIS() throws {
    #if os(Linux)
      // Try a real Shift_JIS decode. If it fails, record as a known issue; if it succeeds, assert normally.
      let bytes: [UInt8] = [0x91, 0xE5, 0x8D, 0xE3, 0x95, 0x7B]  // "大阪府" in Shift_JIS
      let decoded = String(data: Data(bytes), encoding: .shiftJIS)
      if decoded == "大阪府" {
        // It works on this Linux runtime — pass normally (do not use withKnownIssue).
        #expect(decoded == "大阪府")
      } else {
        try withKnownIssue("Got: \(decoded.debugDescription)") {
          // Expected failure on Linux today: Shift_JIS decoding often unavailable in corelibs-foundation.
          // If/when this ever starts working, the branch above will exercise instead.
          #expect(decoded == "大阪府")
        }
      }
      return
    #endif
    // Local helper needs to be @Sendable if captured by a @Sendable closure.
    @Sendable
    func percentDecode(_ s: String, encoding: String.Encoding) -> String? {
      // Replace '+' with space (www-form-urlencoded)
      let replaced = s.replacingOccurrences(of: "+", with: " ")

      // Percent-decode into raw bytes (no UTF-8 interpretation yet)
      var bytes: [UInt8] = []
      bytes.reserveCapacity(replaced.utf8.count)

      let u = Array(replaced.utf8)
      var i = 0
      while i < u.count {
        if u[i] == UInt8(ascii: "%"), i + 2 < u.count,
          let h1 = hexNibble(u[i + 1]), let h2 = hexNibble(u[i + 2])
        {
          bytes.append(UInt8((h1 << 4) | h2))
          i += 3
        } else {
          bytes.append(u[i])
          i += 1
        }
      }

      // Now interpret the bytes as Shift_JIS text.
      return String(data: Data(bytes), encoding: encoding)
    }

    // Make the closure type explicitly @Sendable.
    let decoder: @Sendable (String?, String.Encoding?, DecodeKind?) -> Any? = { s, _, _ in
      guard let s else { return nil }
      return percentDecode(s, encoding: .shiftJIS) ?? s
    }

    let opt = DecodeOptions(decoder: decoder)

    let r = try Qs.decode("%8c%a7=%91%e5%8d%e3%95%7b", options: opt)
    #expect(r["県"] as? String == "大阪府")
  }

  // Tiny hex helper for the percent-decoder
  private func hexNibble(_ b: UInt8) -> Int? {
    switch b {
    case UInt8(ascii: "0")...UInt8(ascii: "9"): return Int(b - UInt8(ascii: "0"))
    case UInt8(ascii: "A")...UInt8(ascii: "F"): return Int(b - UInt8(ascii: "A")) + 10
    case UInt8(ascii: "a")...UInt8(ascii: "f"): return Int(b - UInt8(ascii: "a")) + 10
    default: return nil
    }
  }

  // MARK: - parse other charset

  @Test("parse: other charset iso-8859-1")
  func parse_otherCharset() throws {
    let r = try Qs.decode("%A2=%BD", options: .init(charset: .isoLatin1))
    #expect(r["¢"] as? String == "½")
  }

  // MARK: - charset sentinel (dup of charset suite, kept for parity)

  @Test("parse: charset sentinel variants")
  func parse_charsetSentinel() throws {
    let urlEncodedCheckmarkInUtf8 = "%E2%9C%93"
    let urlEncodedOSlashInUtf8 = "%C3%B8"
    let urlEncodedNumCheckmark = "%26%2310003%3B"

    let iso = DecodeOptions(charset: .isoLatin1, charsetSentinel: true)
    let utf = DecodeOptions(charset: .utf8, charsetSentinel: true)
    let def = DecodeOptions(charsetSentinel: true)

    var r = try Qs.decode(
      "utf8=\(urlEncodedCheckmarkInUtf8)&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)",
      options: iso
    )
    #expect(r["ø"] as? String == "ø")

    r = try Qs.decode(
      "utf8=\(urlEncodedNumCheckmark)&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)",
      options: utf
    )
    #expect(r["Ã¸"] as? String == "Ã¸")

    r = try Qs.decode(
      "a=\(urlEncodedOSlashInUtf8)&utf8=\(urlEncodedNumCheckmark)",
      options: utf
    )
    #expect(r["a"] as? String == "Ã¸")

    r = try Qs.decode(
      "utf8=foo&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)",
      options: utf
    )
    #expect(r["ø"] as? String == "ø")

    r = try Qs.decode(
      "utf8=\(urlEncodedCheckmarkInUtf8)&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)",
      options: def
    )
    #expect(r["ø"] as? String == "ø")

    r = try Qs.decode(
      "utf8=\(urlEncodedNumCheckmark)&\(urlEncodedOSlashInUtf8)=\(urlEncodedOSlashInUtf8)",
      options: def
    )
    #expect(r["Ã¸"] as? String == "Ã¸")
  }

  // MARK: - numeric entities

  @Test("parse: interpret numeric entities")
  func parse_numericEntities() throws {
    let urlEncodedNumSmiley = "%26%239786%3B"
    let iso = DecodeOptions(charset: .isoLatin1)
    let isoInterpret = DecodeOptions(charset: .isoLatin1, interpretNumericEntities: true)
    let utfInterpret = DecodeOptions(charset: .utf8, interpretNumericEntities: true)

    var r = try Qs.decode("foo=\(urlEncodedNumSmiley)", options: isoInterpret)
    #expect(r["foo"] as? String == "☺")

    r = try Qs.decode("foo=\(urlEncodedNumSmiley)", options: iso)
    #expect(r["foo"] as? String == "&#9786;")

    r = try Qs.decode("foo=\(urlEncodedNumSmiley)", options: utfInterpret)
    #expect(r["foo"] as? String == "&#9786;")
  }

  // MARK: - key/value decoder lowercasing

  @Test("parse: allow decoding keys and values")
  func parse_keyValueDecoder() throws {
    let dec: ScalarDecoder = { s, _, _ in s?.lowercased() }
    let opt = DecodeOptions(decoder: dec)

    let r = try Qs.decode("KeY=vAlUe", options: opt)
    #expect(r["key"] as? String == "value")
  }

  // MARK: - proof of concept

  @Test("parse: proof of concept")
  func parse_poc() throws {
    let r = try Qs.decode("filters[name][:eq]=John&filters[age][:ge]=18&filters[age][:le]=60")
    let filters = r["filters"] as? [String: Any]
    let name = filters?["name"] as? [String: Any]
    let age = filters?["age"] as? [String: Any]
    #expect(name?[":eq"] as? String == "John")
    #expect(age?[":ge"] as? String == "18")
    #expect(age?[":le"] as? String == "60")
  }

  // MARK: - Empty test cases

  @Test("decode: parses empty keys (skips empty-string keys)")
  func decode_parses_empty_keys_parametrized() throws {
    for (i, element) in emptyTestCases().enumerated() {
      let label = (element["input"] as? String) ?? "case \(i)"
      let input = element["input"] as! String
      let expected = element["noEmptyKeys"] as! [String: Any]

      // Decode
      let decodedAny = try Qs.decode(input)
      let decoded = decodedAny

      // Deep compare via NSDictionary bridging
      let equal = NSDictionary(dictionary: decoded).isEqual(to: expected)
      #expect(
        equal,
        "mismatch\nENCODED: \(label)\nDECODED: \(decoded)\nEXPECTED: \(expected)"
      )
    }
  }

  // MARK: - Only objectify top-level list*fragments to {"0":..., "1":...}

  @Test("decode: '&' (or trailing &) does not create a 'nil' key")
  func decode_does_not_create_nil_key() throws {
    let r1 = try Qs.decode("&")
    #expect(r1.isEmpty)

    let r2 = try Qs.decode("_r=1&")
    #expect(r2.keys.sorted() == ["_r"])
    #expect(r2["_r"] as? String == "1")
  }

  @Test("decode: bracketed numeric top-level keys become string indices")
  func decode_bracketed_numeric_top_level_to_string_indices() throws {
    let r1 = try Qs.decode("[0]=a&[1]=b")
    #expect(NSDictionary(dictionary: r1).isEqual(to: ["0": "a", "1": "b"]))

    let r2 = try Qs.decode("%5B0%5D=a&%5B1%5D=b")
    #expect(NSDictionary(dictionary: r2).isEqual(to: ["0": "a", "1": "b"]))
  }
}
