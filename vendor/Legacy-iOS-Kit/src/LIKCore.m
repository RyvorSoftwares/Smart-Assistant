#import "LIKCore.h"
NSString * const LIKVersion = @"0.1.0";
NSString * const LIKErrorDomain = @"uk.co.ryvor.legacyioskit";
@interface LIKPreferences ()
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, copy) NSString *prefix;
@end
@implementation LIKPreferences
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults namespace:(NSString *)name {
    NSParameterAssert(defaults && name.length);
    if ((self = [super init])) { _defaults = defaults; _prefix = [name stringByAppendingString:@"."]; }
    return self;
}
- (id)objectForKey:(NSString *)key { return [self.defaults objectForKey:[self.prefix stringByAppendingString:key]]; }
- (void)setObject:(id)value forKey:(NSString *)key {
    NSString *full = [self.prefix stringByAppendingString:key];
    if (value) [self.defaults setObject:value forKey:full]; else [self.defaults removeObjectForKey:full];
}
@end
