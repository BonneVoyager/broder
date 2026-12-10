#import "../../src/extension_package.h"
#import "../../src/extension_patterns.h"

static NSString *jsonLine(NSURL *directory, NSString *identifier, NSDictionary *metadata, NSError *error) {
    NSDictionary *result = error ? @{@"error":error.localizedDescription} : @{@"directory":directory.path ?: @"", @"id":identifier ?: @"", @"metadata":metadata ?: @{}};
    NSData *json = [NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:nil];
    return [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] ?: @"{}";
}

static int runCommand(NSArray<NSString *> *args, NSString **out) {
    if (args.count == 2 && ([args[0] isEqualToString:@"--patterns"] || [args[0] isEqualToString:@"--patterns-inline"])) {
        NSData *data = [args[0] isEqualToString:@"--patterns-inline"]
            ? [args[1] dataUsingEncoding:NSUTF8StringEncoding]
            : [NSData dataWithContentsOfFile:args[1]];
        NSDictionary *input = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        __block BRExtensionHostAccess *access = nil;
        __block NSError *error = nil;
        if ([input[@"background"] boolValue]) {
            __block BOOL done = NO;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                access = BRParseExtensionHostAccess(input[@"manifest"], &error);
                dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
            });
            NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
            while (!done && deadline.timeIntervalSinceNow > 0)
                [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.002]];
            if (!done) return 2;
        } else {
            access = BRParseExtensionHostAccess(input[@"manifest"], &error);
        }
        NSArray<WKWebExtensionMatchPattern *> *grants = access ? BRResolveExtensionHostGrants(input[@"reviewed"] ?: access.grants, access, &error) : nil;
        if (!grants) { *out = jsonLine(nil, nil, nil, error); return 1; }
        NSMutableArray *matches = [NSMutableArray new];
        for (NSString *string in input[@"urls"] ?: @[]) {
            BOOL matched = NO;
            NSURL *url = [NSURL URLWithString:string];
            for (WKWebExtensionMatchPattern *pattern in grants) matched |= [pattern matchesURL:url];
            [matches addObject:@(matched)];
        }
        *out = jsonLine(nil, nil, @{@"requested":access.requested, @"optional":access.optional, @"grants":access.grants, @"resolved":[grants valueForKey:@"string"], @"warnings":access.warnings, @"matches":matches}, nil);
        return 0;
    }
    if (args.count == 2 && [args[0] isEqualToString:@"--id"]) {
        NSString *identifier = BRChromeWebStoreID(args[1]);
        *out = identifier ?: @"";
        return identifier ? 0 : 1;
    }
    if (args.count == 2 && [args[0] isEqualToString:@"--download-url"]) {
        *out = @"";
        return BRPackageDownloadURLIsAllowedFixture([NSURL URLWithString:args[1]]) ? 0 : 1;
    }
    if (args.count == 4 && ([args[0] isEqualToString:@"--fixture"] || [args[0] isEqualToString:@"--publisher"])) {
        NSData *data = [NSData dataWithContentsOfFile:args[1]];
        NSString *identifier = args[2];
        NSURL *root = [NSURL fileURLWithPath:args[3] isDirectory:YES];
        NSURL *directory = nil;
        NSError *error = nil;
        NSDictionary *metadata = BRPrepareExtensionPackageFixture(data, identifier, root, [args[0] isEqualToString:@"--publisher"], &directory, &error);
        *out = jsonLine(directory, identifier, metadata, error);
        return error ? 1 : 0;
    }
    if (args.count == 3 && ([args[0] isEqualToString:@"--store"] || [args[0] isEqualToString:@"--cancel"])) {
        __block BOOL finished = NO;
        __block int result = 2;
        __block NSString *line = @"";
        NSProgress *progress = BRPrepareChromeWebStorePackage(args[1], [NSURL fileURLWithPath:args[2] isDirectory:YES], ^(NSURL *directory, NSString *identifier, NSDictionary *metadata, NSError *error) {
            line = jsonLine(directory, identifier, metadata, error);
            result = error ? 1 : 0;
            finished = YES;
        });
        if ([args[0] isEqualToString:@"--cancel"]) [progress cancel];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:145];
        while (!finished && deadline.timeIntervalSinceNow > 0)
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
        *out = line;
        return result;
    }
    return 2;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc == 2 && !strcmp(argv[1], "--serve")) {
            char *line = NULL;
            size_t cap = 0;
            ssize_t len = 0;
            while ((len = getline(&line, &cap, stdin)) > 0) {
                @autoreleasepool {
                    NSData *reqData = [NSData dataWithBytesNoCopy:line length:(NSUInteger)len freeWhenDone:NO];
                    NSArray<NSString *> *args = [NSJSONSerialization JSONObjectWithData:reqData options:0 error:nil];
                    NSString *text = @"";
                    int code = [args isKindOfClass:NSArray.class] ? runCommand(args, &text) : 2;
                    NSData *resp = [NSJSONSerialization dataWithJSONObject:@{@"code": @(code), @"stdout": text ?: @""} options:0 error:nil];
                    fwrite(resp.bytes, 1, resp.length, stdout);
                    fputc('\n', stdout);
                    fflush(stdout);
                }
            }
            free(line);
            return 0;
        }
        NSMutableArray<NSString *> *args = [NSMutableArray arrayWithCapacity:(NSUInteger)(argc > 1 ? argc - 1 : 0)];
        for (int i = 1; i < argc; i++) [args addObject:[NSString stringWithUTF8String:argv[i]]];
        NSString *text = @"";
        int code = runCommand(args, &text);
        if (text.length) puts(text.UTF8String);
        return code;
    }
}
