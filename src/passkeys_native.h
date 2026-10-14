#import <Foundation/Foundation.h>

NSDictionary *BRPasskeyRequest(NSArray *requests, NSString **error);

@interface BRTunnelSocket : NSObject <NSURLSessionWebSocketDelegate>
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionWebSocketTask *socket;
@property(nonatomic, copy) void (^opened)(void);
@property(nonatomic, copy) void (^message)(NSData *);
@property(nonatomic, copy) void (^failed)(NSString *);
@property(nonatomic) BOOL closed, ready, receiving;
- (instancetype)initWithURL:(NSURL *)url;
- (void)start;
- (void)send:(NSData *)data completion:(void (^)(void))completion;
- (void)receive;
- (void)close;
@end
