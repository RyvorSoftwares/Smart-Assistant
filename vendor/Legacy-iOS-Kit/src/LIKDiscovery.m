#import "LIKDiscovery.h"
@interface LIKDiscovery () <NSNetServiceBrowserDelegate>
@property (nonatomic, strong) NSNetServiceBrowser *browser;
@property (nonatomic, strong) NSMutableArray<NSNetService *> *services;
@property (nonatomic, copy) LIKDiscoveryUpdate update;
@end
@implementation LIKDiscovery
- (void)startWithType:(NSString *)type update:(LIKDiscoveryUpdate)update {
    NSAssert([NSThread isMainThread], @"Main thread required");
    [self stop]; self.update = update; self.services = [NSMutableArray array];
    self.browser = [NSNetServiceBrowser new]; self.browser.delegate = self;
    [self.browser searchForServicesOfType:type inDomain:@"local."];
}
- (void)stop { self.browser.delegate = nil; [self.browser stop]; self.browser = nil; self.update = nil; self.services = nil; }
- (void)dealloc { [self stop]; }
- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didFindService:(NSNetService *)service moreComing:(BOOL)more {
    if (browser != self.browser) return;
    if (![self.services containsObject:service]) [self.services addObject:service];
    if (!more && self.update) self.update([self.services copy], nil);
}
- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didRemoveService:(NSNetService *)service moreComing:(BOOL)more {
    if (browser != self.browser) return;
    [self.services removeObject:service];
    if (!more && self.update) self.update([self.services copy], nil);
}
- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didNotSearch:(NSDictionary *)errorDict {
    if (browser != self.browser) return;
    LIKDiscoveryUpdate done = self.update;
    [self stop];
    if (done) done(@[], [NSError errorWithDomain:NSNetServicesErrorDomain code:[errorDict[NSNetServicesErrorCode] integerValue] userInfo:nil]);
}
@end
