#import <AuthenticationServices/AuthenticationServices.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

// C entry points into the Zig implementation (used by native block adapters/tests).
BOOL BRWebAuthnIsAvailable(void);

/// All runtime interposition is confined to registered WebKit views in this process.
@interface BRWebAuthnOperation : NSObject
@property (nonatomic, readonly) NSArray<ASAuthorizationRequest *> *requests;
@property (nonatomic, readonly) BOOL conditional;
@property (nonatomic, copy, nullable) void (^cancellationHandler)(void);
- (void)finishWithResponse:(nullable NSDictionary<NSString *, id> *)response error:(nullable NSError *)error;
@end

BOOL BRWebAuthnRegister(WKWebView *view, void (^handler)(BRWebAuthnOperation *authorization));
void BRWebAuthnUnregister(WKWebView *view);

/// Read only selectors known to exist; convert Objective-C exceptions into absence.
id _Nullable BRWebAuthnValue(id _Nullable object, NSString *key);

NS_ASSUME_NONNULL_END
