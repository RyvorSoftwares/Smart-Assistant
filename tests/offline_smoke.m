#import <Foundation/Foundation.h>
#import "SAOffline.h"
#include <stdio.h>
#define CHECK(x) do { if(!(x)){ NSLog(@"Failed at line %d",__LINE__);return 1;} }while(0)
int main(void){@autoreleasepool {
    NSUserDefaults *d=[[NSUserDefaults alloc] initWithSuiteName:@"smart.offline.tests"];
    [d removePersistentDomainForName:@"smart.offline.tests"];
    NSDate *now=[NSDate dateWithTimeIntervalSince1970:1000];
    CHECK([[SAOffline replyForText:@"What is 7 times 6?" defaults:d now:now] isEqual:@"42"]);
    CHECK([[SAOffline replyForText:@"what is 9 divided by zero" defaults:d now:now] containsString:@"zero"]);
    CHECK([[SAOffline replyForText:@"set a timer for five minutes" defaults:d now:now] containsString:@"Timer set"]);
    CHECK([[SAOffline timerDeadline:d] timeIntervalSinceDate:now]==300);
    CHECK(![SAOffline consumeExpiredTimer:d now:now]);
    CHECK([SAOffline consumeExpiredTimer:d now:[now dateByAddingTimeInterval:301]]);
    CHECK([SAOffline timerDeadline:d]==nil);
    CHECK([SAOffline replyForText:@"remember Buy Milk" defaults:d now:now]!=nil);
    CHECK([[SAOffline replyForText:@"show notes" defaults:d now:now] isEqual:@"Buy Milk"]);
    CHECK([SAOffline replyForText:@"turn on the lights" defaults:d now:now]==nil);
    CHECK([SAOffline replyForText:@"explain the universe" defaults:d now:now]==nil);
    [d removePersistentDomainForName:@"smart.offline.tests"];
    puts("Offline command tests passed");return 0;
}}
