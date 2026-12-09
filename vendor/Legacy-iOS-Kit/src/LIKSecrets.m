#import "LIKSecrets.h"
@interface LIKKeychain ()
@property (nonatomic, copy) NSString *service;
@end
@implementation LIKKeychain
- (instancetype)initWithService:(NSString *)service {
    NSParameterAssert(service.length);
    if ((self = [super init])) _service = [service copy];
    return self;
}
- (NSDictionary *)query:(NSString *)key {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService:self.service,
             (__bridge id)kSecAttrAccount:key};
}
- (OSStatus)saveData:(NSData *)data forKey:(NSString *)key {
    if (!data || !key.length) return errSecParam;
    NSDictionary *query = [self query:key];
    NSDictionary *values = @{(__bridge id)kSecValueData:data,
      (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)values);
    if (status == errSecItemNotFound) {
        NSMutableDictionary *item = [query mutableCopy]; [item addEntriesFromDictionary:values];
        status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
        if (status == errSecDuplicateItem) status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)values);
    }
    return status;
}
- (NSData *)dataForKey:(NSString *)key status:(OSStatus *)status {
    if (!key.length) { if (status) *status = errSecParam; return nil; }
    NSMutableDictionary *query = [[self query:key] mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = NULL;
    OSStatus code = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status) *status = code;
    return CFBridgingRelease(result);
}
- (OSStatus)removeDataForKey:(NSString *)key {
    if (!key.length) return errSecParam;
    OSStatus code = SecItemDelete((__bridge CFDictionaryRef)[self query:key]);
    return code == errSecItemNotFound ? errSecSuccess : code;
}
@end
