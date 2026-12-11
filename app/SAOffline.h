#import <Foundation/Foundation.h>

@interface SAOffline : NSObject
// Returns a deterministic response, or nil for an unsupported request.
+ (NSString *)replyForText:(NSString *)text defaults:(NSUserDefaults *)defaults now:(NSDate *)now;
+ (NSDate *)timerDeadline:(NSUserDefaults *)defaults;
+ (BOOL)consumeExpiredTimer:(NSUserDefaults *)defaults now:(NSDate *)now;
@end
@interface SAWorker : NSObject
- (void)cancel;
- (NSString *)transcribe:(NSData *)wav;
- (NSString *)generate:(NSString *)prompt context:(NSUInteger)context;
+ (BOOL)speechInstalled;
+ (BOOL)modelInstalled;
+ (BOOL)bundledModelInstalled;
@end
