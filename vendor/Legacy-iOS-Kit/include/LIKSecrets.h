#import <Foundation/Foundation.h>
#import <Security/Security.h>

@protocol LIKSecretStore <NSObject>
- (OSStatus)saveData:(NSData *)data forKey:(NSString *)key;
- (NSData *)dataForKey:(NSString *)key status:(OSStatus *)status;
- (OSStatus)removeDataForKey:(NSString *)key;
@end
@interface LIKKeychain : NSObject <LIKSecretStore>
/* Supply a unique app bundle identifier, never a shared service name. */
- (instancetype)initWithService:(NSString *)service NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end
