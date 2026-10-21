#import <Foundation/Foundation.h>
@class WKWebExtensionContext;
NS_ASSUME_NONNULL_BEGIN
/// Main-thread diagnostic journal. Only native callers select events and files.
@interface BRExtensionDiagnostics : NSObject
@property(nonatomic, copy, nullable) void (^errorsDidChange)(NSString *identifier);
- (instancetype)initWithDirectoryURL:(NSURL *)extensionDirectory;
- (nullable NSString *)pathForExtension:(nullable NSString *)identifier;
- (void)recordExtension:(nullable NSString *)identifier event:(NSString *)event message:(nullable NSString *)message;
- (void)observeContext:(WKWebExtensionContext *)context;
- (void)forgetContext:(WKWebExtensionContext *)context;
- (BOOL)revealExtension:(nullable NSString *)identifier error:(NSError **)error;
- (void)close;
@end
NS_ASSUME_NONNULL_END
