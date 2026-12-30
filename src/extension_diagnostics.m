#import "extension_diagnostics.h"
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

static const off_t BRLogLimit = 2 * 1024 * 1024;
static BOOL BRLogIdentifier(NSString *identifier) {
    return !identifier || ([identifier isKindOfClass:NSString.class] && identifier.length == 32 &&
        [identifier rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnop"] invertedSet]].location == NSNotFound);
}
static NSString *BRLogText(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *text = value.length > 8192 ? [[value substringToIndex:8192] stringByAppendingString:@"…"] : value;
    // Diagnostics never record request bodies, headers or extension storage.
    // Also scrub common credential forms and URL query/fragment payloads from errors.
    NSArray *rules = @[
        @[@"(?i)([a-z][a-z0-9+.-]{0,31}://[^\\s?#]+)[?#][^\\s]*", @"$1?[redacted]"],
        @[@"(?i)bearer\\s+[a-z0-9._~+/-]+=*", @"Bearer [redacted]"],
        @[@"(?i)((?:authorization|cookie|password|passwd|access_token|refresh_token|token|secret|api[_-]?key)[\\\"']?\\s*[:=]\\s*[\\\"']?)[^\\s,;\\\"'}]+", @"$1[redacted]"],
        @[@"[A-Za-z0-9._%+-]{1,128}@[A-Za-z0-9.-]{1,253}\\.[A-Za-z]{2,}", @"[email]"]
    ];
    for (NSArray *rule in rules) {
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:rule[0] options:0 error:nil];
        text = [regex stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0,text.length) withTemplate:rule[1]];
    }
    return text;
}
@interface BRExtensionDiagnostics ()
@property(strong) NSURL *directory;
@property(strong) NSMapTable<WKWebExtensionContext *, id> *observers;
@property(strong) NSMapTable<WKWebExtensionContext *, NSArray<NSString *> *> *lastErrors;
@property BOOL closed;
@end
@implementation BRExtensionDiagnostics
- (instancetype)initWithDirectoryURL:(NSURL *)extensionDirectory {
    if ((self = [super init])) {
        _observers = [NSMapTable weakToStrongObjectsMapTable];
        _lastErrors = [NSMapTable weakToStrongObjectsMapTable];
        NSURL *directory = [extensionDirectory URLByAppendingPathComponent:@"Logs" isDirectory:YES];
        struct stat info;
        if (directory.isFileURL && (lstat(directory.fileSystemRepresentation,&info) != 0 || (S_ISDIR(info.st_mode) && !S_ISLNK(info.st_mode))) &&
            [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]) {
            int fd = open(directory.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
            if (fd >= 0) { if (fchmod(fd,0700) == 0) _directory = directory; close(fd); }
        }
    }
    return self;
}
- (int)directoryDescriptor {
    return !self.closed && self.directory ? open(self.directory.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC) : -1;
}
- (NSString *)filename:(NSString *)identifier { return identifier ? [identifier stringByAppendingString:@".jsonl"] : @"runtime.jsonl"; }
- (int)openFile:(NSString *)name inDirectory:(int)directory {
    int fd = openat(directory,name.fileSystemRepresentation,O_WRONLY|O_CREAT|O_APPEND|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK,0600);
    if (fd < 0) return -1;
    struct stat info;
    if (fstat(fd,&info) != 0 || !S_ISREG(info.st_mode) || info.st_nlink != 1 || fchmod(fd,0600) != 0) { close(fd); return -1; }
    return fd;
}
- (NSString *)pathForExtension:(NSString *)identifier {
    if (!BRLogIdentifier(identifier)) return nil;
    int directory = [self directoryDescriptor]; if (directory < 0) return nil;
    NSString *name = [self filename:identifier];
    int fd = [self openFile:name inDirectory:directory]; close(directory);
    if (fd < 0) return nil;
    close(fd); return [self.directory URLByAppendingPathComponent:name].path;
}
- (void)append:(NSData *)data identifier:(NSString *)identifier {
    int directory = [self directoryDescriptor]; if (directory < 0) return;
    NSString *name = [self filename:identifier];
    int fd = [self openFile:name inDirectory:directory];
    struct stat info;
    if (fd >= 0 && fstat(fd,&info) == 0 && info.st_size + (off_t)data.length > BRLogLimit) {
        close(fd); fd = -1;
        NSString *previous = [name stringByAppendingString:@".1"];
        // renameat replaces the directory entry; it never follows a symlink.
        if (renameat(directory,name.fileSystemRepresentation,directory,previous.fileSystemRepresentation) == 0) fd = [self openFile:name inDirectory:directory];
    }
    if (fd >= 0) {
        const char *bytes = data.bytes; NSUInteger remaining = data.length;
        while (remaining) { ssize_t count = write(fd,bytes,remaining); if (count <= 0) break; remaining -= (NSUInteger)count; bytes += count; }
        close(fd);
    }
    close(directory);
}
- (void)recordExtension:(NSString *)identifier event:(NSString *)event message:(NSString *)message {
    if (!BRLogIdentifier(identifier) || self.closed) return;
    NSISO8601DateFormatter *formatter = [NSISO8601DateFormatter new];
    NSDictionary *record = @{@"time":[formatter stringFromDate:NSDate.date],@"extension":identifier ?: (id)NSNull.null,
        @"event":BRLogText(event),@"message":BRLogText(message)};
    NSMutableData *data = [[NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingSortedKeys error:nil] mutableCopy];
    if (!data) return;
    [data appendBytes:"\n" length:1];
    [self append:data identifier:nil];
    if (identifier) [self append:data identifier:identifier];
}
- (void)captureErrors:(WKWebExtensionContext *)context {
    NSArray *messages = [context.errors valueForKey:@"localizedDescription"] ?: @[];
    NSArray *previous = [self.lastErrors objectForKey:context] ?: @[];
    if ([messages isEqual:previous]) return;
    [self.lastErrors setObject:messages forKey:context];
    for (NSString *message in messages) if (![previous containsObject:message]) [self recordExtension:context.uniqueIdentifier event:@"runtime.error" message:message];
    if (!messages.count) [self recordExtension:context.uniqueIdentifier event:@"runtime.errorsCleared" message:nil];
    if (self.errorsDidChange) self.errorsDidChange(context.uniqueIdentifier);
}
- (void)observeContext:(WKWebExtensionContext *)context {
    if (!context || self.closed || [self.observers objectForKey:context]) return;
    __weak BRExtensionDiagnostics *weakSelf = self;
    __weak WKWebExtensionContext *weakContext = context;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:WKWebExtensionContextErrorsDidUpdateNotification object:context queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        (void)note;
        WKWebExtensionContext *live = weakContext; if (live) [weakSelf captureErrors:live];
    }];
    [self.observers setObject:observer forKey:context]; [self captureErrors:context];
}
- (void)forgetContext:(WKWebExtensionContext *)context {
    id observer = [self.observers objectForKey:context];
    if (observer) [NSNotificationCenter.defaultCenter removeObserver:observer];
    [self.observers removeObjectForKey:context]; [self.lastErrors removeObjectForKey:context];
}
- (BOOL)revealExtension:(NSString *)identifier error:(NSError **)error {
    NSString *path = [self pathForExtension:identifier];
    if (!path) { if (error) *error = [NSError errorWithDomain:@"OrigamiExtensionDiagnostics" code:1 userInfo:@{NSLocalizedDescriptionKey:@"The extension log is unavailable."}]; return NO; }
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:path]]]; return YES;
}
- (void)close {
    self.closed = YES; self.errorsDidChange = nil;
    for (id observer in self.observers.objectEnumerator) [NSNotificationCenter.defaultCenter removeObserver:observer];
    [self.observers removeAllObjects]; [self.lastErrors removeAllObjects];
}
- (void)dealloc { [self close]; }
@end
