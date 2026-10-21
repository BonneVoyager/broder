#import <AppKit/AppKit.h>
extern void *broder_extensions_smoke(void *directory);
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2 && argc != 3) return 2;
        [NSApplication sharedApplication];
        NSURL *directory = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        NSDictionary *report = CFBridgingRelease(broder_extensions_smoke((__bridge void *)directory));
        NSData *data = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
        fwrite(data.bytes, 1, data.length, stdout);
        fputc('\n', stdout);
        BOOL strict = argc == 3 && !strcmp(argv[2], "--strict");
        return [report[strict ? @"passed" : @"corePassed"] boolValue] ? 0 : 1;
    }
}
