#import <Foundation/Foundation.h>
typedef void (^LIKDiscoveryUpdate)(NSArray<NSNetService *> *services, NSError *error);
/* Main thread only. Results are untrusted advertisements; resolve and authenticate in app. */
@interface LIKDiscovery : NSObject
- (void)startWithType:(NSString *)type update:(LIKDiscoveryUpdate)update;
- (void)stop;
@end
