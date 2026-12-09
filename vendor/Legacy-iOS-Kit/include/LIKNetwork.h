#import <Foundation/Foundation.h>
#import "LIKCore.h"

typedef void (^LIKJSONCompletion)(id json, NSInteger status, NSError *error);
@protocol LIKCancellable <NSObject>
- (void)cancel;
@end
@protocol LIKTransport <NSObject>
/* Completion on main queue, exactly once, including cancellation. */
- (id<LIKCancellable>)sendRequest:(NSURLRequest *)request completion:(LIKJSONCompletion)completion;
@end

@interface LIKHTTPClient : NSObject <LIKTransport>
/* HTTP is disabled by default; enable only for explicitly trusted local endpoints. No redirects. */
- (instancetype)initWithAllowsInsecureHTTP:(BOOL)allowsHTTP NS_DESIGNATED_INITIALIZER;
- (instancetype)init;
@end
