#import "WebKitWebAuthn.h"
#import <objc/runtime.h>
#import <string.h>

// Private constructors verified on macOS 27.0.1. No AuthenticationServices daemon
// calls or credential-store access: the data comes from our hybrid authenticator.
@interface NSObject (BroderHybridPrivate)
- (id)initWithRelyingPartyIdentifier:(NSString *)rp authenticatorData:(NSData *)data signature:(NSData *)signature userHandle:(nullable NSData *)user rawClientDataJSON:(NSData *)json credentialID:(NSData *)credential extensions:(nullable id)extensions attachment:(NSString *)attachment isExternal:(BOOL)external;
- (id)initWithRelyingPartyIdentifier:(NSString *)rp attestationObject:(NSData *)attestation rawClientDataJSON:(NSData *)json credentialID:(NSData *)credential transports:(NSArray *)transports extensions:(nullable id)extensions attachment:(NSString *)attachment isExternal:(BOOL)external;
- (id)initWithCorePlatformKeyCredentialAssertion:(id)credential;
- (id)initWithCorePlatformKeyCredentialRegistration:(id)credential;
- (id)initWithCoreCredential:(id)credential;
- (id)initWithProvider:(id)provider credential:(id)credential;
- (id)initWithFirst:(NSData *)first second:(nullable NSData *)second;
- (id)initWithIsSupported:(BOOL)supported first:(nullable NSData *)first second:(nullable NSData *)second;
- (id)_initWithData:(nullable NSData *)data didWrite:(BOOL)didWrite;
- (id)_initWithIsSupported:(BOOL)supported;
@end

// Keep WebKit's native credential conversion (including native JS prototypes).
// The system's core extension objects have no usable Objective-C constructors;
// provide the public output getters on a native credential subclass instead.
@interface BRWebAuthnAssertion : ASAuthorizationPlatformPublicKeyCredentialAssertion
@property (nonatomic, copy) NSDictionary *hybridExtensions;
@end
@implementation BRWebAuthnAssertion
- (ASAuthorizationPublicKeyCredentialPRFAssertionOutput *)prf {
    NSDictionary *e = self.hybridExtensions;
    return e[@"prfFirst"] ? [[ASAuthorizationPublicKeyCredentialPRFAssertionOutput alloc]
        initWithFirst:e[@"prfFirst"] second:e[@"prfSecond"]] : nil;
}
- (ASAuthorizationPublicKeyCredentialLargeBlobAssertionOutput *)largeBlob {
    NSDictionary *e = self.hybridExtensions;
    return e[@"largeBlobRead"] || e[@"largeBlobWritten"] ? [[ASAuthorizationPublicKeyCredentialLargeBlobAssertionOutput alloc]
        _initWithData:e[@"largeBlobData"] didWrite:[e[@"largeBlobWritten"] boolValue]] : nil;
}
@end

@interface BRWebAuthnRegistration : ASAuthorizationPlatformPublicKeyCredentialRegistration
@property (nonatomic, copy) NSDictionary *hybridExtensions;
@end
@implementation BRWebAuthnRegistration
- (ASAuthorizationPublicKeyCredentialPRFRegistrationOutput *)prf {
    NSDictionary *e = self.hybridExtensions;
    return e[@"prfEnabled"] ? [[ASAuthorizationPublicKeyCredentialPRFRegistrationOutput alloc]
        initWithIsSupported:[e[@"prfEnabled"] boolValue] first:e[@"prfFirst"] second:e[@"prfSecond"]] : nil;
}
- (ASAuthorizationPublicKeyCredentialLargeBlobRegistrationOutput *)largeBlob {
    NSDictionary *e = self.hybridExtensions;
    return e[@"largeBlobSupported"] ? [[ASAuthorizationPublicKeyCredentialLargeBlobRegistrationOutput alloc]
        _initWithIsSupported:[e[@"largeBlobSupported"] boolValue]] : nil;
}
@end

static NSMapTable<WKWebView *, id> *handlers;
static NSHashTable<BRWebAuthnOperation *> *pending;
static const void *invocationKey = &invocationKey;
static IMP originalPerform, originalOptions, originalAutoFill, originalSilent, originalCancel;
static Ivar viewIvar;

@interface BRWebAuthnOperation ()
@property (nonatomic, strong) ASAuthorizationController *controller;
@property (nonatomic, weak) WKWebView *view;
@property (nonatomic, readwrite) BOOL conditional;
@property (nonatomic) BOOL completed;
@end

@implementation BRWebAuthnOperation
- (NSArray<ASAuthorizationRequest *> *)requests { return self.controller.authorizationRequests; }
- (void)finishWithResponse:(NSDictionary<NSString *,id> *)response error:(NSError *)error {
    NSAssert(NSThread.isMainThread, @"Hybrid authorization must finish on main thread");
    if (self.completed) return;
    self.completed = YES;
    ASAuthorizationController *controller = self.controller;
    id<ASAuthorizationControllerDelegate> delegate = controller.delegate;
    self.cancellationHandler = nil;
    objc_setAssociatedObject(controller, invocationKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [pending removeObject:self];
    self.controller = nil;
    ASAuthorization *authorization = nil;
    if (response && !error) {
        @try {
            if (response[@"attestationObject"]) {
                id credential = [[NSClassFromString(@"ASCPlatformPublicKeyCredentialRegistration") alloc]
                    initWithRelyingPartyIdentifier:response[@"rpID"] attestationObject:response[@"attestationObject"]
                    rawClientDataJSON:response[@"clientDataJSON"] credentialID:response[@"credentialID"]
                    transports:@[@"hybrid"] extensions:response[@"extensions"] attachment:@"cross-platform" isExternal:YES];
                BRWebAuthnRegistration *wrapper = [[BRWebAuthnRegistration alloc] initWithCoreCredential:credential];
                wrapper.hybridExtensions = response[@"extensionResults"];
                authorization = [[ASAuthorization alloc] initWithProvider:
                    [[ASAuthorizationPlatformPublicKeyCredentialProvider alloc] initWithRelyingPartyIdentifier:response[@"rpID"]] credential:wrapper];
            } else {
                id credential = [[NSClassFromString(@"ASCPlatformPublicKeyCredentialAssertion") alloc]
                    initWithRelyingPartyIdentifier:response[@"rpID"] authenticatorData:response[@"authenticatorData"]
                    signature:response[@"signature"] userHandle:response[@"userHandle"] rawClientDataJSON:response[@"clientDataJSON"]
                    credentialID:response[@"credentialID"] extensions:response[@"extensions"] attachment:@"cross-platform" isExternal:YES];
                BRWebAuthnAssertion *wrapper = [[BRWebAuthnAssertion alloc] initWithCoreCredential:credential];
                wrapper.hybridExtensions = response[@"extensionResults"];
                authorization = [[ASAuthorization alloc] initWithProvider:
                    [[ASAuthorizationPlatformPublicKeyCredentialProvider alloc] initWithRelyingPartyIdentifier:response[@"rpID"]] credential:wrapper];
            }
        } @catch (NSException *exception) {
            // Never expose credential data through diagnostics.
            error = [NSError errorWithDomain:ASAuthorizationErrorDomain code:ASAuthorizationErrorFailed userInfo:nil];
        }
    }
    if (authorization) [delegate authorizationController:controller didCompleteWithAuthorization:authorization];
    else [delegate authorizationController:controller didCompleteWithError:error ?: [NSError errorWithDomain:ASAuthorizationErrorDomain code:ASAuthorizationErrorFailed userInfo:nil]];
}
@end

id BRWebAuthnValue(id object, NSString *key) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [object valueForKey:key]; } @catch (NSException *exception) { return nil; }
}

static BOOL handle(ASAuthorizationController *controller, BOOL conditional) {
    if (!NSThread.isMainThread || ![controller.delegate isKindOfClass:NSClassFromString(@"_WKASDelegate")]) return NO;
    // WebKit's delegate retains its exact WKWebView. Check the ivar's complete
    // layout before installation, then read only this pointer-sized RetainPtr.
    // Window-based matching would route background tabs to the wrong request.
    __unsafe_unretained WKWebView *view = nil;
    const char *bytes = (__bridge const void *)controller.delegate;
    memcpy(&view, bytes + ivar_getOffset(viewIvar), sizeof(view));
    void (^handler)(BRWebAuthnOperation *) = [handlers objectForKey:view];
    if (!handler) return NO;
    if (objc_getAssociatedObject(controller, invocationKey)) return YES;
    BRWebAuthnOperation *invocation = [BRWebAuthnOperation new];
    invocation.controller = controller; invocation.view = view; invocation.conditional = conditional;
    objc_setAssociatedObject(controller, invocationKey, invocation, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [pending addObject:invocation];
    // WebKit is still installing state when performRequests is called. Complete
    // only on a later main-loop turn, as the native framework does.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!invocation.completed) handler(invocation);
    });
    return YES;
}

static void perform(ASAuthorizationController *controller, SEL selector) {
    if (!handle(controller, NO)) ((void (*)(id, SEL))originalPerform)(controller, selector);
}
static void options(ASAuthorizationController *controller, SEL selector, NSUInteger options) {
    if (!handle(controller, options != 0)) ((void (*)(id, SEL, NSUInteger))originalOptions)(controller, selector, options);
}
static void autofill(ASAuthorizationController *controller, SEL selector) {
    if (!handle(controller, YES)) ((void (*)(id, SEL))originalAutoFill)(controller, selector);
}
static void silent(ASAuthorizationController *controller, SEL selector) {
    if (!handle(controller, YES)) ((void (*)(id, SEL))originalSilent)(controller, selector);
}
static void cancel(ASAuthorizationController *controller, SEL selector) {
    BRWebAuthnOperation *invocation = objc_getAssociatedObject(controller, invocationKey);
    if (!invocation) { ((void (*)(id, SEL))originalCancel)(controller, selector); return; }
    void (^callback)(void) = invocation.cancellationHandler;
    if (callback) callback();
    [invocation finishWithResponse:nil error:[NSError errorWithDomain:ASAuthorizationErrorDomain code:ASAuthorizationErrorCanceled userInfo:nil]];
}

static BOOL signature(Class cls, SEL selector, NSString *arguments, char result) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (sig.methodReturnType[0] != result || sig.numberOfArguments != arguments.length + 2) return NO;
    for (NSUInteger i = 0; i < arguments.length; i++) {
        if ([sig getArgumentTypeAtIndex:i + 2][0] != [arguments characterAtIndex:i]) return NO;
    }
    return YES;
}

static BOOL install(void) {
    static BOOL attempted = NO, installed = NO;
    if (attempted) return installed;
    attempted = YES;
    Class delegate = NSClassFromString(@"_WKASDelegate");
    viewIvar = class_getInstanceVariable(delegate, "m_view");
    if (!viewIvar || strcmp(ivar_getTypeEncoding(viewIvar), "{RetainPtr<WKWebView>=\"m_ptr\"@\"WKWebView\"}") != 0
        || ivar_getOffset(viewIvar) + sizeof(void *) > class_getInstanceSize(delegate)) return NO;
    if (!signature(NSClassFromString(@"ASCPlatformPublicKeyCredentialAssertion"),
        @selector(initWithRelyingPartyIdentifier:authenticatorData:signature:userHandle:rawClientDataJSON:credentialID:extensions:attachment:isExternal:), @"@@@@@@@@B", '@')
        || !signature(NSClassFromString(@"ASCPlatformPublicKeyCredentialRegistration"),
        @selector(initWithRelyingPartyIdentifier:attestationObject:rawClientDataJSON:credentialID:transports:extensions:attachment:isExternal:), @"@@@@@@@B", '@')
        || !signature(ASAuthorization.class, @selector(initWithProvider:credential:), @"@@", '@')
        || !signature(BRWebAuthnAssertion.class, @selector(initWithCoreCredential:), @"@", '@')
        || !signature(BRWebAuthnRegistration.class, @selector(initWithCoreCredential:), @"@", '@')
        || !signature(ASAuthorizationPublicKeyCredentialPRFAssertionOutput.class, @selector(initWithFirst:second:), @"@@", '@')
        || !signature(ASAuthorizationPublicKeyCredentialPRFRegistrationOutput.class, @selector(initWithIsSupported:first:second:), @"B@@", '@')
        || !signature(ASAuthorizationPublicKeyCredentialLargeBlobAssertionOutput.class, @selector(_initWithData:didWrite:), @"@B", '@')
        || !signature(ASAuthorizationPublicKeyCredentialLargeBlobRegistrationOutput.class, @selector(_initWithIsSupported:), @"B", '@')) return NO;
    Class controller = ASAuthorizationController.class;
    if (!signature(controller, @selector(performRequests), @"", 'v')
        || !signature(controller, @selector(performRequestsWithOptions:), @"Q", 'v')
        || !signature(controller, @selector(performAutoFillAssistedRequests), @"", 'v')
        || !signature(controller, NSSelectorFromString(@"performSilentRequests"), @"", 'v')
        || !signature(controller, @selector(cancel), @"", 'v')) return NO;
    handlers = [NSMapTable weakToStrongObjectsMapTable];
    pending = [NSHashTable weakObjectsHashTable];
    originalPerform = method_setImplementation(class_getInstanceMethod(controller, @selector(performRequests)), (IMP)perform);
    originalOptions = method_setImplementation(class_getInstanceMethod(controller, @selector(performRequestsWithOptions:)), (IMP)options);
    originalAutoFill = method_setImplementation(class_getInstanceMethod(controller, @selector(performAutoFillAssistedRequests)), (IMP)autofill);
    originalSilent = method_setImplementation(class_getInstanceMethod(controller, NSSelectorFromString(@"performSilentRequests")), (IMP)silent);
    originalCancel = method_setImplementation(class_getInstanceMethod(controller, @selector(cancel)), (IMP)cancel);
    installed = YES;
    return YES;
}

BOOL BRWebAuthnRegister(WKWebView *view, void (^handler)(BRWebAuthnOperation *)) {
    NSCAssert(NSThread.isMainThread, @"Register hybrid view on main thread");
    if (!install()) return NO;
    [handlers setObject:[handler copy] forKey:view];
    return YES;
}

BOOL BRWebAuthnIsAvailable(void) { return install(); }

void BRWebAuthnUnregister(WKWebView *view) {
    NSCAssert(NSThread.isMainThread, @"Unregister hybrid view on main thread");
    [handlers removeObjectForKey:view];
    for (BRWebAuthnOperation *invocation in pending.allObjects) {
        if (invocation.view == view) cancel(invocation.controller, @selector(cancel));
    }
}
