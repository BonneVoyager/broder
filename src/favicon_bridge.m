// NSURLSession delegate/block ownership and image decoding boundary.
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>

// An SVG whose styles AppKit doesn't support can decode to an empty image.
// Treat a transparent thumbnail as a failed candidate so the next icon wins.
static NSImage *visibleIcon(CGImageRef bitmap) {
    if (!bitmap) return nil;
    uint8_t alpha[32 * 32] = {0};
    CGContextRef context = CGBitmapContextCreate(alpha, 32, 32, 8, 32, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    if (!context) return nil;
    CGContextDrawImage(context, CGRectMake(0, 0, 32, 32), bitmap);
    CGContextRelease(context);
    for (size_t i = 0; i < sizeof(alpha); i++) {
        if (alpha[i]) return [[NSImage alloc] initWithCGImage:bitmap size:NSMakeSize(16,16)];
    }
    return nil;
}

static NSImage *decode(NSData *data) {
    if (!data.length || data.length > 256 * 1024) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    CGImageRef bitmap = source ? CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @32,
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES}) : NULL;
    if (source) CFRelease(source);
    if (bitmap) {
        NSImage *result = visibleIcon(bitmap);
        CGImageRelease(bitmap);
        return result;
    }
    NSString *prefix = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, MIN(4096,data.length))] encoding:NSUTF8StringEncoding];
    if (![prefix containsString:@"<svg"]) return nil;
    NSImage *vector = [[NSImage alloc] initWithData:data];
    if (vector.size.width <= 0 || vector.size.height <= 0) return nil;
    NSBitmapImageRep *raster = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:32 pixelsHigh:32 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:128 bitsPerPixel:32];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:raster];
    CGFloat scale = MIN(32 / vector.size.width, 32 / vector.size.height);
    NSSize size = NSMakeSize(vector.size.width * scale, vector.size.height * scale);
    [vector drawInRect:NSMakeRect((32-size.width)/2,(32-size.height)/2,size.width,size.height) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    return visibleIcon(raster.CGImage);
}
@interface OrigamiIconRequest : NSObject <NSURLSessionDataDelegate>
@property(strong) NSMutableData *data;
@property void *context;
@property void (*done)(void *, void *);
@end
@implementation OrigamiIconRequest
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    BOOL valid = [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode == 200 && response.expectedContentLength <= 256 * 1024;
    completion(valid ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (self.data.length + data.length > 256 * 1024) { [task cancel]; return; }
    [self.data appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSImage *image = error ? nil : decode(self.data);
    dispatch_async(dispatch_get_main_queue(), ^{ self.done(self.context, (__bridge void *)image); });
    [session finishTasksAndInvalidate];
}
@end
void *origami_icon_fetch_protocol(void *url, void *context, void (*done)(void *, void *), void *protocol) {
    OrigamiIconRequest *delegate = [OrigamiIconRequest new];
    delegate.context = context;
    delegate.done = done;
    delegate.data = [NSMutableData data];
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    if (protocol) configuration.protocolClasses = @[(__bridge Class)protocol];
    configuration.URLCache = nil;
    configuration.HTTPCookieStorage = nil;
    configuration.URLCredentialStorage = nil;
    configuration.HTTPShouldSetCookies = NO;
    configuration.timeoutIntervalForRequest = 10;
    configuration.timeoutIntervalForResource = 15;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration delegate:delegate delegateQueue:nil];
    [[session dataTaskWithURL:(__bridge NSURL *)url] resume];
    return (__bridge_retained void *)session;
}
void *origami_icon_fetch(void *url, void *context, void (*done)(void *, void *)) {
    return origami_icon_fetch_protocol(url, context, done, NULL);
}
void *origami_icon_decode(void *data) { return (__bridge_retained void *)decode((__bridge NSData *)data); }
