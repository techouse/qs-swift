@import XCTest;
@import QsObjC;

#import "ObjCE2ETests-Swift.h" // for SPMOrdered helpers
#define OD(KS, VS) [SPMOrdered dictWithKeys:(KS) values:(VS)]

@interface ObjCBridgeExtrasTests : XCTestCase
@end

#pragma mark - Stage E COMMA memo fixture

// A custom NSString whose -length appends a date to a 20-item sibling array once. A Swift
// `is String` test on it reads -length, so the encoder must not reuse a memoised walk of the
// sibling after this string has been classified.
static NSMutableArray* QsStageETarget;
static NSUInteger QsStageELengthCalls;

@interface QsStageELengthHookString : NSString
@end

@implementation QsStageELengthHookString
- (NSUInteger)length {
  QsStageELengthCalls += 1;
  if (QsStageETarget.count == 20) {
    [QsStageETarget addObject:[NSDate dateWithTimeIntervalSince1970:0]];
  }
  return 1;
}
- (unichar)characterAtIndex:(NSUInteger)index {
  return 'x';
}
@end

@implementation ObjCBridgeExtrasTests

#pragma mark - Helpers

- (QsEncodeOptions*)optsNoEncode {
  QsEncodeOptions* o = [[QsEncodeOptions alloc] init];
  o.encode = NO;
  return o;
}

#pragma mark - 1) Cycles surface as NSError

- (void)test_encode_cycle_returnsNSError {
  NSMutableDictionary* m = [NSMutableDictionary dictionary];
  m[@"self"] = m; // cycle

  NSError* err = nil;
  NSString* s = [Qs encode:m options:nil error:&err];

  XCTAssertNil(s);
  XCTAssertNotNil(err);
  XCTAssertEqualObjects(err.domain, QsEncodeErrorInfo.domain);
  XCTAssertEqual(err.code, QsEncodeErrorCodeCyclicObject);
}

- (void)test_encode_depth_exceeded_reports_max_depth {
  QsEncodeOptions* options = [[QsEncodeOptions alloc] init];
  options.depth = 0;
  NSError* error = nil;
  NSString* encoded = [Qs encode:@{ @"a" : @ { @"b" : @"c" } } options:options error:&error];

  XCTAssertNil(encoded);
  XCTAssertNotNil(error);
  XCTAssertEqualObjects(error.domain, QsEncodeErrorInfo.domain);
  XCTAssertEqual(error.code, QsEncodeErrorCodeDepthExceeded);
  NSNumber* maxDepth = [QsEncodeError maxDepthFrom:error];
  XCTAssertNotNil(maxDepth);
  XCTAssertEqual(maxDepth.integerValue, 0);

  options.depth = -1;
  error = nil;
  encoded = [Qs encode:@{ @"a" : @"b" } options:options error:&error];

  XCTAssertNil(encoded);
  XCTAssertNotNil(error);
  XCTAssertEqualObjects(error.domain, QsEncodeErrorInfo.domain);
  XCTAssertEqual(error.code, QsEncodeErrorCodeDepthExceeded);
  maxDepth = [QsEncodeError maxDepthFrom:error];
  XCTAssertNotNil(maxDepth);
  XCTAssertEqual(maxDepth.integerValue, -1);

  NSError* withoutMetadata = [NSError errorWithDomain:QsEncodeErrorInfo.domain
                                                 code:QsEncodeErrorCodeDepthExceeded
                                             userInfo:@{ }];
  XCTAssertNil([QsEncodeError maxDepthFrom:withoutMetadata]);
}

#pragma mark - 2) Custom value encoder block is invoked (values only)

- (void)test_valueEncoderBlock_is_called_for_values_only {
  QsEncodeOptions* o = [[QsEncodeOptions alloc] init];
  o.encode = YES; // normal percent-encoding
  o.encodeValuesOnly = YES; // do NOT touch keys with the block
  o.valueEncoderBlock = ^NSString* _Nonnull(id value, NSNumber* charsetNum, NSNumber* formatNum) {
    // Make it obvious it ran:
    return @"VV";
  };

  NSString* got = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ @"b" ]) options:o];
  XCTAssertEqualObjects(got, @"a=VV");
}

- (void)test_valueEncoderBlock_receives_the_selected_format_code {
  NSArray<NSNumber*>* formats = @[ @(QsFormatRfc3986), @(QsFormatRfc1738), @(QsFormatWhatwg) ];
  for (NSNumber* format in formats) {
    QsEncodeOptions* o = [[QsEncodeOptions alloc] init];
    o.format = (QsFormat)format.integerValue;
    NSMutableArray<NSNumber*>* seen = [NSMutableArray array];
    o.valueEncoderBlock = ^NSString* _Nonnull(id value, NSNumber* charsetNum, NSNumber* formatNum) {
      [seen addObject:formatNum ?: (NSNumber*)@(-1)];
      return [NSString stringWithFormat:@"%@", value ?: @""];
    };

    NSString* got = [QsObjCTestHelpers encode:OD(@[ @"k" ], @[ @"v" ]) options:o];
    XCTAssertEqualObjects(got, @"k=v");
    XCTAssertEqual(seen.count, 2u); // the key, then the value
    for (NSNumber* code in seen) {
      XCTAssertEqualObjects(code, format, @"format %@", format);
    }
  }
}

#pragma mark - 3) Date serializer bridges through

- (void)test_dateSerializer_is_used {
  NSDate* epoch = [NSDate dateWithTimeIntervalSince1970:0];

  QsEncodeOptions* o = [[QsEncodeOptions alloc] init];
  o.dateSerializerBlock = ^NSString* _Nonnull(NSDate* _Nonnull date) {
    // return a plain string; the core will encode if needed
    return @"epoch";
  };

  NSString* got = [QsObjCTestHelpers encode:OD(@[ @"when" ], @[ epoch ]) options:o];
  XCTAssertEqualObjects(got, @"when=epoch");
}

#pragma mark - 4) Sort comparator controls top-level order

- (void)test_sortComparator_controls_key_order {
  QsEncodeOptions* o = [self optsNoEncode];
  o.sortComparatorBlock = ^NSInteger(id a, id b) {
      NSString* sa = [NSString stringWithFormat:@"%@", a ?: @""];
      NSString* sb = [NSString stringWithFormat:@"%@", b ?: @""];
      NSComparisonResult primary = [sa caseInsensitiveCompare:sb];
      if (primary != NSOrderedSame)
        return -primary; // reverse
      NSComparisonResult tie = [sa compare:sb];
      return (tie == NSOrderedAscending) ? -1 : (tie == NSOrderedSame ? 0 : 1);
  };

  NSString* got = [QsObjCTestHelpers encode:[SPMOrdered dictWithKeys:@[ @"a", @"b", @"c" ] values:@[ @"1", @"2", @"3" ]]
                                    options:o];
  XCTAssertEqualObjects(got, @"c=3&b=2&a=1");
}

#pragma mark - 5) Function filter can drop a key via Undefined

- (void)test_functionFilter_drops_key_withUndefined {
  QsFunctionFilter* ff = [[QsFunctionFilter alloc] init:^id _Nullable(NSString* key, id value) {
      if ([key isEqualToString:@"secret"])
        return [QsUndefined new]; // omit it
      return value;
  }];

  QsEncodeOptions* o = [self optsNoEncode];
  o.filter = [QsFilter function:ff];

  NSString* got = [QsObjCTestHelpers encode:[SPMOrdered dictWithKeys:@[ @"ok", @"secret" ] values:@[ @"1", @"2" ]]
                                    options:o];
  XCTAssertEqualObjects(got, @"ok=1");
}

#pragma mark - 6) Regex delimiter on decode

- (void)test_decode_with_regex_delimiter {
  QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
  d.delimiter = QsDelimiter.commaOrSemicolon; // /\s*[,;]\s*/
  NSError* err = nil;

  NSDictionary* map = [Qs decode:@"a=1; b=2, c=3" options:d error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(map[@"a"], @"1");
  XCTAssertEqualObjects(map[@"b"], @"2");
  XCTAssertEqualObjects(map[@"c"], @"3");
}

#pragma mark - 7) Decode duplicates policy (combine/first/last)

- (void)test_decode_duplicates_policy {
  NSString* q = @"a=1&a=2";

  // combine → array
  QsDecodeOptions* d1 = [[QsDecodeOptions alloc] init];
  d1.duplicates = QsDuplicatesCombine;
  NSError* err = nil;
  NSDictionary* m1 = [Qs decode:q options:d1 error:&err];
  XCTAssertNil(err);
  id v1 = m1[@"a"];
  XCTAssertTrue([v1 isKindOfClass:[NSArray class]]);
  NSArray* arr = (NSArray*)v1;
  XCTAssertEqual(arr.count, 2u);
  XCTAssertEqualObjects(arr[0], @"1");
  XCTAssertEqualObjects(arr[1], @"2");

  // first → "1"
  QsDecodeOptions* d2 = [[QsDecodeOptions alloc] init];
  d2.duplicates = QsDuplicatesFirst;
  NSDictionary* m2 = [Qs decode:q options:d2 error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(m2[@"a"], @"1");

  // last → "2"
  QsDecodeOptions* d3 = [[QsDecodeOptions alloc] init];
  d3.duplicates = QsDuplicatesLast;
  NSDictionary* m3 = [Qs decode:q options:d3 error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(m3[@"a"], @"2");
}

- (void)test_decode_dot_options_keep_the_bridge_contract {
  // Unlike Swift's optional allowDots, this BOOL defaults to NO. Either flag enables dots.
  QsDecodeOptions* options = [QsDecodeOptions new];
  options.allowDots = NO;
  options.decodeDotInKeys = YES;
  NSError* error = nil;
  NSDictionary* result = [Qs decode:@"a%252eb.c=x" options:options error:&error];
  XCTAssertNil(error);
  XCTAssertEqualObjects(result, (@{ @"a.b" : @ { @"c" : @"x" } }));
  XCTAssertEqual(QsDecodeErrorCodeDecodeDotInKeysRequiresAllowDots, 6);
}

- (void)test_decode_qs_6_17_entities_and_overflow {
  QsDecodeOptions* options = [QsDecodeOptions new];
  options.charset = NSISOLatin1StringEncoding;
  options.comma = YES;
  options.interpretNumericEntities = YES;
  NSError* error = nil;
  NSDictionary* result = [Qs decode:@"a[]=%26%2355357%3B%26%2356832%3B,%26%231114112%3B" options:options error:&error];
  XCTAssertNil(error);
  XCTAssertEqualObjects(result[@"a"], (@[ @[ @"😀", @"�" ] ]));
  options.listLimit = 2;
  result = [Qs decode:@"a[1]=x&a[]=A&a[]=B&a[]=C" options:options error:&error];
  XCTAssertNil(error);
  XCTAssertEqualObjects(result[@"a"], (@{ @"0" : @"A", @"1" : @"x", @"2" : @"B", @"3" : @"C" }));
}

- (void)test_decode_root_bracket_numeric_key_collisions_match_node {
  NSError* error = nil;
  NSDictionary* merged = [Qs decode:@"[]=a&[]=b&1=c" options:nil error:&error];
  XCTAssertNil(error);
  XCTAssertEqualObjects(merged, (@{ @"0" : @"a", @"1" : @[ @"c", @"b" ] }));

  QsDecodeOptions* legacy = [QsDecodeOptions new];
  legacy.strictMerge = NO;
  NSDictionary* structOrder = [Qs decode:@"[][x]=1&0=y" options:legacy error:&error];
  XCTAssertNil(error);
  XCTAssertEqualObjects(structOrder, (@{ @"0" : @[ @"y", @ { @"x" : @"1" } ] }));
}

- (void)test_decode_qs_6_15_3_cumulative_list_limits {
  QsDecodeOptions* strict = [[QsDecodeOptions alloc] init];
  strict.comma = YES;
  strict.listLimit = 3;
  strict.throwOnLimitExceeded = YES;

  NSError* err = nil;
  NSDictionary* failed = [Qs decode:@"a=1,2&a=3,4" options:strict error:&err];
  XCTAssertNil(failed);
  XCTAssertNotNil(err);
  XCTAssertEqualObjects(err.domain, QsDecodeErrorInfo.domain);
  XCTAssertEqual(err.code, QsDecodeErrorCodeListLimitExceeded);

  QsDecodeOptions* soft = [[QsDecodeOptions alloc] init];
  soft.comma = YES;
  soft.listLimit = 3;
  err = nil;
  NSDictionary* overflowed = [Qs decode:@"a=1,2&a=3,4" options:soft error:&err];
  XCTAssertNil(err);
  NSDictionary* overflow = overflowed[@"a"];
  XCTAssertEqualObjects(overflow[@"0"], @"1");
  XCTAssertEqualObjects(overflow[@"3"], @"4");

  QsDecodeOptions* bracketed = [[QsDecodeOptions alloc] init];
  bracketed.comma = YES;
  bracketed.listLimit = 1;
  bracketed.throwOnLimitExceeded = YES;
  err = nil;
  NSDictionary* oversized = [Qs decode:@"a[]=1,2,3,4" options:bracketed error:&err];
  XCTAssertNil(oversized);
  XCTAssertNotNil(err);
  XCTAssertEqualObjects(err.domain, QsDecodeErrorInfo.domain);
  XCTAssertEqual(err.code, QsDecodeErrorCodeListLimitExceeded);

  bracketed.listLimit = 4;
  err = nil;
  NSDictionary* nested = [Qs decode:@"a[]=1,2,3,4" options:bracketed error:&err];
  XCTAssertNil(err);
  NSArray* outer = nested[@"a"];
  XCTAssertEqual(outer.count, 1u);
  XCTAssertEqualObjects(outer[0], (@[ @"1", @"2", @"3", @"4" ]));

  bracketed.listLimit = 1;
  bracketed.throwOnLimitExceeded = NO;
  err = nil;
  nested = [Qs decode:@"a[]=1,2,3,4" options:bracketed error:&err];
  XCTAssertNil(err);
  outer = nested[@"a"];
  XCTAssertEqual(outer.count, 1u);
  XCTAssertEqualObjects(outer[0], (@[ @"1", @"2", @"3", @"4" ]));
}

#pragma mark - 8) RFC1738 uses + for spaces when encoding

- (void)test_encode_rfc1738_space_plus {
  QsEncodeOptions* o = [self optsNoEncode];
  o.encode = YES; // allow percent-encoding
  o.format = QsFormatRfc1738; // space → "+"
  NSString* got = [QsObjCTestHelpers encode:OD(@[ @"q" ], @[ @"a b" ]) options:o];
  XCTAssertEqualObjects(got, @"q=a+b");
}

- (void)test_encode_whatwg_format {
  QsEncodeOptions* o = [self optsNoEncode];
  o.encode = YES;
  o.format = QsFormatWhatwg; // like URLSearchParams: space → "+", "*" kept, "~()" encoded
  NSString* got = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ @"b c~*()" ]) options:o];
  XCTAssertEqualObjects(got, @"a=b+c%7E*%28%29");
}

#pragma mark - 9) Comma list format round-trip flag

- (void)test_encode_comma_list_roundtrip_flag {
  QsEncodeOptions* o = [self optsNoEncode];
  o.listFormat = @(QsListFormatComma);

  // roundTrip = YES → single-item lists get [] to re-inflate to array
  o.commaRoundTrip = YES;
  NSString* got = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ @[ @"x" ] ]) options:o];
  XCTAssertEqualObjects(got, @"a[]=x");

  // roundTrip = NO → single-item array encoded as scalar
  o.commaRoundTrip = NO;
  got = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ @[ @"x" ] ]) options:o];
  XCTAssertEqualObjects(got, @"a=x");
}

- (void)test_encode_comma_list_compact_nulls {
  QsEncodeOptions* o = [self optsNoEncode];
  o.listFormat = @(QsListFormatComma);

  NSArray* payload = @[ @"one", [NSNull null], @"two" ];
  NSString* baseline = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ payload ]) options:o];
  XCTAssertEqualObjects(baseline, @"a=one,,two");

  o.commaCompactNulls = YES;
  NSString* compact = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ payload ]) options:o];
  XCTAssertEqualObjects(compact, @"a=one,two");
}

- (void)test_encode_comma_list_encodes_each_element {
  QsEncodeOptions* o = [QsEncodeOptions new];
  o.listFormat = @(QsListFormatComma);

  // Each element is encoded on its own and joined with a literal comma (qs 6.17.2).
  NSArray* flat = @[ @"c,d", @"e f" ];
  NSString* got = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ flat ]) options:o];
  XCTAssertEqualObjects(got, @"a=c%2Cd,e%20f");

  NSArray* nested = @[ @[ @"x", @"y" ], @"z" ];
  got = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ nested ]) options:o];
  XCTAssertEqualObjects(got, @"a=x%2Cy,z");
}

#pragma mark - 10) allowDots vs encodeDotInKeys

- (void)test_allowDots_vs_encodeDotInKeys {
  QsEncodeOptions* o = [self optsNoEncode];
  o.allowDots = NO;
  o.encodeDotInKeys = NO;

  // Use nested input so the encoder chooses between bracket vs dot notation.
  id nested = OD(@[ @"a" ], @[ OD(@[ @"b" ], @[ @"1" ]) ]);

  NSString* got = [QsObjCTestHelpers encode:nested options:o];
  XCTAssertEqualObjects(got, @"a[b]=1");

  o.allowDots = YES; // use dot notation for nested paths
  got = [QsObjCTestHelpers encode:nested options:o];
  XCTAssertEqualObjects(got, @"a.b=1");
}

#pragma mark - 11) Async wrappers queue behavior and error paths

- (void)test_encode_async_on_main_queue {
  XCTestExpectation* exp = [self expectationWithDescription:@"encode-async-main"];
  QsEncodeOptions* o = [self optsNoEncode];
  [Qs encodeAsyncOnMain:OD(@[ @"a" ], @[ @"b" ])
                options:o
             completion:^(NSString* _Nullable s, NSError* _Nullable err) {
                 XCTAssertTrue([NSThread isMainThread]);
                 XCTAssertNil(err);
                 XCTAssertEqualObjects(s, @"a=b");
                 [exp fulfill];
             }];
  [self waitForExpectations:@[ exp ]
                    timeout:2.0]; // macOS runners can be sluggish intermittently. A 2s timeout (like in other async
                                  // tests) is safer.
}

- (void)test_decode_async_on_main_queue {
  XCTestExpectation* exp = [self expectationWithDescription:@"decode-async-main"];
  [Qs decodeAsyncOnMain:@"a=b"
                options:nil
             completion:^(NSDictionary* _Nullable dict, NSError* _Nullable err) {
                 XCTAssertTrue([NSThread isMainThread]);
                 XCTAssertNil(err);
                 XCTAssertEqualObjects(dict[@"a"], @"b");
                 [exp fulfill];
             }];
  [self waitForExpectations:@[ exp ]
                    timeout:2.0]; // macOS runners can be sluggish intermittently. A 2s timeout (like in other async
                                  // tests) is safer.
}

- (void)test_decode_async_background_queue {
  XCTestExpectation* exp = [self expectationWithDescription:@"decode-async-background"];
  [Qs decodeAsync:@"a=b"
          options:nil
       completion:^(NSDictionary* _Nullable dict, NSError* _Nullable err) {
           XCTAssertFalse([NSThread isMainThread]);
           XCTAssertNil(err);
           XCTAssertEqualObjects(dict[@"a"], @"b");
           [exp fulfill];
       }];
  [self waitForExpectations:@[ exp ] timeout:2.0];
}

- (void)test_decode_async_on_main_invalid_input_returns_error {
  XCTestExpectation* exp = [self expectationWithDescription:@"decode-async-main-error"];
  [Qs decodeAsyncOnMain:@(1)
                options:nil
             completion:^(NSDictionary* _Nullable dict, NSError* _Nullable err) {
                 XCTAssertTrue([NSThread isMainThread]);
                 XCTAssertNil(dict);
                 XCTAssertNotNil(err);
                 XCTAssertEqualObjects(err.domain, QsDecodeErrorInfo.domain);
                 [exp fulfill];
             }];
  [self waitForExpectations:@[ exp ] timeout:2.0];
}

- (void)test_decode_async_invalid_input_returns_error_off_main {
  XCTestExpectation* exp = [self expectationWithDescription:@"decode-async-background-error"];
  [Qs decodeAsync:@(1)
          options:nil
       completion:^(NSDictionary* _Nullable dict, NSError* _Nullable err) {
           XCTAssertFalse([NSThread isMainThread]);
           XCTAssertNil(dict);
           XCTAssertNotNil(err);
           XCTAssertEqualObjects(err.domain, QsDecodeErrorInfo.domain);
           [exp fulfill];
       }];
  [self waitForExpectations:@[ exp ] timeout:2.0];
}

#pragma mark - 12) Charset sentinel is present when requested

- (void)test_encode_includes_charset_sentinel_when_enabled {
  QsEncodeOptions* o = [self optsNoEncode];
  o.charsetSentinel = YES;
  o.encode = YES; // ensure sentinel token is encoded
  NSString* got = [QsObjCTestHelpers encode:OD(@[ @"a" ], @[ @"b" ]) options:o];
  // We don't assume position; just ensure the known token is present
  XCTAssertTrue([got containsString:@"utf8=%E2%9C%93"]);
}

#pragma mark - 13) skipNulls & Undefined omit keys

- (void)test_encode_skips_nulls_and_undefined {
  // NSNull + skipNulls
  QsEncodeOptions* o1 = [self optsNoEncode];
  o1.skipNulls = YES;
  NSString* got1 = [QsObjCTestHelpers encode:OD((@[ @"a", @"b" ]), (@[ [NSNull null], @"x" ])) options:o1];
  XCTAssertEqualObjects(got1, @"b=x");

  // Direct Undefined sentinel value
  QsEncodeOptions* o2 = [self optsNoEncode];
  NSString* got2 = [QsObjCTestHelpers encode:OD((@[ @"a", @"b" ]), (@[ [QsUndefined new], @"x" ])) options:o2];
  XCTAssertEqualObjects(got2, @"b=x");
}

#pragma mark - 14) Decode depth limit surfaces error when strict & throwing

- (void)test_decode_depth_exceeded_throws_when_strict {
  QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
  d.depth = 1; // allow one level; we'll exceed with two below
  d.strictDepth = YES; // enforce exact depth
  d.throwOnLimitExceeded = YES;

  NSError* err = nil;
  NSDictionary* map = [Qs decode:@"a[b][c]=1" options:d error:&err];
  XCTAssertNil(map);
  XCTAssertNotNil(err);
  XCTAssertEqualObjects(err.domain, QsDecodeErrorInfo.domain);
  XCTAssertEqual(err.code, QsDecodeErrorCodeDepthExceeded);
}

#pragma mark - 15) valueEncoderBlock can encode keys when encodeValuesOnly = NO

- (void)test_valueEncoderBlock_encodes_keys_when_allowed {
  QsEncodeOptions* o = [self optsNoEncode];
  o.encode = YES;
  o.encodeValuesOnly = NO; // allow block for keys too
  o.valueEncoderBlock = ^NSString* _Nonnull(id value, NSNumber* charsetNum, NSNumber* formatNum) {
    return @"V"; // obvious marker
  };
  NSString* got = [QsObjCTestHelpers encode:OD(@[ @"A" ], @[ @"b" ]) options:o];
  XCTAssertEqualObjects(got, @"V=V");
}

// MARK: - 16) Decode: scalar decoder block is invoked for KEY and VALUE

- (void)test_decode_scalarDecoderBlock_invoked_for_key_and_value {
  QsDecodeOptions* d = [[QsDecodeOptions alloc] init];

  __block BOOL sawKey = NO;
  __block BOOL sawValue = NO;

  d.decoderBlock
      = ^id _Nullable(NSString* _Nullable token, NSNumber* _Nullable charsetNum, NSNumber* _Nullable kindNum) {
    QsDecodeKind kind = (QsDecodeKind)kindNum.integerValue; // enum-backed
    if (kind == 0) {
      sawKey = YES;
      return [NSString stringWithFormat:@"K:%@", token ?: @"<nil>"];
    } else { // QsDecodeKindValue
      sawValue = YES;
      return [NSString stringWithFormat:@"V:%@", token ?: @"<nil>"];
    }
  };

  NSError* err = nil;
  // Mix a top-level key with an indexed key to ensure we see both KEY and VALUE paths
  NSDictionary* m = [Qs decode:@"a%2Eb=c&a[b]=d" options:d error:&err];
  XCTAssertNil(err);

  // Custom decoder echoes keys/values with a prefix; verify both were used.
  // For the dotted key, allowDots defaults to NO so no splitting occurs.
  XCTAssertEqualObjects(m[@"K:a%2Eb"], @"V:c");
  // For the bracketed key, the key is decoded *before* splitting, so "K:a[b]"
  // becomes parent "K:a" with child "b".
  id Ka = m[@"K:a"];
  XCTAssertTrue([Ka isKindOfClass:[NSDictionary class]]);
  XCTAssertEqualObjects(((NSDictionary*)Ka)[@"b"], @"V:d");
  XCTAssertTrue(sawKey);
  XCTAssertTrue(sawValue);
}

#pragma mark - 17) Decode: decoder wins over legacyDecoder when both provided

- (void)test_decode_decoderBlock_wins_over_legacyDecoderBlock {
  QsDecodeOptions* d = [[QsDecodeOptions alloc] init];

  d.legacyDecoderBlock = ^id _Nullable(NSString* _Nullable v, NSNumber* _Nullable cs) {
    return [NSString stringWithFormat:@"L:%@", v ?: @"null"]; // should be ignored
  };
  d.decoderBlock = ^id _Nullable(NSString* _Nullable v, NSNumber* _Nullable cs, NSNumber* _Nullable kind) {
    return [NSString stringWithFormat:@"K:%@", v ?: @"null"]; // should win
  };

  NSError* err = nil;
  NSDictionary* r = [Qs decode:@"x=y" options:d error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(r[@"K:x"], @"K:y");
}

#pragma mark - 18) Decode: depth=0 normalizes dots without bracket splitting

- (void)test_decode_depth_zero_normalizes_dots_without_bracket_splitting {
  QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
  d.allowDots = YES;
  d.depth = 0; // normalize dots, but never split bracket syntax

  NSError* err = nil;
  NSDictionary* m = [Qs decode:@"a.b=c" options:d error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(m[@"a[b]"], @"c");
}

#pragma mark - 19) Decode: top-level dot guardrails (leading/trailing/double)

- (void)test_decode_top_level_dot_guardrails {
  NSError* err = nil;

  // Leading dot: ".a" → { "a": "x" }
  {
    QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
    d.allowDots = YES;
    d.decodeDotInKeys = NO;
    NSDictionary* m = [Qs decode:@".a=x" options:d error:&err];
    XCTAssertNil(err);
    XCTAssertEqualObjects(m[@"a"], @"x");
  }

  // Trailing dot: "a." remains literal
  {
    QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
    d.allowDots = YES;
    d.decodeDotInKeys = NO;
    NSDictionary* m = [Qs decode:@"a.=x" options:d error:&err];
    XCTAssertNil(err);
    XCTAssertEqualObjects(m[@"a."], @"x");
  }

  // Double dots: first dot is literal on the parent; second splits
  {
    QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
    d.allowDots = YES;
    d.decodeDotInKeys = NO;
    NSDictionary* m = [Qs decode:@"a..b=x" options:d error:&err];
    XCTAssertNil(err);
    id parent = m[@"a."];
    XCTAssertTrue([parent isKindOfClass:[NSDictionary class]]);
    XCTAssertEqualObjects(((NSDictionary*)parent)[@"b"], @"x");
  }
}

#pragma mark - 20) Decode: encoded dot behavior at top level & inside brackets

- (void)test_decode_encoded_dot_behavior_top_level_and_brackets {
  NSError* err = nil;

  // Top-level, allowDots=false, decodeDotInKeys=false → no split; %2E → '.'
  {
    QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
    d.allowDots = NO;
    d.decodeDotInKeys = NO;
    NSDictionary* m = [Qs decode:@"a%2Eb=c" options:d error:&err];
    XCTAssertNil(err);
    XCTAssertEqualObjects(m[@"a.b"], @"c");
  }

  // Top-level, allowDots=true, decodeDotInKeys=true → split
  {
    QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
    d.allowDots = YES;
    d.decodeDotInKeys = YES;
    NSDictionary* m = [Qs decode:@"a%2Eb=c" options:d error:&err];
    XCTAssertNil(err);
    id a = m[@"a"];
    XCTAssertTrue([a isKindOfClass:[NSDictionary class]]);
    XCTAssertEqualObjects(((NSDictionary*)a)[@"b"], @"c");
  }

  // Top-level, allowDots=true, decodeDotInKeys=false → also splits
  {
    QsDecodeOptions* d = [[QsDecodeOptions alloc] init];
    d.allowDots = YES;
    d.decodeDotInKeys = NO;
    NSDictionary* m = [Qs decode:@"a%2Eb=c" options:d error:&err];
    XCTAssertNil(err);
    id a = m[@"a"];
    XCTAssertTrue([a isKindOfClass:[NSDictionary class]]);
    XCTAssertEqualObjects(((NSDictionary*)a)[@"b"], @"c");
  }

  // Bracket segment: percent-decoding yields '.' regardless of decodeDotInKeys
  {
    QsDecodeOptions* d1 = [[QsDecodeOptions alloc] init];
    d1.allowDots = YES;
    d1.decodeDotInKeys = NO;
    NSDictionary* m1 = [Qs decode:@"a[%2E]=x" options:d1 error:&err];
    XCTAssertNil(err);
    XCTAssertEqualObjects(((NSDictionary*)m1[@"a"])[@"."], @"x");

    QsDecodeOptions* d2 = [[QsDecodeOptions alloc] init];
    d2.allowDots = YES;
    d2.decodeDotInKeys = YES;
    NSDictionary* m2 = [Qs decode:@"a[%2e]=x" options:d2 error:&err];
    XCTAssertNil(err);
    XCTAssertEqualObjects(((NSDictionary*)m2[@"a"])[@"."], @"x");
  }
}

#pragma mark - 21) Decode: value tokens percent-decode %2E → "."

- (void)test_decode_value_token_decodes_percent_dot {
  NSError* err = nil;
  NSDictionary* m = [Qs decode:@"x=%2E" options:nil error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(m[@"x"], @".");
}

#pragma mark - 22) Encode: very deep nested maps do not crash

- (void)test_encode_very_deep_nested_maps_does_not_crash {
  NSUInteger depth = 1000;

  id leaf = @{ @"v" : @"x" };
  for (NSUInteger i = 0; i < depth; i++) {
    leaf = @{ @"p" : leaf };
  }

  NSDictionary* payload = @{ @"root" : leaf };
  NSError* err = nil;
  NSString* encoded = [Qs encode:payload options:nil error:&err];

  XCTAssertNil(err);
  XCTAssertNotNil(encoded);
  XCTAssertTrue([encoded hasPrefix:@"root"]);
  XCTAssertTrue([encoded hasSuffix:@"=x"]);
}

#pragma mark - 23) Decode: plain and [] spellings keep arrival order (upstream 0ca5fa89, after 6.17.2)

- (void)test_decode_plain_and_bracket_spellings_keep_arrival_order {
  NSError* err = nil;
  NSDictionary* m1 = [Qs decode:@"a=1&a[]=2&a=3" options:nil error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(m1[@"a"], (@[ @"1", @"2", @"3" ]));

  NSDictionary* m2 = [Qs decode:@"5[]=x&b=1&5=y" options:nil error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(m2[@"5"], (@[ @"x", @"y" ]));
  XCTAssertEqualObjects(m2[@"b"], @"1");

  NSDictionary* m3 = [Qs decode:@"__proto__[]=x&__proto__=y&__proto__[]=z" options:nil error:&err];
  XCTAssertNil(err);
  XCTAssertEqualObjects(m3[@"__proto__"], (@[ @"x", @"y", @"z" ]));
}

#pragma mark - 16) Stage E COMMA memo: a bridged scalar mutating a memoised sibling

- (void)test_comma_memo_custom_string_bridge_mutating_sibling_is_observed {
  NSMutableArray* sibling = [NSMutableArray array];
  for (NSUInteger i = 0; i < 20; i++)
    [sibling addObject:@"x"];
  NSMutableArray* other = [NSMutableArray array];
  for (NSUInteger i = 0; i < 20; i++)
    [other addObject:@"x"];
  QsStageETarget = sibling;
  QsStageELengthCalls = 0;
  [other addObject:[QsStageELengthHookString new]];

  NSString* trace = [QsStageECommaProbe encodeTrace:@[ sibling, other, sibling, other ] sibling:sibling];
  QsStageETarget = nil;

  // Reference (476d2b8f) behaviour: the sibling is rebuilt after the string appended a date.
  XCTAssertEqualObjects(trace, @"a=S,A,R,A | S,A,R,A | calls=1");
  XCTAssertEqual(sibling.count, (NSUInteger)21);
  XCTAssertTrue(QsStageELengthCalls > 0);
}

- (void)test_comma_memo_objc_string_literals_are_reused {
  // Not an array literal: the compiler turns one that holds only constants into a constant array,
  // which is walked each time.
  id node = [NSArray arrayWithObjects:@"x", @"caf\u00e9", @YES, nil];
  // Walked anew at each occurrence, this takes about 2^24 steps (far more than ten seconds).
  for (NSUInteger i = 0; i < 24; i++)
    node = @[ node, node ];
  NSDate* start = [NSDate date];
  NSString* trace = [QsStageECommaProbe encodeTrace:@[ node, node ] sibling:[NSMutableArray array]];
  XCTAssertEqualObjects(trace, @"a=A,A | A,A | calls=0");
  XCTAssertLessThan(-start.timeIntervalSinceNow, 5.0);
}

@end
