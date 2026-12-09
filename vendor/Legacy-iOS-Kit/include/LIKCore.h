#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString * const LIKVersion;
FOUNDATION_EXPORT NSString * const LIKErrorDomain;
typedef NS_ENUM(NSInteger, LIKErrorCode) {
    LIKErrorInvalidRequest = 1,
    LIKErrorHTTPStatus = 2,
    LIKErrorInvalidResponse = 3,
    LIKErrorInsecureTransport = 4,
    LIKErrorResponseTooLarge = 5
};

@protocol LIKSettings <NSObject>
- (id)objectForKey:(NSString *)key;
- (void)setObject:(id)value forKey:(NSString *)key;
@end

@interface LIKPreferences : NSObject <LIKSettings>
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults namespace:(NSString *)name NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end
