#import "WebKitWebAuthn.h"
#import <objc/runtime.h>
#import <string.h>

extern void origami_webauthn_finish(id, id, id);
extern void origami_webauthn_deliver(id);

// Private constructors are signature-checked at runtime. No AuthenticationServices daemon
// calls or credential-store access: the data comes from our hybrid authenticator.
@interface NSObject (OrigamiHybridPrivate)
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

@interface BRWebAuthnOperation ()
@property (nonatomic, strong) ASAuthorizationController *controller;
@property (nonatomic, weak) WKWebView *view;
@property (nonatomic, readwrite) BOOL conditional;
@property (nonatomic) BOOL completed;
@property (nonatomic, copy) void (^handler)(BRWebAuthnOperation *);
@end

@implementation BRWebAuthnOperation
- (NSArray<ASAuthorizationRequest *> *)requests { return self.controller.authorizationRequests; }
- (void)finishWithResponse:(NSDictionary<NSString *,id> *)response error:(NSError *)error {
    origami_webauthn_finish(self, response, error);
}
- (void)deliver { origami_webauthn_deliver(self); }

@end

id BRWebAuthnValue(id object, NSString *key) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [object valueForKey:key]; } @catch (NSException *exception) { return nil; }
}

// Construct private framework objects inside an exception boundary. Routing,
// validation, lifetime and completion policy are implemented in webauthn.zig.
id origami_webauthn_authorization(NSDictionary *response) {
    ASAuthorization *authorization = nil;
    if (response) {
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
            return nil;
        }
    }
    return authorization;
}
void origami_webauthn_invoke(void *block, void *operation) {
    ((__bridge void (^)(BRWebAuthnOperation *))block)((__bridge BRWebAuthnOperation *)operation);
}
