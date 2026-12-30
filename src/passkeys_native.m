// Foundation/CoreBluetooth block and delegate boundary. No Zig std.Io networking.
#import "WebKitWebAuthn.h"
#import "passkeys_native.h"
#import <AppKit/AppKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>

extern void *origami_fido_create(id, NSString **);
extern void origami_fido_destroy(void *);
extern NSString *origami_fido_qr(void *, uint64_t, NSString **);
extern NSString *origami_fido_advert(void *, NSData *, NSString **);
extern NSData *origami_fido_open(void *, NSString **);
extern NSDictionary *origami_fido_receive(void *, NSData *, NSString **);

// AuthenticationServices supplies WebKit-validated RP/origin/challenge data.
// No page JS injection, origin reconstruction, or browser credential-store access.
NSDictionary *BRPasskeyRequest(NSArray<ASAuthorizationRequest *> *requests, NSString **error) {
    @try {
        ASAuthorizationRequest *request = nil, *security = nil;
        for (ASAuthorizationRequest *candidate in requests) {
            if (!request && ([candidate isKindOfClass:ASAuthorizationPlatformPublicKeyCredentialAssertionRequest.class] ||
                [candidate isKindOfClass:ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest.class] ||
                [candidate isKindOfClass:ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest.class])) request = candidate;
            if ([candidate isKindOfClass:ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest.class]) security = candidate;
        }
        if (!request) { *error = @"This website requested a physical security key instead of a phone passkey."; return nil; }
        BOOL registration = ![request isKindOfClass:ASAuthorizationPlatformPublicKeyCredentialAssertionRequest.class];
        if (registration && !security) { *error = @"This website requires a passkey on this Mac. Choose another sign-in method."; return nil; }
        if ([BRWebAuthnValue(request, @"shouldShowHybridTransport") isEqual:@NO]) {
            *error = @"This website does not allow a passkey from another device."; return nil;
        }
        NSString *rp = BRWebAuthnValue(request, @"relyingPartyIdentifier");
        id client = BRWebAuthnValue(request, @"clientData");
        NSString *origin = BRWebAuthnValue(client, @"origin");
        NSData *challenge = BRWebAuthnValue(client, @"challenge");
        if (![rp isKindOfClass:NSString.class] || !rp.length || ![origin isKindOfClass:NSString.class] ||
            ![challenge isKindOfClass:NSData.class] || !challenge.length || challenge.length > 65536) {
            *error = @"This macOS version does not expose the passkey request data Origami needs."; return nil;
        }
        NSString *encoded = [[[challenge base64EncodedStringWithOptions:0] stringByReplacingOccurrencesOfString:@"+" withString:@"-"]
            stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
        encoded = [encoded stringByReplacingOccurrencesOfString:@"=" withString:@""];
        BOOL crossOrigin = [BRWebAuthnValue(client, @"crossOrigin") integerValue] == 1;
        NSMutableDictionary *json = [@{@"type":registration ? @"webauthn.create" : @"webauthn.get", @"challenge":encoded,
            @"origin":origin, @"crossOrigin":@(crossOrigin)} mutableCopy];
        if (crossOrigin) {
            NSString *top = BRWebAuthnValue(client, @"topOrigin");
            if (![top isKindOfClass:NSString.class]) { *error = @"The cross-origin passkey request could not be validated."; return nil; }
            json[@"topOrigin"] = top;
        }
        NSData *clientJSON = [NSJSONSerialization dataWithJSONObject:json options:NSJSONWritingSortedKeys | NSJSONWritingWithoutEscapingSlashes error:nil];
        if (!clientJSON) { *error = @"The passkey request could not be encoded."; return nil; }
        NSMutableDictionary *result = [@{@"registration":@(registration), @"rpID":rp, @"origin":origin,
            @"clientDataJSON":clientJSON, @"userVerification":BRWebAuthnValue(request, @"userVerificationPreference") ?: @"required"} mutableCopy];
        NSMutableArray *ids = [NSMutableArray array];
        for (id source in registration ? requests : @[request]) {
            id descriptors = BRWebAuthnValue(source, registration ? @"excludedCredentials" : @"allowedCredentials");
            for (id descriptor in descriptors) {
                NSData *credential = BRWebAuthnValue(descriptor, @"credentialID");
                if (![credential isKindOfClass:NSData.class] || !credential.length || credential.length > 1023) {
                    *error = @"The website supplied an invalid passkey identifier."; return nil;
                }
                if (![ids containsObject:credential]) [ids addObject:credential];
                if (ids.count > 1024) { *error = @"The website requested too many passkeys."; return nil; }
            }
        }
        result[@"credentialIDs"] = ids;
        if (registration) {
            result[@"userID"] = BRWebAuthnValue(request, @"userID");
            result[@"userName"] = BRWebAuthnValue(request, @"name");
            result[@"displayName"] = BRWebAuthnValue(request, @"displayName") ?: result[@"userName"];
            result[@"residentKey"] = BRWebAuthnValue(security, @"residentKeyPreference") ?: @"preferred";
            result[@"attestation"] = BRWebAuthnValue(request, @"attestationPreference") ?: @"none";
            NSMutableArray *algorithms = [NSMutableArray array];
            for (id parameter in BRWebAuthnValue(security, @"credentialParameters")) {
                NSNumber *algorithm = BRWebAuthnValue(parameter, @"algorithm");
                if ([algorithm isKindOfClass:NSNumber.class]) [algorithms addObject:algorithm];
            }
            result[@"algorithms"] = algorithms;
        }
        id extensions = BRWebAuthnValue(request, @"extensions");
        if ([BRWebAuthnValue(extensions, @"hasAtLeastOneExtension") boolValue]) {
            NSData *cbor = BRWebAuthnValue(extensions, @"cborForHybrid");
            if (![cbor isKindOfClass:NSData.class]) { *error = @"This macOS version cannot encode the requested passkey extensions."; return nil; }
            result[@"extensions"] = cbor;
        }
        for (NSString *key in @[@"userVerification"]) {
            if (![result[key] isKindOfClass:NSString.class]) { *error = @"The website supplied an invalid passkey preference."; return nil; }
        }
        if (registration && (![result[@"userID"] isKindOfClass:NSData.class] ||
            ![result[@"userName"] isKindOfClass:NSString.class] || ![result[@"displayName"] isKindOfClass:NSString.class] ||
            ![result[@"residentKey"] isKindOfClass:NSString.class] || ![result[@"attestation"] isKindOfClass:NSString.class])) {
            *error = @"The website supplied an invalid passkey registration."; return nil;
        }
        return result;
    } @catch (NSException *exception) {
        *error = @"This macOS version supplied an unsupported passkey request."; return nil;
    }
}

// Reusable transport: TLS uses system trust. No cookies, credentials, redirects,
// text frames or protocol fallback. All public callbacks run on the main queue.
@implementation BRTunnelSocket
- (instancetype)initWithURL:(NSURL *)url {
    if (!(self = [super init])) return nil;
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPCookieStorage = nil; config.HTTPShouldSetCookies = NO; config.URLCredentialStorage = nil;
    config.URLCache = nil; config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    config.timeoutIntervalForRequest = 30; config.timeoutIntervalForResource = 120;
    _session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:[@"wss://" stringByAppendingString:url.host] forHTTPHeaderField:@"Origin"];
    [request setValue:@"fido.cable" forHTTPHeaderField:@"Sec-WebSocket-Protocol"];
    _socket = [_session webSocketTaskWithRequest:request]; _socket.maximumMessageSize = 1048576;
    return self;
}
- (void)start { if (!self.closed) [self.socket resume]; }
- (void)fail:(NSString *)message {
    if (self.closed) return;
    void (^callback)(NSString *) = self.failed;
    [self close]; if (callback) callback(message);
}
- (void)send:(NSData *)data completion:(void (^)(void))completion {
    if (self.closed || !self.ready) return;
    __weak BRTunnelSocket *weak = self;
    [self.socket sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithData:data] completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            BRTunnelSocket *self = weak; if (!self || self.closed) return;
            if (error) [self fail:@"Could not send the passkey request to your phone."];
            else if (completion) completion();
        });
    }];
}
- (void)receive {
    if (self.closed || !self.ready || self.receiving) return;
    self.receiving = YES;
    __weak BRTunnelSocket *weak = self;
    [self.socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            BRTunnelSocket *self = weak; if (!self || self.closed) return;
            self.receiving = NO;
            if (error) [self fail:@"The connection to your phone was interrupted. Try a new QR code."];
            else if (message.type != NSURLSessionWebSocketMessageTypeData || message.data.length > 1048576)
                [self fail:@"The passkey tunnel returned an invalid message."];
            else if (self.message) self.message(message.data);
        });
    }];
}
- (void)close {
    if (self.closed) return;
    self.closed = YES; self.opened = nil; self.message = nil; self.failed = nil;
    [self.socket cancelWithCloseCode:NSURLSessionWebSocketCloseCodeGoingAway reason:nil];
    [self.session invalidateAndCancel]; self.session = nil; self.socket = nil;
}
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)task didOpenWithProtocol:(NSString *)protocol {
    if (self.closed) return;
    if (![protocol isEqualToString:@"fido.cable"]) { [self fail:@"The tunnel did not negotiate the FIDO protocol."]; return; }
    self.ready = YES; if (self.opened) self.opened();
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    [self fail:@"The passkey tunnel could not connect or was closed. Check your internet connection and try again."];
}
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)task didCloseWithCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    [self fail:@"The passkey tunnel closed. Try again with a new QR code."];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil); [self fail:@"The passkey tunnel attempted an unexpected redirect."];
}
@end

@interface BRQRCodeView : NSImageView @end
@implementation BRQRCodeView
- (void)drawRect:(NSRect)rect {
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationNone;
    [super drawRect:rect];
    [NSGraphicsContext restoreGraphicsState];
}
@end

@interface BRHybridSession : NSObject <CBCentralManagerDelegate>
@property(nonatomic, weak) WKWebView *view;
@property(nonatomic, strong) BRWebAuthnOperation *operation;
@property(nonatomic) void *context;
@property(nonatomic) BOOL finished;
@property(nonatomic, strong) CBCentralManager *bluetooth;
@property(nonatomic, strong) BRTunnelSocket *tunnel;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) NSAlert *alert;
@property(nonatomic, strong) NSImageView *qrView;
@property(nonatomic, copy) NSString *origin;
@property(nonatomic, copy) NSArray<NSDictionary *> *verifiedResponses;
- (void)start;
@end
// Implemented directly by Zig with class_addMethod; declared for native callers.
@interface BRHybridSession (ZigLifecycle)
- (void)finish:(NSDictionary *)response error:(NSString *)message;
- (void)dismiss;
@end
@implementation BRHybridSession
- (void)status:(NSString *)message hideQR:(BOOL)hide {
    self.alert.informativeText = [NSString stringWithFormat:@"%@\n\n%@", self.origin, message];
    if (hide) { self.qrView.image = nil; self.qrView.hidden = YES; }
}
- (void)start {
    __weak BRHybridSession *weak = self;
    self.operation.cancellationHandler = ^{ [weak finish:nil error:nil]; };
    // Conditional autofill probes stay passive, with no timer, dialog or radio use.
    if (self.operation.conditional) return;
    if (!self.view.window.visible || self.view.hiddenOrHasHiddenAncestor || self.view.window.attachedSheet) { [self finish:nil error:nil]; return; }
    NSString *error = nil;
    NSDictionary *request = BRPasskeyRequest(self.operation.requests, &error);
    if (!request) { [self finish:nil error:error]; return; }
    self.context = origami_fido_create(request, &error);
    if (!self.context) { [self finish:nil error:error]; return; }
    NSString *qr = origami_fido_qr(self.context, (uint64_t)MAX(0, NSDate.date.timeIntervalSince1970), &error);
    if (!qr) { [self finish:nil error:error]; return; }
    self.origin = request[@"origin"];
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:[qr dataUsingEncoding:NSASCIIStringEncoding] forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *ci = [filter.outputImage imageByApplyingTransform:CGAffineTransformMakeScale(4, 4)];
    CGImageRef cg = [[CIContext contextWithOptions:nil] createCGImage:ci fromRect:ci.extent];
    if (!cg) { [self finish:nil error:@"Could not display the passkey QR code."]; return; }
    NSImage *image = [[NSImage alloc] initWithCGImage:cg size:NSMakeSize(256, 256)]; CGImageRelease(cg);
    self.qrView = [[BRQRCodeView alloc] initWithFrame:NSMakeRect(0, 0, 280, 280)];
    self.qrView.image = image; self.qrView.imageScaling = NSImageScaleNone;
    self.qrView.wantsLayer = YES; self.qrView.layer.backgroundColor = NSColor.whiteColor.CGColor;
    self.qrView.layer.magnificationFilter = @"nearest";
    self.qrView.accessibilityLabel = @"Scan this QR code with your phone’s camera";
    self.alert = [NSAlert new];
    self.alert.messageText = [request[@"registration"] boolValue] ? @"Create a Passkey on Your Phone" : @"Use a Passkey on Your Phone";
    self.alert.informativeText = [NSString stringWithFormat:@"%@\n\nScan with your phone’s camera. Keep Bluetooth on and your phone nearby.", self.origin];
    self.alert.accessoryView = self.qrView; [self.alert addButtonWithTitle:@"Cancel"];
    NSAlert *shown = self.alert;
    [shown beginSheetModalForWindow:self.view.window completionHandler:^(NSModalResponse result) {
        BRHybridSession *self = weak;
        if (self && !self.finished && self.alert == shown) [self finish:nil error:nil];
    }];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:120 repeats:NO block:^(NSTimer *timer) {
        [weak finish:nil error:@"The passkey request timed out. Try again with a new QR code."];
    }];
    // Starting discovery on a later main-loop turn ensures the sheet is visible first.
    dispatch_async(dispatch_get_main_queue(), ^{
        BRHybridSession *self = weak;
        if (self && !self.finished && self.alert.window.sheetParent)
            self.bluetooth = [[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue()
                options:@{CBCentralManagerOptionShowPowerAlertKey:@NO}];
    });
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (self.finished) return;
    switch (central.state) {
        case CBManagerStatePoweredOn:
            [self status:@"Scan the QR code with your phone’s camera. Keep your phone nearby." hideQR:NO];
            // macOS can omit service-data-only adverts from UUID-filtered scans.
            [central scanForPeripheralsWithServices:nil options:@{CBCentralManagerScanOptionAllowDuplicatesKey:@YES}]; break;
        case CBManagerStatePoweredOff:
            [self status:@"Turn on Bluetooth on this Mac and your phone, then scan the QR code." hideQR:NO]; break;
        case CBManagerStateUnauthorized:
            [self finish:nil error:@"Allow Origami to use Bluetooth in System Settings → Privacy & Security → Bluetooth."]; break;
        case CBManagerStateUnsupported:
            [self finish:nil error:@"Bluetooth is unavailable on this Mac."]; break;
        default: break;
    }
}
- (void)centralManager:(CBCentralManager *)central didDiscoverPeripheral:(CBPeripheral *)peripheral advertisementData:(NSDictionary *)advertisement RSSI:(NSNumber *)rssi {
    if (self.finished || self.tunnel || !self.context) return;
    NSDictionary *services = advertisement[CBAdvertisementDataServiceDataKey];
    for (CBUUID *uuid in services) {
        if (![uuid isEqual:[CBUUID UUIDWithString:@"FFF9"]] && ![uuid isEqual:[CBUUID UUIDWithString:@"FDE2"]]) continue;
        NSString *error = nil;
        NSString *url = origami_fido_advert(self.context, services[uuid], &error);
        if (error) { [self finish:nil error:error]; return; }
        if (!url) continue;
        [central stopScan]; central.delegate = nil; self.bluetooth = nil;
        [self status:@"Connecting securely to your phone…" hideQR:YES];
        self.tunnel = [[BRTunnelSocket alloc] initWithURL:[NSURL URLWithString:url]];
        __weak BRHybridSession *weak = self;
        self.tunnel.failed = ^(NSString *failure) {
            BRHybridSession *self = weak;
            if (self.verifiedResponses) [self choose:self.verifiedResponses];
            else [self finish:nil error:failure];
        };
        self.tunnel.opened = ^{
            BRHybridSession *self = weak; if (!self || self.finished) return;
            NSString *failure = nil; NSData *initial = origami_fido_open(self.context, &failure);
            if (!initial) { [self finish:nil error:failure]; return; }
            [self.tunnel send:initial completion:^{ [weak.tunnel receive]; }];
        };
        self.tunnel.message = ^(NSData *frame) { [weak receive:frame]; };
        [self.tunnel start]; return;
    }
}
- (void)choose:(NSArray<NSDictionary *> *)responses {
    if (self.finished) return;
    self.verifiedResponses = nil;
    [self.tunnel close]; self.tunnel = nil;
    if (responses.count == 1) { [self finish:responses.firstObject error:nil]; return; }
    [self dismiss];
    self.alert = [NSAlert new]; self.alert.messageText = @"Choose a Passkey";
    self.alert.informativeText = [NSString stringWithFormat:@"%@\n\nChoose the account to sign in with.", self.origin];
    NSPopUpButton *picker = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 300, 30) pullsDown:NO];
    for (NSUInteger i = 0; i < responses.count; i++) {
        // Duplicate display names are legitimate; addItemWithTitle deduplicates them.
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:responses[i][@"accountName"] ?: [NSString stringWithFormat:@"Account %lu", i + 1] action:nil keyEquivalent:@""];
        [picker.menu addItem:item];
    }
    [picker selectItemAtIndex:0]; self.alert.accessoryView = picker;
    [self.alert addButtonWithTitle:@"Continue"]; [self.alert addButtonWithTitle:@"Cancel"];
    __weak BRHybridSession *weak = self;
    [self.alert beginSheetModalForWindow:self.view.window completionHandler:^(NSModalResponse answer) {
        BRHybridSession *self = weak; if (!self || self.finished) return;
        NSInteger index = picker.indexOfSelectedItem;
        [self finish:answer == NSAlertFirstButtonReturn && index >= 0 && index < responses.count ? responses[index] : nil error:nil];
    }];
}
- (void)receive:(NSData *)frame {
    if (self.finished || !self.context) return;
    NSString *error = nil; NSDictionary *action = origami_fido_receive(self.context, frame, &error);
    if (!action) { [self finish:nil error:error]; return; }
    __weak BRHybridSession *weak = self;
    if (action[@"responses"]) {
        NSArray *responses = action[@"responses"];
        if (action[@"shutdown"]) {
            // Shutdown is best-effort: an already validated assertion must not
            // fail just because the phone closes its tunnel immediately afterward.
            self.verifiedResponses = responses;
            [self.tunnel send:action[@"shutdown"] completion:^{
                if (weak.verifiedResponses) [weak choose:responses];
            }];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{
                if (weak.verifiedResponses) [weak choose:responses];
            });
        } else [self choose:responses];
    } else if (action[@"send"]) {
        [self status:@"Choose a passkey and follow the instructions on your phone." hideQR:YES];
        [self.tunnel send:action[@"send"] completion:^{ [weak.tunnel receive]; }];
    } else [self.tunnel receive];
}
@end

// The block captures a weak view; request/session policy lives in Zig.
extern void origami_passkeys_begin(void *view, void *operation);
void *origami_passkeys_handler(void *viewPointer) {
    __weak WKWebView *view = (__bridge WKWebView *)viewPointer;
    return (__bridge_retained void *)[^(BRWebAuthnOperation *operation) {
        origami_passkeys_begin((__bridge void *)view, (__bridge void *)operation);
    } copy];
}
