#import <AuthenticationServices/AuthenticationServices.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

__attribute__((swift_attr("@MainActor")))
BOOL BRWebAuthnIsAvailable(void);

/// All runtime interposition is confined to registered WebKit views in this process.
__attribute__((swift_attr("@MainActor")))
@interface BRWebAuthnOperation : NSObject
@property (nonatomic, readonly) NSArray<ASAuthorizationRequest *> *requests;
@property (nonatomic, readonly) BOOL conditional;
@property (nonatomic, copy, nullable) void (^cancellationHandler)(void);
- (void)finishWithResponse:(nullable NSDictionary<NSString *, id> *)response error:(nullable NSError *)error;
@end

__attribute__((swift_attr("@MainActor")))
BOOL BRWebAuthnRegister(WKWebView *view, void (^handler)(BRWebAuthnOperation *authorization));
__attribute__((swift_attr("@MainActor")))
void BRWebAuthnUnregister(WKWebView *view);

/// Read only selectors known to exist; convert Objective-C exceptions into absence.
__attribute__((swift_attr("@MainActor")))
id _Nullable BRWebAuthnValue(id _Nullable object, NSString *key);

NS_ASSUME_NONNULL_END
