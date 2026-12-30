#import <CoreLocation/CoreLocation.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

// macOS WebKit has no default geolocation source. Its C provider API connects
// the process pool to Core Location; website permission policy stays in Zig.
// ABI: Source/WebKit/UIProcess/API/C/WKGeolocationManager.h in WebKit.
typedef struct { int version; const void *clientInfo; } GeolocationProviderBase;
typedef struct {
    GeolocationProviderBase base;
    void (*start)(const void *, const void *);
    void (*stop)(const void *, const void *);
    void (*accuracy)(const void *, bool, const void *);
} GeolocationProvider;
extern const void *WKContextGetGeolocationManager(const void *);
extern void WKGeolocationManagerSetProvider(const void *, const GeolocationProviderBase *);
extern const void *WKGeolocationPositionCreate(double, double, double, double);
extern void WKGeolocationManagerProviderDidChangePosition(const void *, const void *);
extern void WKGeolocationManagerProviderDidFailToDeterminePositionWithErrorMessage(const void *, const void *);
extern const void *WKStringCreateWithCFString(CFStringRef);
extern void WKRelease(const void *);

@interface OrigamiLocationProvider : NSObject <CLLocationManagerDelegate>
// The process pool owns this object and the WebKit manager. Do not retain either
// from the provider, which would keep a private browsing session alive forever.
@property const void *webManager;
@property(strong) CLLocationManager *locationManager;
@property BOOL active;
@property BOOL updating;
@property BOOL highAccuracy;
- (CLLocationManager *)makeLocationManager;
- (void)start;
- (void)stop;
- (void)applyAuthorization;
@end

@implementation OrigamiLocationProvider
- (CLLocationManager *)makeLocationManager { return [CLLocationManager new]; }
- (void)fail:(NSString *)message {
    if (!self.active) return;
    const void *text = WKStringCreateWithCFString((__bridge CFStringRef)message);
    WKGeolocationManagerProviderDidFailToDeterminePositionWithErrorMessage(self.webManager, text);
    WKRelease(text);
}
- (void)start {
    self.active = YES;
    if (!self.locationManager) self.locationManager = [self makeLocationManager];
    self.locationManager.delegate = self;
    self.locationManager.desiredAccuracy = self.highAccuracy ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters;
    [self applyAuthorization];
    if ([CLLocationManager locationServicesEnabled] && self.locationManager.authorizationStatus == kCLAuthorizationStatusNotDetermined)
        [self.locationManager requestWhenInUseAuthorization];
}
- (void)stop {
    self.active = NO;
    self.updating = NO;
    [self.locationManager stopUpdatingLocation];
    self.locationManager.delegate = nil;
}
- (void)applyAuthorization {
    if (!self.active) return;
    if (![CLLocationManager locationServicesEnabled]) {
        [self fail:@"Location Services are disabled in System Settings → Privacy & Security."];
        return;
    }
    switch (self.locationManager.authorizationStatus) {
        case kCLAuthorizationStatusNotDetermined: return;
        case kCLAuthorizationStatusDenied:
        case kCLAuthorizationStatusRestricted:
            [self.locationManager stopUpdatingLocation];
            self.updating = NO;
            [self fail:@"Allow Origami to use Location Services in System Settings → Privacy & Security → Location Services."];
            return;
        case kCLAuthorizationStatusAuthorized:
            if (!self.updating) {
                self.updating = YES;
                [self.locationManager startUpdatingLocation];
            }
            return;
        default:
            [self fail:@"Location authorization is unavailable."];
            return;
    }
}
- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager {
    if (manager == self.locationManager) [self applyAuthorization];
}
- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    if (!self.active || manager != self.locationManager) return;
    CLLocation *location = locations.lastObject;
    if (!location || location.horizontalAccuracy < 0 || !CLLocationCoordinate2DIsValid(location.coordinate)) return;
    const void *position = WKGeolocationPositionCreate(location.timestamp.timeIntervalSince1970,
        location.coordinate.latitude, location.coordinate.longitude, location.horizontalAccuracy);
    WKGeolocationManagerProviderDidChangePosition(self.webManager, position);
    WKRelease(position);
}
- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
    if (manager != self.locationManager) return;
    // Core Location uses LocationUnknown while it is still obtaining a fix.
    if ([error.domain isEqualToString:kCLErrorDomain] && error.code == kCLErrorLocationUnknown) return;
    if ([error.domain isEqualToString:kCLErrorDomain] && error.code == kCLErrorDenied) {
        [self.locationManager stopUpdatingLocation];
        self.updating = NO;
    }
    [self fail:error.localizedDescription];
}
- (void)dealloc {
    _locationManager.delegate = nil;
    [_locationManager stopUpdatingLocation];
}
@end

static void startLocation(const void *manager, const void *context) {
    [(__bridge OrigamiLocationProvider *)context start];
}
static void stopLocation(const void *manager, const void *context) {
    [(__bridge OrigamiLocationProvider *)context stop];
}
static void setAccuracy(const void *manager, bool highAccuracy, const void *context) {
    OrigamiLocationProvider *provider = (__bridge OrigamiLocationProvider *)context;
    provider.highAccuracy = highAccuracy;
    provider.locationManager.desiredAccuracy = highAccuracy ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters;
}
static char providerKey;
void origami_geolocation_configure(void *value) {
    WKWebViewConfiguration *configuration = (__bridge WKWebViewConfiguration *)value;
    WKProcessPool *pool = configuration.processPool;
    if (objc_getAssociatedObject(pool, &providerKey)) return;
    OrigamiLocationProvider *provider = [OrigamiLocationProvider new];
    provider.webManager = WKContextGetGeolocationManager((__bridge const void *)pool);
    objc_setAssociatedObject(pool, &providerKey, provider, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    GeolocationProvider callbacks = { {1, (__bridge const void *)provider}, startLocation, stopLocation, setAccuracy };
    WKGeolocationManagerSetProvider(provider.webManager, &callbacks.base);
}
