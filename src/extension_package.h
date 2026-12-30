#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Prepare only: no extension code executes and no permission is granted.
/// Source is a Chrome Web Store detail URL or an exact 32-character a-p ID.
/// stagingRoot must be a profile-owned local directory, not a symlink.
/// Completion runs exactly once on the main queue. Retain/cancel the progress
/// object when the requesting view/session closes. Failure/cancellation removes
/// temporary files. On success the caller owns packageDirectory and must either
/// remove it on rejection or atomically move it into its installation registry.
/// Consent must happen after showing the returned package metadata and before
/// loading/activating the package. Only grantableHostPermissions may be granted;
/// the requested hostPermissions list may additionally contain denied schemes.
NSProgress *BRPrepareChromeWebStorePackage(
    NSString *source,
    NSURL *stagingRoot,
    void (^completion)(NSURL * _Nullable packageDirectory,
                       NSString * _Nullable extensionID,
                       NSDictionary * _Nullable metadata,
                       NSError * _Nullable error));

/// Strict source validation; returns nil for non-store URLs, malformed IDs,
/// credentials, fragments, extra path components or an unexpected URL port.
NSString * _Nullable BRChromeWebStoreID(NSString *source);

#if ORIGAMI_EXTENSION_PACKAGE_TESTING
/// Synchronous original-fixture entry point. Production always additionally
/// requires Google's CRX3 publisher proof; fixtures use generated developer keys.
NSDictionary * _Nullable BRPrepareExtensionPackageFixture(
    NSData *data, NSString *expectedID, NSURL *stagingRoot,
    BOOL requirePublisher, NSURL * _Nullable * _Nonnull packageDirectory, NSError **error);
BOOL BRPackageDownloadURLIsAllowedFixture(NSURL *url);
#endif

NS_ASSUME_NONNULL_END
