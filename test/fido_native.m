#import "../src/WebKitWebAuthn.h"
#import "../src/passkeys_native.h"
#import <AppKit/AppKit.h>

static BOOL until(BOOL (^predicate)(void), NSTimeInterval seconds) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!predicate() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return predicate();
}

extern const char *origami_test_fixture(void);

bool origami_test_fido_transport(void) {
    NSTask *server = [NSTask new];
    server.executableURL = [NSURL fileURLWithPath:@(origami_test_fixture())];
    server.arguments = @[@"serve"];
    NSMutableDictionary *env = [NSProcessInfo.processInfo.environment mutableCopy];
    env[@"ORIGAMI_WATCH_STDIN"] = @"1";
    server.environment = env;
    NSPipe *input = [NSPipe pipe], *output = [NSPipe pipe];
    server.standardInput = input; server.standardOutput = output; server.standardError = NSFileHandle.fileHandleWithNullDevice;
    if (![server launchAndReturnError:nil]) return false;
    [input.fileHandleForReading closeFile];
    BOOL valid = YES;
    @try {
        NSMutableData *line = [NSMutableData data];
        while (line.length < 8) {
            NSData *byte = [output.fileHandleForReading readDataOfLength:1];
            if (!byte.length || ((const uint8_t *)byte.bytes)[0] == '\n') break;
            [line appendData:byte];
        }
        NSInteger port = [[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding].integerValue;
        if (port < 1 || port > 65535) return false;
        for (NSString *path in @[@"echo", @"text", @"missing-protocol", @"redirect"]) {
            @autoreleasepool {
                BRTunnelSocket *socket = [[BRTunnelSocket alloc] initWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"ws://127.0.0.1:%ld/fido/%@", port, path]]];
                __block BOOL done = NO, failed = NO; __block NSData *received;
                __block BOOL main = YES;
                NSData *sent = [NSData dataWithBytes:(uint8_t[]){1,2,3,4,5} length:5];
                __weak BRTunnelSocket *weak = socket;
                socket.opened = ^{
                    main &= NSThread.isMainThread;
                    if ([path isEqual:@"echo"]) [weak send:sent completion:^{ [weak receive]; }];
                    else [weak receive];
                };
                socket.message = ^(NSData *data) { main &= NSThread.isMainThread; received = data; done = YES; };
                socket.failed = ^(NSString *error) { main &= NSThread.isMainThread; failed = YES; done = YES; };
                [socket start];
                valid &= until(^BOOL{ return done; }, 8) && main;
                valid &= [path isEqual:@"echo"] ? (!failed && [received isEqual:sent]) : failed;
                [socket close]; [socket close];
                __block BOOL late = NO;
                [socket send:sent completion:^{ late = YES; }];
                [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
                valid &= !late;
                if (!valid) break;
            }
        }
        // Cancellation while opening must suppress late URLSession callbacks.
        BRTunnelSocket *cancelled = [[BRTunnelSocket alloc] initWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"ws://127.0.0.1:%ld/echo", port]]];
        __block BOOL callback = NO;
        cancelled.opened = ^{ callback = YES; }; cancelled.failed = ^(NSString *error) { callback = YES; };
        [cancelled start]; [cancelled close];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        valid &= !callback;
    } @finally {
        [input.fileHandleForWriting closeFile];
        if (server.running) { [server terminate]; [server waitUntilExit]; }
        [output.fileHandleForReading closeFile];
    }
    return valid;
}

@interface BRTestCredentialDelegate : NSObject <ASAuthorizationControllerDelegate>
@property(nonatomic, strong) ASAuthorization *authorization;
@property(nonatomic, strong) NSError *error;
@property(nonatomic) NSUInteger count;
@end
@implementation BRTestCredentialDelegate
- (void)authorizationController:(ASAuthorizationController *)controller didCompleteWithAuthorization:(ASAuthorization *)authorization {
    self.authorization = authorization; self.count++;
}
- (void)authorizationController:(ASAuthorizationController *)controller didCompleteWithError:(NSError *)error { self.error = error; self.count++; }
@end

bool origami_test_fido_native_credentials(void) {
    if (!BRWebAuthnIsAvailable()) return false;
    NSData *credential = [NSData dataWithBytes:(uint8_t[]){1,2,3} length:3];
    NSData *client = [@"{\"type\":\"webauthn.get\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *auth = [NSMutableData dataWithLength:37];
    NSData *prf = [NSMutableData dataWithLength:32];
    for (NSNumber *registration in @[@NO, @YES]) {
        BRTestCredentialDelegate *delegate = [BRTestCredentialDelegate new];
        ASAuthorizationPlatformPublicKeyCredentialProvider *provider = [[ASAuthorizationPlatformPublicKeyCredentialProvider alloc] initWithRelyingPartyIdentifier:@"example.com"];
        ASAuthorizationRequest *request = [provider createCredentialAssertionRequestWithChallenge:credential];
        ASAuthorizationController *controller = [[ASAuthorizationController alloc] initWithAuthorizationRequests:@[request]];
        controller.delegate = delegate;
        BRWebAuthnOperation *operation = [BRWebAuthnOperation new];
        [operation setValue:controller forKey:@"controller"];
        NSMutableDictionary *response = [@{@"rpID":@"example.com", @"clientDataJSON":client, @"credentialID":credential, @"authenticatorData":auth} mutableCopy];
        if (registration.boolValue) {
            response[@"attestationObject"] = [NSData dataWithBytes:(uint8_t[]){0xa0} length:1];
            response[@"extensionResults"] = @{@"prfEnabled":@YES, @"largeBlobSupported":@YES};
        } else {
            response[@"signature"] = credential; response[@"userHandle"] = credential;
            response[@"extensionResults"] = @{@"prfFirst":prf, @"largeBlobRead":@YES, @"largeBlobData":credential};
        }
        [operation finishWithResponse:response error:nil];
        [operation finishWithResponse:nil error:[NSError errorWithDomain:@"test" code:1 userInfo:nil]];
        if (delegate.count != 1 || delegate.error || !delegate.authorization) return false;
        if (registration.boolValue) {
            ASAuthorizationPlatformPublicKeyCredentialRegistration *result = (id)delegate.authorization.credential;
            if (![result isKindOfClass:ASAuthorizationPlatformPublicKeyCredentialRegistration.class] ||
                ![result.credentialID isEqual:credential] || !result.prf.isSupported || !result.largeBlob.isSupported ||
                ![result.rawClientDataJSON isEqual:client]) return false;
        } else {
            ASAuthorizationPlatformPublicKeyCredentialAssertion *result = (id)delegate.authorization.credential;
            if (![result isKindOfClass:ASAuthorizationPlatformPublicKeyCredentialAssertion.class] ||
                ![result.credentialID isEqual:credential] || ![result.prf.first isEqual:prf] ||
                ![result.largeBlob.readData isEqual:credential] || ![result.rawClientDataJSON isEqual:client]) return false;
        }
    }
    return true;
}

@interface WKWebView (OrigamiFidoTestClose)
- (void)_close;
@end

static NSString *javascript(WKWebView *view, NSString *source) {
    __block BOOL done = NO; __block NSString *result;
    [view evaluateJavaScript:source completionHandler:^(id value, NSError *error) {
        result = error ? error.localizedDescription : [value description]; done = YES;
    }];
    return until(^BOOL{ return done; }, 5) ? result : @"test-evaluation-timeout";
}
bool origami_test_fido_webkit_routing(void) {
    [NSApplication sharedApplication];
    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400) configuration:configuration];
    WKWebView *other = [[WKWebView alloc] initWithFrame:view.frame configuration:configuration];
    __block BRWebAuthnOperation *pending;
    __block NSUInteger calls = 0, otherCalls = 0, cancellations = 0;
    BOOL valid = BRWebAuthnRegister(view, ^(BRWebAuthnOperation *operation) {
        calls++; pending = operation;
        operation.cancellationHandler = ^{ cancellations++; };
    }) && BRWebAuthnRegister(other, ^(BRWebAuthnOperation *operation) { otherCalls++; });
    @try {
        [view loadHTMLString:@"<!doctype html><title>FIDO fixture</title><input autocomplete='username webauthn'>" baseURL:[NSURL URLWithString:@"http://localhost/"]];
        valid &= until(^BOOL{ return [view.title isEqual:@"FIDO fixture"] && !view.loading; }, 8);
        javascript(view, @"window.result=null; window.abort=new AbortController(); navigator.credentials.get({mediation:'conditional',signal:abort.signal,publicKey:{challenge:new Uint8Array(32),rpId:'localhost'}}).catch(e=>window.result=e.name); 'started'");
        valid &= until(^BOOL{ return pending != nil; }, 3);
        if (!valid) { fprintf(stderr, "FIDO WebKit routing: calls=%lu other=%lu result=%s\n", calls, otherCalls, [javascript(view, @"window.result || 'pending'") UTF8String]); return false; }
        valid &= pending.conditional && calls == 1 && otherCalls == 0;
        valid &= [javascript(view, @"window.result || 'pending'") isEqual:@"pending"];
        NSString *error = nil; NSDictionary *request = BRPasskeyRequest(pending.requests, &error);
        valid &= request && [request[@"rpID"] isEqual:@"localhost"] && [request[@"origin"] isEqual:@"http://localhost"];
        BRWebAuthnUnregister(other);
        valid &= cancellations == 0;
        javascript(view, @"abort.abort(); 'aborted'");
        valid &= until(^BOOL{ return cancellations == 1; }, 3);
        valid &= until(^BOOL{ return [javascript(view, @"window.result || 'pending'") isEqual:@"AbortError"]; }, 3);
        BRWebAuthnUnregister(view);
        valid &= cancellations == 1;
        // Unregister must also cancel a request that is still pending, without
        // invoking another view's handler or completing the old request twice.
        pending = nil;
        valid &= BRWebAuthnRegister(view, ^(BRWebAuthnOperation *operation) {
            calls++; pending = operation;
            operation.cancellationHandler = ^{ cancellations++; };
        });
        javascript(view, @"window.result=null; navigator.credentials.get({mediation:'conditional',publicKey:{challenge:new Uint8Array(32),rpId:'localhost'}}).catch(e=>window.result=e.name); 'started'");
        valid &= until(^BOOL{ return pending != nil; }, 3);
        BRWebAuthnUnregister(view);
        valid &= cancellations == 2 && calls == 2 && otherCalls == 0;
        __block NSString *cancelResult;
        valid &= until(^BOOL{ cancelResult = javascript(view, @"window.result || 'pending'"); return [cancelResult isEqual:@"NotAllowedError"]; }, 3);
        if (!valid) fprintf(stderr, "FIDO pending unregister: calls=%lu other=%lu cancellations=%lu result=%s\n", calls, otherCalls, cancellations, cancelResult.UTF8String);
    } @finally {
        BRWebAuthnUnregister(view); BRWebAuthnUnregister(other); [view stopLoading]; [other stopLoading];
        [view _close]; [other _close];
    }
    return valid;
}

bool origami_test_fido_webkit_response(void) {
    [NSApplication sharedApplication];
    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400) configuration:configuration];
    __block NSUInteger intercepted = 0;
    __block BOOL valid = YES;
    if (!BRWebAuthnRegister(view, ^(BRWebAuthnOperation *operation) {
        intercepted++;
        NSString *error = nil; NSDictionary *request = BRPasskeyRequest(operation.requests, &error);
        if (!request) { valid = NO; [operation finishWithResponse:nil error:[NSError errorWithDomain:@"test" code:1 userInfo:nil]]; return; }
        NSData *idData = [NSData dataWithBytes:(uint8_t[]){1,2,3} length:3];
        NSMutableDictionary *response = [@{@"rpID":request[@"rpID"], @"clientDataJSON":request[@"clientDataJSON"], @"credentialID":idData,
            @"authenticatorData":[NSMutableData dataWithLength:37]} mutableCopy];
        if ([request[@"registration"] boolValue]) {
            response[@"attestationObject"] = [NSData dataWithBytes:(uint8_t[]){0xa0} length:1];
            response[@"extensionResults"] = @{@"prfEnabled":@YES, @"largeBlobSupported":@YES};
        } else {
            response[@"signature"] = idData; response[@"userHandle"] = idData;
            response[@"extensionResults"] = @{@"prfFirst":[NSMutableData dataWithLength:32], @"largeBlobRead":@YES, @"largeBlobData":idData};
        }
        [operation finishWithResponse:response error:nil];
    })) return false;
    @try {
        [view loadHTMLString:@"<!doctype html><title>FIDO fixture</title>" baseURL:[NSURL URLWithString:@"http://localhost/"]];
        valid &= until(^BOOL{ return [view.title isEqual:@"FIDO fixture"] && !view.loading; }, 8);
        javascript(view, @"window.result=null; (async()=>{const outcomes=[]; for(const action of ['get','create']) {try { const challenge=new Uint8Array(32).fill(7); const publicKey=action==='get'?{challenge,rpId:'localhost',extensions:{prf:{eval:{first:new Uint8Array([8])}},largeBlob:{read:true}},timeout:3000}:{challenge,rp:{id:'localhost',name:'Local'},user:{id:new Uint8Array([4]),name:'test',displayName:'Test'},pubKeyCredParams:[{type:'public-key',alg:-7}],timeout:3000}; const credential=await navigator.credentials[action]({publicKey,...(action==='get'?{mediation:'conditional'}:{})}); const ext=credential.getClientExtensionResults(); outcomes.push({action,native:credential instanceof PublicKeyCredential,response:credential.response.constructor.name,attachment:credential.authenticatorAttachment,id:credential.id,prf:action==='get'?new Uint8Array(ext.prf.results.first).length:ext.prf.enabled,blob:action==='get'?Array.from(new Uint8Array(ext.largeBlob.blob)):ext.largeBlob.supported}); }catch(e){outcomes.push({action,error:e.name,message:e.message});}} window.result=JSON.stringify(outcomes)})(); 'started'");
        __block NSString *result;
        valid &= until(^BOOL{ result = javascript(view, @"window.result || 'pending'"); return ![result isEqual:@"pending"]; }, 8);
        // Hidden pages may perform conditional assertions, but WebKit must reject
        // registration without focus. Native registration conversion is tested above.
        valid &= intercepted == 1 && [result containsString:@"AuthenticatorAssertionResponse"] && [result containsString:@"The document is not focused."] &&
            [result containsString:@"\"attachment\":\"cross-platform\""] && [result containsString:@"\"prf\":32"] &&
            [result containsString:@"\"blob\":[1,2,3]"] && [result containsString:@"\"native\":true"];
        if (!valid) fprintf(stderr, "FIDO WebKit response: intercepted=%lu result=%s\n", intercepted, result.UTF8String);
    } @finally {
        BRWebAuthnUnregister(view); [view stopLoading]; [view _close];
    }
    return valid;
}

@interface NSObject (BRSessionTest)
- (void)start;
- (void)finish:(NSDictionary *)response error:(NSString *)message;
@end
extern void *origami_fido_create(id, NSString **);
extern void origami_fido_destroy(void *);
extern NSString *origami_fido_qr(void *, uint64_t, NSString **);

bool origami_test_fido_passive_session(void) {
    ASAuthorizationPlatformPublicKeyCredentialProvider *provider = [[ASAuthorizationPlatformPublicKeyCredentialProvider alloc] initWithRelyingPartyIdentifier:@"example.com"];
    ASAuthorizationRequest *request = [provider createCredentialAssertionRequestWithChallenge:[NSMutableData dataWithLength:32]];
    ASAuthorizationController *controller = [[ASAuthorizationController alloc] initWithAuthorizationRequests:@[request]];
    BRTestCredentialDelegate *delegate = [BRTestCredentialDelegate new]; controller.delegate = delegate;
    BRWebAuthnOperation *operation = [BRWebAuthnOperation new];
    [operation setValue:controller forKey:@"controller"]; [operation setValue:@YES forKey:@"conditional"];
    NSObject *session = [NSClassFromString(@"BRHybridSession") new]; [session setValue:operation forKey:@"operation"];
    [session start];
    BOOL valid = ![session valueForKey:@"bluetooth"] && ![session valueForKey:@"tunnel"] && ![session valueForKey:@"alert"] && ![session valueForKey:@"timer"] && delegate.count == 0;
    if (operation.cancellationHandler) operation.cancellationHandler(); else valid = NO;
    [session finish:nil error:nil];
    valid &= delegate.count == 1 && delegate.error.code == ASAuthorizationErrorCanceled;
    // Exercise allocation, ephemeral QR creation, and destruction through the real ABI.
    NSString *error = nil;
    NSDictionary *parameters = @{@"registration":@NO, @"rpID":@"example.com", @"origin":@"https://example.com",
        @"clientDataJSON":[@"client" dataUsingEncoding:NSUTF8StringEncoding], @"credentialIDs":@[]};
    for (int i = 0; i < 3; i++) {
        void *context = origami_fido_create(parameters, &error);
        if (!context || error) return false;
        NSString *qr = origami_fido_qr(context, 1700000000, &error);
        valid &= !error && [qr hasPrefix:@"FIDO:/"];
        origami_fido_destroy(context);
    }
    return valid;
}
