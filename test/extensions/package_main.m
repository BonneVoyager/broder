#import "../../src/extension_package.h"

static int output(NSURL *directory, NSString *identifier, NSDictionary *metadata, NSError *error) {
    NSDictionary *result = error ? @{@"error":error.localizedDescription} : @{@"directory":directory.path ?: @"", @"id":identifier ?: @"", @"metadata":metadata ?: @{}};
    NSData *json = [NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:nil];
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    return error ? 1 : 0;
}
int main(int argc, const char *argv[]) {
    @autoreleasepool {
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
