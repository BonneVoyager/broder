#import "extension_patterns.h"

static const NSUInteger BRMaxPatterns=2048;
static const NSUInteger BRMaxPatternBytes=1024;
static NSError *BRPatternError(NSString *message, NSError *underlying) {
    NSMutableDictionary *info=[@{NSLocalizedDescriptionKey:message} mutableCopy];
    if (underlying) info[NSUnderlyingErrorKey]=underlying;
    return [NSError errorWithDomain:@"OrigamiExtensionPatterns" code:1 userInfo:info];
}
static BOOL BRPatternFail(NSError **error, NSString *message) {
    if (error) *error=BRPatternError(message,nil);
    return NO;
}
static BOOL BRPatternString(id value) {
    return [value isKindOfClass:NSString.class] && [value length]>0 &&
        [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=BRMaxPatternBytes &&
        [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound;
}
static NSArray<NSString *> *BRPatternStrings(id value, NSError **error) {
    if (!value) return @[];
    if (![value isKindOfClass:NSArray.class] || [value count]>BRMaxPatterns) {
        BRPatternFail(error,@"Invalid or oversized extension pattern list."); return nil;
    }
    for (id item in value) if (!BRPatternString(item)) {
        BRPatternFail(error,@"Extension patterns must be bounded, nonempty strings without control characters."); return nil;
    }
    return value;
}

// This is the only pattern parser used for preparation and grant restoration.
// WebKit owns the grammar; Foundation canonicalizes the already-parsed host.
static WKWebExtensionMatchPattern *BRPattern(NSString *string, NSError **error) {
    NSCAssert(NSThread.isMainThread,@"WebKit match patterns are main-thread only");
    NSError *cause=nil;
    WKWebExtensionMatchPattern *parsed=[[WKWebExtensionMatchPattern alloc] initWithString:string error:&cause];
    if (!parsed) {
        if (error) *error=BRPatternError(@"Invalid extension URL match pattern.",cause);
        return nil;
    }
    if (parsed.matchesAllURLs || !parsed.host.length || [parsed.host isEqual:@"*"]) return parsed;
    BOOL wildcard=[parsed.host hasPrefix:@"*."];
    NSString *host=wildcard ? [parsed.host substringFromIndex:2] : parsed.host;
    // Encoded authority characters must never acquire a different meaning when
    // canonicalized. Percent escapes in the path remain literal match syntax.
    if ([host containsString:@"%"] || [host containsString:@"\\"]) {
        BRPatternFail(error,@"Encoded or escaped extension pattern hosts are not allowed."); return nil;
    }
    NSURL *url=[NSURL URLWithString:[@"https://" stringByAppendingString:host]];
    if (!url || url.user || url.password || url.port || url.query || url.fragment || url.path.length) {
        BRPatternFail(error,@"Extension pattern host cannot contain URL credentials, ports or delimiters."); return nil;
    }
    host=url.host.lowercaseString;
    if (!host.length) { BRPatternFail(error,@"Invalid extension pattern host."); return nil; }
    if ([host containsString:@":"] && ![host hasPrefix:@"["]) host=[NSString stringWithFormat:@"[%@]",host];
    if (wildcard) host=[@"*." stringByAppendingString:host];
    return [[WKWebExtensionMatchPattern alloc] initWithScheme:parsed.scheme host:host path:parsed.path error:error];
}

static NSArray<WKWebExtensionMatchPattern *> *BRPatterns(id input, BOOL allowExcluded, NSMutableArray<NSString *> *warnings, NSError **error) {
    NSArray *strings=BRPatternStrings(input,error);
    if (!strings) return nil;
    NSMutableOrderedSet<WKWebExtensionMatchPattern *> *patterns=[NSMutableOrderedSet new];
    for (NSString *string in strings) {
        WKWebExtensionMatchPattern *parsed=BRPattern(string,error);
        if (!parsed) return nil;
        NSArray<NSString *> *schemes=parsed.matchesAllURLs || [parsed.scheme isEqual:@"*"] ? @[@"http",@"https"] : @[parsed.scheme];
        for (NSString *scheme in schemes) {
            if (![@[@"http",@"https"] containsObject:scheme]) {
                if (!allowExcluded) { BRPatternFail(error,@"Reviewed extension grants must use HTTP or HTTPS."); return nil; }
                [warnings addObject:[NSString stringWithFormat:@"Host access to %@ is not granted by Origami.",string]];
                continue;
            }
            WKWebExtensionMatchPattern *grant=[[WKWebExtensionMatchPattern alloc] initWithScheme:scheme host:parsed.matchesAllURLs ? @"*" : parsed.host path:parsed.matchesAllURLs ? @"/*" : parsed.path error:error];
            if (!grant) return nil;
            [patterns addObject:grant];
            if (patterns.count>BRMaxPatterns) { BRPatternFail(error,@"Too many normalized extension patterns."); return nil; }
        }
    }
    return patterns.array;
}

@interface BRExtensionHostAccess ()
@property(readwrite, copy) NSArray<NSString *> *requested;
@property(readwrite, copy) NSArray<NSString *> *optional;
@property(readwrite, copy) NSArray<NSString *> *grants;
@property(readwrite, copy) NSArray<NSString *> *warnings;
- (instancetype)initValidated;
@end
@implementation BRExtensionHostAccess
- (instancetype)initValidated { return [super init]; }
@end

BRExtensionHostAccess *BRParseExtensionHostAccess(id manifest, NSError **error) {
    if (error) *error=nil;
    if (![manifest isKindOfClass:NSDictionary.class]) { BRPatternFail(error,@"Invalid extension manifest."); return nil; }
    NSArray *hosts=BRPatternStrings(manifest[@"host_permissions"],error);
    NSArray *optional=BRPatternStrings(manifest[@"optional_host_permissions"],error);
    NSArray *permissions=BRPatternStrings(manifest[@"permissions"],error);
    NSArray *optionalPermissions=BRPatternStrings(manifest[@"optional_permissions"],error);
    if (!hosts || !optional || !permissions || !optionalPermissions) return nil;
    NSMutableOrderedSet *requested=[NSMutableOrderedSet orderedSetWithArray:hosts];
    NSMutableOrderedSet *optionalPatterns=[NSMutableOrderedSet orderedSetWithArray:optional];
    for (NSString *value in permissions) if ([value containsString:@"://"] || [value isEqual:@"<all_urls>"]) [requested addObject:value];
    for (NSString *value in optionalPermissions) if ([value containsString:@"://"] || [value isEqual:@"<all_urls>"]) [optionalPatterns addObject:value];
    id scripts=manifest[@"content_scripts"] ?: @[];
    if (![scripts isKindOfClass:NSArray.class] || [scripts count]>256) { BRPatternFail(error,@"Invalid content script declarations."); return nil; }
    NSMutableOrderedSet *excluded=[NSMutableOrderedSet new];
    for (id script in scripts) {
        if (![script isKindOfClass:NSDictionary.class]) { BRPatternFail(error,@"Invalid content script declaration."); return nil; }
        NSArray *matches=BRPatternStrings(script[@"matches"],error);
        NSArray *excludes=BRPatternStrings(script[@"exclude_matches"],error);
        if (!matches || !excludes) return nil;
        if (!matches.count) { BRPatternFail(error,@"Content scripts require match patterns."); return nil; }
        [requested addObjectsFromArray:matches]; [excluded addObjectsFromArray:excludes];
    }
    __block BRExtensionHostAccess *result=nil;
    __block NSError *failure=nil;
    void (^parse)(void)=^{ @autoreleasepool {
        NSMutableArray *warnings=[NSMutableArray new];
        NSArray *grants=BRPatterns(requested.array,YES,warnings,&failure);
        if (!grants || !BRPatterns(optionalPatterns.array,YES,warnings,&failure) || !BRPatterns(excluded.array,YES,[NSMutableArray new],&failure)) return;
        result=[[BRExtensionHostAccess alloc] initValidated];
        result.requested=requested.array; result.optional=optionalPatterns.array;
        result.grants=[grants valueForKey:@"string"]; result.warnings=warnings;
    }};
    if (NSThread.isMainThread) parse(); else dispatch_sync(dispatch_get_main_queue(),parse);
    if (error) *error=failure;
    return result;
}

NSArray<WKWebExtensionMatchPattern *> *BRResolveExtensionHostGrants(id reviewed, BRExtensionHostAccess *manifestAccess, NSError **error) {
    NSCAssert(NSThread.isMainThread,@"Extension grants are main-thread only");
    if (error) *error=nil;
    if (!reviewed || !manifestAccess) { BRPatternFail(error,@"Missing reviewed extension host access."); return nil; }
    NSArray *patterns=BRPatterns(reviewed,NO,[NSMutableArray new],error);
    if (!patterns) return nil;
    NSSet *declared=[NSSet setWithArray:manifestAccess.grants];
    for (WKWebExtensionMatchPattern *pattern in patterns) if (![declared containsObject:pattern.string]) {
        BRPatternFail(error,@"Reviewed website access no longer matches the extension manifest. Reinstall the extension to review its permissions."); return nil;
    }
    return patterns;
}
