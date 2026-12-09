#import "LIKNetwork.h"
static NSError *LIKFailure(LIKErrorCode code) {
    return [NSError errorWithDomain:LIKErrorDomain code:code userInfo:nil];
}
@interface LIKOperation : NSObject <LIKCancellable, NSURLSessionDataDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, strong) NSMutableData *buffer;
@property (nonatomic, copy) LIKJSONCompletion completion;
@property (nonatomic) NSInteger status;
@property (nonatomic, strong) NSError *failure;
@end
@implementation LIKOperation
- (void)cancel { [self.task cancel]; }
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
 willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
 didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    if (![response isKindOfClass:[NSHTTPURLResponse class]]) {
        self.failure = LIKFailure(LIKErrorInvalidResponse);
    } else {
        self.status = [(NSHTTPURLResponse *)response statusCode];
        if (self.status < 200 || self.status >= 300) self.failure = LIKFailure(LIKErrorHTTPStatus);
        else if (response.expectedContentLength > 2 * 1024 * 1024) self.failure = LIKFailure(LIKErrorResponseTooLarge);
    }
    completionHandler(self.failure ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (data.length > 2 * 1024 * 1024 - self.buffer.length) {
        self.failure = LIKFailure(LIKErrorResponseTooLarge); [task cancel]; return;
    }
    [self.buffer appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSError *resultError = self.failure ?: error;
    id json = nil;
    if (!resultError && self.buffer.length) {
        json = [NSJSONSerialization JSONObjectWithData:self.buffer options:NSJSONReadingAllowFragments error:&resultError];
    }
    LIKJSONCompletion done = self.completion;
    self.completion = nil;
    NSInteger status = self.status;
    [session finishTasksAndInvalidate];
    self.task = nil;
    self.session = nil;
    if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(json, status, resultError); });
}
@end

@interface LIKHTTPClient ()
@property (nonatomic) BOOL allowsHTTP;
@end
@implementation LIKHTTPClient
- (instancetype)init { return [self initWithAllowsInsecureHTTP:NO]; }
- (instancetype)initWithAllowsInsecureHTTP:(BOOL)allowsHTTP {
    if ((self = [super init])) _allowsHTTP = allowsHTTP;
    return self;
}
- (id<LIKCancellable>)sendRequest:(NSURLRequest *)request completion:(LIKJSONCompletion)completion {
    NSParameterAssert(completion);
    NSString *scheme = request.URL.scheme.lowercaseString;
    BOOL https = [scheme isEqualToString:@"https"];
    BOOL http = [scheme isEqualToString:@"http"];
    NSError *error = nil;
    if (!request.URL.host.length || request.URL.user || request.URL.password || (!https && !http)) error = LIKFailure(LIKErrorInvalidRequest);
    else if (http && !self.allowsHTTP) error = LIKFailure(LIKErrorInsecureTransport);
    if (error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, 0, error); });
        return nil;
    }
    LIKOperation *op = [LIKOperation new];
    op.buffer = [NSMutableData data];
    op.completion = completion;
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 15;
    config.timeoutIntervalForResource = 30;
    config.HTTPShouldSetCookies = NO;
    config.URLCredentialStorage = nil;
    config.URLCache = nil;
    NSOperationQueue *queue = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = 1;
    op.session = [NSURLSession sessionWithConfiguration:config delegate:op delegateQueue:queue];
    op.task = [op.session dataTaskWithRequest:request];
    [op.task resume];
    return op;
}
@end
