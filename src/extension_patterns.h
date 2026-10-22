#import <Foundation/Foundation.h>
#import <WebKit/WKWebExtensionMatchPattern.h>

NS_ASSUME_NONNULL_BEGIN

/// Immutable, serializable host-access metadata. Safe to pass between queues.
@interface BRExtensionHostAccess : NSObject
@property(readonly, copy) NSArray<NSString *> *requested;
@property(readonly, copy) NSArray<NSString *> *optional;
@property(readonly, copy) NSArray<NSString *> *grants;
@property(readonly, copy) NSArray<NSString *> *warnings;
- (instancetype)init NS_UNAVAILABLE;
@end

/// Validates manifest host permissions, legacy permission patterns and content
/// script matches with WebKit. Expands broad schemes into HTTP(S), canonicalizes
/// hosts, and validates optional/excluded patterns without granting them.
/// May run on a worker queue; WebKit parsing is synchronously marshalled to main.
/// The main thread must remain available while awaiting a worker's result.
BRExtensionHostAccess * _Nullable BRParseExtensionHostAccess(id manifest, NSError **error);

/// Main-thread only. Revalidates saved/reviewed grants with the same parser.
/// Every grant must be HTTP(S) and present in the installed manifest's canonical
/// grant list. Returns the complete typed set or an error, never partial grants.
NSArray<WKWebExtensionMatchPattern *> * _Nullable BRResolveExtensionHostGrants(
    id reviewed, BRExtensionHostAccess *manifestAccess, NSError **error);

NS_ASSUME_NONNULL_END
