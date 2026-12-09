#import <Foundation/Foundation.h>
#import "LIKCore.h"
#import "LIKNetwork.h"
#import "LIKSecrets.h"
#import "LIKDiscovery.h"
static void require(BOOL ok, NSString *message) {
    if (!ok) { NSLog(@"FAIL: %@", message); exit(1); }
}
int main(void) {
    @autoreleasepool {
        NSString *suite = [@"uk.co.ryvor.lik.test." stringByAppendingString:[[NSUUID UUID] UUIDString]];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        LIKPreferences *a = [[LIKPreferences alloc] initWithDefaults:defaults namespace:@"a"];
        LIKPreferences *b = [[LIKPreferences alloc] initWithDefaults:defaults namespace:@"b"];
        [a setObject:@"value" forKey:@"k"];
        BOOL settingsOK = [[a objectForKey:@"k"] isEqual:@"value"] && ![b objectForKey:@"k"];
        [a setObject:nil forKey:@"k"];
        settingsOK = settingsOK && ![a objectForKey:@"k"];
        [defaults removePersistentDomainForName:suite];
        require(settingsOK, @"preferences isolation and removal");
        LIKHTTPClient *client = [LIKHTTPClient new];
        __block NSUInteger calls = 0;
        __block BOOL passed = NO;
        id<LIKCancellable> op = [client sendRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"http://example.invalid/"]] completion:^(id json, NSInteger status, NSError *error) {
            calls++;
            passed = [NSThread isMainThread] && !json && status == 0 && [error.domain isEqual:LIKErrorDomain] && error.code == LIKErrorInsecureTransport;
        }];
        require(!op, @"insecure request rejected without task");
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!calls && [deadline timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }
        require(calls == 1 && passed, @"HTTP guard completion");
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        require(calls == 1, @"completion delivered once");
        // Link and initialize adapters without touching the user's keychain/network.
        require([[LIKKeychain alloc] initWithService:suite] != nil, @"Keychain adapter");
        LIKDiscovery *discovery = [LIKDiscovery new]; [discovery stop];
        NSLog(@"Native smoke tests passed");
    }
    return 0;
}
