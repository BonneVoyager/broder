#import "../../src/extension_package.h"
#import "../../src/extension_patterns.h"

static int output(NSURL *directory, NSString *identifier, NSDictionary *metadata, NSError *error) {
    NSDictionary *result = error ? @{@"error":error.localizedDescription} : @{@"directory":directory.path ?: @"", @"id":identifier ?: @"", @"metadata":metadata ?: @{}};
    NSData *json = [NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:nil];
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    return error ? 1 : 0;
}
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc == 3 && !strcmp(argv[1], "--patterns")) {
            NSData *data=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]];
            NSDictionary *input=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            __block BRExtensionHostAccess *access=nil; __block NSError *error=nil;
            if ([input[@"background"] boolValue]) {
                __block BOOL done=NO;
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
                    access=BRParseExtensionHostAccess(input[@"manifest"],&error);
                    dispatch_async(dispatch_get_main_queue(), ^{done=YES;});
                });
                NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:5];
                while (!done && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
                if (!done) return 2;
            } else access=BRParseExtensionHostAccess(input[@"manifest"],&error);
            NSArray<WKWebExtensionMatchPattern *> *grants=access ? BRResolveExtensionHostGrants(input[@"reviewed"] ?: access.grants,access,&error) : nil;
            if (!grants) return output(nil,nil,nil,error);
            NSMutableArray *matches=[NSMutableArray new];
            for (NSString *string in input[@"urls"] ?: @[]) {
                BOOL matched=NO;
                for (WKWebExtensionMatchPattern *pattern in grants) matched |= [pattern matchesURL:[NSURL URLWithString:string]];
                [matches addObject:@(matched)];
            }
            return output(nil,nil,@{@"requested":access.requested,@"optional":access.optional,@"grants":access.grants,@"resolved":[grants valueForKey:@"string"],@"warnings":access.warnings,@"matches":matches},nil);
        }
        if (argc == 3 && !strcmp(argv[1], "--id")) {
            NSString *identifier = BRChromeWebStoreID([NSString stringWithUTF8String:argv[2]]);
            if (identifier) puts(identifier.UTF8String);
            return identifier ? 0 : 1;
        }
        if (argc == 3 && !strcmp(argv[1], "--download-url")) {
            return BRPackageDownloadURLIsAllowedFixture([NSURL URLWithString:[NSString stringWithUTF8String:argv[2]]]) ? 0 : 1;
        }
        if (argc == 5 && (!strcmp(argv[1], "--fixture") || !strcmp(argv[1], "--publisher"))) {
            NSData *data = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]];
            NSString *identifier = [NSString stringWithUTF8String:argv[3]];
            NSURL *root = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[4]] isDirectory:YES];
            NSURL *directory;
            NSError *error;
            NSDictionary *metadata = BRPrepareExtensionPackageFixture(data, identifier, root, !strcmp(argv[1], "--publisher"), &directory, &error);
            return output(directory, identifier, metadata, error);
        }
        if (argc == 4 && (!strcmp(argv[1], "--store") || !strcmp(argv[1], "--cancel"))) {
            __block BOOL finished = NO;
            __block int result = 2;
            NSProgress *progress = BRPrepareChromeWebStorePackage([NSString stringWithUTF8String:argv[2]], [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[3]] isDirectory:YES], ^(NSURL *directory, NSString *identifier, NSDictionary *metadata, NSError *error) {
                result = output(directory, identifier, metadata, error);
                finished = YES;
            });
            if (!strcmp(argv[1], "--cancel")) [progress cancel];
            NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:145];
            while (!finished && deadline.timeIntervalSinceNow > 0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
            return result;
        }
        return 2;
    }
}
