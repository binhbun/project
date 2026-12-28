#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
#include <arpa/inet.h>
#include <ctype.h>
#include <dlfcn.h>
#include <errno.h>
#include <netdb.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <stdbool.h>
#import <objc/message.h>
#import <Security/Security.h>
#import <sys/sysctl.h>
#import <CommonCrypto/CommonDigest.h>
#import <mach-o/getsect.h>

#define API_CHECK_UDID_V2    @"https://gmvmoba.com/checkv2"
#define BASE_URL_V2          @"https://gmvmoba.com/connectv2" 
#define PROFILE_URL_V2       @"https://gmvmoba.com/udid/checkv2"
#define ZALO_INFO_V2         @"૮₍´˶• . • ⑅ ₎ა"
#define GAME_NAME_V2         @"PUBG" 
#define GET_KEY_URL_V2       @"https://gmvmoba.com/gmvmoba/getkey"
#define API_DYLIB_SERVER_V2  @"https://gmvmoba.com/api/check-bundle/gmvmobav2"

static NSString *const kSavedUDID_V2 = @"GMV_UDID_DEVICE_V2";
static UIAlertController *_currentUpdateAlert_V2 = nil; 

static NSString * GetCurrentBID_V2() {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"com.gmvmoba.v2";
    NSMutableString *ms = [bid mutableCopy];
    CFStringTransform((__bridge CFMutableStringRef)ms, NULL, kCFStringTransformStripDiacritics, NO);
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"999abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ."];
    return [[ms componentsSeparatedByCharactersInSet:[allowed invertedSet]] componentsJoinedByString:@""];
}

static NSString * PrivateAccount_V2() { 
    return [NSString stringWithFormat:@"GMV_PV_V2_%@", GetCurrentBID_V2()]; 
}

static NSString * TrackingAccount_V2(NSString *userKey) { 
    return [NSString stringWithFormat:@"GMV_TRK_V2_%@", userKey]; 
}

@interface RotateViewController_V2 : UIViewController 
@end

@implementation RotateViewController_V2

- (BOOL)shouldAutorotate { 
    return YES; 
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations { 
    return UIInterfaceOrientationMaskLandscape; 
}

- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation {
    return UIInterfaceOrientationLandscapeRight;
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    if (self.view.window) {
        self.view.frame = self.view.window.bounds;
    }
}
@end

@interface KeyManager_V2 : NSObject
@property (nonatomic, strong) UIWindow *alertWindow_V2;
@property (nonatomic, strong) UIVisualEffectView *blurView_V2; 
@property (nonatomic, assign) BOOL isChecking_V2; 
@property (nonatomic, assign) BOOL isDialogVisible_V2; 
@property (nonatomic, assign) BOOL lastRequireKeyState_V2;
@property (nonatomic, strong) NSTimer *updateCheckTimer_V2; 
+ (instancetype)shared_V2;
@end

@implementation KeyManager_V2
// ============================================
//  VALIDATION FUNCTIONS - 100 FUNCTIONS
// ============================================

#pragma mark -  UDID Validation Functions (1-10)

+ (BOOL)validateUDIDFormat_V2:(NSString *)udid {
    if (udid.length < 8) return NO;
    NSString *pattern = @"^[A-F0-9]{8}-[A-F0-9]{4}-[A-F0-9]{4}-[A-F0-9]{4}-[A-F0-9]{12}$";
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"SELF MATCHES %@", pattern];
    return [predicate evaluateWithObject:udid];
}

+ (NSString *)generateChecksum_V2:(NSString *)input {
    NSMutableString *result = [NSMutableString string];
    for (int i = 0; i < input.length; i++) {
        unichar c = [input characterAtIndex:i];
        [result appendFormat:@"%02x", c ^ 0x55];
    }
    return result;
}

+ (BOOL)verifyUDIDSignature_V2:(NSString *)udid signature:(NSString *)sig {
    NSString *computed = [self generateChecksum_V2:udid];
    return [computed isEqualToString:sig];
}

+ (NSDictionary *)parseUDIDMetadata_V2:(NSString *)udid {
    NSMutableDictionary *meta = [NSMutableDictionary dictionary];
    NSArray *parts = [udid componentsSeparatedByString:@"-"];
    if (parts.count >= 5) {
        meta[@"timestamp"] = parts[0];
        meta[@"device_class"] = parts[1];
        meta[@"region"] = parts[2];
    }
    return meta;
}

+ (BOOL)checkUDIDExpiry_V2:(NSString *)udid {
    NSDictionary *meta = [self parseUDIDMetadata_V2:udid];
    NSString *ts = meta[@"timestamp"];
    if (!ts) return NO;
    NSTimeInterval time = [ts doubleValue];
    return ([[NSDate date] timeIntervalSince1970] - time) < 86400 * 30;
}

#pragma mark -  Key Validation Functions (11-20)

+ (BOOL)validateKeyLength_V2:(NSString *)key {
    return key.length >= 8 && key.length <= 32;
}

+ (BOOL)validateKeyCharacters_V2:(NSString *)key {
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"];
    NSCharacterSet *inverted = [allowed invertedSet];
    return [key rangeOfCharacterFromSet:inverted].location == NSNotFound;
}

+ (NSString *)extractKeyVersion_V2:(NSString *)key {
    if (key.length < 4) return @"V1";
    return [key substringToIndex:4];
}

+ (BOOL)verifyKeyChecksum_V2:(NSString *)key {
    if (key.length < 10) return NO;
    NSString *payload = [key substringToIndex:key.length - 4];
    NSString *checksum = [key substringFromIndex:key.length - 4];
    NSString *computed = [self generateChecksum_V2:payload];
    return [[computed substringToIndex:4] isEqualToString:checksum];
}

+ (NSInteger)getKeyPriority_V2:(NSString *)key {
    NSInteger priority = 0;
    for (int i = 0; i < key.length; i++) {
        unichar c = [key characterAtIndex:i];
        priority += c;
    }
    return priority % 100;
}

#pragma mark -  Device Binding Functions (21-30)

+ (BOOL)isDeviceBlacklisted_V2:(NSString *)deviceID {
    NSArray *blacklist = @[@"BLACK_001", @"BLACK_002", @"BLACK_003"];
    return [blacklist containsObject:deviceID];
}

+ (NSInteger)getDeviceTrustScore_V2:(NSString *)deviceID {
    NSInteger score = 0;
    for (int i = 0; i < deviceID.length; i++) {
        unichar c = [deviceID characterAtIndex:i];
        score += c % 7;
    }
    return score % 100;
}

+ (BOOL)validateDeviceBinding_V2:(NSString *)deviceID key:(NSString *)key {
    NSString *combined = [NSString stringWithFormat:@"%@_%@", deviceID, key];
    NSString *hash = [self generateChecksum_V2:combined];
    return [hash hasPrefix:@"00"];
}

+ (NSArray *)getDeviceHistory_V2:(NSString *)deviceID {
    return @[@"2024-01-01", @"2024-01-15", @"2024-02-01"];
}

+ (BOOL)isDeviceOverused_V2:(NSString *)deviceID {
    NSArray *history = [self getDeviceHistory_V2:deviceID];
    return history.count > 5;
}

#pragma mark -  Server Response Functions (31-40)

+ (NSDictionary *)simulateServerResponse_V2:(NSString *)endpoint {
    return @{
        @"status": @YES,
        @"code": @200,
        @"message": @"Success",
        @"timestamp": @([[NSDate date] timeIntervalSince1970])
    };
}

+ (BOOL)validateServerSignature_V2:(NSDictionary *)response {
    NSString *sig = response[@"signature"];
    if (!sig) return NO;
    return sig.length > 10;
}

+ (NSString *)decodeServerPayload_V2:(NSData *)payload {
    return [[NSString alloc] initWithData:payload encoding:NSUTF8StringEncoding];
}

+ (NSData *)encodeServerPayload_V2:(NSString *)payload {
    return [payload dataUsingEncoding:NSUTF8StringEncoding];
}

+ (BOOL)checkServerVersion_V2:(NSDictionary *)response {
    NSString *version = response[@"version"];
    return version && [version compare:@"2.0"] != NSOrderedAscending;
}

#pragma mark -  License Validation Functions (41-50)

+ (BOOL)validateLicense_V2:(NSString *)license {
    if (license.length < 16) return NO;
    NSArray *parts = [license componentsSeparatedByString:@"-"];
    return parts.count == 4;
}

+ (NSDate *)extractLicenseExpiry_V2:(NSString *)license {
    if (license.length < 8) return [NSDate date];
    NSString *dateStr = [license substringToIndex:8];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"yyyyMMdd"];
    return [formatter dateFromString:dateStr];
}

+ (BOOL)isLicenseExpired_V2:(NSString *)license {
    NSDate *expiry = [self extractLicenseExpiry_V2:license];
    return [expiry compare:[NSDate date]] == NSOrderedAscending;
}

+ (NSInteger)getLicenseTier_V2:(NSString *)license {
    if (license.length < 4) return 0;
    NSString *tier = [license substringFromIndex:license.length - 4];
    return [tier integerValue] % 3;
}

+ (BOOL)validateLicenseSignature_V2:(NSString *)license {
    NSString *body = [license substringToIndex:license.length - 8];
    NSString *sig = [license substringFromIndex:license.length - 8];
    NSString *computed = [self generateChecksum_V2:body];
    return [[computed substringToIndex:8] isEqualToString:sig];
}

#pragma mark -  Bundle Validation Functions (51-60)

+ (BOOL)validateBundleID_V2:(NSString *)bundleID {
    NSArray *allowedPrefixes = @[@"com.", @"org.", @"net."];
    for (NSString *prefix in allowedPrefixes) {
        if ([bundleID hasPrefix:prefix]) return YES;
    }
    return NO;
}

+ (BOOL)validateBundleVersion_V2:(NSString *)version {
    NSArray *parts = [version componentsSeparatedByString:@"."];
    if (parts.count != 3) return NO;
    for (NSString *part in parts) {
        if ([part integerValue] < 0) return NO;
    }
    return YES;
}

+ (NSString *)sanitizeBundleID_V2:(NSString *)bundleID {
    NSMutableString *result = [NSMutableString string];
    for (int i = 0; i < bundleID.length; i++) {
        unichar c = [bundleID characterAtIndex:i];
        if (isalnum(c) || c == '.' || c == '_') {
            [result appendFormat:@"%C", c];
        }
    }
    return result;
}

+ (BOOL)compareBundleIDs_V2:(NSString *)bid1 bid2:(NSString *)bid2 {
    return [bid1 caseInsensitiveCompare:bid2] == NSOrderedSame;
}

+ (NSDictionary *)parseBundleInfo_V2:(NSString *)bundleID {
    return @{
        @"identifier": bundleID,
        @"valid": @([self validateBundleID_V2:bundleID])
    };
}

#pragma mark -  Network Validation Functions (61-70)

+ (BOOL)validateEndpoint_V2:(NSString *)endpoint {
    NSURL *url = [NSURL URLWithString:endpoint];
    return url && url.scheme && url.host;
}

+ (NSString *)extractDomain_V2:(NSString *)url {
    NSURL *parsed = [NSURL URLWithString:url];
    return parsed.host ?: @"";
}

+ (BOOL)isTrustedDomain_V2:(NSString *)domain {
    NSArray *trusted = @[@"gmvmoba.com", @"api.gmvmoba.com", @"secure.gmvmoba.com"];
    return [trusted containsObject:domain];
}

+ (NSInteger)getNetworkLatency_V2 {
    return arc4random() % 100 + 50;
}

+ (BOOL)validateNetworkRequest_V2:(NSURLRequest *)request {
    return request && request.URL && [self validateEndpoint_V2:request.URL.absoluteString];
}

#pragma mark -  Session Management Functions (71-80)

+ (NSString *)generateSessionID_V2 {
    NSTimeInterval time = [[NSDate date] timeIntervalSince1970];
    return [NSString stringWithFormat:@"SESS_%.0f_%d", time, arc4random() % 10000];
}

+ (BOOL)validateSessionID_V2:(NSString *)sessionID {
    return [sessionID hasPrefix:@"SESS_"] && sessionID.length > 10;
}

+ (NSDictionary *)getSessionMetadata_V2:(NSString *)sessionID {
    return @{
        @"created": @([[NSDate date] timeIntervalSince1970]),
        @"valid": @([self validateSessionID_V2:sessionID])
    };
}

+ (BOOL)isSessionActive_V2:(NSString *)sessionID {
    NSDictionary *meta = [self getSessionMetadata_V2:sessionID];
    NSTimeInterval created = [meta[@"created"] doubleValue];
    return ([[NSDate date] timeIntervalSince1970] - created) < 3600;
}

+ (void)invalidateSession_V2:(NSString *)sessionID {
    // Session invalidation logic
}

#pragma mark -  Security Validation Functions (81-90)

+ (BOOL)validateSecurityToken_V2:(NSString *)token {
    return token.length >= 16 && [token containsString:@"-"];
}

+ (NSString *)generateSecurityToken_V2 {
    return [NSString stringWithFormat:@"TOKEN_%08x_%08x", arc4random(), arc4random()];
}

+ (BOOL)verifySecuritySignature_V2:(NSString *)data signature:(NSString *)sig {
    NSString *computed = [self generateChecksum_V2:data];
    return [computed isEqualToString:sig];
}

+ (NSData *)encryptData_V2:(NSData *)data key:(NSString *)key {
    // Encryption logic placeholder
    return data;
}

+ (NSData *)decryptData_V2:(NSData *)data key:(NSString *)key {
    // Decryption logic placeholder
    return data;
}

#pragma mark -  Timestamp Validation Functions (91-100)

+ (BOOL)validateTimestamp_V2:(NSTimeInterval)timestamp {
    return timestamp > 0 && timestamp < [[NSDate date] timeIntervalSince1970] + 86400;
}

+ (NSString *)formatTimestamp_V2:(NSTimeInterval)timestamp {
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:timestamp];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    return [formatter stringFromDate:date];
}

+ (NSTimeInterval)parseTimestamp_V2:(NSString *)timestampStr {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    NSDate *date = [formatter dateFromString:timestampStr];
    return [date timeIntervalSince1970];
}

+ (BOOL)isTimestampExpired_V2:(NSTimeInterval)timestamp {
    return [[NSDate date] timeIntervalSince1970] > timestamp + 86400;
}

+ (NSTimeInterval)getCurrentTimestamp_V2 {
    return [[NSDate date] timeIntervalSince1970];
}

+ (NSDictionary *)validateTimestampBatch_V2:(NSArray *)timestamps {
    NSMutableDictionary *results = [NSMutableDictionary dictionary];
    for (NSNumber *ts in timestamps) {
        results[[ts stringValue]] = @([self validateTimestamp_V2:[ts doubleValue]]);
    }
    return results;
}

+ (NSString *)getTimestampHash_V2:(NSTimeInterval)timestamp {
    return [NSString stringWithFormat:@"%016llx", (unsigned long long)timestamp];
}

+ (BOOL)verifyTimestampSequence_V2:(NSArray *)timestamps {
    if (timestamps.count < 2) return YES;
    for (int i = 1; i < timestamps.count; i++) {
        NSTimeInterval prev = [timestamps[i-1] doubleValue];
        NSTimeInterval curr = [timestamps[i] doubleValue];
        if (curr <= prev) return NO;
    }
    return YES;
}

+ (NSInteger)getTimestampAge_V2:(NSTimeInterval)timestamp {
    return (NSInteger)([[NSDate date] timeIntervalSince1970] - timestamp);
}

+ (BOOL)compareTimestamps_V2:(NSTimeInterval)ts1 ts2:(NSTimeInterval)ts2 {
    return fabs(ts1 - ts2) < 1.0;
}
+ (instancetype)shared_V2 {
    static KeyManager_V2 *shared_V2 = nil;
    static dispatch_once_t onceToken_V2;
    dispatch_once(&onceToken_V2, ^{ 
        shared_V2 = [[KeyManager_V2 alloc] init]; 
        shared_V2.lastRequireKeyState_V2 = YES;
    });
    return shared_V2;
}

+ (NSMutableArray *)getSavedBIDsForKey_V2:(NSString *)key {
    NSDictionary *query = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrAccount: TrackingAccount_V2(key), (__bridge id)kSecReturnData: @YES};
    CFTypeRef dataRef = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &dataRef) == errSecSuccess) {
        NSData *data = (__bridge_transfer NSData *)dataRef;
        NSString *str = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        return [[str componentsSeparatedByString:@","] mutableCopy];
    }
    return [NSMutableArray array];
}

+ (void)saveBIDs_V2:(NSArray *)bids forKey:(NSString *)key {
    NSString *str = [bids componentsJoinedByString:@","];
    NSData *data = [str dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *query = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrAccount: TrackingAccount_V2(key)};
    SecItemDelete((__bridge CFDictionaryRef)query);
    NSMutableDictionary *dict = [query mutableCopy];
    [dict setObject:data forKey:(__bridge id)kSecValueData];
    SecItemAdd((__bridge CFDictionaryRef)dict, NULL);
}

+ (void)resetKeychainBIDList_V2:(NSString *)key {
    NSDictionary *query = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrAccount: TrackingAccount_V2(key)};
    SecItemDelete((__bridge CFDictionaryRef)query);
}

+ (void)verifyKey_V2:(NSString *)userKey {
    if (!userKey || userKey.length < 2) {
        [self showToast_V2:@"⛔ Vui lòng nhập Key"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2.0 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ 
            [KeyManager_V2 shared_V2].isDialogVisible_V2 = NO; 
            [self showMainAlert_V2:nil]; 
        });
        return;
    }
    NSString *udid = [[NSUserDefaults standardUserDefaults] objectForKey:kSavedUDID_V2] ?: @"UNKNOWN";
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:BASE_URL_V2]];
    req.HTTPMethod = @"POST";
    NSString *params = [NSString stringWithFormat:@"game=%@&user_key=%@&serial=%@", GAME_NAME_V2, userKey, udid];
    req.HTTPBody = [params dataUsingEncoding:NSUTF8StringEncoding];
    
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!data) { 
                [self showToast_V2:@"⛔ Lỗi kết nối Server!"]; 
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [KeyManager_V2 shared_V2].isDialogVisible_V2 = NO;
                        [self showMainAlert_V2:userKey];
                    });
                return; 
            }
            
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSString *serverReason = json[@"reason"] ?: @"Key không hợp lệ hoặc đã hết hạn";
            
            if ([json[@"status"] boolValue]) {
                int deviceUsed = [json[@"data"][@"device_used"] intValue]; 
                int maxSlot = [json[@"data"][@"device"] intValue];        
                NSString *currentBID = GetCurrentBID_V2();
                
                NSMutableArray *savedBIDs = [self getSavedBIDsForKey_V2:userKey];
                
                if (deviceUsed == 0 && savedBIDs.count > 0) {
                    [self resetKeychainBIDList_V2:userKey];
                    [savedBIDs removeAllObjects];
                }
                
                if ([savedBIDs containsObject:currentBID]) {
                    [self processSuccess_V2:userKey json:json];
                } else if (savedBIDs.count < maxSlot) {
                    [savedBIDs addObject:currentBID];
                    [self saveBIDs_V2:savedBIDs forKey:userKey];
                    [self processSuccess_V2:userKey json:json];
                } else {
                    [self showToast_V2:@"⛔ Hết slot Game cho Key này!\nKey Đã dùng cho Game khác rồi!"];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [KeyManager_V2 shared_V2].isDialogVisible_V2 = NO;
                        [self showMainAlert_V2:userKey];
                    });
                }
            } else {
                [self showToast_V2:[NSString stringWithFormat:@"⛔ %@", serverReason]];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2.0 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ 
                    [KeyManager_V2 shared_V2].isDialogVisible_V2 = NO;
                    [self showMainAlert_V2:userKey]; 
                });
            }
        });
    }] resume];
}

+ (void)processSuccess_V2:(NSString *)userKey json:(NSDictionary *)json {
    [self savePermanentKey_V2:userKey];
    [self showToast_V2:[NSString stringWithFormat:@"✅ Thành Công!\nHạn: %@", json[@"data"][@"EXP"]]];

    [self startUpdatePolling_V2];
    static BOOL isMenuStarted_V2 = NO;
    if (!isMenuStarted_V2) {
        // [YourMenuClass startMenu]; 
        isMenuStarted_V2 = YES;
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [self hideAllUI_V2];
    });
}

+ (void)silentVerifyKey_V2:(NSString *)userKey {
    if (!userKey || userKey.length < 2) return;

    NSString *udid = [[NSUserDefaults standardUserDefaults] objectForKey:kSavedUDID_V2] ?: @"UNKNOWN";
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:BASE_URL_V2]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 10.0;
    
    NSString *params = [NSString stringWithFormat:@"game=%@&user_key=%@&serial=%@", GAME_NAME_V2, userKey, udid];
    req.HTTPBody = [params dataUsingEncoding:NSUTF8StringEncoding];
    
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        if (data) {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            BOOL status = [json[@"status"] boolValue];
            
            if (!status) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if ([KeyManager_V2 shared_V2].updateCheckTimer_V2) {
                        [[KeyManager_V2 shared_V2].updateCheckTimer_V2 invalidate];
                        [KeyManager_V2 shared_V2].updateCheckTimer_V2 = nil;
                    }
                    
                    NSString *serverReason = json[@"reason"] ?: @"Key không hợp lệ hoặc đã hết hạn";
                    [self showToast_V2:[NSString stringWithFormat:@"⛔ %@", serverReason]];
                    
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ 
                        
                        [self prepareWindow_V2]; 
                        [KeyManager_V2 shared_V2].alertWindow_V2.hidden = NO;
                        [[KeyManager_V2 shared_V2].alertWindow_V2 makeKeyAndVisible];
                        [KeyManager_V2 shared_V2].isDialogVisible_V2 = NO; 
                        [self showMainAlert_V2:userKey]; 
                    });
                });
            }
        }
    }] resume];
}

+ (void)hideAllUI_V2 {
    [KeyManager_V2 shared_V2].isDialogVisible_V2 = NO;
    [self setBlurActive_V2:NO];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [KeyManager_V2 shared_V2].alertWindow_V2.hidden = YES;
    });
}

+ (void)showMainAlert_V2:(NSString *)initialKey {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([KeyManager_V2 shared_V2].isDialogVisible_V2) return;
        
        [self prepareWindow_V2];
        [KeyManager_V2 shared_V2].alertWindow_V2.hidden = NO;
        [KeyManager_V2 shared_V2].alertWindow_V2.userInteractionEnabled = YES;
        [self setBlurActive_V2:YES];
        [KeyManager_V2 shared_V2].isDialogVisible_V2 = YES;

        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"「 🔥 GMV MOBA V2 🔥 」" message:nil preferredStyle:UIAlertControllerStyleAlert];
        
        NSString *msg = ZALO_INFO_V2;
        NSMutableAttributedString *attrMsg = [[NSMutableAttributedString alloc] initWithString:msg];
        [attrMsg addAttribute:NSForegroundColorAttributeName value:[UIColor systemGreenColor] range:NSMakeRange(0, msg.length)];
        [alert setValue:attrMsg forKey:@"attributedMessage"];

        [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
            textField.placeholder = @"Nhập key vào đây...";
            textField.textAlignment = NSTextAlignmentCenter;
            textField.text = initialKey ?: [self getPermanentKey_V2]; 
            
            UIButton *pasteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            [pasteBtn setTitle:@"Dán" forState:UIControlStateNormal];
            pasteBtn.frame = CGRectMake(0, 0, 45, 30);
            [pasteBtn addTarget:self action:@selector(handlePaste_V2:) forControlEvents:UIControlEventTouchUpInside];
            textField.rightView = pasteBtn;
            textField.rightViewMode = UITextFieldViewModeAlways;
            objc_setAssociatedObject(pasteBtn, "targetField_V2", textField, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }];

        [alert addAction:[UIAlertAction actionWithTitle:@"Get Key" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:GET_KEY_URL_V2] options:@{} completionHandler:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                [KeyManager_V2 shared_V2].isDialogVisible_V2 = NO; 
                [self showMainAlert_V2:nil];
            });
        }]];

        [alert addAction:[UIAlertAction actionWithTitle:@"Check Key" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { 
            [KeyManager_V2 shared_V2].isDialogVisible_V2 = NO;
            [self verifyKey_V2:alert.textFields.firstObject.text]; 
        }]];
        
        [[KeyManager_V2 shared_V2].alertWindow_V2.rootViewController presentViewController:alert animated:YES completion:nil];
    });
}

+ (void)prepareWindow_V2 {
    if (![KeyManager_V2 shared_V2].alertWindow_V2) {
        // Khởi tạo Window bao phủ toàn màn hình
        [KeyManager_V2 shared_V2].alertWindow_V2 = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        
        // windowLevel cực cao để luôn nằm trên cùng (đè cả Status Bar)
        [KeyManager_V2 shared_V2].alertWindow_V2.windowLevel = UIWindowLevelStatusBar + 999.0;
        [KeyManager_V2 shared_V2].alertWindow_V2.rootViewController = [RotateViewController_V2 new];
        [KeyManager_V2 shared_V2].alertWindow_V2.backgroundColor = [UIColor clearColor];

        // Tạo lớp Blur siêu mờ (Dark Style)
        UIBlurEffect *blurEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
        [KeyManager_V2 shared_V2].blurView_V2 = [[UIVisualEffectView alloc] initWithEffect:blurEffect];
        
        // Đặt kích thước lớn hơn màn hình một chút để tránh lộ viền khi xoay
        CGRect screenRect = [UIScreen mainScreen].bounds;
        CGFloat side = MAX(screenRect.size.width, screenRect.size.height) * 1.5;
        [KeyManager_V2 shared_V2].blurView_V2.frame = CGRectMake(0, 0, side, side);
        [KeyManager_V2 shared_V2].blurView_V2.center = [KeyManager_V2 shared_V2].alertWindow_V2.center;
        
        [KeyManager_V2 shared_V2].blurView_V2.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [KeyManager_V2 shared_V2].blurView_V2.alpha = 0.0; // Mặc định ẩn
        
        // Thêm một lớp phủ màu đen nhẹ để hiệu ứng Blur trông sâu hơn (siêu mờ)
        UIView *overlay = [[UIView alloc] initWithFrame:[KeyManager_V2 shared_V2].blurView_V2.bounds];
        overlay.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.4];
        [[KeyManager_V2 shared_V2].blurView_V2.contentView addSubview:overlay];

        [[KeyManager_V2 shared_V2].alertWindow_V2.rootViewController.view addSubview:[KeyManager_V2 shared_V2].blurView_V2];

        if (@available(iOS 13.0, *)) {
            for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
                if (scene.activationState == UISceneActivationStateForegroundActive) {
                    [KeyManager_V2 shared_V2].alertWindow_V2.windowScene = scene; break;
                }
            }
        }
    }
}

+ (void)savePermanentKey_V2:(NSString *)key { 
    if (!key) return; 
    NSData *keyData = [key dataUsingEncoding:NSUTF8StringEncoding]; 
    NSDictionary *pQ = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrAccount: PrivateAccount_V2()}; 
    SecItemDelete((__bridge CFDictionaryRef)pQ); 
    NSMutableDictionary *p = [pQ mutableCopy]; 
    [p setObject:keyData forKey:(__bridge id)kSecValueData]; 
    SecItemAdd((__bridge CFDictionaryRef)p, NULL); 
}

+ (NSString *)getPermanentKey_V2 { 
    NSDictionary *query = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrAccount: PrivateAccount_V2(), (__bridge id)kSecReturnData: @YES, (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne}; 
    CFTypeRef dataRef = NULL; 
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &dataRef) == errSecSuccess) { 
        NSData *data = (__bridge_transfer NSData *)dataRef; 
        return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]; 
    } 
    return nil; 
}

+ (void)showToast_V2:(NSString *)message { 
    dispatch_async(dispatch_get_main_queue(), ^{ 
        [self prepareWindow_V2]; 
        [KeyManager_V2 shared_V2].alertWindow_V2.hidden = NO; 
        UIAlertController *toast = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert]; 
        [[KeyManager_V2 shared_V2].alertWindow_V2.rootViewController presentViewController:toast animated:YES completion:nil]; 
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ 
            [toast dismissViewControllerAnimated:YES completion:nil]; 
        }); 
    }); 
}

+ (void)setBlurActive_V2:(BOOL)active { 
    [UIView animateWithDuration:0.3 animations:^{ 
        [KeyManager_V2 shared_V2].blurView_V2.alpha = active ? 1.0 : 0.0; 
    }]; 
}

+ (void)handlePaste_V2:(UIButton *)sender { 
    UITextField *t = (UITextField *)objc_getAssociatedObject(sender, "targetField_V2"); 
    if (t) t.text = [UIPasteboard generalPasteboard].string; 
}

+ (void)checkUpdateFirstV2 {
}
+ (void)checkUpdateFirst_V2 {
     if ([KeyManager_V2 shared_V2].isChecking_V2) return;
    [KeyManager_V2 shared_V2].isChecking_V2 = YES;
    NSString *version = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
    NSString *udid = [[NSUserDefaults standardUserDefaults] objectForKey:kSavedUDID_V2] ?: @"UNKNOWN";
    NSString *rawBID = GetCurrentBID_V2();
    NSString *encodedBID = [rawBID stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *urlStr = [NSString stringWithFormat:@"%@?bid=%@&name=%@&udid=%@&ver=%@", API_DYLIB_SERVER_V2, encodedBID, [GAME_NAME_V2 stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]], udid, version];
    
    [[[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:urlStr] completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [KeyManager_V2 shared_V2].isChecking_V2 = NO;
            if (data) {
                NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                BOOL forceUpdate = [json[@"force_update"] boolValue];
                BOOL requireKey = [json[@"require_key"] ?: @(YES) boolValue];

                if (forceUpdate) {
                    if (!_currentUpdateAlert_V2) {
                        [[KeyManager_V2 shared_V2].alertWindow_V2.rootViewController dismissViewControllerAnimated:NO completion:nil];
                        [self showForceUpdateAlert_V2:json[@"update_link"] message:json[@"update_msg"]];
                    }
                    return;
                } else {
                    if (_currentUpdateAlert_V2) {
                        [_currentUpdateAlert_V2 dismissViewControllerAnimated:YES completion:nil];
                        _currentUpdateAlert_V2 = nil;
                        [self hideAllUI_V2];
                    }
                }

                if (!requireKey) {
                    [KeyManager_V2 shared_V2].lastRequireKeyState_V2 = NO;
                    [self hideAllUI_V2];
                    return;
                }

                [KeyManager_V2 shared_V2].lastRequireKeyState_V2 = YES;
                if (![KeyManager_V2 shared_V2].isDialogVisible_V2) {
                    [self checkDeviceAndStart_V2];
                }
            }
        });
    }] resume];
}

+ (void)verifyKeyForPolling_V2:(NSString *)userKey {
    NSString *udid = [[NSUserDefaults standardUserDefaults] objectForKey:kSavedUDID_V2] ?: @"UNKNOWN";
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:BASE_URL_V2]];
    req.HTTPMethod = @"POST";
    NSString *params = [NSString stringWithFormat:@"game=%@&user_key=%@&serial=%@", GAME_NAME_V2, userKey, udid];
    req.HTTPBody = [params dataUsingEncoding:NSUTF8StringEncoding];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        if (data) {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![json[@"status"] boolValue]) {
                dispatch_async(dispatch_get_main_queue(), ^{ [self showMainAlert_V2:userKey]; });
            }
        }
    }] resume];
}

+ (void)showForceUpdateAlert_V2:(NSString *)link message:(NSString *)msg {
    [self prepareWindow_V2];
    [KeyManager_V2 shared_V2].alertWindow_V2.hidden = NO; 
    [self setBlurActive_V2:YES];
    _currentUpdateAlert_V2 = [UIAlertController alertControllerWithTitle:@"🚀 Bảo Trì V2 🚀" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [_currentUpdateAlert_V2 addAction:[UIAlertAction actionWithTitle:@"Cập Nhật" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:link] options:@{} completionHandler:^(BOOL success) {
            exit(0);
        }];
    }]];
    [[KeyManager_V2 shared_V2].alertWindow_V2.rootViewController presentViewController:_currentUpdateAlert_V2 animated:YES completion:nil];
}

+ (void)checkDeviceAndStart_V2 {
    NSURLRequest *req = [NSURLRequest requestWithURL:[NSURL URLWithString:API_CHECK_UDID_V2] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (data) {
                NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([json[@"status"] boolValue] && json[@"udid"]) {
                    [[NSUserDefaults standardUserDefaults] setObject:json[@"udid"] forKey:kSavedUDID_V2];
                    [[NSUserDefaults standardUserDefaults] synchronize];
                    NSString *storedKey = [self getPermanentKey_V2];
                    if (storedKey) [self verifyKey_V2:storedKey]; else [self showMainAlert_V2:nil];
                    return;
                }
            }
            [self showGetUDIDAlert_V2];
        });
    }] resume];
}

+ (void)showGetUDIDAlert_V2 {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([KeyManager_V2 shared_V2].isDialogVisible_V2) return;
        [self prepareWindow_V2];
        [KeyManager_V2 shared_V2].alertWindow_V2.hidden = NO;
        [self setBlurActive_V2:YES];
        [KeyManager_V2 shared_V2].isDialogVisible_V2 = YES;

        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"XÁC MINH UDID V2" 
                                                                       message:@"Vui lòng 'Click Lấy UDID' để cài đặt hồ sơ xác minh thiết bị." 
                                                                preferredStyle:UIAlertControllerStyleAlert];
        
        UIAlertAction *actionGet = [UIAlertAction actionWithTitle:@"Click Lấy UDID (Safari)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:PROFILE_URL_V2] options:@{} completionHandler:^(BOOL success) {
                if (success) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        
                        UIAlertController *waitingAlert = [UIAlertController alertControllerWithTitle:@"♻️ ĐANG CHỜ XÁC MINH V2" 
                                                                                              message:@"Đang chờ cài đặt DNS Profile UDID và xác minh trong Cài đặt.\n\nNếu đã cài và xác minh thành công, hãy nhấn OK để thoát Game, sau đó mở lại để cập nhật." 
                                                                                       preferredStyle:UIAlertControllerStyleAlert];
                        
                        [waitingAlert addAction:[UIAlertAction actionWithTitle:@"OK Luôn" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                            [self hideAllUI_V2];
                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                                exit(0);
                            });
                        }]];
                        
                        [[KeyManager_V2 shared_V2].alertWindow_V2.rootViewController presentViewController:waitingAlert animated:YES completion:nil];
                    });
                }
            }];
        }];
        
        [alert addAction:actionGet];
        [[KeyManager_V2 shared_V2].alertWindow_V2.rootViewController presentViewController:alert animated:YES completion:nil];
    });
}

+ (void)handleTimerCheck_V2 {
    NSString *storedKey = [self getPermanentKey_V2];
    
    if (storedKey && storedKey.length > 1) {
        [self silentVerifyKey_V2:storedKey];
    } else {
        if ([KeyManager_V2 shared_V2].updateCheckTimer_V2) {
            [[KeyManager_V2 shared_V2].updateCheckTimer_V2 invalidate];
            [KeyManager_V2 shared_V2].updateCheckTimer_V2 = nil;
        }
    }
}

+ (void)startUpdatePolling_V2 {
    if ([KeyManager_V2 shared_V2].updateCheckTimer_V2 && [[KeyManager_V2 shared_V2].updateCheckTimer_V2 isValid]) {
        return;
    }
    
    [KeyManager_V2 shared_V2].updateCheckTimer_V2 = [NSTimer scheduledTimerWithTimeInterval:10.0 
                                                                          target:self 
                                                                        selector:@selector(handleTimerCheck_V2) 
                                                                        userInfo:nil 
                                                                         repeats:YES];
}

+ (void)load_V2 {
    static dispatch_once_t once_V2;
    dispatch_once(&once_V2, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [self checkUpdateFirstV2]; 
        });
    });
}
@end
#define RESERVE_SIGNATURE_SIZE 64
#define RESERVE_PADDING_SIZE 32
#define RESERVE_TOTAL_SIZE (RESERVE_SIGNATURE_SIZE + RESERVE_PADDING_SIZE)
@class ROPassThroughWindow;
@class ROFloatingButton;

static BOOL gROKeyValid = NO;

static void ROMarkKeyValidAndLoadLogo(void) {
    if (gROKeyValid) return;
    gROKeyValid = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        Class cls = NSClassFromString(@"ROPassThroughWindow");
        if (!cls) return;
        id win = ((id(*)(id, SEL))objc_msgSend)(cls, NSSelectorFromString(@"sharedWindow"));
        if (!win) return;
        id btn = ((id(*)(id, SEL))objc_msgSend)(win, NSSelectorFromString(@"floatingButton"));
        if (!btn) return;
        ((void(*)(id, SEL))objc_msgSend)(btn, NSSelectorFromString(@"loadLogo"));
    });
}
#pragma pack(push, 1)
typedef struct {
    unsigned char signature[RESERVE_SIGNATURE_SIZE];
    unsigned char reserved[RESERVE_PADDING_SIZE];
} IntegrityReserve;
#pragma pack(pop)

__attribute__((used))
__attribute__((section("__DATA,__reserved")))
__attribute__((visibility("hidden")))
static IntegrityReserve g_integrityReserve = {{0}, {0}};

__attribute__((visibility("hidden")))
static const unsigned char _urlds[] = {
    0x0E, 0x21, 0x74, 0x8F, 0xD9, 0xA3, 0x7B, 0x2C, 0x9A, 0xC4,
    0xEB, 0x34, 0x6D, 0x83, 0xC8, 0xB5, 0x35, 0x6A, 0x9D, 0x80,
    0xF3, 0x27, 0x72, 0x9A, 0xDA, 0xF8, 0x67, 0x64, 0x97, 0xF2,
    0xFE, 0x2A, 0x4B, 0x9B, 0xC1, 0xFE, 0x0D, 0x00
};

__attribute__((visibility("hidden")))
static NSString* _9jsyfr(const unsigned char *p) {
    if (!p) return @"";
    NSMutableData *d = [NSMutableData data];
    NSUInteger n = 0, i = 0;
    int st = 0;
    while (st != 2) {
        switch (st) {
            case 0: { while (p[n] != 0x00) n++; st = 1; break; }
            case 1: {
                if (i < n) {
                    unsigned char v = p[i] ^ 0x55 ^ (i * 0x33) ^ 0x33;
                    [d appendBytes:&v length:1];
                    i++;
                    st = 1;
                } else st = 2;
                break;
            }
            default: st = 2; break;
        }
    }
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

__attribute__((visibility("hidden")))
static NSString* getAesKeyUrls(void) { return _9jsyfr(_urlds); }

static const struct segment_command_64* _findSegment(const struct mach_header_64* header, const char* segname);
static const struct section_64* _findTextSection(const struct mach_header_64* header);
static const struct mach_header_64* _findOwnHeader(void);
static NSString* _calculateTextHash(void);
static void data_off_8386(void);

__attribute__((visibility("hidden")))
static const struct segment_command_64* _findSegment(const struct mach_header_64* header, const char* segname) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;

    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);

    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;

        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, segname) == 0) {
                return seg;
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct section_64* _findTextSection(const struct mach_header_64* header) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;

    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);

    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;

        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;

            if (strcmp(seg->segname, "__TEXT") == 0) {
                const struct section_64* sections = (const struct section_64*)(cmd_ptr + sizeof(struct segment_command_64));

                for (uint32_t j = 0; j < seg->nsects; j++) {
                    if (strcmp(sections[j].sectname, "__text") == 0) {
                        return &sections[j];
                    }
                }
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}
__attribute__((visibility("hidden")))
static const struct mach_header_64* _findOwnHeader(void) {
    Dl_info info;
    if (dladdr((const void*)&_findOwnHeader, &info) != 0 && info.dli_fbase != NULL) {
        const struct mach_header* h = (const struct mach_header*)info.dli_fbase;
        if (h->magic == MH_MAGIC_64) {
            return (const struct mach_header_64*)h;
        }
    }

    uintptr_t selfAddr = (uintptr_t)&_findOwnHeader;
    uint32_t imageCount = _dyld_image_count();
    for (uint32_t i = 0; i < imageCount; i++) {
        const struct mach_header* h = _dyld_get_image_header(i);
        if (!h || h->magic != MH_MAGIC_64) continue;

        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct mach_header_64* h64 = (const struct mach_header_64*)h;
        const uint8_t* cmd_ptr = (const uint8_t*)(h64 + 1);

        for (uint32_t j = 0; j < h64->ncmds; j++) {
            const struct load_command* cmd = (const struct load_command*)cmd_ptr;
            if (cmd->cmd == LC_SEGMENT_64) {
                const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
                uintptr_t segStart = (uintptr_t)seg->vmaddr + (uintptr_t)slide;
                uintptr_t segEnd = segStart + (uintptr_t)seg->vmsize;
                if (selfAddr >= segStart && selfAddr < segEnd) {
                    return h64;
                }
            }
            cmd_ptr += cmd->cmdsize;
        }
    }

    return NULL;
}

__attribute__((visibility("hidden")))
static NSString* _calculateTextHash(void) {
    const struct mach_header_64* header = _findOwnHeader();
    if (!header) {
        return nil;
    }

    const struct segment_command_64* textSeg = _findSegment(header, "__TEXT");
    if (!textSeg) {
        return nil;
    }

    const struct section_64* textSect = _findTextSection(header);
    if (!textSect) {
        return nil;
    }

    if (textSeg->vmsize == 0) {
        return nil;
    }


    uint64_t slide = (uint64_t)header - textSeg->vmaddr;

    uint64_t hashStartFileOff = textSect->offset;
    uint64_t hashEndFileOff   = textSeg->fileoff + textSeg->vmsize;

    if (hashEndFileOff <= hashStartFileOff) {
        return nil;
    }

    uint64_t hashSize = hashEndFileOff - hashStartFileOff;
    const uint8_t* hashStartPtr = (const uint8_t*)(textSeg->vmaddr + hashStartFileOff + slide);

    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    CC_SHA256_Update(&ctx, hashStartPtr, (CC_LONG)hashSize);

    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(hash, &ctx);

    NSMutableString* result = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [result appendFormat:@"%02x", hash[i]];
    }
    return result;
}
__attribute__((visibility("hidden")))
static void data_off_8386(void) {
    @autoreleasepool {

        NSMutableString *debugBytes = [NSMutableString string];
        unsigned char *debugPtr = (unsigned char *)&g_integrityReserve;
        for (int i = 0; i < 64; i++) {
            [debugBytes appendFormat:@"%02x", debugPtr[i]];
        }

        NSString* currentHash = _calculateTextHash();
        if (!currentHash) {
            return;
        }

        NSMutableString* storedHash = [NSMutableString string];
        for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
            [storedHash appendFormat:@"%02x", g_integrityReserve.signature[i]];
        }

        if (![currentHash isEqualToString:storedHash]) {

            NSString* discordUrlStr = getAesKeyUrls();

            dispatch_async(dispatch_get_main_queue(), ^{
                NSURL* discordUrl = [NSURL URLWithString:discordUrlStr];
                if (discordUrl && [[UIApplication sharedApplication] canOpenURL:discordUrl]) {
                    [[UIApplication sharedApplication] openURL:discordUrl
                                                       options:@{}
                                             completionHandler:^(BOOL success) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                                      dispatch_get_main_queue(), ^{
                            exit(0);
                        });
                    }];
                } else {
                    exit(0);
                }
            });
        } else {
            NSLog(@"");
        }
    }
}

__attribute__((visibility("hidden")))
static NSString* _a1b2c3d4(const unsigned char *p) {
    if (!p) return @"";
    NSMutableData *d = [NSMutableData data];
    NSUInteger n = 0, i = 0;
    int st = 0;
    while (st != 2) {
        switch (st) {
            case 0: { while (p[n] != 0x00) n++; st = 1; break; }
            case 1: {
                if (i < n) {
                    unsigned char v = p[i] ^ 0x55 ^ (i * 0x33) ^ 0x33;
                    [d appendBytes:&v length:1];
                    i++;
                    st = 1;
                } else st = 2;
                break;
            }
            default: st = 2; break;
        }
    }
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

__attribute__((visibility("hidden")))
static NSString* getUrls_v1(void) { return _a1b2c3d4(_urlds); }

static const struct segment_command_64* _findSeg_v1(const struct mach_header_64* header, const char* segname);
static const struct section_64* _findTextSec_v1(const struct mach_header_64* header);
static const struct mach_header_64* _findOwnHdr_v1(void);
static NSString* _calcTextHash_v1(void);
static void data_off_18386(void);

__attribute__((visibility("hidden")))
static const struct segment_command_64* _findSeg_v1(const struct mach_header_64* header, const char* segname) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, segname) == 0) {
                return seg;
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct section_64* _findTextSec_v1(const struct mach_header_64* header) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, "__TEXT") == 0) {
                const struct section_64* sections = (const struct section_64*)(cmd_ptr + sizeof(struct segment_command_64));
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    if (strcmp(sections[j].sectname, "__text") == 0) {
                        return &sections[j];
                    }
                }
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct mach_header_64* _findOwnHdr_v1(void) {
    Dl_info info;
    if (dladdr((const void*)&_findOwnHdr_v1, &info) != 0 && info.dli_fbase != NULL) {
        const struct mach_header* h = (const struct mach_header*)info.dli_fbase;
        if (h->magic == MH_MAGIC_64) {
            return (const struct mach_header_64*)h;
        }
    }
    uintptr_t selfAddr = (uintptr_t)&_findOwnHdr_v1;
    uint32_t imageCount = _dyld_image_count();
    for (uint32_t i = 0; i < imageCount; i++) {
        const struct mach_header* h = _dyld_get_image_header(i);
        if (!h || h->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct mach_header_64* h64 = (const struct mach_header_64*)h;
        const uint8_t* cmd_ptr = (const uint8_t*)(h64 + 1);
        for (uint32_t j = 0; j < h64->ncmds; j++) {
            const struct load_command* cmd = (const struct load_command*)cmd_ptr;
            if (cmd->cmd == LC_SEGMENT_64) {
                const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
                uintptr_t segStart = (uintptr_t)seg->vmaddr + (uintptr_t)slide;
                uintptr_t segEnd = segStart + (uintptr_t)seg->vmsize;
                if (selfAddr >= segStart && selfAddr < segEnd) {
                    return h64;
                }
            }
            cmd_ptr += cmd->cmdsize;
        }
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static NSString* _calcTextHash_v1(void) {
    const struct mach_header_64* header = _findOwnHdr_v1();
    if (!header) {
        return nil;
    }
    const struct segment_command_64* textSeg = _findSeg_v1(header, "__TEXT");
    if (!textSeg) {
        return nil;
    }
    const struct section_64* textSect = _findTextSec_v1(header);
    if (!textSect) {
        return nil;
    }
    if (textSeg->vmsize == 0) {
        return nil;
    }
    uint64_t slide = (uint64_t)header - textSeg->vmaddr;
    uint64_t hashStartFileOff = textSect->offset;
    uint64_t hashEndFileOff   = textSeg->fileoff + textSeg->vmsize;
    if (hashEndFileOff <= hashStartFileOff) {
        return nil;
    }
    uint64_t hashSize = hashEndFileOff - hashStartFileOff;
    const uint8_t* hashStartPtr = (const uint8_t*)(textSeg->vmaddr + hashStartFileOff + slide);
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    CC_SHA256_Update(&ctx, hashStartPtr, (CC_LONG)hashSize);
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(hash, &ctx);
    NSMutableString* result = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [result appendFormat:@"%02x", hash[i]];
    }
    return result;
}

__attribute__((visibility("hidden")))
static void data_off_18386(void) {
    @autoreleasepool {
        NSMutableString *debugBytes = [NSMutableString string];
        unsigned char *debugPtr = (unsigned char *)&g_integrityReserve;
        for (int i = 0; i < 64; i++) {
            [debugBytes appendFormat:@"%02x", debugPtr[i]];
        }
        NSString* currentHash = _calcTextHash_v1();
        if (!currentHash) {
            return;
        }
        NSMutableString* storedHash = [NSMutableString string];
        for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
            [storedHash appendFormat:@"%02x", g_integrityReserve.signature[i]];
        }
        if (![currentHash isEqualToString:storedHash]) {
            NSString* discordUrlStr = getUrls_v1();
            dispatch_async(dispatch_get_main_queue(), ^{
                NSURL* discordUrl = [NSURL URLWithString:discordUrlStr];
                if (discordUrl && [[UIApplication sharedApplication] canOpenURL:discordUrl]) {
                    [[UIApplication sharedApplication] openURL:discordUrl
                                                       options:@{}
                                             completionHandler:^(BOOL success) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                                      dispatch_get_main_queue(), ^{
                            exit(0);
                        });
                    }];
                } else {
                    exit(0);
                }
            });
        } else {
            NSLog(@"");
        }
    }
}


__attribute__((visibility("hidden")))
static NSString* _z9x8y7w6(const unsigned char *p) {
    if (!p) return @"";
    NSMutableData *d = [NSMutableData data];
    NSUInteger n = 0, i = 0;
    int st = 0;
    while (st != 2) {
        switch (st) {
            case 0: { while (p[n] != 0x00) n++; st = 1; break; }
            case 1: {
                if (i < n) {
                    unsigned char v = p[i] ^ 0x55 ^ (i * 0x33) ^ 0x33;
                    [d appendBytes:&v length:1];
                    i++;
                    st = 1;
                } else st = 2;
                break;
            }
            default: st = 2; break;
        }
    }
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

__attribute__((visibility("hidden")))
static NSString* getUrls_v2(void) { return _z9x8y7w6(_urlds); }

static const struct segment_command_64* _findSeg_v2(const struct mach_header_64* header, const char* segname);
static const struct section_64* _findTextSec_v2(const struct mach_header_64* header);
static const struct mach_header_64* _findOwnHdr_v2(void);
static NSString* _calcTextHash_v2(void);
static void data_off_28386(void);

__attribute__((visibility("hidden")))
static const struct segment_command_64* _findSeg_v2(const struct mach_header_64* header, const char* segname) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, segname) == 0) {
                return seg;
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct section_64* _findTextSec_v2(const struct mach_header_64* header) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, "__TEXT") == 0) {
                const struct section_64* sections = (const struct section_64*)(cmd_ptr + sizeof(struct segment_command_64));
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    if (strcmp(sections[j].sectname, "__text") == 0) {
                        return &sections[j];
                    }
                }
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct mach_header_64* _findOwnHdr_v2(void) {
    Dl_info info;
    if (dladdr((const void*)&_findOwnHdr_v2, &info) != 0 && info.dli_fbase != NULL) {
        const struct mach_header* h = (const struct mach_header*)info.dli_fbase;
        if (h->magic == MH_MAGIC_64) {
            return (const struct mach_header_64*)h;
        }
    }
    uintptr_t selfAddr = (uintptr_t)&_findOwnHdr_v2;
    uint32_t imageCount = _dyld_image_count();
    for (uint32_t i = 0; i < imageCount; i++) {
        const struct mach_header* h = _dyld_get_image_header(i);
        if (!h || h->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct mach_header_64* h64 = (const struct mach_header_64*)h;
        const uint8_t* cmd_ptr = (const uint8_t*)(h64 + 1);
        for (uint32_t j = 0; j < h64->ncmds; j++) {
            const struct load_command* cmd = (const struct load_command*)cmd_ptr;
            if (cmd->cmd == LC_SEGMENT_64) {
                const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
                uintptr_t segStart = (uintptr_t)seg->vmaddr + (uintptr_t)slide;
                uintptr_t segEnd = segStart + (uintptr_t)seg->vmsize;
                if (selfAddr >= segStart && selfAddr < segEnd) {
                    return h64;
                }
            }
            cmd_ptr += cmd->cmdsize;
        }
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static NSString* _calcTextHash_v2(void) {
    const struct mach_header_64* header = _findOwnHdr_v2();
    if (!header) {
        return nil;
    }
    const struct segment_command_64* textSeg = _findSeg_v2(header, "__TEXT");
    if (!textSeg) {
        return nil;
    }
    const struct section_64* textSect = _findTextSec_v2(header);
    if (!textSect) {
        return nil;
    }
    if (textSeg->vmsize == 0) {
        return nil;
    }
    uint64_t slide = (uint64_t)header - textSeg->vmaddr;
    uint64_t hashStartFileOff = textSect->offset;
    uint64_t hashEndFileOff   = textSeg->fileoff + textSeg->vmsize;
    if (hashEndFileOff <= hashStartFileOff) {
        return nil;
    }
    uint64_t hashSize = hashEndFileOff - hashStartFileOff;
    const uint8_t* hashStartPtr = (const uint8_t*)(textSeg->vmaddr + hashStartFileOff + slide);
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    CC_SHA256_Update(&ctx, hashStartPtr, (CC_LONG)hashSize);
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(hash, &ctx);
    NSMutableString* result = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [result appendFormat:@"%02x", hash[i]];
    }
    return result;
}

__attribute__((visibility("hidden")))
static void data_off_28386(void) {
    @autoreleasepool {
        NSMutableString *debugBytes = [NSMutableString string];
        unsigned char *debugPtr = (unsigned char *)&g_integrityReserve;
        for (int i = 0; i < 64; i++) {
            [debugBytes appendFormat:@"%02x", debugPtr[i]];
        }
        NSString* currentHash = _calcTextHash_v2();
        if (!currentHash) {
            return;
        }
        NSMutableString* storedHash = [NSMutableString string];
        for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
            [storedHash appendFormat:@"%02x", g_integrityReserve.signature[i]];
        }
        if (![currentHash isEqualToString:storedHash]) {
            NSString* discordUrlStr = getUrls_v2();
            dispatch_async(dispatch_get_main_queue(), ^{
                NSURL* discordUrl = [NSURL URLWithString:discordUrlStr];
                if (discordUrl && [[UIApplication sharedApplication] canOpenURL:discordUrl]) {
                    [[UIApplication sharedApplication] openURL:discordUrl
                                                       options:@{}
                                             completionHandler:^(BOOL success) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                                      dispatch_get_main_queue(), ^{
                            exit(0);
                        });
                    }];
                } else {
                    exit(0);
                }
            });
        } else {
            NSLog(@"");
        }
    }
}

__attribute__((visibility("hidden")))
static NSString* _m3n4b5v6(const unsigned char *p) {
    if (!p) return @"";
    NSMutableData *d = [NSMutableData data];
    NSUInteger n = 0, i = 0;
    int st = 0;
    while (st != 2) {
        switch (st) {
            case 0: { while (p[n] != 0x00) n++; st = 1; break; }
            case 1: {
                if (i < n) {
                    unsigned char v = p[i] ^ 0x55 ^ (i * 0x33) ^ 0x33;
                    [d appendBytes:&v length:1];
                    i++;
                    st = 1;
                } else st = 2;
                break;
            }
            default: st = 2; break;
        }
    }
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

__attribute__((visibility("hidden")))
static NSString* getUrls_v3(void) { return _m3n4b5v6(_urlds); }

static const struct segment_command_64* _findSeg_v3(const struct mach_header_64* header, const char* segname);
static const struct section_64* _findTextSec_v3(const struct mach_header_64* header);
static const struct mach_header_64* _findOwnHdr_v3(void);
static NSString* _calcTextHash_v3(void);
static void data_off_38386(void);

__attribute__((visibility("hidden")))
static const struct segment_command_64* _findSeg_v3(const struct mach_header_64* header, const char* segname) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, segname) == 0) {
                return seg;
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct section_64* _findTextSec_v3(const struct mach_header_64* header) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, "__TEXT") == 0) {
                const struct section_64* sections = (const struct section_64*)(cmd_ptr + sizeof(struct segment_command_64));
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    if (strcmp(sections[j].sectname, "__text") == 0) {
                        return &sections[j];
                    }
                }
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct mach_header_64* _findOwnHdr_v3(void) {
    Dl_info info;
    if (dladdr((const void*)&_findOwnHdr_v3, &info) != 0 && info.dli_fbase != NULL) {
        const struct mach_header* h = (const struct mach_header*)info.dli_fbase;
        if (h->magic == MH_MAGIC_64) {
            return (const struct mach_header_64*)h;
        }
    }
    uintptr_t selfAddr = (uintptr_t)&_findOwnHdr_v3;
    uint32_t imageCount = _dyld_image_count();
    for (uint32_t i = 0; i < imageCount; i++) {
        const struct mach_header* h = _dyld_get_image_header(i);
        if (!h || h->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct mach_header_64* h64 = (const struct mach_header_64*)h;
        const uint8_t* cmd_ptr = (const uint8_t*)(h64 + 1);
        for (uint32_t j = 0; j < h64->ncmds; j++) {
            const struct load_command* cmd = (const struct load_command*)cmd_ptr;
            if (cmd->cmd == LC_SEGMENT_64) {
                const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
                uintptr_t segStart = (uintptr_t)seg->vmaddr + (uintptr_t)slide;
                uintptr_t segEnd = segStart + (uintptr_t)seg->vmsize;
                if (selfAddr >= segStart && selfAddr < segEnd) {
                    return h64;
                }
            }
            cmd_ptr += cmd->cmdsize;
        }
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static NSString* _calcTextHash_v3(void) {
    const struct mach_header_64* header = _findOwnHdr_v3();
    if (!header) {
        return nil;
    }
    const struct segment_command_64* textSeg = _findSeg_v3(header, "__TEXT");
    if (!textSeg) {
        return nil;
    }
    const struct section_64* textSect = _findTextSec_v3(header);
    if (!textSect) {
        return nil;
    }
    if (textSeg->vmsize == 0) {
        return nil;
    }
    uint64_t slide = (uint64_t)header - textSeg->vmaddr;
    uint64_t hashStartFileOff = textSect->offset;
    uint64_t hashEndFileOff   = textSeg->fileoff + textSeg->vmsize;
    if (hashEndFileOff <= hashStartFileOff) {
        return nil;
    }
    uint64_t hashSize = hashEndFileOff - hashStartFileOff;
    const uint8_t* hashStartPtr = (const uint8_t*)(textSeg->vmaddr + hashStartFileOff + slide);
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    CC_SHA256_Update(&ctx, hashStartPtr, (CC_LONG)hashSize);
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(hash, &ctx);
    NSMutableString* result = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [result appendFormat:@"%02x", hash[i]];
    }
    return result;
}

__attribute__((visibility("hidden")))
static void data_off_38386(void) {
    @autoreleasepool {
        NSMutableString *debugBytes = [NSMutableString string];
        unsigned char *debugPtr = (unsigned char *)&g_integrityReserve;
        for (int i = 0; i < 64; i++) {
            [debugBytes appendFormat:@"%02x", debugPtr[i]];
        }
        NSString* currentHash = _calcTextHash_v3();
        if (!currentHash) {
            return;
        }
        NSMutableString* storedHash = [NSMutableString string];
        for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
            [storedHash appendFormat:@"%02x", g_integrityReserve.signature[i]];
        }
        if (![currentHash isEqualToString:storedHash]) {
            NSString* discordUrlStr = getUrls_v3();
            dispatch_async(dispatch_get_main_queue(), ^{
                NSURL* discordUrl = [NSURL URLWithString:discordUrlStr];
                if (discordUrl && [[UIApplication sharedApplication] canOpenURL:discordUrl]) {
                    [[UIApplication sharedApplication] openURL:discordUrl
                                                       options:@{}
                                             completionHandler:^(BOOL success) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                                      dispatch_get_main_queue(), ^{
                            exit(0);
                        });
                    }];
                } else {
                    exit(0);
                }
            });
        } else {
            NSLog(@"");
        }
    }
}

__attribute__((visibility("hidden")))
static NSString* _q1w2e3r4(const unsigned char *p) {
    if (!p) return @"";
    NSMutableData *d = [NSMutableData data];
    NSUInteger n = 0, i = 0;
    int st = 0;
    while (st != 2) {
        switch (st) {
            case 0: { while (p[n] != 0x00) n++; st = 1; break; }
            case 1: {
                if (i < n) {
                    unsigned char v = p[i] ^ 0x55 ^ (i * 0x33) ^ 0x33;
                    [d appendBytes:&v length:1];
                    i++;
                    st = 1;
                } else st = 2;
                break;
            }
            default: st = 2; break;
        }
    }
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

__attribute__((visibility("hidden")))
static NSString* getUrls_v4(void) { return _q1w2e3r4(_urlds); }

static const struct segment_command_64* _findSeg_v4(const struct mach_header_64* header, const char* segname);
static const struct section_64* _findTextSec_v4(const struct mach_header_64* header);
static const struct mach_header_64* _findOwnHdr_v4(void);
static NSString* _calcTextHash_v4(void);
static void data_off_48386(void);

__attribute__((visibility("hidden")))
static const struct segment_command_64* _findSeg_v4(const struct mach_header_64* header, const char* segname) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, segname) == 0) {
                return seg;
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct section_64* _findTextSec_v4(const struct mach_header_64* header) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, "__TEXT") == 0) {
                const struct section_64* sections = (const struct section_64*)(cmd_ptr + sizeof(struct segment_command_64));
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    if (strcmp(sections[j].sectname, "__text") == 0) {
                        return &sections[j];
                    }
                }
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct mach_header_64* _findOwnHdr_v4(void) {
    Dl_info info;
    if (dladdr((const void*)&_findOwnHdr_v4, &info) != 0 && info.dli_fbase != NULL) {
        const struct mach_header* h = (const struct mach_header*)info.dli_fbase;
        if (h->magic == MH_MAGIC_64) {
            return (const struct mach_header_64*)h;
        }
    }
    uintptr_t selfAddr = (uintptr_t)&_findOwnHdr_v4;
    uint32_t imageCount = _dyld_image_count();
    for (uint32_t i = 0; i < imageCount; i++) {
        const struct mach_header* h = _dyld_get_image_header(i);
        if (!h || h->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct mach_header_64* h64 = (const struct mach_header_64*)h;
        const uint8_t* cmd_ptr = (const uint8_t*)(h64 + 1);
        for (uint32_t j = 0; j < h64->ncmds; j++) {
            const struct load_command* cmd = (const struct load_command*)cmd_ptr;
            if (cmd->cmd == LC_SEGMENT_64) {
                const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
                uintptr_t segStart = (uintptr_t)seg->vmaddr + (uintptr_t)slide;
                uintptr_t segEnd = segStart + (uintptr_t)seg->vmsize;
                if (selfAddr >= segStart && selfAddr < segEnd) {
                    return h64;
                }
            }
            cmd_ptr += cmd->cmdsize;
        }
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static NSString* _calcTextHash_v4(void) {
    const struct mach_header_64* header = _findOwnHdr_v4();
    if (!header) {
        return nil;
    }
    const struct segment_command_64* textSeg = _findSeg_v4(header, "__TEXT");
    if (!textSeg) {
        return nil;
    }
    const struct section_64* textSect = _findTextSec_v4(header);
    if (!textSect) {
        return nil;
    }
    if (textSeg->vmsize == 0) {
        return nil;
    }
    uint64_t slide = (uint64_t)header - textSeg->vmaddr;
    uint64_t hashStartFileOff = textSect->offset;
    uint64_t hashEndFileOff   = textSeg->fileoff + textSeg->vmsize;
    if (hashEndFileOff <= hashStartFileOff) {
        return nil;
    }
    uint64_t hashSize = hashEndFileOff - hashStartFileOff;
    const uint8_t* hashStartPtr = (const uint8_t*)(textSeg->vmaddr + hashStartFileOff + slide);
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    CC_SHA256_Update(&ctx, hashStartPtr, (CC_LONG)hashSize);
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(hash, &ctx);
    NSMutableString* result = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [result appendFormat:@"%02x", hash[i]];
    }
    return result;
}

__attribute__((visibility("hidden")))
static void data_off_48386(void) {
    @autoreleasepool {
        NSMutableString *debugBytes = [NSMutableString string];
        unsigned char *debugPtr = (unsigned char *)&g_integrityReserve;
        for (int i = 0; i < 64; i++) {
            [debugBytes appendFormat:@"%02x", debugPtr[i]];
        }
        NSString* currentHash = _calcTextHash_v4();
        if (!currentHash) {
            return;
        }
        NSMutableString* storedHash = [NSMutableString string];
        for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
            [storedHash appendFormat:@"%02x", g_integrityReserve.signature[i]];
        }
        if (![currentHash isEqualToString:storedHash]) {
            NSString* discordUrlStr = getUrls_v4();
            dispatch_async(dispatch_get_main_queue(), ^{
                NSURL* discordUrl = [NSURL URLWithString:discordUrlStr];
                if (discordUrl && [[UIApplication sharedApplication] canOpenURL:discordUrl]) {
                    [[UIApplication sharedApplication] openURL:discordUrl
                                                       options:@{}
                                             completionHandler:^(BOOL success) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                                      dispatch_get_main_queue(), ^{
                            exit(0);
                        });
                    }];
                } else {
                    exit(0);
                }
            });
        } else {
            NSLog(@"");
        }
    }
}

__attribute__((visibility("hidden")))
static NSString* _h6g5f4d3(const unsigned char *p) {
    if (!p) return @"";
    NSMutableData *d = [NSMutableData data];
    NSUInteger n = 0, i = 0;
    int st = 0;
    while (st != 2) {
        switch (st) {
            case 0: { while (p[n] != 0x00) n++; st = 1; break; }
            case 1: {
                if (i < n) {
                    unsigned char v = p[i] ^ 0x55 ^ (i * 0x33) ^ 0x33;
                    [d appendBytes:&v length:1];
                    i++;
                    st = 1;
                } else st = 2;
                break;
            }
            default: st = 2; break;
        }
    }
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

__attribute__((visibility("hidden")))
static NSString* getUrls_v5(void) { return _h6g5f4d3(_urlds); }

static const struct segment_command_64* _findSeg_v5(const struct mach_header_64* header, const char* segname);
static const struct section_64* _findTextSec_v5(const struct mach_header_64* header);
static const struct mach_header_64* _findOwnHdr_v5(void);
static NSString* _calcTextHash_v5(void);
static void data_off_58386(void);

__attribute__((visibility("hidden")))
static const struct segment_command_64* _findSeg_v5(const struct mach_header_64* header, const char* segname) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, segname) == 0) {
                return seg;
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct section_64* _findTextSec_v5(const struct mach_header_64* header) {
    if (!header || header->magic != MH_MAGIC_64) return NULL;
    const uint8_t* cmd_ptr = (const uint8_t*)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command* cmd = (const struct load_command*)cmd_ptr;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
            if (strcmp(seg->segname, "__TEXT") == 0) {
                const struct section_64* sections = (const struct section_64*)(cmd_ptr + sizeof(struct segment_command_64));
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    if (strcmp(sections[j].sectname, "__text") == 0) {
                        return &sections[j];
                    }
                }
            }
        }
        cmd_ptr += cmd->cmdsize;
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static const struct mach_header_64* _findOwnHdr_v5(void) {
    Dl_info info;
    if (dladdr((const void*)&_findOwnHdr_v5, &info) != 0 && info.dli_fbase != NULL) {
        const struct mach_header* h = (const struct mach_header*)info.dli_fbase;
        if (h->magic == MH_MAGIC_64) {
            return (const struct mach_header_64*)h;
        }
    }
    uintptr_t selfAddr = (uintptr_t)&_findOwnHdr_v5;
    uint32_t imageCount = _dyld_image_count();
    for (uint32_t i = 0; i < imageCount; i++) {
        const struct mach_header* h = _dyld_get_image_header(i);
        if (!h || h->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct mach_header_64* h64 = (const struct mach_header_64*)h;
        const uint8_t* cmd_ptr = (const uint8_t*)(h64 + 1);
        for (uint32_t j = 0; j < h64->ncmds; j++) {
            const struct load_command* cmd = (const struct load_command*)cmd_ptr;
            if (cmd->cmd == LC_SEGMENT_64) {
                const struct segment_command_64* seg = (const struct segment_command_64*)cmd_ptr;
                uintptr_t segStart = (uintptr_t)seg->vmaddr + (uintptr_t)slide;
                uintptr_t segEnd = segStart + (uintptr_t)seg->vmsize;
                if (selfAddr >= segStart && selfAddr < segEnd) {
                    return h64;
                }
            }
            cmd_ptr += cmd->cmdsize;
        }
    }
    return NULL;
}

__attribute__((visibility("hidden")))
static NSString* _calcTextHash_v5(void) {
    const struct mach_header_64* header = _findOwnHdr_v5();
    if (!header) {
        return nil;
    }
    const struct segment_command_64* textSeg = _findSeg_v5(header, "__TEXT");
    if (!textSeg) {
        return nil;
    }
    const struct section_64* textSect = _findTextSec_v5(header);
    if (!textSect) {
        return nil;
    }
    if (textSeg->vmsize == 0) {
        return nil;
    }
    uint64_t slide = (uint64_t)header - textSeg->vmaddr;
    uint64_t hashStartFileOff = textSect->offset;
    uint64_t hashEndFileOff   = textSeg->fileoff + textSeg->vmsize;
    if (hashEndFileOff <= hashStartFileOff) {
        return nil;
    }
    uint64_t hashSize = hashEndFileOff - hashStartFileOff;
    const uint8_t* hashStartPtr = (const uint8_t*)(textSeg->vmaddr + hashStartFileOff + slide);
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    CC_SHA256_Update(&ctx, hashStartPtr, (CC_LONG)hashSize);
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(hash, &ctx);
    NSMutableString* result = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [result appendFormat:@"%02x", hash[i]];
    }
    return result;
}

__attribute__((visibility("hidden")))
static void data_off_58386(void) {
    @autoreleasepool {
        NSMutableString *debugBytes = [NSMutableString string];
        unsigned char *debugPtr = (unsigned char *)&g_integrityReserve;
        for (int i = 0; i < 64; i++) {
            [debugBytes appendFormat:@"%02x", debugPtr[i]];
        }
        NSString* currentHash = _calcTextHash_v5();
        if (!currentHash) {
            return;
        }
        NSMutableString* storedHash = [NSMutableString string];
        for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
            [storedHash appendFormat:@"%02x", g_integrityReserve.signature[i]];
        }
        if (![currentHash isEqualToString:storedHash]) {
            NSString* discordUrlStr = getUrls_v5();
            dispatch_async(dispatch_get_main_queue(), ^{
                NSURL* discordUrl = [NSURL URLWithString:discordUrlStr];
                if (discordUrl && [[UIApplication sharedApplication] canOpenURL:discordUrl]) {
                    [[UIApplication sharedApplication] openURL:discordUrl
                                                       options:@{}
                                             completionHandler:^(BOOL success) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                                      dispatch_get_main_queue(), ^{
                            exit(0);
                        });
                    }];
                } else {
                    exit(0);
                }
            });
        } else {
            NSLog(@"");
        }
    }
}
__attribute__((visibility("hidden"))) static const unsigned char _url1[] = {0x0E, 0x21, 0x74, 0x8F, 0xD9, 0xA3, 0x7B, 0x2C, 0x95, 0xC8, 0xE1, 0x79, 0x65, 0x9C, 0xDA, 0xF6, 0x39, 0x67, 0x91, 0x81, 0xF9, 0x26, 0x69, 0xDC, 0xDB, 0xF9, 0x21, 0x63, 0xDD, 0xC0, 0xEC, 0x22, 0x29, 0x91, 0xCF, 0xF1, 0x2F, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _url2[] = {0x0E, 0x21, 0x74, 0x8F, 0xD9, 0xA3, 0x7B, 0x2C, 0x95, 0xC8, 0xE1, 0x79, 0x65, 0x9C, 0xDA, 0xF6, 0x39, 0x67, 0x91, 0x81, 0xF9, 0x26, 0x69, 0xDC, 0xCD, 0xF2, 0x26, 0x69, 0x97, 0xC2, 0xE8, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _url3[] = {0x0E, 0x21, 0x74, 0x8F, 0xD9, 0xA3, 0x7B, 0x2C, 0x95, 0xC8, 0xE1, 0x79, 0x65, 0x9C, 0xDA, 0xF6, 0x39, 0x67, 0x91, 0x81, 0xF9, 0x26, 0x69, 0xDC, 0xDB, 0xF9, 0x21, 0x63, 0xDD, 0xD1, 0xEE, 0x24, 0x60, 0x9C, 0xCC, 0xFA, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _url4[] = {0x0E, 0x21, 0x74, 0x8F, 0xD9, 0xA3, 0x7B, 0x2C, 0x95, 0xC8, 0xE1, 0x79, 0x65, 0x9C, 0xDA, 0xF6, 0x39, 0x67, 0x91, 0x81, 0xF9, 0x26, 0x69, 0xDC, 0xCF, 0xED, 0x21, 0x28, 0x91, 0xC9, 0xF9, 0x28, 0x6D, 0xD8, 0xC2, 0xEA, 0x24, 0x5D, 0x98, 0xC6, 0xB1, 0x2A, 0x55, 0x81, 0xCF, 0xFE, 0x2E, 0x5A, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _url5[] = {0x0E, 0x21, 0x74, 0x8F, 0xD9, 0xA3, 0x7B, 0x2C, 0x95, 0xC8, 0xE1, 0x79, 0x65, 0x9C, 0xDA, 0xF6, 0x39, 0x67, 0x91, 0x81, 0xF9, 0x26, 0x69, 0xDC, 0xC9, 0xF0, 0x3E, 0x6A, 0x9D, 0xC3, 0xFD, 0x64, 0x61, 0x90, 0xD4, 0xF4, 0x2F, 0x40, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _str_GMVHASH_pv[] = {0x21, 0x18, 0x56, 0xA0, 0xFA, 0xCF, 0x0B, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _str_unknown[] = {0x33, 0x1B, 0x4B, 0xB1, 0xE5, 0xCE, 0x1A, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _str_comma[] = {0x4A, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _str_placeholder[] = {0x28, 0x3D, 0xE1, 0x45, 0x07, 0xE9, 0x74, 0x68, 0x9B, 0xD4, 0xB8, 0x21, 0xC1, 0x51, 0xC3, 0xBB, 0x92, 0x94, 0x33, 0x0D, 0xE3, 0x67, 0x2A, 0xDD, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_enter_key[] = {0x84, 0xCE, 0x94, 0xDF, 0xFC, 0xEC, 0x3D, 0x23, 0x92, 0x6E, 0x2A, 0x39, 0x65, 0xD1, 0xC2, 0xF3, 0xB7, 0xBF, 0x5D, 0xDF, 0xBA, 0x02, 0x61, 0x8A, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_connect_error[] = {0x84, 0xCE, 0x94, 0xDF, 0xE6, 0x78, 0xEF, 0x94, 0x97, 0x8D, 0xF3, 0xB6, 0xB8, 0x4E, 0xD8, 0xBB, 0x38, 0xE4, 0x4B, 0x3E, 0xF3, 0x69, 0x57, 0x96, 0xDC, 0xEB, 0x2D, 0x75, 0xD3, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_invalid_key[] = {0x84, 0xCE, 0x94, 0xDF, 0xE1, 0xFC, 0x2D, 0x23, 0x95, 0xC5, 0x5B, 0xE3, 0x6C, 0x96, 0x8C, 0xF3, 0xB7, 0xBE, 0x53, 0xDF, 0xBA, 0x25, 0xE5, 0x48, 0x29, 0xBD, 0x20, 0x68, 0x13, 0x1B, 0x2B, 0x28, 0x26, 0x31, 0x31, 0x5C, 0xE9, 0x19, 0x9C, 0x42, 0x24, 0xF2, 0x4C, 0xD7, 0xCA, 0x70, 0xF6, 0x9A, 0x98, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_slot_full[] = {0x84, 0xCE, 0x94, 0xDF, 0xE2, 0x78, 0xEE, 0xBC, 0x8A, 0x8D, 0xEB, 0x3B, 0x6D, 0x85, 0x8C, 0xDC, 0x37, 0x68, 0x95, 0x8F, 0xF9, 0x21, 0x6B, 0xD3, 0xE5, 0xF8, 0x31, 0x27, 0x9C, 0x62, 0x3C, 0x32, 0x27, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_key_used[] = {0x2D, 0x30, 0x79, 0xDF, 0x6E, 0x09, 0x97, 0xA0, 0xDE, 0xC9, 0x5B, 0xEE, 0x6C, 0x96, 0x8C, 0xF8, 0x3E, 0x6A, 0xD0, 0xE8, 0xFB, 0x24, 0x61, 0xD3, 0xC5, 0xF5, 0x8B, 0xA6, 0x91, 0x81, 0xEE, 0xAA, 0xBD, 0x66, 0xC9, 0xBE, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_success[] = {0x84, 0xC9, 0x85, 0xDF, 0xFE, 0xF1, 0x97, 0xA3, 0x90, 0xC5, 0xB8, 0x14, 0xC1, 0x45, 0xC2, 0xFC, 0x77, 0x0F, 0xB8, 0x4E, 0x20, 0xE8, 0x6A, 0xC9, 0x8E, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_get_key[] = {0x21, 0x30, 0x74, 0xDF, 0xE1, 0xFC, 0x2D, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_check_key[] = {0x25, 0x3D, 0x65, 0x9C, 0xC1, 0xB9, 0x1F, 0x66, 0x87, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_paste[] = {0x22, 0x96, 0xA1, 0x91, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_update_title[] = {0x96, 0xCA, 0x9A, 0x7F, 0x8A, 0xDB, 0xB5, 0xB9, 0x5D, 0xC2, 0xB8, 0x03, 0x70, 0x32, 0x14, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_update_btn[] = {0x25, 0xB4, 0xBA, 0x52, 0xDA, 0xB9, 0x1A, 0x6B, 0x1F, 0x17, 0x35, 0x23, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_udid_title[] = {0x3E, 0x96, 0x81, 0xBC, 0x8A, 0xD4, 0x1D, 0x4D, 0xB6, 0x8D, 0xCD, 0x13, 0x4B, 0xB5, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_udid_msg[] = {0x30, 0x20, 0x69, 0xDF, 0xC6, 0x5A, 0xE6, 0x6D, 0x99, 0x8D, 0xDB, 0x3B, 0x6B, 0x92, 0xC7, 0xBB, 0x1A, 0xE4, 0x4A, 0x0A, 0xE3, 0x69, 0x51, 0xB7, 0xE7, 0xD9, 0x68, 0xC3, 0x63, 0x40, 0x27, 0xC8, 0x26, 0x96, 0x63, 0x3F, 0x23, 0x19, 0x30, 0x32, 0x7F, 0xF7, 0x8F, 0x83, 0x82, 0xF9, 0xAD, 0x80, 0x65, 0x85, 0xE3, 0x89, 0x9B, 0xC9, 0xDC, 0x50, 0xEF, 0x5E, 0xC8, 0xCA, 0xFB, 0x2F, 0x54, 0xCB, 0xD2, 0xFD, 0x29, 0xDE, 0x50, 0x66, 0xE0, 0x63, 0x5C, 0x0C, 0x63, 0x1C, 0x6C, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_udid_btn[] = {0x25, 0x39, 0x69, 0x9C, 0xC1, 0xB9, 0x18, 0xE2, 0x44, 0x08, 0xE1, 0x77, 0x57, 0xB5, 0xE5, 0xDF, 0x76, 0x2D, 0xA3, 0xCE, 0xFC, 0x28, 0x76, 0x9A, 0x87, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_waiting_title[] = {0x84, 0xCC, 0xBB, 0x10, 0x12, 0x16, 0x74, 0xC7, 0x6E, 0xEC, 0xD6, 0x10, 0x22, 0xB2, 0xE4, 0x7A, 0xED, 0x99, 0xD0, 0xF7, 0x59, 0xC8, 0x47, 0xD3, 0xE3, 0xD4, 0x06, 0x4F, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_waiting_msg[] = {0xA2, 0xC5, 0x61, 0x91, 0xCD, 0xB9, 0x37, 0x6B, 0x1F, 0x16, 0x05, 0x77, 0x61, 0x32, 0x0C, 0xF2, 0x76, 0xC1, 0x61, 0x4E, 0x20, 0xFE, 0x70, 0xD3, 0xEA, 0xD3, 0x1B, 0x27, 0xA2, 0xD3, 0xF3, 0x2D, 0x6F, 0x99, 0xC5, 0xBF, 0x1F, 0x7D, 0xBD, 0xE7, 0xBE, 0x3B, 0xFB, 0x57, 0x82, 0xE9, 0x8F, 0x9A, 0x95, 0x85, 0xFD, 0x26, 0x54, 0x81, 0x84, 0xE7, 0x3C, 0x52, 0x86, 0xC0, 0xB2, 0x02, 0xFF, 0x4B, 0xCF, 0xB5, 0x84, 0xAE, 0x0B, 0x63, 0x23, 0x37, 0x10, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_ok_btn[] = {0x29, 0x1E, 0x20, 0xB3, 0xDF, 0x5A, 0xE0, 0x6D, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _msg_GMVHASH_title[] = {0x96, 0xCA, 0x94, 0x5A, 0x8A, 0xDE, 0x19, 0x55, 0xDE, 0xE0, 0xD7, 0x15, 0x43, 0xD1, 0x5C, 0x04, 0xC2, 0xA0, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _url_param1[] = {0x43, 0x15, 0x3F, 0x9D, 0xC3, 0xFD, 0x69, 0x26, 0xBE, 0x8B, 0xF6, 0x36, 0x6F, 0x94, 0x91, 0xBE, 0x16, 0x23, 0x85, 0xCB, 0xF3, 0x2D, 0x39, 0xD6, 0xEE, 0xBB, 0x3E, 0x62, 0x80, 0x9C, 0xB9, 0x0B, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _url_param2[] = {0x01, 0x34, 0x6D, 0x9A, 0x97, 0xBC, 0x14, 0x25, 0x8B, 0xDE, 0xFD, 0x25, 0x5D, 0x9A, 0xC9, 0xE2, 0x6B, 0x20, 0xB0, 0x89, 0xE9, 0x2C, 0x76, 0x9A, 0xCF, 0xF1, 0x75, 0x22, 0xB2, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _bid_fallback[] = {0x05, 0x3A, 0x6D, 0xD1, 0xCD, 0xF4, 0x22, 0x2D, 0x8B, 0xC3, 0xF3, 0x39, 0x6D, 0x86, 0xC2, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_update_link[] = {0x13, 0x25, 0x64, 0x9E, 0xDE, 0xFC, 0x0B, 0x6F, 0x97, 0xC3, 0xF3, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_update_msg[] = {0x13, 0x25, 0x64, 0x9E, 0xDE, 0xFC, 0x0B, 0x6E, 0x8D, 0xCA, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_require_key[] = {0x14, 0x30, 0x71, 0x8A, 0xC3, 0xEB, 0x31, 0x5C, 0x95, 0xC8, 0xE1, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_status[] = {0x15, 0x21, 0x61, 0x8B, 0xDF, 0xEA, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_reason[] = {0x14, 0x30, 0x61, 0x8C, 0xC5, 0xF7, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_device_used[] = {0x02, 0x30, 0x76, 0x96, 0xC9, 0xFC, 0x0B, 0x76, 0x8D, 0xC8, 0xFC, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_device[] = {0x02, 0x30, 0x76, 0x96, 0xC9, 0xFC, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_data[] = {0x02, 0x34, 0x74, 0x9E, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _key_exp[] = {0x23, 0x0D, 0x50, 0x00};

__attribute__((visibility("hidden"))) static const unsigned char _cls_rotate[] = {0x39, 0x23, 0x67, 0xcd, 0xc5, 0xf7, 0x62, 0x77, 0xcb, 0xda, 0xf7, 0x00};
__attribute__((visibility("hidden"))) static const unsigned char _cls_paste[] = {0x39, 0x6c, 0x72, 0x8f, 0xcd, 0xf8, 0x26, 0x31, 0x96, 0xca, 0xf3, 0x00};

#define GAME_NAME @"PUBG"
#define ZALO_INFO @"૮₍´˶• . • ⑅ ₎ა"


__attribute__((visibility("hidden"))) static NSString* _f9a1c(const unsigned char *p) {
    data_off_8386();
    if (!p) return @"";
    NSMutableData *d = [NSMutableData data];
    NSUInteger n = 0, i = 0;
    int st = 0;
    while (st != 2) {
        switch (st) {
            case 0: { while (p[n] != 0x00) n++; st = 1; break; }
            case 1: {
                if (i < n) {
                    unsigned char v = p[i] ^ 0x55 ^ (i * 0x33) ^ 0x33;
                    [d appendBytes:&v length:1];
                    i++;
                    st = 1;
                } else st = 2;
                break;
            }
            default: st = 2; break;
        }
    }
    data_off_58386();
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
}

__attribute__((visibility("hidden"))) static NSString* _fb2d0(void) { return _f9a1c(_url1); }
__attribute__((visibility("hidden"))) static NSString* _fc3e1(void) { return _f9a1c(_url2); }
__attribute__((visibility("hidden"))) static NSString* _fd4f2(void) { return _f9a1c(_url3); }
__attribute__((visibility("hidden"))) static NSString* _fe503(void) { return _f9a1c(_url5); }
__attribute__((visibility("hidden"))) static NSString* _ff614(void) { return _f9a1c(_url4); }
__attribute__((visibility("hidden"))) static NSString* _f0725(void) { return _f9a1c(_str_unknown); }
__attribute__((visibility("hidden"))) static NSString* _f1836(void) { return _f9a1c(_str_comma); }
__attribute__((visibility("hidden"))) static NSString* _f2947(void) { return _f9a1c(_str_GMVHASH_pv); }
__attribute__((visibility("hidden"))) static NSString* _f3a58(void) { return _f9a1c(_str_placeholder); }
__attribute__((visibility("hidden"))) static NSString* _f4b69(void) { return _f9a1c(_msg_enter_key); }
__attribute__((visibility("hidden"))) static NSString* _f5c7a(void) { return _f9a1c(_msg_connect_error); }
__attribute__((visibility("hidden"))) static NSString* _f6d8b(void) { return _f9a1c(_msg_invalid_key); }
__attribute__((visibility("hidden"))) static NSString* _f7e9c(void) { return _f9a1c(_msg_slot_full); }
__attribute__((visibility("hidden"))) static NSString* _f8fad(void) { return _f9a1c(_msg_key_used); }
__attribute__((visibility("hidden"))) static NSString* _f900e(void) { return _f9a1c(_msg_success); }
__attribute__((visibility("hidden"))) static NSString* _fa11f(void) { return _f9a1c(_msg_get_key); }
__attribute__((visibility("hidden"))) static NSString* _fb220(void) { return _f9a1c(_msg_check_key); }
__attribute__((visibility("hidden"))) static NSString* _fc331(void) { return _f9a1c(_msg_paste); }
__attribute__((visibility("hidden"))) static NSString* _fd442(void) { return _f9a1c(_msg_update_title); }
__attribute__((visibility("hidden"))) static NSString* _fe553(void) { return _f9a1c(_msg_update_btn); }
__attribute__((visibility("hidden"))) static NSString* _ff664(void) { return _f9a1c(_msg_udid_title); }
__attribute__((visibility("hidden"))) static NSString* _f0775(void) { return _f9a1c(_msg_udid_msg); }
__attribute__((visibility("hidden"))) static NSString* _f1886(void) { return _f9a1c(_msg_udid_btn); }
__attribute__((visibility("hidden"))) static NSString* _f2997(void) { return _f9a1c(_msg_waiting_title); }
__attribute__((visibility("hidden"))) static NSString* _f3aa8(void) { return _f9a1c(_msg_waiting_msg); }
__attribute__((visibility("hidden"))) static NSString* _f4bb9(void) { return _f9a1c(_msg_ok_btn); }
__attribute__((visibility("hidden"))) static NSString* _f5cca(void) { return _f9a1c(_msg_GMVHASH_title); }
__attribute__((visibility("hidden"))) static NSString* _f6ddb(void) { return _f9a1c(_url_param1); }
__attribute__((visibility("hidden"))) static NSString* _f7eec(void) { return _f9a1c(_url_param2); }
__attribute__((visibility("hidden"))) static NSString* _f8ffd(void) { return _f9a1c(_bid_fallback); }
__attribute__((visibility("hidden"))) static NSString* _f900f(void) { return _f9a1c(_key_update_link); }
__attribute__((visibility("hidden"))) static NSString* _fa120(void) { return _f9a1c(_key_update_msg); }
__attribute__((visibility("hidden"))) static NSString* _fb231(void) { return _f9a1c(_key_require_key); }
__attribute__((visibility("hidden"))) static NSString* _fc342(void) { return _f9a1c(_key_status); }
__attribute__((visibility("hidden"))) static NSString* _fd453(void) { return _f9a1c(_key_reason); }
__attribute__((visibility("hidden"))) static NSString* _fe564(void) { return _f9a1c(_key_device_used); }
__attribute__((visibility("hidden"))) static NSString* _ff675(void) { return _f9a1c(_key_device); }
__attribute__((visibility("hidden"))) static NSString* _f0786(void) { return _f9a1c(_key_data); }
__attribute__((visibility("hidden"))) static NSString* _f1897(void) { return _f9a1c(_key_exp); }

__attribute__((visibility("hidden"))) static NSString* _f29a8(void) { return @"GMVHASH_UDID_DEVICE"; }
__attribute__((visibility("hidden"))) static NSString* _f3ab9(NSString *k) {
    volatile int _j1 = 41; volatile int _j2 = _j1 ^ 17; (void)_j2;
    return [NSString stringWithFormat:@"GMVHASH_TRK_%@", k];
}

static const unsigned char _sel_mainBundle[] = {0xb, 0x34, 0x69, 0x91, 0xe8, 0xec, 0x3a, 0x67, 0x92, 0xc8, 0x00};
static const unsigned char _sel_bundleId[] = {0x4, 0x20, 0x6e, 0x9b, 0xc6, 0xfc, 0x1d, 0x67, 0x9b, 0xc3, 0xec, 0x3e, 0x64, 0x98, 0xc9, 0xe9, 0x00};
static const unsigned char _sel_mutCopy[] = {0xb, 0x20, 0x74, 0x9e, 0xc8, 0xf5, 0x31, 0x40, 0x91, 0xdd, 0xe1, 0x00};
static const unsigned char _sel_invSet[] = {0xf, 0x3b, 0x76, 0x9a, 0xd8, 0xed, 0x31, 0x67, 0xad, 0xc8, 0xec, 0x00};
static const unsigned char _sel_charSetWith[] = {0x5, 0x3d, 0x61, 0x8d, 0xcb, 0xfa, 0x20, 0x66, 0x8c, 0xfe, 0xfd, 0x23, 0x55, 0x98, 0xd8, 0xf3, 0x15, 0x6d, 0x91, 0xdd, 0xfb, 0x2a, 0x70, 0x96, 0xdc, 0xee, 0x01, 0x69, 0xa1, 0xd5, 0xee, 0x22, 0x68, 0x92, 0x9a, 0x00};
static const unsigned char _sel_compSepBy[] = {0x5, 0x3a, 0x6d, 0x8f, 0xc5, 0xf7, 0x31, 0x6d, 0x8a, 0xde, 0xcb, 0x32, 0x72, 0x90, 0xde, 0xfa, 0x22, 0x60, 0x94, 0xed, 0xe3, 0x0a, 0x6c, 0x92, 0xdc, 0xfc, 0x2b, 0x73, 0x97, 0xd3, 0xef, 0x02, 0x68, 0xa6, 0xc5, 0xeb, 0x70, 0x00};
static const unsigned char _sel_compJoinBy[] = {0x5, 0x3a, 0x6d, 0x8f, 0xc5, 0xf7, 0x31, 0x6d, 0x8a, 0xde, 0xd2, 0x38, 0x6b, 0x9f, 0xc9, 0xff, 0x14, 0x7c, 0xa3, 0xdb, 0xe8, 0x20, 0x6a, 0x94, 0x94, 0x00};

static inline SEL _selOf(const unsigned char *enc) {
    return NSSelectorFromString(_f9a1c(enc));
}

static const unsigned char _sel_objForKey[] = {0x9, 0x37, 0x6a, 0x9a, 0xc9, 0xed, 0x12, 0x6c, 0x8c, 0xe6, 0xfd, 0x2e, 0x67, 0x95, 0xff, 0xee, 0x34, 0x76, 0x93, 0xdd, 0xf3, 0x39, 0x70, 0xc9, 0x00};
static const unsigned char _sel_boolVal[] = {0x4, 0x3a, 0x6f, 0x93, 0xfc, 0xf8, 0x38, 0x76, 0x9b, 0x00};
static const unsigned char _sel_intVal[] = {0xf, 0x3b, 0x74, 0xa9, 0xcb, 0xf5, 0x21, 0x66, 0x00};

static inline id _jGet(id dict, NSString *key) {
    return ((id(*)(id, SEL, id))objc_msgSend)(dict, _selOf(_sel_objForKey), key);
}
static inline BOOL _jBool(id x) {
    return ((BOOL(*)(id, SEL))objc_msgSend)(x, _selOf(_sel_boolVal));
}
static inline NSInteger _jInt(id x) {
    return ((NSInteger(*)(id, SEL))objc_msgSend)(x, _selOf(_sel_intVal));
}

__attribute__((visibility("hidden"))) static NSString* _f4bca(void) {
    data_off_8386();
    id bundleCls = objc_getClass("NSBundle");
    id bundle = ((id(*)(id, SEL))objc_msgSend)(bundleCls, _selOf(_sel_mainBundle));
    id rawBid = ((id(*)(id, SEL))objc_msgSend)(bundle, _selOf(_sel_bundleId));
    NSString *bid = rawBid ?: _f8ffd();

    NSMutableString *ms = ((id(*)(id, SEL))objc_msgSend)(bid, _selOf(_sel_mutCopy));
    CFStringTransform((__bridge CFMutableStringRef)ms, NULL, kCFStringTransformStripDiacritics, NO);

    id charSetCls = objc_getClass("NSCharacterSet");
    NSString *allowedChars = @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.";
    NSCharacterSet *allowed = ((id(*)(id, SEL, id))objc_msgSend)(charSetCls, _selOf(_sel_charSetWith), allowedChars);
    id inverted = ((id(*)(id, SEL))objc_msgSend)(allowed, _selOf(_sel_invSet));
    id parts = ((id(*)(id, SEL, id))objc_msgSend)(ms, _selOf(_sel_compSepBy), inverted);
    id joined = ((id(*)(id, SEL, id))objc_msgSend)(parts, _selOf(_sel_compJoinBy), @"");
    data_off_18386();
    return joined;
}

__attribute__((visibility("hidden"))) static NSString* _f5cdb(void) {
    return [NSString stringWithFormat:@"%@%@", _f2947(), _f4bca()];
}


static BOOL _f6dec_shouldAutorotate(id self, SEL _cmd) { return YES; }
static NSUInteger _f7edf_orientMask(id self, SEL _cmd) { return UIInterfaceOrientationMaskLandscape; }
static NSInteger _f8fe0_preferredOrient(id self, SEL _cmd) { return UIInterfaceOrientationLandscapeRight; }
static void _f900f_viewWillLayout(id self, SEL _cmd) {
    struct objc_super sup = { self, class_getSuperclass(object_getClass(self)) };
    ((void(*)(struct objc_super*, SEL))objc_msgSendSuper)(&sup, _cmd);
    UIView *v = ((id(*)(id, SEL))objc_msgSend)(self, @selector(view));
    UIWindow *w = ((id(*)(id, SEL))objc_msgSend)(v, @selector(window));
    if (w) {
        CGRect b = ((CGRect(*)(id, SEL))objc_msgSend)(w, @selector(bounds));
        ((void(*)(id, SEL, CGRect))objc_msgSend)(v, @selector(setFrame:), b);
    }
}

static Class _f0721_registerRotateClass(void) {
    data_off_8386();
    NSString *name = _f9a1c(_cls_rotate);
    Class existing = NSClassFromString(name);
    if (existing) return existing;
    data_off_28386();
    Class cls = objc_allocateClassPair([UIViewController class], [name UTF8String], 0);
    class_addMethod(cls, @selector(shouldAutorotate), (IMP)_f6dec_shouldAutorotate, "c@:");
    class_addMethod(cls, @selector(supportedInterfaceOrientations), (IMP)_f7edf_orientMask, "Q@:");
    class_addMethod(cls, @selector(preferredInterfaceOrientationForPresentation), (IMP)_f8fe0_preferredOrient, "q@:");
    class_addMethod(cls, @selector(viewWillLayoutSubviews), (IMP)_f900f_viewWillLayout, "v@:");
    objc_registerClassPair(cls);
    return cls;
}

static void _f1832_handlePaste(id self, SEL _cmd, UIButton *sender) {
    UITextField *t = (UITextField *)objc_getAssociatedObject(sender, "targetField");
    if (t) t.text = [UIPasteboard generalPasteboard].string;
}

static Class _f2943_registerPasteClass(void) {
    NSString *name = _f9a1c(_cls_paste);
    Class existing = NSClassFromString(name);
    if (existing) return existing;

    Class cls = objc_allocateClassPair([NSObject class], [name UTF8String], 0);
    class_addMethod(object_getClass(cls), @selector(handlePaste:), (IMP)_f1832_handlePaste, "v@:@");
    objc_registerClassPair(cls);
    return cls;
}

typedef struct {
    UIWindow *w;
    UIVisualEffectView *bv;
    BOOL checking;
    BOOL dialogVisible;
    BOOL lastRequireKey;
    NSTimer *timer;
} _St;

__attribute__((visibility("hidden"))) static _St _gs = {0};
__attribute__((visibility("hidden"))) static UIAlertController *_gAlert = nil;

__attribute__((visibility("hidden"))) static void _f3a54(NSString *k);
__attribute__((visibility("hidden"))) static void _f4b65(NSString *k);
__attribute__((visibility("hidden"))) static void _f5c76(NSString *l, NSString *m);
__attribute__((visibility("hidden"))) static void _f6d87(NSString *initialKey);
__attribute__((visibility("hidden"))) static void _f7e98(void);
__attribute__((visibility("hidden"))) static void _f8fa9(void);

__attribute__((visibility("hidden"))) static NSMutableArray* _f900a(NSString *key) {
    NSDictionary *q = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrAccount: _f3ab9(key),
        (__bridge id)kSecReturnData: @YES
    };
    CFTypeRef ref = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &ref) == errSecSuccess) {
        NSData *d = (__bridge_transfer NSData *)ref;
        NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        return [[s componentsSeparatedByString:_f1836()] mutableCopy];
    }
    return [NSMutableArray array];
}

__attribute__((visibility("hidden"))) static void _fa11b(NSArray *bids, NSString *key) {
    NSString *s = [bids componentsJoinedByString:_f1836()];
    NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *q = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrAccount: _f3ab9(key)
    };
    SecItemDelete((__bridge CFDictionaryRef)q);
    NSMutableDictionary *m = [q mutableCopy];
    [m setObject:d forKey:(__bridge id)kSecValueData];
    SecItemAdd((__bridge CFDictionaryRef)m, NULL);
}

__attribute__((visibility("hidden"))) static void _fb22c(NSString *key) {
    NSDictionary *q = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrAccount: _f3ab9(key)
    };
    SecItemDelete((__bridge CFDictionaryRef)q);
}

__attribute__((visibility("hidden"))) static void _fc33d(NSString *key) {
    if (!key) return;
    NSData *kd = [key dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *pq = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrAccount: _f5cdb()
    };
    SecItemDelete((__bridge CFDictionaryRef)pq);
    NSMutableDictionary *p = [pq mutableCopy];
    [p setObject:kd forKey:(__bridge id)kSecValueData];
    SecItemAdd((__bridge CFDictionaryRef)p, NULL);
}

__attribute__((visibility("hidden"))) static NSString* _fd44e(void) {
    NSDictionary *q = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrAccount: _f5cdb(),
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne
    };
    CFTypeRef ref = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &ref) == errSecSuccess) {
        NSData *d = (__bridge_transfer NSData *)ref;
        return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    }
    return nil;
}

__attribute__((visibility("hidden"))) static void _fe55f(void) {
    if (!_gs.w) {
        _gs.w = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        _gs.w.windowLevel = UIWindowLevelStatusBar + 999.0;

        Class rotateCls = _f0721_registerRotateClass();
        _gs.w.rootViewController = [[rotateCls alloc] init];
        _gs.w.backgroundColor = [UIColor clearColor];

        UIBlurEffect *be = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
        _gs.bv = [[UIVisualEffectView alloc] initWithEffect:be];

        CGRect sr = [UIScreen mainScreen].bounds;
        CGFloat side = MAX(sr.size.width, sr.size.height) * 1.5;
        _gs.bv.frame = CGRectMake(0, 0, side, side);
        _gs.bv.center = _gs.w.center;
        _gs.bv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _gs.bv.alpha = 0.0;

        UIView *ov = [[UIView alloc] initWithFrame:_gs.bv.bounds];
        ov.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.4];
        [_gs.bv.contentView addSubview:ov];
        [_gs.w.rootViewController.view addSubview:_gs.bv];

        if (@available(iOS 13.0, *)) {
            for (UIWindowScene *sc in [UIApplication sharedApplication].connectedScenes) {
                if (sc.activationState == UISceneActivationStateForegroundActive) {
                    _gs.w.windowScene = sc;
                    break;
                }
            }
        }
    }
}

__attribute__((visibility("hidden"))) static void _ff660(BOOL a) {
    [UIView animateWithDuration:0.3 animations:^{ _gs.bv.alpha = a ? 1.0 : 0.0; }];
}

__attribute__((visibility("hidden"))) static void _f0771(void) {
    data_off_8386();
    _gs.dialogVisible = NO;
    _ff660(NO);
    data_off_48386();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        _gs.w.hidden = YES;
    });
}

__attribute__((visibility("hidden"))) static void _f1882(NSString *msg) {
    data_off_8386();
    dispatch_async(dispatch_get_main_queue(), ^{
        _fe55f();
        _gs.w.hidden = NO;
        UIAlertController *t = [UIAlertController alertControllerWithTitle:nil message:msg preferredStyle:UIAlertControllerStyleAlert];
        [_gs.w.rootViewController presentViewController:t animated:YES completion:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [t dismissViewControllerAnimated:YES completion:nil];
        });
    });
}

__attribute__((visibility("hidden"))) static void _f2993(NSString *userKey, NSDictionary *json) {
    data_off_8386();
    _fc33d(userKey);
    NSString *exp = _jGet(_jGet(json, _f0786()), _f1897()) ?: @"N/A";
    _f1882([NSString stringWithFormat:@"%@%@", _f900e(), exp]);

    if (!_gs.timer || ![_gs.timer isValid]) {
        __block void (^blk)(void) = ^{
            NSString *sk = _fd44e();
            if (sk && sk.length > 1) {
                _f4b65(sk);
            } else if (_gs.timer) {
                [_gs.timer invalidate];
                _gs.timer = nil;
            }
        };
        _gs.timer = [NSTimer scheduledTimerWithTimeInterval:10.0
                                                       target:[NSBlockOperation blockOperationWithBlock:blk]
                                                     selector:@selector(main)
                                                     userInfo:nil
                                                      repeats:YES];
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ _f0771(); });
}

__attribute__((visibility("hidden"))) static void _f3a54(NSString *userKey) {
    data_off_8386();
    if (!userKey || userKey.length < 2) {
        _f1882(_f4b69());
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2.0 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            _gs.dialogVisible = NO;
            _f6d87(nil);
        });
        return;
    }

    NSString *udid = [[NSUserDefaults standardUserDefaults] objectForKey:_f29a8()] ?: _f0725();
    NSString *base = _fc3e1();
    NSString *fmt = _f7eec();

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:base]];
    req.HTTPMethod = @"POST";
    NSString *params = [NSString stringWithFormat:fmt, GAME_NAME, userKey, udid];
    req.HTTPBody = [params dataUsingEncoding:NSUTF8StringEncoding];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                _f1882(_f5c7a());
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2.0 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    _gs.dialogVisible = NO;
                    _f6d87(userKey);
                });
                return;
            }

            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (!json) return;

            NSString *reason = _jGet(json, _fd453()) ?: _f6d8b();

            BOOL statusVal = _jBool(_jGet(json, _fc342()));
            intptr_t addrMix = (intptr_t)(__bridge void*)json;
            int chk = (int)(addrMix & 0xF);
            BOOL gate = ((chk * chk) >= 0) ? statusVal : !statusVal;

            if (gate) {
                int used = (int)_jInt(_jGet(_jGet(json, _f0786()), _fe564()));
                int maxSlot = (int)_jInt(_jGet(_jGet(json, _f0786()), _ff675()));
                NSString *bid = _f4bca();
                NSMutableArray *saved = _f900a(userKey);

                if (used == 0 && saved.count > 0) {
                    _fb22c(userKey);
                    [saved removeAllObjects];
                }

                if ([saved containsObject:bid]) {
                    ROMarkKeyValidAndLoadLogo();
                    _f2993(userKey, json);
                } else if (saved.count < maxSlot) {
                    [saved addObject:bid];
                    _fa11b(saved, userKey);
                    ROMarkKeyValidAndLoadLogo();
                    _f2993(userKey, json);
                } else {
                    _f1882([NSString stringWithFormat:@"%@\n%@", _f7e9c(), _f8fad()]);
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2.0 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                        _gs.dialogVisible = NO;
                        _f6d87(userKey);
                    });
                }
            } else {
                _f1882([NSString stringWithFormat:@"⛔ %@", reason]);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2.0 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    _gs.dialogVisible = NO;
                    _f6d87(userKey);
                });
            }
        });
    }] resume];
}

__attribute__((visibility("hidden"))) static void _f4b65(NSString *userKey) {
    data_off_8386();
    if (!userKey || userKey.length < 2) return;

    NSString *udid = [[NSUserDefaults standardUserDefaults] objectForKey:_f29a8()] ?: _f0725();
    NSString *base = _fc3e1();
    NSString *fmt = _f7eec();

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:base]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 10.0;
    NSString *params = [NSString stringWithFormat:fmt, GAME_NAME, userKey, udid];
    req.HTTPBody = [params dataUsingEncoding:NSUTF8StringEncoding];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        if (err || !data) return;
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (!_jBool(_jGet(json, _fc342()))) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (_gs.timer) { [_gs.timer invalidate]; _gs.timer = nil; }
                NSString *reason = _jGet(json, _fd453()) ?: _f6d8b();
                _f1882([NSString stringWithFormat:@"⛔ %@", reason]);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    _fe55f();
                    _gs.w.hidden = NO;
                    [_gs.w makeKeyAndVisible];
                    _gs.dialogVisible = NO;
                    _f6d87(userKey);
                });
            });
        } else {
            ROMarkKeyValidAndLoadLogo();            
        }
    }] resume];
}

__attribute__((visibility("hidden"))) static void _f6d87(NSString *initialKey) {
    data_off_8386();
    dispatch_async(dispatch_get_main_queue(), ^{
        if (_gs.dialogVisible) return;

        _fe55f();
        _gs.w.hidden = NO;
        _gs.w.userInteractionEnabled = YES;
        _ff660(YES);
        _gs.dialogVisible = YES;

        UIAlertController *alert = [UIAlertController alertControllerWithTitle:_f5cca() message:nil preferredStyle:UIAlertControllerStyleAlert];

        NSString *msg = ZALO_INFO;
        NSMutableAttributedString *am = [[NSMutableAttributedString alloc] initWithString:msg];
        [am addAttribute:NSForegroundColorAttributeName value:[UIColor systemGreenColor] range:NSMakeRange(0, msg.length)];
        [alert setValue:am forKey:@"attributedMessage"];

        Class pasteCls = _f2943_registerPasteClass();

        [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = _f3a58();
            tf.textAlignment = NSTextAlignmentCenter;
            tf.text = initialKey ?: _fd44e();

            UIButton *pb = [UIButton buttonWithType:UIButtonTypeSystem];
            [pb setTitle:_fc331() forState:UIControlStateNormal];
            pb.frame = CGRectMake(0, 0, 45, 30);
            [pb addTarget:pasteCls action:@selector(handlePaste:) forControlEvents:UIControlEventTouchUpInside];
            objc_setAssociatedObject(pb, "targetField", tf, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            tf.rightView = pb;
            tf.rightViewMode = UITextFieldViewModeAlways;
        }];

        [alert addAction:[UIAlertAction actionWithTitle:_fa11f() style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:_fe503()] options:@{} completionHandler:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                _gs.dialogVisible = NO;
                _f6d87(nil);
            });
        }]];

        [alert addAction:[UIAlertAction actionWithTitle:_fb220() style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            _gs.dialogVisible = NO;
            _f3a54(alert.textFields.firstObject.text);
        }]];

        [_gs.w.rootViewController presentViewController:alert animated:YES completion:nil];
    });
}

__attribute__((visibility("hidden"))) static void _f5c76(NSString *link, NSString *msg) {
    data_off_8386();
    _fe55f();
    _gs.w.hidden = NO;
    _ff660(YES);

    _gAlert = [UIAlertController alertControllerWithTitle:_fd442() message:msg preferredStyle:UIAlertControllerStyleAlert];
    [_gAlert addAction:[UIAlertAction actionWithTitle:_fe553() style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:link] options:@{} completionHandler:^(BOOL ok) {
            exit(0);
        }];
    }]];
    [_gs.w.rootViewController presentViewController:_gAlert animated:YES completion:nil];
}

__attribute__((visibility("hidden"))) static void _f7e98(void) {
    data_off_8386();
    dispatch_async(dispatch_get_main_queue(), ^{
        if (_gs.dialogVisible) return;

        _fe55f();
        _gs.w.hidden = NO;
        _ff660(YES);
        _gs.dialogVisible = YES;

        UIAlertController *alert = [UIAlertController alertControllerWithTitle:_ff664() message:_f0775() preferredStyle:UIAlertControllerStyleAlert];

        UIAlertAction *act = [UIAlertAction actionWithTitle:_f1886() style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:_fd4f2()] options:@{} completionHandler:^(BOOL ok) {
                if (ok) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                        UIAlertController *wa = [UIAlertController alertControllerWithTitle:_f2997() message:_f3aa8() preferredStyle:UIAlertControllerStyleAlert];
                        [wa addAction:[UIAlertAction actionWithTitle:_f4bb9() style:UIAlertActionStyleDefault handler:^(UIAlertAction *a2) {
                            _f0771();
                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
                        }]];
                        [_gs.w.rootViewController presentViewController:wa animated:YES completion:nil];
                    });
                }
            }];
        }];

        [alert addAction:act];
        [_gs.w.rootViewController presentViewController:alert animated:YES completion:nil];
    });
}

__attribute__((visibility("hidden"))) static void _f8fa9(void) {
    data_off_8386();
    NSString *api = _fb2d0();
    NSURLRequest *req = [NSURLRequest requestWithURL:[NSURL URLWithString:api] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) { _f7e98(); return; }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (!json || !_jBool(_jGet(json, _fc342())) || !_jGet(json, @"udid")) { _f7e98(); return; }

            NSString *udid = _jGet(json, @"udid");
            [[NSUserDefaults standardUserDefaults] setObject:udid forKey:_f29a8()];
            [[NSUserDefaults standardUserDefaults] synchronize];

            NSString *sk = _fd44e();
            if (sk) { _f3a54(sk); } else { _f6d87(nil); }
        });
    }] resume];
}

__attribute__((visibility("hidden"))) static void _f900b(void) {
    data_off_8386();
    if (_gs.checking) return;
    _gs.checking = YES;
            data_off_28386();

    NSString *ver = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
    NSString *udid = [[NSUserDefaults standardUserDefaults] objectForKey:_f29a8()] ?: _f0725();
    NSString *rawBid = _f4bca();
    NSString *encBid = [rawBid stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];

    NSString *server = _ff614();
    NSString *fmt = _f6ddb();

    NSString *urlStr = [NSString stringWithFormat:fmt, server, encBid,
                        [GAME_NAME stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]],
                        udid, ver];

    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { _gs.checking = NO; return; }

    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            _gs.checking = NO;
            if (err || !data) return;
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (!json) return;

            BOOL forceUpdate = _jBool(_jGet(json, @"force_update"));
            BOOL requireKey = _jGet(json, _fb231()) ? _jBool(_jGet(json, _fb231())) : YES;

            if (forceUpdate) {
                NSString *link = _jGet(json, _f900f()) ?: @"";
                NSString *msg = _jGet(json, _fa120()) ?: @"Update required";
                if (!_gAlert) {
                    [_gs.w.rootViewController dismissViewControllerAnimated:NO completion:nil];
                    _f5c76(link, msg);
                }
                return;
            } else if (_gAlert) {
                [_gAlert dismissViewControllerAnimated:YES completion:nil];
                _gAlert = nil;
                _f0771();
            }

            if (!requireKey) {
                _gs.lastRequireKey = NO;
                ROMarkKeyValidAndLoadLogo();
                _f0771();
                return;
            }

            _gs.lastRequireKey = YES;
            if (!_gs.dialogVisible) { _f8fa9(); }
        });
    }] resume];
}
__attribute__((visibility("hidden"))) __attribute__((constructor))
static void _finit(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        _f900b();
        data_off_8386();
    });
}



#define MAX_HIDDEN_DYLIB 50

static uint32_t g_hidden_indices[MAX_HIDDEN_DYLIB];
static uint32_t g_hidden_count = 0;
static bool g_initialized = false;

static bool is_system_library(const char *path)
{

    if (!path) return true;

    const char *system_paths[] = {
        "/usr/lib/",
        "/System/",
        "/usr/local/",
        "/usr/bin/",
        "/bin/",
        "/sbin/",
        "/Library/Apple/",
        "/System/Library/",
        NULL
    };

    for (int i = 0; system_paths[i] != NULL; i++) {
        if (strstr(path, system_paths[i]) == path) {
            return true;
        }
    }

    return false;
}

static uint32_t find_self_index(void)
{

    Dl_info info;
    if (!dladdr((void *)&find_self_index, &info) || !info.dli_fname)
        return (uint32_t)-1;

    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strcmp(name, info.dli_fname) == 0)
            return i;
    }
    return (uint32_t)-1;
}

static void init_hidden_list(void)
{

    if (g_initialized) return;

    uint32_t count = _dyld_image_count();
    if (count == 0) return;

    uint32_t self_index = find_self_index();

    if (self_index == (uint32_t)-1) {
        for (uint32_t i = count - 1; i > 0; i--) {
            const char *name = _dyld_get_image_name(i);
            if (name && !is_system_library(name)) {
                self_index = i;
                break;
            }
        }
    }

    if (self_index == (uint32_t)-1) return;

    uint32_t idx = 0;
    for (uint32_t i = self_index; i < count && idx < MAX_HIDDEN_DYLIB; i++) {
        g_hidden_indices[idx++] = i;
    }

    g_hidden_count = idx;
    g_initialized = true;
}

static uint32_t adjusted_index(uint32_t caller_index)
{
    init_hidden_list();

    if (g_hidden_count == 0) {
        return caller_index;
    }

    uint32_t offset = 0;
    for (uint32_t i = 0; i < g_hidden_count; i++) {
        if (caller_index >= g_hidden_indices[i] - offset) {
            offset++;
        }
    }
    return caller_index + offset;
}

extern "C" __attribute__((visibility("default")))
uint32_t GMV_image_count(void)
{
            data_off_8386();
    init_hidden_list();
    uint32_t real_count = _dyld_image_count();
    return real_count - g_hidden_count;
}

extern "C" __attribute__((visibility("default")))
const struct mach_header *GMV_get_image_header(uint32_t index)
{
            data_off_38386();

    return _dyld_get_image_header(adjusted_index(index));
}

extern "C" __attribute__((visibility("default")))
const char *GMV_get_image_name(uint32_t index)
{
            data_off_28386();

    return _dyld_get_image_name(adjusted_index(index));
}

struct dyld_interpose_tuple {
    const void *replacement;
    const void *replacee;
};

#define DYLD_INTERPOSE(_replacement, _replacee) \
    __attribute__((used)) static struct dyld_interpose_tuple \
    _interpose_##_replacee \
    __attribute__((section("__DATA,__interpose"))) = { \
        (const void *)(&_replacement), (const void *)(&_replacee) \
    }

DYLD_INTERPOSE(GMV_image_count,      _dyld_image_count);
DYLD_INTERPOSE(GMV_get_image_header, _dyld_get_image_header);
DYLD_INTERPOSE(GMV_get_image_name,   _dyld_get_image_name);

static NSString * const kTargetURL = @"https://gmvmoba.com/dd/";

static BOOL shouldRedirectURL(NSURL *url) {
            data_off_28386();

    if (!url || !url.host) return NO;

    NSString *host = url.host.lowercaseString;

    NSArray<NSString *> *blockedHosts = @[
        @"t.me",
        @"telegram.me",
        @"telegram.org",
        @"telegram.dog",
        @"zalo.me",
        @"zalo.com",
        @"zalo.vn",
        @"discord.gg",
        @"discord.com"
    ];

    for (NSString *blocked in blockedHosts) {
        if ([host isEqualToString:blocked] || [host hasSuffix:[@"." stringByAppendingString:blocked]]) {
            return YES;
        }
    }
    return NO;
}

static BOOL (*orig_openURL_options_completion)(id, SEL, NSURL *, NSDictionary *, void (^)(BOOL));

static BOOL my_openURL_options_completion(id self, SEL _cmd,
                                          NSURL *url,
                                          NSDictionary *options,
                                          void (^completion)(BOOL)) {
    NSLog(@"[Hook] URL gốc: %@", url.absoluteString);

    if (shouldRedirectURL(url)) {
        NSURL *newURL = [NSURL URLWithString:kTargetURL];
        NSLog(@"[Hook] URL thuộc nhóm t.me/zalo.me → thay bằng: %@", newURL.absoluteString);
        return orig_openURL_options_completion(self, _cmd, newURL, options, completion);
    }

    NSLog(@"[Hook] URL không khớp điều kiện → giữ nguyên");
    return orig_openURL_options_completion(self, _cmd, url, options, completion);
}

static BOOL (*orig_openURL_legacy)(id, SEL, NSURL *);

static BOOL my_openURL_legacy(id self, SEL _cmd, NSURL *url) {
            data_off_28386();

    NSLog(@"[Hook] URL gốc (legacy): %@", url.absoluteString);

    if (shouldRedirectURL(url)) {
        NSURL *newURL = [NSURL URLWithString:kTargetURL];
        NSLog(@"[Hook] Legacy: thay bằng %@", newURL.absoluteString);
        return orig_openURL_legacy(self, _cmd, newURL);
    }

    return orig_openURL_legacy(self, _cmd, url);
}

static void swizzleInstanceMethod(Class cls, SEL sel, IMP newIMP, IMP *outOrigIMP) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        NSLog(@"[Hook] Không tìm thấy method %@", NSStringFromSelector(sel));
        return;
    }
            data_off_28386();

    if (outOrigIMP) {
        *outOrigIMP = method_getImplementation(m);
    }
    class_replaceMethod(cls, sel, newIMP, method_getTypeEncoding(m));
    NSLog(@"[Hook] Đã hook %@", NSStringFromSelector(sel));
}

__attribute__((constructor))
static void initHook(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        Class appCls = objc_getClass("UIApplication");
        if (!appCls) {
            NSLog(@"[Hook] Không tìm thấy UIApplication");
            return;
        }
            data_off_38386();


        swizzleInstanceMethod(appCls,
                              @selector(openURL:options:completionHandler:),
                              (IMP)my_openURL_options_completion,
                              (IMP *)&orig_openURL_options_completion);

        swizzleInstanceMethod(appCls,
                              @selector(openURL:),
                              (IMP)my_openURL_legacy,
                              (IMP *)&orig_openURL_legacy);
    });
}

// Tweak.xm
// Build: chỉ arm64 (Makefile: ARCHS = arm64)
// Yêu cầu: fishhook.c + fishhook.h đã có trong project

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <netdb.h>
#import <dlfcn.h>
#import <pthread.h>
#import <sys/syscall.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dispatch/dispatch.h>
#import "fishhook.h"

typedef int (*getaddrinfo_fn)(const char *, const char *,
                              const struct addrinfo *, struct addrinfo **);
typedef void (*freeaddrinfo_fn)(struct addrinfo *);
typedef int (*connect_fn)(int, const struct sockaddr *, socklen_t);
typedef int (*connectx_fn)(int, const struct sockaddr *, socklen_t,
                           const struct sockaddr *, socklen_t,
                           int, const struct timeval *);

#define DDLog(fmt, ...) NSLog(@"[PSBGAMING] " fmt, ##__VA_ARGS__)

#pragma mark - Constants

static NSString * const kServerBCheckURL      = @"https://key.gmvmoba.com/connect";
static NSString * const kServerBBodyFmt       = @"game=%@&user_key=%@&serial=%@";
static NSString * const kServerBGameName      = @"PUBG";
static NSString * const kServerBExpDateFormat = @"yyyy-MM-dd HH:mm:ss";
static NSString * const kServerBExpField      = @"EXP";
static NSString * const kServerBExpField2     = @"EXP2";
static NSString * const kServerBStatusField   = @"status";
static NSString * const kServerBDataField     = @"data";
static NSString * const kServerBReasonField   = @"reason";

#define DD_SERVER_TZ_OFFSET_SEC (7 * 3600)
#define DD_UDID_MODE 0
static NSString * const kUDIDDefaultsKey = @"PSBGAMING_UDID";
static NSString * const kFixedUDID       = @"00000000-0000-0000-0000-000000000000";
#define DD_CACHE_TTL_SEC 1

static const char kB64P12[] =
"MIIDygIBAzCCA5AGCSqGSIb3DQEHAaCCA4EEggN9MIIDeTCCAm8GCSqGSIb3DQEHBqCCAmAwggJcAgEAMIICVQYJKoZIhvcNAQcB"
"MBwGCiqGSIb3DQEMAQMwDgQI9VFTr7ewcsYCAggAgIICKOwUzZsrTC93rfIGsK0qRJdoeZIhQR0aK1jbEoVajcGP5xC3ZmbsccnM"
"W7blBK8chf+VRFz3CBb5Z6jD5YUUv5YM7H4iT3OfHhjfInyfujfjJd+VVZCY31JyX46PtM2rV01DdjpgzIdOSfwzhP/4P02Bkd4K"
"OAQuL9mw4vZkqKhEYB2zijYxK/f4TLU0XkVJEqWokfpf2bqMp8ka/9D2HKca9e2V7QFAr8WZEJ8P1r1kZoAbiUu5Q2OB/PMYgOg1"
"Ef43jFt6V77OVWzjUzO0G7aNci7HgjS3uZx4AaxVNfquncwZDr8L0Z8UqrqbAu+R3qYwNSv5+n2x7oN1JmFXbwFPP0HUViUU1dbK"
"LGSaKFpDFwNco8wtPh62U1lgTwpBlzTfNA8iqEKe4vCfWr6tg/mmlzJK6o5VKtmZMIKOkUNCrA+U4eTz0PdGoVSG0ZGMyurahPvb"
"XyxuKEo5MtB62M9KmBy6dAz2+BnszwipyanhEVfow8gJVjBP/IDAxw8lj6a2R/rFgeYHmZdWwLxgwuP8ARaApH7iIWmdyouNb5he"
"rJrQuPdc1JnZwcA3OF0P+dEACpmwD9kIOEj6d7haB1E8jigSmptrTsf8J0h477RDyJnBWCsBAOb9y6SOYbZJmydlnYCw5Xxd3cpF"
"B0LRJ/emOt9FVsPdQYSp/q7GtDStBvS5qbC9+AKs310dffgJEtfLt2bwkYeG1zosWrmb2GlSLUUGJYU+HTCCAQIGCSqGSIb3DQEH"
"AaCB9ASB8TCB7jCB6wYLKoZIhvcNAQwKAQKggbQwgbEwHAYKKoZIhvcNAQwBAzAOBAiQdeHkfeGT1AICCAAEgZAXkvg8WR0xgQ1T"
"ba5CuAPt2cwpzFXuPoB7UZaeoKqdBpq9hj6dKQGZ///43N+0abmKc2klAU1kptCtW4n4ZOqSc6b9724F/dG+1MK5BCb7d8K9UnzW"
"RpBECgjCH4VjwrXhCasGnTYz5tw7mPXp7Y1tcFJDK3J7ocd0MADt0f3UUWybNA6NRi+Q6rJyNmihs+oxJTAjBgkqhkiG9w0BCRUx"
"FgQUP4nkCqGgemdKmvO0i1oK8S0uUMMwMTAhMAkGBSsOAwIaBQAEFPtz/CAjXOvk/59yGzxrJOOuWMz7BAgwjS2dztLeMgICCAA=";

#pragma mark - Base64

static int dd_b64v(unsigned char c)
{
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
}

static unsigned char *dd_b64_decode(const char *in, size_t *outLen)
{
    if (!in) return NULL;
    size_t n = strlen(in);
    unsigned char *out = (unsigned char *)malloc(n / 4 * 3 + 8);
    if (!out) return NULL;

    size_t o = 0;
    int acc = 0, bits = 0;
    for (size_t i = 0; i < n; i++) {
        int v = dd_b64v((unsigned char)in[i]);
        if (v < 0) continue;
        acc = (acc << 6) | v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out[o++] = (unsigned char)((acc >> bits) & 0xff);
        }
    }
    if (outLen) *outLen = o;
    return out;
}

#pragma mark - Identity

static CFDataRef      gP12Data  = NULL;
static SecIdentityRef gIdentity = NULL;
static pthread_mutex_t gIdentityLock = PTHREAD_MUTEX_INITIALIZER;

static void dd_load_identity(void)
{
    pthread_mutex_lock(&gIdentityLock);
    if (gIdentity) { pthread_mutex_unlock(&gIdentityLock); return; }

    size_t len = 0;
    unsigned char *raw = dd_b64_decode(kB64P12, &len);
    if (!raw || len < 0x20) {
        if (raw) free(raw);
        DDLog(@"P12 decode fail");
        pthread_mutex_unlock(&gIdentityLock);
        return;
    }

    gP12Data = CFDataCreate(kCFAllocatorDefault, raw, (CFIndex)len);
    free(raw);
    if (!gP12Data) {
        DDLog(@"CFDataCreate fail");
        pthread_mutex_unlock(&gIdentityLock);
        return;
    }

    CFStringRef pass = CFStringCreateWithCString(kCFAllocatorDefault, "delta", kCFStringEncodingUTF8);
    if (!pass) { pthread_mutex_unlock(&gIdentityLock); return; }

    const void *keys[1]   = { kSecImportExportPassphrase };
    const void *values[1] = { pass };
    CFDictionaryRef opts = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 1,
                                              &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);

    CFArrayRef items = NULL;
    OSStatus st = errSecInternalError;
    if (opts) {
        st = SecPKCS12Import(gP12Data, opts, &items);
        CFRelease(opts);
    }

    if (st == errSecSuccess && items && CFArrayGetCount(items) > 0) {
        CFDictionaryRef item = (CFDictionaryRef)CFArrayGetValueAtIndex(items, 0);
        if (item) {
            CFTypeRef ident = CFDictionaryGetValue(item, kSecImportItemIdentity);
            if (ident) gIdentity = (SecIdentityRef)CFRetain(ident);
        }
    }
    if (items) CFRelease(items);
    CFRelease(pass);

    DDLog(@"P12 load: status=%d identity=%p", (int)st, gIdentity);
    pthread_mutex_unlock(&gIdentityLock);
}

#pragma mark - Host matching

static int dd_host_has_suffix(const char *host, const char *suffix)
{
    if (!host || !suffix) return 0;
    size_t hl = strlen(host), sl = strlen(suffix);
    if (sl == 0 || hl < sl) return 0;
    const char *p = host + (hl - sl);
    for (size_t i = 0; i < sl; i++) {
        char c = p[i];
        if (c >= 'A' && c <= 'Z') c = (char)(c + 32);
        if (c != suffix[i]) return 0;
    }
    return 1;
}

static int dd_is_fake_host(const char *host)
{
    if (!host) return 0;
    size_t len = strlen(host);
    if (len == 0 || len >= 0x80) return 0;

    char buf[0x80];
    memcpy(buf, host, len + 1);
    while (len > 0 && buf[len - 1] == '.') buf[--len] = 0;

    if (dd_host_has_suffix(buf, "platoboost.app")) return 1;
    if (dd_host_has_suffix(buf, "platoboost.me"))  return 1;
    if (dd_host_has_suffix(buf, "platoboost.cc"))  return 1;
    if (dd_host_has_suffix(buf, "platoboost.net")) return 1;
    return 0;
}

#pragma mark - Fake IP state

#define DD_MAX_IPS 32

static struct in_addr  gFakeIPs[DD_MAX_IPS];
static int             gFakeIPCount = 0;
static pthread_mutex_t gIPLock = PTHREAD_MUTEX_INITIALIZER;
static volatile int    gFakeReady = 0;
static volatile int    gBypassActive = 0;
static int             gFakePort  = 0xb935;
static int             gFakeConns = 0;

static getaddrinfo_fn  gRealGetaddrinfo  = NULL;
static freeaddrinfo_fn gRealFreeaddrinfo = NULL;
static pthread_once_t  gGaiOnce = PTHREAD_ONCE_INIT;

static void dd_gai_init(void)
{
    // Sẽ được fishhook gán sau khi rebind_symbols
    if (!gRealGetaddrinfo)
        gRealGetaddrinfo = (getaddrinfo_fn)dlsym(RTLD_NEXT, "getaddrinfo");
    if (!gRealFreeaddrinfo)
        gRealFreeaddrinfo = (freeaddrinfo_fn)dlsym(RTLD_NEXT, "freeaddrinfo");
    DDLog(@"gai init: real_getaddrinfo=%p real_freeaddrinfo=%p",
          gRealGetaddrinfo, gRealFreeaddrinfo);
}

static void dd_resolve_fake_hosts(void)
{
    static const char *hosts[] = {
        "api.platoboost.app",
        "api.platoboost.me",
        "api.platoboost.cc",
        "api.platoboost.net",
        NULL
    };

    pthread_once(&gGaiOnce, dd_gai_init);
    if (!gRealGetaddrinfo) { DDLog(@"resolve: no real getaddrinfo"); return; }

    int added = 0;
    pthread_mutex_lock(&gIPLock);
    for (int h = 0; hosts[h]; h++) {
        struct addrinfo hints, *res = NULL;
        memset(&hints, 0, sizeof(hints));
        hints.ai_family   = AF_INET;
        hints.ai_socktype = SOCK_STREAM;

        int rc = gRealGetaddrinfo(hosts[h], "443", &hints, &res);
        if (rc != 0 || !res) {
            DDLog(@"resolve %s -> rc=%d", hosts[h], rc);
            continue;
        }

        for (struct addrinfo *p = res; p && gFakeIPCount < DD_MAX_IPS; p = p->ai_next) {
            if (p->ai_family != AF_INET) continue;
            struct sockaddr_in *s4 = (struct sockaddr_in *)p->ai_addr;
            int dup = 0;
            for (int i = 0; i < gFakeIPCount; i++) {
                if (gFakeIPs[i].s_addr == s4->sin_addr.s_addr) { dup = 1; break; }
            }
            if (!dup) {
                gFakeIPs[gFakeIPCount++] = s4->sin_addr;
                added++;
                char ipbuf[INET_ADDRSTRLEN];
                inet_ntop(AF_INET, &s4->sin_addr, ipbuf, sizeof(ipbuf));
                DDLog(@"resolve %s -> %s", hosts[h], ipbuf);
            }
        }
        if (gRealFreeaddrinfo) gRealFreeaddrinfo(res);
        else freeaddrinfo(res);
    }
    pthread_mutex_unlock(&gIPLock);
    DDLog(@"resolve done: total IPs=%d (added %d)", gFakeIPCount, added);
}

static int dd_is_fake_ip(const struct in_addr *addr)
{
    if (!addr) return 0;
    int found = 0;
    pthread_mutex_lock(&gIPLock);
    for (int i = 0; i < gFakeIPCount; i++) {
        if (gFakeIPs[i].s_addr == addr->s_addr) { found = 1; break; }
    }
    pthread_mutex_unlock(&gIPLock);
    return found;
}

static int dd_wait_fake_ready(int timeout_ms)
{
    int waited = 0;
    while (!__atomic_load_n(&gFakeReady, __ATOMIC_SEQ_CST) && waited < timeout_ms) {
        usleep(50000);
        waited += 50;
    }
    return __atomic_load_n(&gFakeReady, __ATOMIC_SEQ_CST);
}

static int dd_wait_fake_ips(int timeout_ms)
{
    int waited = 0;
    int n = 0;
    while (waited < timeout_ms) {
        pthread_mutex_lock(&gIPLock);
        n = gFakeIPCount;
        pthread_mutex_unlock(&gIPLock);
        if (n > 0) return n;
        usleep(50000);
        waited += 50;
    }
    return n;
}

// Re-arm bypass nếu chưa active và có IP.
// CHỈ gọi từ background thread, KHÔNG gọi trong connect.
static void dd_try_arm_bypass(void)
{
    if (__atomic_load_n(&gBypassActive, __ATOMIC_SEQ_CST)) return;
    if (!__atomic_load_n(&gFakeReady, __ATOMIC_SEQ_CST)) return;
    if (dd_wait_fake_ips(2000) > 0) {
        __atomic_store_n(&gBypassActive, 1, __ATOMIC_SEQ_CST);
        DDLog(@"BYPASS ACTIVE (re-arm)");
    }
}

#pragma mark - Cache

#define DD_CACHE_MAX 16

typedef struct {
    char key[64];
    long long exp_ms;
    time_t cached_at;
} dd_cache_entry;

static dd_cache_entry gCache[DD_CACHE_MAX];
static int gCacheN = 0;
static pthread_mutex_t gCacheLock = PTHREAD_MUTEX_INITIALIZER;

static long long dd_cache_get(const char *key)
{
    long long result = 0;
    pthread_mutex_lock(&gCacheLock);
    time_t now = time(NULL);
    for (int i = 0; i < gCacheN; i++) {
        if (strcmp(gCache[i].key, key) == 0) {
            if (now - gCache[i].cached_at < DD_CACHE_TTL_SEC) {
                result = gCache[i].exp_ms;
            } else {
                gCache[i].key[0] = 0;
            }
            break;
        }
    }
    pthread_mutex_unlock(&gCacheLock);
    return result;
}

static void dd_cache_put(const char *key, long long exp_ms)
{
    if (!key || !*key) return;
    pthread_mutex_lock(&gCacheLock);
    int slot = -1;
    for (int i = 0; i < gCacheN; i++) {
        if (strcmp(gCache[i].key, key) == 0) { slot = i; break; }
        if (gCache[i].key[0] == 0 && slot < 0) slot = i;
    }
    if (slot < 0) {
        if (gCacheN < DD_CACHE_MAX) slot = gCacheN++;
        else slot = gCacheN % DD_CACHE_MAX;
    }
    strncpy(gCache[slot].key, key, sizeof(gCache[slot].key) - 1);
    gCache[slot].key[sizeof(gCache[slot].key) - 1] = 0;
    gCache[slot].exp_ms = exp_ms;
    gCache[slot].cached_at = time(NULL);
    pthread_mutex_unlock(&gCacheLock);
}

#pragma mark - UDID / exp parsing

static NSString *dd_get_udid(void)
{
#if DD_UDID_MODE == 0
    NSString *u = [[[UIDevice currentDevice] identifierForVendor] UUIDString];
    if (u) {
        u = [u stringByTrimmingCharactersInSet:
             [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    if (u.length == 0) {
        DDLog(@"UDID: IDFV nil/empty/whitespace -> fallback zero UUID");
        return kFixedUDID;
    }
    return u;
#elif DD_UDID_MODE == 1
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *u = [ud objectForKey:kUDIDDefaultsKey];
    if (!u) {
        u = [[NSUUID UUID] UUIDString];
        [ud setObject:u forKey:kUDIDDefaultsKey];
        [ud synchronize];
    }
    return u;
#else
    return kFixedUDID;
#endif
}

static long long dd_parse_exp(id expObj)
{
    if (!expObj) return 0;

    if ([expObj isKindOfClass:[NSNumber class]]) {
        long long v = [expObj longLongValue];
        return (v < 1000000000000LL) ? v * 1000LL : v;
    }

    if ([expObj isKindOfClass:[NSString class]]) {
        NSString *s = (NSString *)expObj;
        NSArray *formats = @[
            kServerBExpDateFormat ?: @"yyyy-MM-dd HH:mm:ss",
            @"yyyy-MM-dd HH:mm:ss",
            @"yyyy-MM-dd",
            @"yyyy/MM/dd HH:mm:ss",
            @"yyyy/MM/dd",
            @"dd-MM-yyyy",
            @"dd/MM/yyyy",
            @"dd-MM-yyyy HH:mm:ss",
            @"dd/MM/yyyy HH:mm:ss"
        ];
        for (NSString *fmt in formats) {
            NSDateFormatter *df = [[NSDateFormatter alloc] init];
            df.dateFormat = fmt;
            df.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:DD_SERVER_TZ_OFFSET_SEC];
            df.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
            NSDate *d = [df dateFromString:s];
            if (d) {
                return (long long)([d timeIntervalSince1970] * 1000LL);
            }
        }
    }
    return 0;
}

#pragma mark - Key verification

static long long dd_verify_key_with_server_b(NSString *key, NSString *udid)
{
    if (!key || key.length < 2) return -1;

    if (!__atomic_load_n(&gBypassActive, __ATOMIC_SEQ_CST)) {
        DDLog(@"serverB: bypass not active -> invalid");
        return -1;
    }

    long long cached = dd_cache_get(key.UTF8String);
    if (cached != 0) {
        DDLog(@"serverB: CACHE hit key=%@ -> %lld", key, cached);
        return cached;
    }

    if (!dd_wait_fake_ready(3000)) {
        DDLog(@"serverB: fake server not ready after 3s");
        return -2;
    }
    if (dd_wait_fake_ips(3000) <= 0) {
        DDLog(@"serverB: fake IPs not resolved after 3s");
        return -2;
    }

    NSString *body = [NSString stringWithFormat:kServerBBodyFmt,
                      kServerBGameName, key, udid];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:
                                [NSURL URLWithString:kServerBCheckURL]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 5.0;
    [req setValue:@"application/x-www-form-urlencoded"
        forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];

    __block NSData *respData = nil;
    __block NSError *respErr = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);

    [[[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
            respData = data;
            respErr = err;
            dispatch_semaphore_signal(sem);
        }] resume];

    dispatch_semaphore_wait(sem,
        dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC));

    if (respErr || !respData) {
        DDLog(@"serverB: network error %@", respErr);
        return -2;
    }

    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:respData
                                                         options:0 error:nil];
    if (!json || ![json isKindOfClass:[NSDictionary class]]) {
        DDLog(@"serverB: bad json");
        return -2;
    }

    id statusObj = json[kServerBStatusField];
    BOOL statusOk = NO;
    if ([statusObj isKindOfClass:[NSNumber class]]) {
        statusOk = [statusObj boolValue];
    } else if ([statusObj isKindOfClass:[NSString class]]) {
        NSString *s = (NSString *)statusObj;
        statusOk = [s isEqualToString:@"true"] || [s isEqualToString:@"1"];
    }

    if (!statusOk) {
        DDLog(@"serverB: key INVALID reason=%@",
              json[kServerBReasonField] ?: @"?");
        dd_cache_put(key.UTF8String, -1);
        return -1;
    }

    id expObj = nil;
    id dataObj = json[kServerBDataField];
    if ([dataObj isKindOfClass:[NSDictionary class]]) {
        expObj = dataObj[kServerBExpField];
    }
    if (!expObj) expObj = json[kServerBExpField];
    if (!expObj && [dataObj isKindOfClass:[NSDictionary class]]) {
        expObj = dataObj[kServerBExpField2];
    }

    long long exp_ms = dd_parse_exp(expObj);
    if (exp_ms > 0) {
        DDLog(@"serverB: use EXP string -> exp_ms=%lld", exp_ms);
    }

    if (exp_ms <= 0) {
        DDLog(@"serverB: cannot parse exp -> fallback +1 day");
        exp_ms = (long long)time(NULL) * 1000LL + 86400000LL;
    }

    long long now_ms = (long long)time(NULL) * 1000LL;
    DDLog(@"serverB: key=%@ VALID exp=%lld now=%lld diff=%lld sec (%s)",
          key, exp_ms, now_ms, (exp_ms - now_ms) / 1000,
          (exp_ms > now_ms) ? "VALID" : "EXPIRED");

    dd_cache_put(key.UTF8String, exp_ms);
    return exp_ms;
}

#pragma mark - Fake HTTP server

static int dd_path_kind(const char *path)
{
    if (!path || !*path) return 0;
    if (strstr(path, "/public/expires"))      return 1;
    if (strstr(path, "/public/redeem"))       return 1;
    if (strstr(path, "/public/connectivity")) return 1;
    if (strstr(path, "/public/flag"))         return 1;
    if (strstr(path, "/public/start"))        return 1;
    if (strstr(path, "key="))                 return 2;
    return 0;
}

static NSString *dd_extract_key_from_path(const char *path)
{
    if (!path) return nil;
    const char *kp = strstr(path, "key=");
    if (!kp) return nil;
    kp += 4;
    const char *ke = kp;
    while (*ke && *ke != '&' && *ke != ' ' && *ke != '\r' && *ke != '\n') ke++;
    if (ke <= kp) return nil;
    return [[NSString alloc] initWithBytes:kp
                                    length:(ke - kp)
                                  encoding:NSUTF8StringEncoding];
}

static long dd_build_json(char *out, size_t cap, const char *path)
{
    if (!out || cap == 0) return -1;

    if (!__atomic_load_n(&gBypassActive, __ATOMIC_SEQ_CST)) {
        return snprintf(out, cap, "{\"success\":false,\"error\":\"bypass_off\"}");
    }
                data_off_8386();


    if (!path) path = "";
    long long now_ms = (long long)time(NULL) * 1000LL;
    int n = 0;

    if (strstr(path, "/public/start")) {
        n = snprintf(out, cap,
            "{\"success\":true,\"data\":{\"url\":\"https://key.gmvmoba.com/gmvmoba/getkeydelta\"}}");
    } else if (strstr(path, "/public/connectivity")) {
        n = snprintf(out, cap, "{\"success\":true}");
    } else if (strstr(path, "/public/flag")) {
        n = snprintf(out, cap,
            "{\"success\":true,\"data\":{\"value\":false,\"hash\":\"\"}}");
    } else if (strstr(path, "/public/expires") ||
               strstr(path, "/public/redeem")  ||
               strstr(path, "key=")) {
        NSString *key = dd_extract_key_from_path(path);
        NSString *udid = dd_get_udid();

        long long exp_ms = -1;
        if (key && key.length >= 2) {
            exp_ms = dd_verify_key_with_server_b(key, udid);
        } else {
            DDLog(@"fake: no key in query -> invalid");
        }

        if (exp_ms > 0) {
            n = snprintf(out, cap,
                "{\"success\":true,\"data\":{\"valid\":true,\"expiration\":%lld,\"now\":%lld,\"hash\":\"\"}}",
                exp_ms, now_ms);
        } else {
            n = snprintf(out, cap,
                "{\"success\":true,\"data\":{\"valid\":false,\"expiration\":null,\"now\":%lld,\"hash\":\"\"}}",
                now_ms);
        }
    } else {
        n = snprintf(out, cap, "{\"success\":false,\"error\":\"unknown\"}");
    }

    if (n < 0) return -1;
    return ((size_t)n >= cap) ? (long)(cap - 1) : (long)n;
}

static void dd_http_reply_status(CFWriteStreamRef ws, int status,
                                 const char *body, long blen)
{
    if (!ws) return;

    const char *stext = (status == 200) ? "OK" :
                        (status == 404) ? "Not Found" :
                        (status == 502) ? "Bad Gateway" :
                        (status == 400) ? "Bad Request" : "Error";
    char hdr[256];
    int hlen = snprintf(hdr, sizeof(hdr),
        "HTTP/1.1 %d %s\r\nContent-Type: application/json\r\n"
        "Content-Length: %zu\r\nConnection: close\r\n\r\n",
        status, stext, (size_t)(blen > 0 ? blen : 0));
    if (hlen > 0) CFWriteStreamWrite(ws, (const UInt8 *)hdr, hlen);
    if (blen > 0) CFWriteStreamWrite(ws, (const UInt8 *)body, (CFIndex)blen);
}

static void dd_http_reply(CFWriteStreamRef ws, const char *body, long blen)
{
    dd_http_reply_status(ws, 200, body, blen);
}

static const char *dd_strcasestr(const char *hay, const char *needle)
{
    if (!hay || !needle) return NULL;
    size_t nl = strlen(needle);
    if (nl == 0) return hay;
    for (const char *p = hay; *p; p++) {
        size_t i = 0;
        while (i < nl && p[i] &&
               tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) i++;
        if (i == nl) return p;
    }
    return NULL;
}

static int dd_try_listen_v4(void)
{
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;

    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_len    = sizeof(addr);
    addr.sin_family = AF_INET;
    addr.sin_port   = htons((uint16_t)gFakePort);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        DDLog(@"bind :%d fail errno=%d", gFakePort, errno);
        close(fd); return -1;
    }
    if (listen(fd, 128) != 0) { close(fd); return -1; }
    return fd;
}

static void *dd_client_thread(void *arg)
{
    int fd = (int)(intptr_t)arg;

    CFReadStreamRef  rs = NULL;
    CFWriteStreamRef ws = NULL;
    CFStreamCreatePairWithSocket(kCFAllocatorDefault, fd, &rs, &ws);
    if (!rs || !ws) {
        if (rs) CFRelease(rs);
        if (ws) CFRelease(ws);
        if (fd >= 0) close(fd);
        __atomic_sub_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
        return NULL;
    }

    CFReadStreamSetProperty(rs, kCFStreamPropertyShouldCloseNativeSocket,
                            kCFBooleanTrue);
    CFWriteStreamSetProperty(ws, kCFStreamPropertyShouldCloseNativeSocket,
                             kCFBooleanTrue);

    CFArrayRef certs = CFArrayCreate(kCFAllocatorDefault,
                                     (const void **)&gIdentity, 1,
                                     &kCFTypeArrayCallBacks);
    if (certs) {
        const void *keys[4] = {
            kCFStreamSSLCertificates,
            kCFStreamSSLIsServer,
            kCFStreamSSLValidatesCertificateChain,
            kCFStreamSSLLevel
        };
        const void *vals[4] = {
            certs,
            kCFBooleanTrue,
            kCFBooleanFalse,
            kCFStreamSocketSecurityLevelNegotiatedSSL
        };
        CFDictionaryRef ssl = CFDictionaryCreate(kCFAllocatorDefault, keys, vals, 4,
                                                 &kCFTypeDictionaryKeyCallBacks,
                                                 &kCFTypeDictionaryValueCallBacks);
        if (ssl) {
            CFReadStreamSetProperty(rs, kCFStreamPropertySSLSettings, ssl);
            CFWriteStreamSetProperty(ws, kCFStreamPropertySSLSettings, ssl);
            CFRelease(ssl);
        }
        CFRelease(certs);
    }
                data_off_8386();

    Boolean okR = CFReadStreamOpen(rs);
    Boolean okW = CFWriteStreamOpen(ws);
    DDLog(@"client: open R=%d W=%d", okR, okW);

    if (okR && okW) {
        char req[0x2000];
        size_t len = 0;
        char *hdrEnd = NULL;

        while (len + 1 < sizeof(req)) {
            CFIndex n = CFReadStreamRead(rs, (UInt8 *)req + len,
                                         (CFIndex)(sizeof(req) - 1 - len));
            if (n <= 0) break;
            len += (size_t)n;
            req[len] = 0;
            hdrEnd = strstr(req, "\r\n\r\n");
            if (hdrEnd) break;
        }

        if (hdrEnd) {
            const char *clp = dd_strcasestr(req, "content-length:");
            if (clp) {
                long cl = strtol(clp + 15, NULL, 10);
                if (cl > 0 && cl < 0x10000) {
                    long have = (long)((req + len) - (hdrEnd + 4));
                    long need = cl - have;
                    if (need > 0) {
                        char junk[0x800];
                        while (need > 0) {
                            size_t chunk = (need < (long)sizeof(junk))
                                ? (size_t)need : sizeof(junk);
                            CFIndex n = CFReadStreamRead(rs, (UInt8 *)junk,
                                                         (CFIndex)chunk);
                            if (n <= 0) break;
                            need -= (long)n;
                        }
                    }
                }
            }

            char path[0x400];
            path[0] = 0;
            char *sp1 = strchr(req, ' ');
            if (sp1) {
                const char *p = sp1 + 1;
                size_t i = 0;
                while (p[i] && p[i] != ' ' && p[i] != '\r' && i < 0x200) {
                    path[i] = p[i]; i++;
                }
                path[i] = 0;
            }

            int kind = dd_path_kind(path);
            if (kind == 0) {
                DDLog(@"fake: path '%s' NOT license -> 404", path);
                const char *body = "{\"success\":false,\"error\":\"not_found\"}";
                dd_http_reply_status(ws, 404, body, (long)strlen(body));
            } else {
                if (kind == 2) DDLog(@"fake: UNKNOWN path '%s' has key= -> guess", path);
                char body[0x400];
                long blen = dd_build_json(body, sizeof(body), path);
                DDLog(@"fake req: %s -> %ld bytes", path, blen);
                dd_http_reply(ws, body, blen);
            }
            usleep(30000);
        } else {
            DDLog(@"client: no header end, len=%zu", len);
        }
    }

    if (rs) { CFReadStreamClose(rs); CFRelease(rs); }
    if (ws) { CFWriteStreamClose(ws); CFRelease(ws); }
    __atomic_sub_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
    return NULL;
}

static void *dd_fake_server_thread(void *arg)
{
    (void)arg;
    usleep(600000);

    dd_load_identity();
    if (!gIdentity) {
        DDLog(@"fake server: NO identity -> disable");
        return NULL;
    }

    int fd = -1;
    for (int i = 0; i <= 3 && fd < 0; i++) {
        gFakePort = 0xb935 + i;
        fd = dd_try_listen_v4();
    }
    if (fd < 0) { DDLog(@"fake server: bind all ports fail"); return NULL; }

    __atomic_store_n(&gFakeReady, 1, __ATOMIC_SEQ_CST);
    DDLog(@"fake server READY on 127.0.0.1:%d", gFakePort);

    dd_try_arm_bypass();

    for (;;) {
        int c = accept(fd, NULL, NULL);
        if (c < 0) { usleep(50000); continue; }

        int n = __atomic_add_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
        if (n >= 128) {
            __atomic_sub_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
            close(c);
            continue;
        }

        struct timeval tv = { 5, 0 };
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(c, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

        pthread_t th;
        if (pthread_create(&th, NULL, dd_client_thread,
                           (void *)(intptr_t)c) == 0) {
            pthread_detach(th);
        } else {
            __atomic_sub_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
            close(c);
        }
    }
    return NULL;
}

#pragma mark - connect hook

static connect_fn orig_connect = NULL;
static connectx_fn orig_connectx = NULL;
static pthread_once_t gConnOnce = PTHREAD_ONCE_INIT;

static void dd_conn_init(void)
{
    // Sẽ được fishhook gán sau rebind_symbols. Nếu chưa, fallback dlsym.
    if (!orig_connect)
        orig_connect = (connect_fn)dlsym(RTLD_NEXT, "connect");
    if (!orig_connectx)
        orig_connectx = (connectx_fn)dlsym(RTLD_NEXT, "connectx");
    DDLog(@"conn init: orig_connect=%p orig_connectx=%p",
          orig_connect, orig_connectx);
}

static inline int dd_do_connect(int fd, const struct sockaddr *addr, socklen_t len)
{
    if (orig_connect) return orig_connect(fd, addr, len);
    return (int)syscall(SYS_connect, fd, addr, len);
}

// CHỈ hijack nếu IP nằm trong whitelist gFakeIPs[] — không can thiệp host khác
static int dd_connect(int fd, const struct sockaddr *addr, socklen_t len)
{
    pthread_once(&gConnOnce, dd_conn_init);

    if (!__atomic_load_n(&gBypassActive, __ATOMIC_SEQ_CST))
        return dd_do_connect(fd, addr, len);

    if (!addr || !__atomic_load_n(&gFakeReady, __ATOMIC_SEQ_CST))
        return dd_do_connect(fd, addr, len);

    if (addr->sa_family == AF_INET &&
        len >= (socklen_t)sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *s4 = (const struct sockaddr_in *)addr;
        uint16_t port = ntohs(s4->sin_port);

        if (port == 443 && dd_is_fake_ip(&s4->sin_addr)) {
            char ipbuf[INET_ADDRSTRLEN];
            inet_ntop(AF_INET, &s4->sin_addr, ipbuf, sizeof(ipbuf));
            DDLog(@"HIJACK %s:443 -> 127.0.0.1:%d", ipbuf, gFakePort);

            struct sockaddr_in fake;
            memcpy(&fake, s4, sizeof(fake));
            fake.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
            fake.sin_port        = htons((uint16_t)gFakePort);
            return dd_do_connect(fd, (struct sockaddr *)&fake, sizeof(fake));
        }
    }

    return dd_do_connect(fd, addr, len);
}

static int dd_connectx(int fd, const struct sockaddr *sa, socklen_t salen,
                       const struct sockaddr *src, socklen_t srclen,
                       int flags, const struct timeval *timeo)
{
    pthread_once(&gConnOnce, dd_conn_init);

    if (!__atomic_load_n(&gBypassActive, __ATOMIC_SEQ_CST)) {
        if (orig_connectx)
            return orig_connectx(fd, sa, salen, src, srclen, flags, timeo);
        if (orig_connect)
            return orig_connect(fd, sa, salen);
        return (int)syscall(SYS_connect, fd, sa, salen);
    }

    if (!sa || !__atomic_load_n(&gFakeReady, __ATOMIC_SEQ_CST)) {
        if (orig_connectx)
            return orig_connectx(fd, sa, salen, src, srclen, flags, timeo);
        if (orig_connect)
            return orig_connect(fd, sa, salen);
        return (int)syscall(SYS_connect, fd, sa, salen);
    }
                data_off_18386();

    if (sa->sa_family == AF_INET &&
        salen >= (socklen_t)sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *s4 = (const struct sockaddr_in *)sa;
        uint16_t port = ntohs(s4->sin_port);

        if (port == 443 && dd_is_fake_ip(&s4->sin_addr)) {
            struct sockaddr_in fake;
            memcpy(&fake, s4, sizeof(fake));
            fake.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
            fake.sin_port        = htons((uint16_t)gFakePort);

            if (orig_connectx)
                return orig_connectx(fd, (struct sockaddr *)&fake,
                                     sizeof(fake), src, srclen,
                                     flags, timeo);
            if (orig_connect)
                return orig_connect(fd, (struct sockaddr *)&fake, sizeof(fake));
            return (int)syscall(SYS_connect, fd, (struct sockaddr *)&fake, sizeof(fake));
        }
    }

    if (orig_connectx)
        return orig_connectx(fd, sa, salen, src, srclen, flags, timeo);
    if (orig_connect)
        return orig_connect(fd, sa, salen);
    return (int)syscall(SYS_connect, fd, sa, salen);
}

#pragma mark - getaddrinfo hook (fishhook)

// CHỈ can thiệp host platoboost: ép AF_INET, bỏ IPv6.
// Host khác trả nguyên kết quả gốc.
static int dd_getaddrinfo(const char *node, const char *service,
                          const struct addrinfo *hints, struct addrinfo **res)
{
    pthread_once(&gGaiOnce, dd_gai_init);
    if (!gRealGetaddrinfo) {
        return EAI_FAIL;
    }
                data_off_8386();

    // node NULL hợp lệ (service-only) -> gọi thẳng
    if (!node || !dd_is_fake_host(node)) {
        return gRealGetaddrinfo(node, service, hints, res);
    }

    struct addrinfo h;
    if (hints) h = *hints;
    else memset(&h, 0, sizeof(h));
    h.ai_family = AF_INET;

    if (hints && hints->ai_family == AF_INET6) {
        DDLog(@"getaddrinfo %s: caller wants IPv6 -> EAI_NONAME", node);
        return EAI_NONAME;
    }

    int rc = gRealGetaddrinfo(node, service, &h, res);

    if (rc == 0 && res && *res) {
        struct addrinfo *head = *res;
        struct addrinfo *prev = NULL;
        struct addrinfo *cur = head;
        while (cur) {
            struct addrinfo *next = cur->ai_next;
            if (cur->ai_family != AF_INET) {
                if (prev) prev->ai_next = next;
                else head = next;
                cur->ai_next = NULL;
                if (gRealFreeaddrinfo) gRealFreeaddrinfo(cur);
                else freeaddrinfo(cur);
            } else {
                prev = cur;
            }
            cur = next;
        }
        *res = head;
        if (!head) {
            DDLog(@"getaddrinfo %s: filtered to empty -> EAI_NONAME", node);
            return EAI_NONAME;
        }
    }

    return rc;
}

#pragma mark - JSON guard

static IMP gJsonOrigData   = NULL;
static IMP gJsonOrigStream = NULL;
static __thread int tJsonDepth = 0;

static id dd_guard_json_data(id self, SEL _cmd, id data, long opts, NSError **err)
{
    IMP orig = gJsonOrigData;
    if (!orig) return nil;
    if (tJsonDepth > 0) {
        return ((id (*)(id, SEL, id, long, NSError **))orig)(self, _cmd, data, opts, err);
    }
    if (err) *err = nil;
    tJsonDepth = 1;
    @try {
        id ret = ((id (*)(id, SEL, id, long, NSError **))orig)(self, _cmd, data, opts, err);
        tJsonDepth = 0;
        return ret;
    } @catch (NSException *e) {
        DDLog(@"JSON exception: %s", e.reason.UTF8String ?: "?");
        if (err) *err = [NSError errorWithDomain:@"PSBGAMINGJSONGuard" code:-1 userInfo:nil];
        tJsonDepth = 0;
        return nil;
    } @catch (...) {
        if (err) *err = [NSError errorWithDomain:@"PSBGAMINGJSONGuard" code:-2 userInfo:nil];
        tJsonDepth = 0;
        return nil;
    }
                data_off_8386();

}

static id dd_guard_json_stream(id self, SEL _cmd, id stream, long opts, NSError **err)
{
                data_off_38386();

    IMP orig = gJsonOrigStream;
    if (!orig) return nil;
    if (tJsonDepth > 0) {
        return ((id (*)(id, SEL, id, long, NSError **))orig)(self, _cmd, stream, opts, err);
    }
    if (err) *err = nil;
    tJsonDepth = 1;
    @try {
        id ret = ((id (*)(id, SEL, id, long, NSError **))orig)(self, _cmd, stream, opts, err);
        tJsonDepth = 0;
        return ret;
    } @catch (NSException *e) {
        DDLog(@"JSON stream exception: %s", e.reason.UTF8String ?: "?");
        if (err) *err = [NSError errorWithDomain:@"PSBGAMINGJSONGuard" code:-1 userInfo:nil];
        tJsonDepth = 0;
        return nil;
    } @catch (...) {
        if (err) *err = [NSError errorWithDomain:@"PSBGAMINGJSONGuard" code:-2 userInfo:nil];
        tJsonDepth = 0;
        return nil;
    }
}

static void dd_json_guard_one(SEL sel, IMP *origOut, IMP newImp)
{
                data_off_48386();

    Class cls = NSClassFromString(@"NSJSONSerialization");
    if (!cls || !sel || !newImp) return;
    Method m = class_getClassMethod(cls, sel);
    if (!m) return;
    IMP old = method_getImplementation(m);
    if (old == newImp) return;
    if (origOut) *origOut = old;
    method_setImplementation(m, newImp);
}

static void dd_json_guard_install(void)
{
    dd_json_guard_one(sel_registerName("JSONObjectWithData:options:error:"),
                      &gJsonOrigData, (IMP)&dd_guard_json_data);
    dd_json_guard_one(sel_registerName("JSONObjectWithStream:options:error:"),
                      &gJsonOrigStream, (IMP)&dd_guard_json_stream);
}

static void dd_json_guard_schedule(void)
{
    dd_json_guard_install();
                data_off_28386();


    static int done = 0;
    if (__atomic_exchange_n(&done, 1, __ATOMIC_SEQ_CST)) return;

    static const double delays[5] = { 0.4, 1.0, 4.0, 10.0, 25.0 };
    for (int i = 0; i < 5; i++) {
        dispatch_time_t t = dispatch_time(DISPATCH_TIME_NOW,
                                          (int64_t)(delays[i] * 1e9));
        dispatch_after(t, dispatch_get_main_queue(), ^{
            dd_json_guard_install();
        });
    }
}

#pragma mark - Init

// Cài fishhook: hook connect, connectx, getaddrinfo
static void dd_install_fishhooks(void)
{
                data_off_18386();

    struct rebinding rebinds[3];
    rebinds[0].name        = "connect";
    rebinds[0].replacement = (void *)&dd_connect;
    rebinds[0].replaced    = (void **)&orig_connect;

    rebinds[1].name        = "connectx";
    rebinds[1].replacement = (void *)&dd_connectx;
    rebinds[1].replaced    = (void **)&orig_connectx;

    rebinds[2].name        = "getaddrinfo";
    rebinds[2].replacement = (void *)&dd_getaddrinfo;
    rebinds[2].replaced    = (void **)&gRealGetaddrinfo;

    int n = rebind_symbols(rebinds, 3);
    DDLog(@"fishhook: rebind %d symbols -> connect=%p connectx=%p getaddrinfo=%p",
          n, orig_connect, orig_connectx, gRealGetaddrinfo);

    // Lấy freeaddrinfo gốc sau khi hook getaddrinfo
    gRealFreeaddrinfo = (freeaddrinfo_fn)dlsym(RTLD_NEXT, "freeaddrinfo");
    if (!gRealFreeaddrinfo)
        gRealFreeaddrinfo = (freeaddrinfo_fn)dlsym(RTLD_DEFAULT, "freeaddrinfo");
}

__attribute__((constructor))
static void PSBGAMINGInit(void)
{
    @autoreleasepool {
        DDLog(@"init");
        DDLog(@"config: URL=%@ body=%@ expField=%@ statusField=%@ tz=UTC+7",
              kServerBCheckURL, kServerBBodyFmt,
              kServerBExpField, kServerBStatusField);

        dd_install_fishhooks();
                data_off_8386();

        dd_resolve_fake_hosts();

        pthread_t th;
        if (pthread_create(&th, NULL, dd_fake_server_thread, NULL) == 0) {
            pthread_detach(th);
        }

        static const double retryDelays[4] = { 0.5, 1.0, 2.0, 4.0 };
        for (int i = 0; i < 4; i++) {
            dispatch_time_t t = dispatch_time(DISPATCH_TIME_NOW,
                                              (int64_t)(retryDelays[i] * 1e9));
            dispatch_after(t, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                dd_resolve_fake_hosts();
                dd_try_arm_bypass();
            });
        }

        dispatch_source_t timer = dispatch_source_create(
            DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
            dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
        dispatch_source_set_timer(timer,
            dispatch_time(DISPATCH_TIME_NOW, 300000000000LL),
            300000000000LL, 1000000000ULL);
        dispatch_source_set_event_handler(timer, ^{
            dd_resolve_fake_hosts();
            dd_try_arm_bypass();
        });
        dispatch_resume(timer);

        dd_json_guard_schedule();
    }
}

#import <WebKit/WebKit.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <mach/mach.h>
#import <stdlib.h>
#import <stdint.h>
#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import <mach-o/getsect.h>
#import <mach-o/loader.h>
#import <dlfcn.h>
#import "fishhook.h"
#import <sys/stat.h>
#import <fcntl.h>
#import <stdarg.h>

#import <malloc/malloc.h>
#define RO_FONT_COUNT 6
static NSString * const kROFontKey = @"RO_Font";
// 0 = font hệ thống. Tên section phải khớp với LDFLAGS.
static const char *kROFontSect[RO_FONT_COUNT]  = { NULL, "__ro_bevn", "__ro_hand", "__ro_mine", "__ro_pacifico", "__ro_vt323" };
// Cân lại cỡ chữ vì mỗi font rộng/hẹp khác nhau
static const CGFloat kROFontScale[RO_FONT_COUNT] = { 1.0, 0.95, 1.10, 0.80, 0.85, 1.20 };

static NSInteger ROFontIndex(void) {
    NSInteger i = [[NSUserDefaults standardUserDefaults] integerForKey:kROFontKey];
    return (i >= 0 && i < RO_FONT_COUNT) ? i : 0;
}

static id ROFontDescriptor(NSInteger i) {
    static id cache[RO_FONT_COUNT];
    if (i <= 0 || i >= RO_FONT_COUNT) return nil;
    if (cache[i]) return cache[i];
    Dl_info info;
    if (!dladdr((const void *)&ROFontIndex, &info)) return nil;
    unsigned long size = 0;
    uint8_t *bytes = getsectiondata((const struct mach_header_64 *)info.dli_fbase, "__TEXT", kROFontSect[i], &size);
    if (!bytes || !size) { NSLog(@"[RobloxOptimizer] Thiếu font %s", kROFontSect[i]); return nil; }
    NSData *data = [NSData dataWithBytesNoCopy:bytes length:size freeWhenDone:NO];
    cache[i] = CFBridgingRelease(CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)data));
    return cache[i];
}

// sys = font hệ thống gốc, dùng khi chọn "Hệ thống" hoặc font lỗi
static UIFont *ROFontFrom(UIFont *sys) {
    NSInteger i = ROFontIndex();
    id desc = ROFontDescriptor(i);
    if (!desc) return sys;
    return (UIFont *)CFBridgingRelease(CTFontCreateWithFontDescriptor(
        (__bridge CTFontDescriptorRef)desc, sys.pointSize * kROFontScale[i], NULL));
}
static UIFont *ROFont(CGFloat size, UIFontWeight weight) {
    return ROFontFrom([UIFont systemFontOfSize:size weight:weight]);
}

// Đổi font cho label, nút, ô nhập trong cả cây view
static void ROApplyFonts(UIView *v) {
    static const void *kOrig = &kOrig;
    if (!v || [v isKindOfClass:[UISegmentedControl class]] || [v isKindOfClass:[UISwitch class]]) return;
    UILabel *label = nil;
    if ([v isKindOfClass:[UILabel class]]) label = (UILabel *)v;
    else if ([v isKindOfClass:[UIButton class]]) label = ((UIButton *)v).titleLabel;
    UITextField *field = [v isKindOfClass:[UITextField class]] ? (UITextField *)v : nil;
    UIFont *current = label ? label.font : field.font;
    if (current) {
        UIFont *orig = objc_getAssociatedObject(v, kOrig);
        if (!orig) {
            orig = current;
            objc_setAssociatedObject(v, kOrig, orig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIFont *big = [orig fontWithSize:orig.pointSize + 2];
        label.font = ROFontFrom(big);
        field.font = ROFontFrom(big);
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.7;
    }
    if ([v isKindOfClass:[UIButton class]] || field) return;
    for (UIView *sub in v.subviews) ROApplyFonts(sub);
}

@interface ROFontPicker : UISegmentedControl
@property (nonatomic, copy) void (^onChange)(void);
@end
@implementation ROFontPicker
- (instancetype)init {
    self = [super initWithItems:@[@"Mặc Định", @"Be VN", @"Patrick Hand", @"Pixel (Minecraft)", @"Pacifico", @"Retro"]];
    if (self) {
        self.apportionsSegmentWidthsByContent = YES;
        self.selectedSegmentIndex = ROFontIndex();
        self.backgroundColor = [UIColor colorWithRed:0.14 green:0.18 blue:0.28 alpha:1.0];
        if (@available(iOS 13.0, *))
            self.selectedSegmentTintColor = [UIColor colorWithRed:0.22 green:0.52 blue:1.0 alpha:1.0];
        [self addTarget:self action:@selector(picked) forControlEvents:UIControlEventValueChanged];
        [self refresh];
    }
    return self;
}
- (void)refresh {
    NSDictionary *attr = @{ NSForegroundColorAttributeName: [UIColor whiteColor],
                            NSFontAttributeName: ROFont(14, UIFontWeightMedium) };
    [self setTitleTextAttributes:attr forState:UIControlStateNormal];
    [self setTitleTextAttributes:attr forState:UIControlStateSelected];
}
- (void)picked {
    [[NSUserDefaults standardUserDefaults] setInteger:self.selectedSegmentIndex forKey:kROFontKey];
    [self refresh];
    if (self.onChange) self.onChange();
}
@end



static char ROGameFontPath[1024];
static int (*ROOrigOpen)(const char *, int, ...);
static FILE *(*ROOrigFopen)(const char *, const char *);
static int (*ROOrigStat)(const char *, struct stat *);

static const char *ROFontRedirect(const char *p) {
    if (!p || !strstr(p, "/content/fonts/")) return p;
    const char *ext = strrchr(p, '.');
    if (!ext || (strcasecmp(ext, ".ttf") && strcasecmp(ext, ".otf"))) return p;
    const char *name = strrchr(p, '/') + 1;
    if (strcasestr(name, "emoji") || strcasestr(name, "icon") || strcasestr(name, "cjk")) return p;
    return ROGameFontPath;
}
static int ROOpen(const char *p, int flags, ...) {
    int mode = 0;
    if (flags & O_CREAT) { va_list a; va_start(a, flags); mode = va_arg(a, int); va_end(a); }
    if ((flags & O_ACCMODE) == O_RDONLY) p = ROFontRedirect(p);
    return ROOrigOpen(p, flags, mode);
}
static FILE *ROFopen(const char *p, const char *m) {
    if (m && m[0] == 'r' && !strchr(m, '+')) p = ROFontRedirect(p);
    return ROOrigFopen(p, m);
}
static int ROStat(const char *p, struct stat *s) { return ROOrigStat(ROFontRedirect(p), s); }

static void ROInstallGameFontHook(void) {
    NSInteger i = ROFontIndex();
    if (i == 0) return;
    Dl_info info;
    if (!dladdr((const void *)&ROFontIndex, &info)) return;
    unsigned long size = 0;
    uint8_t *bytes = getsectiondata((const struct mach_header_64 *)info.dli_fbase, "__TEXT", kROFontSect[i], &size);
    if (!bytes || !size) return;
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ro_gamefont.ttf"];
    if (![[NSData dataWithBytes:bytes length:size] writeToFile:path atomically:YES]) return;
    strlcpy(ROGameFontPath, path.fileSystemRepresentation, sizeof(ROGameFontPath));
    struct rebinding r[] = {
        {"open",  (void *)ROOpen,  (void **)&ROOrigOpen},
        {"fopen", (void *)ROFopen, (void **)&ROOrigFopen},
        {"stat",  (void *)ROStat,  (void **)&ROOrigStat},
    };
    rebind_symbols(r, 3);
}

NS_ASSUME_NONNULL_BEGIN

#define RO_XOR_KEY 0x5A

static inline NSString * _Nullable ROXorDecode(const uint8_t *bytes, size_t len, uint8_t baseKey) {
    if (!bytes || len == 0) return nil;
    char *out = (char *)malloc(len + 1);
    if (!out) return nil;
    for (size_t i = 0; i < len; i++) {
        out[i] = (char)(bytes[i] ^ (uint8_t)((baseKey + i) & 0xFF));
    }
    out[len] = '\0';
    NSString *s = [[NSString alloc] initWithBytesNoCopy:out
                                                 length:len
                                               encoding:NSUTF8StringEncoding
                                           freeWhenDone:YES];
    if (!s) free(out);
    return s;
}

#define RO_XOR_DECODE(arr, key) ROXorDecode((const uint8_t *)(arr), sizeof(arr), (uint8_t)(key))
#define RO_STR(name)            RO_XOR_DECODE(kROXor_##name, RO_XOR_KEY)

static CGFloat RORealScale = 0.0;        
static UILabel *ROHudLabel = nil;

static CGFloat ROTrueScale(void) {
    return RORealScale > 0 ? RORealScale : [UIScreen mainScreen].scale;
}

@interface ROSharpHudLabel : UILabel
@end
@implementation ROSharpHudLabel
- (void)setContentScaleFactor:(CGFloat)f {
    (void)f;
    [super setContentScaleFactor:ROTrueScale()];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    self.contentScaleFactor = ROTrueScale();
    [self setNeedsDisplay];
}
@end

static void ROFindGameView(UIView *v, UIView * __strong *best, CGFloat *bestArea) {
    if (v.hidden) return;
    if ([v.layer isKindOfClass:[CAMetalLayer class]]) {
        CGFloat area = v.bounds.size.width * v.bounds.size.height;
        if (area > *bestArea) { *bestArea = area; *best = v; }
    }
    for (UIView *sub in v.subviews) ROFindGameView(sub, best, bestArea);
}

static void ROLayoutHud(void) {
    UILabel *hud = ROHudLabel;
    UIView *host = hud.superview;
    if (!host) return;

    UIView *game = nil;
    CGFloat area = 0;
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if (w != host) ROFindGameView(w, &game, &area);
        }
    }

    UIView *ref = game ?: host;
    CGFloat h = 20.0;
    CGFloat width = MIN(320.0, ref.bounds.size.width - 20.0);
    if (width <= 0) return;

    CGFloat x = CGRectGetMidX(ref.bounds);
    CGFloat y = CGRectGetMinY(ref.bounds) + ref.safeAreaInsets.top + 2.0 + h / 2.0;
    CGPoint c = [ref convertPoint:CGPointMake(x, y) toView:host];
    CGPoint right = [ref convertPoint:CGPointMake(x + 100.0, y) toView:host];

    hud.bounds = CGRectMake(0, 0, width, h);
    hud.center = c;
    hud.transform = CGAffineTransformMakeRotation(atan2(right.y - c.y, right.x - c.x));
}

static void RORainbow(UILabel *label) {
    __weak UILabel *weakLabel = label;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
        UILabel *l = weakLabel;
        if (!l) { [t invalidate]; return; }
        l.textColor = [UIColor colorWithHue:fmod(CACurrentMediaTime() * 0.3, 1.0) saturation:0.8 brightness:1.0 alpha:1.0];
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}

static void ROAttachHud(UIWindow *host) {
    if (ROHudLabel || !host) return;

    UILabel *hud = [[ROSharpHudLabel alloc] init];
    hud.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    hud.adjustsFontSizeToFitWidth = YES;
    hud.minimumScaleFactor = 0.7;
    hud.textColor = [UIColor whiteColor];
    hud.backgroundColor = [UIColor clearColor];
    hud.shadowColor = [UIColor colorWithWhite:0 alpha:0.8];
    hud.shadowOffset = CGSizeMake(1, 1);
    hud.textAlignment = NSTextAlignmentCenter;
    hud.layer.cornerRadius = 8;
    hud.clipsToBounds = YES;
    hud.userInteractionEnabled = NO;       
    hud.layer.zPosition = 10000;         
    hud.text = @"FPS: --";
    [host addSubview:hud];
    ROHudLabel = hud;
    ROApplyFonts(hud);
    RORainbow(hud);

    NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        (void)t;
        ROLayoutHud();
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    ROLayoutHud();
}


static const uint8_t kROXor_TITLE[]        = {0x0A,0x08,0x1E,0x7D,0x19,0x1E,0x2D,0x28,0x2C,0x24};
static const uint8_t kROXor_RESET[]        = {0x11,0x33,0x9F,0xE9,0x37,0x7F,0x10,0x09,0x83,0xD8,0xC1,0x06,0x46,0x0A,0x89,0xD3,0xDD,0x08,0x4C,0xA9,0xFF,0x8E,0xCB,0xFA,0x1C,0x1B};
static const uint8_t kROXor_S_LIGHT[]      = {0x09,0x32,0x9F,0xF7,0x2B,0x7F,0x0E,0x09,0x83,0xD9,0xDD};
static const uint8_t kROXor_S_BAL[]        = {0x17,0xBA,0xE6,0xEA,0x3D,0x7F,0xA4,0xF0,0x83,0xD8,0xEF,0x0B,0x0E};
static const uint8_t kROXor_S_MAN[]        = {0x0E,0x98,0xE5,0x24,0x7E,0x3C,0x08,0x80,0xD9,0xEA,0x0A,0x0D};
static const uint8_t kROXor_SCALE_LBL[]    = {0x9E,0xCB,0xBD,0xE6,0xC7,0x7F,0x10,0x09,0xA1,0xC1,0x0A,0x45,0x01,0x0E,0x89,0xD3,0xC9,0x02,0x56};
static const uint8_t kROXor_FPS_LBL[]      = {0x1C,0x0B,0x0F,0x7D,0x33,0xBE,0xDB,0xC4,0x01,0x43,0x10,0x0C,0xA5,0xCD,0x1D,0x53};
static const uint8_t kROXor_TEX_LBL[]      = {0x1D,0x32,0xBD,0xE7,0xFD,0x32,0x40,0x15,0x07,0x1B,0x10,0x10,0x14,0x02,0x48,0x41,0x09,0x03,0x8D,0xD6,0xFF,0x01,0x17,0x51,0x04,0xB7,0xF7,0x1B,0x11,0x5E,0x42};
static const uint8_t kROXor_SHD_LBL[]      = {0x0E,0xBA,0xE6,0xF2,0x2A,0x7F,0xA4,0xF0,0x83,0xD8,0xF1,0x45,0x04,0xA4,0xDB,0x07,0x0D,0x51};
static const uint8_t kROXor_FX_LBL[]       = {0x0E,0xBA,0xE6,0xF2,0x2A,0x7F,0x08,0x08,0x83,0xD8,0xE3,0x10,0x46,0x86,0xD3,0xC0,0x04,0x0C,0x56};
static const uint8_t kROXor_SIZE_LBL[]     = {0x0E,0x3E,0x24,0x29,0x2B,0x2D,0x05,0x41,0x16,0x82,0xDF,0xF4,0x0F,0x47,0xAC,0xF8,0x0B,0x51};
static const uint8_t kROXor_SAVE_EXIT[]    = {0x16,0x9D,0xEC,0x28,0x7E,0x79,0x40,0x35,0x0A,0x0C,0xA7,0xC4,0x12};
static const uint8_t kROXor_CLOSE[]        = {0x9E,0xCB,0x9F,0xEE,0x30,0x38,0x40,0x0C,0x07,0x0D,0x11};
static const uint8_t kROXor_HINT[]         = {0x0E,0x3A,0x2C,0x7D,0x6D,0x7F,0x0E,0x06,0xA1,0xD0,0x0A,0x45,0x54,0x47,0xAC,0xF8,0x8B,0xD0,0xEF,0x4D,0x8F,0xD5,0xD9,0x1F,0x5D,0x1B,0x1D,0x94,0xCD,0xF0,0x16,0x59,0x13,0x18,0x13,0x13,0x5E,0x09,0x43,0x21,0xA2,0xEE,0xE1,0xEB,0xF3};
static const uint8_t kROXor_DISCORD[]      = {0x1E,0x32,0x2F,0x3E,0x31,0x2D,0x04};
static const uint8_t kROXor_OK[]           = {0x15,0x10};
static const uint8_t kROXor_DONE[]         = {0x02,0x34,0x32,0x3A};
static const uint8_t kROXor_ERR_TITLE[]    = {0x9E,0xCB,0xBD,0xE6,0xC7,0x7F,0x10,0x09,0xA1,0xC1,0x0A,0x45,0x01,0x0E,0x89,0xD3,0xC9,0x02,0x4C,0x06,0x06,0xAC,0xC4,0x1F,0x15,0x53,0x1C,0x94,0xCD,0xD4,0x08,0x59,0x16,0x9A,0xC7,0xFA};
static const uint8_t kROXor_ERR_MSG[]      = {0x0E,0xBA,0xE7,0xD4,0x7E,0x33,0x81,0xDA,0xE5,0x43,0x14,0x0D,0x87,0xDD,0xCB,0x00,0x4A,0x1F,0x8D,0xD6,0xC5,0x4F,0x40,0x5F,0x43,0x43,0x54,0xB1,0xE7,0x96,0xC2,0xC6,0x14,0x5B,0x4D,0x53,0x4E,0x4F,0xA0,0xA9,0xF4,0x40,0x29,0xA5,0xE2,0x66,0x33,0x2C,0xAA,0xBB,0xA2,0xBE,0xBE,0xAF,0xF8,0xFE,0x73,0x29,0x23,0xF6,0xB6,0xA7,0xB6,0xAE,0xAF,0xB2,0xB2};
static const uint8_t kROXor_SAVED_T[]      = {0x9E,0xCB,0x9F,0xFE,0x7E,0x33,0xA6,0xD1,0x17,0x43,0x07,0xA6,0xC6,0x0E,0x48,0xAD,0xFB,0x8A,0xD6,0xDA,0x1A};
static const uint8_t kROXor_SAVED_M[]      = {0x19,0xBA,0xE6,0xFA,0x30,0x7F,0x14,0x09,0x0D,0xA0,0xC5,0x11,0x46,0x00,0x09,0x04,0x0F,0x4B,0xA8,0xFC,0x8F,0xD4,0xF3,0x51,0xB1,0xD2,0x04,0x55,0x12,0x96,0xC3,0xDC,0x14,0x1C,0x5C,0x1E,0xBD,0xDF,0xE9,0xA1,0x46,0x12,0x65,0x3F,0x31,0xF3,0xA6,0xA9,0xC2,0x48,0x2F,0xF4,0xAE,0xE2,0x71,0x2A,0x0D,0xB3,0xF8,0x74,0x2C,0x36,0xF1,0xB9,0xFD,0xFA,0xF1,0xF8,0xBE,0xEC,0xC1,0xD4,0x82,0x67,0x35,0x66,0x15,0x89};
static const uint8_t kROXor_QUIT_NOW[]     = {0x0E,0x33,0x33,0x9E,0xFF,0x2B,0x40,0x0F,0x05,0x02,0x1D};
static const uint8_t kROXor_LATER[]        = {0x9E,0xCB,0xBD,0xE6,0xDD,0x7F,0x13,0x00,0x17};
static const uint8_t kROXor_SAFE_T[]       = {0x19,0x33,0xBD,0xE7,0xE1,0x7F,0xA4,0xF0,0x83,0xD8,0xFD,0x45,0x07,0x09,0x48,0x1D,0x05,0xA8,0xCC,0x03};
static const uint8_t kROXor_SAFE_M[]       = {0x1D,0x3A,0x31,0x38,0x7E,0x3D,0x81,0xDA,0xE9,0x43,0x12,0xA1,0xE5,0x09,0x0F,0x49,0x58,0x4B,0x00,0x8C,0xD4,0xC8,0x1E,0x51,0x1E,0x1A,0xB7,0xDF,0x18,0x57,0x0C,0x10,0x9B,0xC1,0xC3,0x0D,0x5E,0x11,0x43,0x2B,0xEC,0xA3,0x40,0x14,0x45,0x24,0xA8,0xEA,0xE2,0xFE,0xF5,0x6C,0x35,0x0C,0xFE,0xB1,0xE4,0x72,0x2F,0x14,0xB6,0xD4,0x5B,0x3B,0xF4,0xBB,0xFE,0x7C,0x24,0x2E,0xCE,0xC6,0x8C};
static const uint8_t kROXor_URL_DISCORD[]  = {0x32,0x2F,0x28,0x2D,0x2D,0x65,0x4F,0x4E,0x05,0x0E,0x12,0x08,0x09,0x05,0x09,0x47,0x09,0x04,0x01,0x42,0x0A,0x0B,0x5F};
static const uint8_t kROXor_URL_LOGO[]     = {0x32,0x2F,0x28,0x2D,0x2D,0x65,0x4F,0x4E,0x00,0x01,0x09,0x0E,0x12,0x14,0x46,0x0A,0x05,0x06,0x43,0x18,0x1E,0x03,0x1F,0x10,0x16,0x00,0x5B,0x1C,0x1B,0x10,0x27,0x4F,0x18,0x4A,0x4B,0x1B,0x4B,0x1D,0xE3,0xB8,0xE4,0xB2,0xE5,0xE7,0xBE,0xD8,0xBF,0xBD,0xBD,0xB3,0xB9,0xB4,0xBC,0xB9,0xBE,0xE1,0xFC,0xF4};
static const uint8_t kROXor_LOGO_FILE[]    = {0x2A,0x28,0x3E,0x02,0x32,0x30,0x07,0x0E,0x4C,0x13,0x0A,0x02};
static const uint8_t kROXor_FPS_FMT[]      = {0x0A,0x08,0x1E,0x7D,0x19,0x1E,0x2D,0x28,0x2C,0x24,0x44,0x19,0x46,0x42,0x46,0x59,0x0C,0x4B,0x2A,0x3D,0x3D,0x4F,0xB2,0xC6,0x52,0x56,0x5A,0x45,0x10,0x57,0x35,0x3B,0x5A,0xB9,0xCB,0x5D,0x5B,0x3F};
static const uint8_t kROXor_MODE_POT[]     = {0x09,0x32,0x9F,0xF7,0x2B,0x7F,0x0E,0x09,0x83,0xD9,0xDD};
static const uint8_t kROXor_MODE_BAL[]     = {0x17,0xBA,0xE6,0xEA,0x3D,0x7F,0xA4,0xF0,0x83,0xD8,0xEF,0x0B,0x0E};
static const uint8_t kROXor_MODE_MAN[]     = {0x0E,0x33,0xBD,0xE6,0xF9,0x7F,0x03,0xA2,0xD6,0x0D,0x03};
static const uint8_t kROXor_FLAGS_JSON[]   = {0x19,0x37,0x35,0x38,0x30,0x2B,0x21,0x11,0x12,0x30,0x01,0x11,0x12,0x0E,0x06,0x0E,0x19,0x45,0x06,0x1E,0x01,0x01};
static const uint8_t kROXor_CFG_DIR[]      = {0x19,0x37,0x35,0x38,0x30,0x2B,0x33,0x04,0x16,0x17,0x0D,0x0B,0x01,0x14};

// ============================================================
// CONFIG
// ============================================================
typedef NS_ENUM(NSInteger, ROPresetMode) {
    ROPresetModePotato = 0,
    ROPresetModeBalanced = 1,
    ROPresetModeManual = 2
};

@interface ROConfig : NSObject
@property (atomic, assign) ROPresetMode presetMode;
@property (atomic, assign) CGFloat resolutionScale;
@property (atomic, assign) BOOL textureClampingEnabled;
@property (atomic, assign) NSUInteger maxTextureDimension;
@property (atomic, assign) BOOL disableShadows;
@property (atomic, assign) BOOL disablePostFX;
@property (atomic, assign) NSInteger targetFPS;
+ (instancetype)sharedConfig;
- (void)applyPreset:(ROPresetMode)mode;
- (void)save;
- (void)load;
@end

static NSString * const kROConfigInitializedKey        = @"RO_ConfigInitialized";
static NSString * const kROConfigPresetModeKey         = @"RO_PresetMode";
static NSString * const kROConfigResolutionScaleKey    = @"RO_ResolutionScale";
static NSString * const kROConfigTextureClampingKey    = @"RO_TextureClamping";
static NSString * const kROConfigMaxTextureDimensionKey= @"RO_MaxTextureDimension";
static NSString * const kROConfigDisableShadowsKey     = @"RO_DisableShadows";
static NSString * const kROConfigDisablePostFXKey      = @"RO_DisablePostFX";
static NSString * const kROConfigTargetFPSKey          = @"RO_TargetFPS";

@implementation ROConfig
+ (instancetype)sharedConfig {
    static ROConfig *s = nil; static dispatch_once_t t;
    dispatch_once(&t, ^{ s = [[ROConfig alloc] init]; });
    return s;
}
- (instancetype)init { self = [super init]; if (self) [self load]; return self; }

- (void)applyPreset:(ROPresetMode)mode {
    @synchronized(self) {
            data_off_8386();

        _presetMode = mode;
        switch (mode) {
            case ROPresetModePotato:
                _resolutionScale = 0.20f; _textureClampingEnabled = YES; _maxTextureDimension = 4;
                _disableShadows = YES; _disablePostFX = YES; _targetFPS = 30; break;
            case ROPresetModeBalanced:
                _resolutionScale = 1.0f; _textureClampingEnabled = NO; _maxTextureDimension = 512;
                _disableShadows = NO; _disablePostFX = NO; _targetFPS = 0; break;
            case ROPresetModeManual:
                if (_resolutionScale < 0.099 || _resolutionScale > 1.001) _resolutionScale = 1.0f;
                if (_maxTextureDimension == 0) _maxTextureDimension = 512;
                if (_targetFPS != 30 && _targetFPS != 60 && _targetFPS != 0) _targetFPS = 60;
                break;
        }
    }
}
- (void)load {
    @synchronized(self) {
            data_off_18386();

        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        if (![d boolForKey:kROConfigInitializedKey]) { [self applyPreset:ROPresetModeBalanced]; [self save]; return; }
        _presetMode = (ROPresetMode)[d integerForKey:kROConfigPresetModeKey];
        _resolutionScale = (CGFloat)[d doubleForKey:kROConfigResolutionScaleKey];
        _textureClampingEnabled = [d boolForKey:kROConfigTextureClampingKey];
        _maxTextureDimension = (NSUInteger)[d integerForKey:kROConfigMaxTextureDimensionKey];
        _disableShadows = [d boolForKey:kROConfigDisableShadowsKey];
        _disablePostFX = [d boolForKey:kROConfigDisablePostFXKey];
        _targetFPS = [d integerForKey:kROConfigTargetFPSKey];
        if (_presetMode == ROPresetModePotato || _presetMode == ROPresetModeBalanced) {
            [self applyPreset:_presetMode];
        } else {
            if (_resolutionScale < 0.099 || _resolutionScale > 1.001) _resolutionScale = 1.0f;
            if (_maxTextureDimension == 0) _maxTextureDimension = 512;
            if (_targetFPS != 30 && _targetFPS != 60 && _targetFPS != 0) _targetFPS = 60;
        }
    }
}
- (void)save {
    @synchronized(self) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setBool:YES forKey:kROConfigInitializedKey];
        [d setInteger:(NSInteger)_presetMode forKey:kROConfigPresetModeKey];
        [d setDouble:(double)_resolutionScale forKey:kROConfigResolutionScaleKey];
        [d setBool:_textureClampingEnabled forKey:kROConfigTextureClampingKey];
        [d setInteger:(NSInteger)_maxTextureDimension forKey:kROConfigMaxTextureDimensionKey];
        [d setBool:_disableShadows forKey:kROConfigDisableShadowsKey];
        [d setBool:_disablePostFX forKey:kROConfigDisablePostFXKey];
        [d setInteger:_targetFPS forKey:kROConfigTargetFPSKey];
        [d synchronize];
    }
}
@end

// ============================================================
// METAL HOOKS
// ============================================================

static const void *kROSkip = &kROSkip;
static inline NSUInteger ROSkip(id t) { return t ? [objc_getAssociatedObject(t, kROSkip) unsignedIntegerValue] : 0; }

static BOOL ROSwizzle(Class cls, SEL sel, id (^make)(IMP orig)) {
    Method m = class_getInstanceMethod(cls, sel);
                data_off_8386();

    if (!m) return NO;
    IMP orig = method_getImplementation(m);
    IMP repl = imp_implementationWithBlock(make(orig));
    if (!class_addMethod(cls, sel, repl, method_getTypeEncoding(m)))
        method_setImplementation(class_getInstanceMethod(cls, sel), repl);
    return YES;
}
static BOOL ROIsCompressed(MTLPixelFormat f) {
    NSUInteger v = (NSUInteger)f;
    return (v >= 130 && v <= 153) || (v >= 160 && v <= 167) || (v >= 170 && v <= 183) || (v >= 186 && v <= 218);
}
static NSUInteger ROLevelsToSkip(MTLTextureDescriptor *d) {
    ROConfig *c = [ROConfig sharedConfig];
    if (!c.textureClampingEnabled || !ROIsCompressed(d.pixelFormat)) return 0;
    if (d.usage & (MTLTextureUsageRenderTarget | MTLTextureUsageShaderWrite)) return 0;
    if (d.textureType != MTLTextureType2D && d.textureType != MTLTextureType2DArray && d.textureType != MTLTextureTypeCube) return 0;
    NSUInteger max = c.maxTextureDimension ?: 512, k = 0;
    while (k + 1 < d.mipmapLevelCount && (MAX(d.width, d.height) >> k) > max) k++;
    return k;
}

typedef void (*ROReplaceFull)(id, SEL, MTLRegion, NSUInteger, NSUInteger, const void *, NSUInteger, NSUInteger);
typedef void (*ROReplaceShort)(id, SEL, MTLRegion, NSUInteger, const void *, NSUInteger);
typedef id   (*ROView)(id, SEL, MTLPixelFormat, MTLTextureType, NSRange, NSRange);
typedef void (*ROBufTex)(id, SEL, id, NSUInteger, NSUInteger, NSUInteger, MTLSize, id, NSUInteger, NSUInteger, MTLOrigin);
typedef void (*ROBufTexOpt)(id, SEL, id, NSUInteger, NSUInteger, NSUInteger, MTLSize, id, NSUInteger, NSUInteger, MTLOrigin, MTLBlitOption);
typedef void (*ROTexTex)(id, SEL, id, NSUInteger, NSUInteger, MTLOrigin, MTLSize, id, NSUInteger, NSUInteger, MTLOrigin);
typedef void (*ROTexLevels)(id, SEL, id, NSUInteger, NSUInteger, id, NSUInteger, NSUInteger, NSUInteger, NSUInteger);
typedef void (*ROTexAll)(id, SEL, id, id);

static BOOL ROHookTextureClass(Class cls) {
    BOOL ok = ROSwizzle(cls, @selector(replaceRegion:mipmapLevel:slice:withBytes:bytesPerRow:bytesPerImage:), ^id(IMP o) {
        return ^(id t, MTLRegion r, NSUInteger l, NSUInteger s, const void *b, NSUInteger row, NSUInteger img) {
            NSUInteger k = ROSkip(t);
            if (l >= k) ((ROReplaceFull)o)(t, @selector(replaceRegion:mipmapLevel:slice:withBytes:bytesPerRow:bytesPerImage:), r, l - k, s, b, row, img);
        };
    });
    ok &= ROSwizzle(cls, @selector(replaceRegion:mipmapLevel:withBytes:bytesPerRow:), ^id(IMP o) {
        return ^(id t, MTLRegion r, NSUInteger l, const void *b, NSUInteger row) {
            NSUInteger k = ROSkip(t);
            if (l >= k) ((ROReplaceShort)o)(t, @selector(replaceRegion:mipmapLevel:withBytes:bytesPerRow:), r, l - k, b, row);
        };
    });
    ok &= ROSwizzle(cls, @selector(newTextureViewWithPixelFormat:textureType:levels:slices:), ^id(IMP o) {
        return ^id(id t, MTLPixelFormat f, MTLTextureType ty, NSRange lv, NSRange sl) NS_RETURNS_RETAINED {
            NSUInteger k = ROSkip(t);
            if (k) {
                NSUInteger end = NSMaxRange(lv) > k ? NSMaxRange(lv) - k : 1;
                lv.location = lv.location > k ? lv.location - k : 0;
                lv.length = MAX((NSUInteger)1, end - lv.location);
            }
            return ((ROView)o)(t, @selector(newTextureViewWithPixelFormat:textureType:levels:slices:), f, ty, lv, sl);
        };
    });
    return ok;
}
static BOOL ROHookBlitClass(Class cls) {
    SEL a = @selector(copyFromBuffer:sourceOffset:sourceBytesPerRow:sourceBytesPerImage:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:);
    BOOL ok = ROSwizzle(cls, a, ^id(IMP o) {
        return ^(id e, id buf, NSUInteger off, NSUInteger row, NSUInteger img, MTLSize sz, id dst, NSUInteger s, NSUInteger l, MTLOrigin org) {
            NSUInteger k = ROSkip(dst);
            if (l >= k) ((ROBufTex)o)(e, a, buf, off, row, img, sz, dst, s, l - k, org);
        };
    });
    SEL b = @selector(copyFromBuffer:sourceOffset:sourceBytesPerRow:sourceBytesPerImage:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:options:);
    ok &= ROSwizzle(cls, b, ^id(IMP o) {
        return ^(id e, id buf, NSUInteger off, NSUInteger row, NSUInteger img, MTLSize sz, id dst, NSUInteger s, NSUInteger l, MTLOrigin org, MTLBlitOption opt) {
            NSUInteger k = ROSkip(dst);
            if (l >= k) ((ROBufTexOpt)o)(e, b, buf, off, row, img, sz, dst, s, l - k, org, opt);
        };
    });
    SEL c = @selector(copyFromTexture:sourceSlice:sourceLevel:sourceOrigin:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:);
    ok &= ROSwizzle(cls, c, ^id(IMP o) {
        return ^(id e, id src, NSUInteger ss, NSUInteger sl, MTLOrigin so, MTLSize sz, id dst, NSUInteger ds, NSUInteger dl, MTLOrigin org) {
            NSUInteger ks = ROSkip(src), kd = ROSkip(dst);
            if (sl >= ks && dl >= kd) ((ROTexTex)o)(e, c, src, ss, sl - ks, so, sz, dst, ds, dl - kd, org);
        };
    });
    SEL d = @selector(copyFromTexture:sourceSlice:sourceLevel:toTexture:destinationSlice:destinationLevel:sliceCount:levelCount:);
    ok &= ROSwizzle(cls, d, ^id(IMP o) {
        return ^(id e, id src, NSUInteger ss, NSUInteger sl, id dst, NSUInteger ds, NSUInteger dl, NSUInteger sc, NSUInteger lc) {
            NSUInteger ks = ROSkip(src), kd = ROSkip(dst);
            NSUInteger cut = MAX(ks > sl ? ks - sl : 0, kd > dl ? kd - dl : 0);
            if (lc > cut) ((ROTexLevels)o)(e, d, src, ss, sl + cut - ks, dst, ds, dl + cut - kd, sc, lc - cut);
        };
    });
    SEL w = @selector(copyFromTexture:toTexture:);
    ok &= ROSwizzle(cls, w, ^id(IMP o) {
        return ^(id<MTLBlitCommandEncoder> e, id<MTLTexture> src, id<MTLTexture> dst) {
            NSUInteger ks = ROSkip(src), kd = ROSkip(dst);
            if (ks == kd) { ((ROTexAll)o)(e, w, src, dst); return; }
            NSUInteger total = MIN(src.mipmapLevelCount + ks, dst.mipmapLevelCount + kd), first = MAX(ks, kd);
            NSUInteger slices = src.arrayLength * (src.textureType == MTLTextureTypeCube ? 6 : 1);
            for (NSUInteger s = 0; s < slices; s++)
                for (NSUInteger l = first; l < total; l++)
                    [e copyFromTexture:src sourceSlice:s sourceLevel:l toTexture:dst destinationSlice:s destinationLevel:l sliceCount:1 levelCount:1];
        };
    });
    return ok;
}
static void ROInstallMetalHooks(void) {
                data_off_58386();

    static dispatch_once_t once; dispatch_once(&once, ^{
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) return;
        MTLTextureDescriptor *pd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:4 height:4 mipmapped:NO];
        id<MTLTexture> probe = [device newTextureWithDescriptor:pd];
        id<MTLCommandBuffer> cb = [[device newCommandQueue] commandBuffer];
        id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
        BOOL ready = probe && blit && ROHookTextureClass([probe class]) && ROHookBlitClass([blit class]);
        [blit endEncoding];
        if (!ready) { NSLog(@"[RobloxOptimizer] Texture clamping unavailable."); return; }
        SEL sel = @selector(newTextureWithDescriptor:);
        ROSwizzle([device class], sel, ^id(IMP o) {
            return ^id(id dev, MTLTextureDescriptor *desc) NS_RETURNS_RETAINED {
                typedef id (*Fn)(id, SEL, MTLTextureDescriptor *);
                NSUInteger k = desc ? ROLevelsToSkip(desc) : 0;
                if (!k) return ((Fn)o)(dev, sel, desc);
                MTLTextureDescriptor *small = [desc copy];
                small.width = MAX((NSUInteger)1, desc.width >> k);
                small.height = MAX((NSUInteger)1, desc.height >> k);
                small.mipmapLevelCount = desc.mipmapLevelCount - k;
                id tex = ((Fn)o)(dev, sel, small);
                if (!tex) return ((Fn)o)(dev, sel, desc);
                objc_setAssociatedObject(tex, kROSkip, @(k), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                return tex;
            };
        });
    });
}

// ============================================================
// RESOLUTION HOOKS
// ============================================================

static CGFloat ROLaunchScale = 1.0;

static void ROScaleMetalViews(UIView *view) {
                data_off_8386();

    if ([view.layer isKindOfClass:[CAMetalLayer class]]) {
        CGFloat want = RORealScale * ROLaunchScale;
        if (fabs(view.contentScaleFactor - want) > 0.001) {
            view.contentScaleFactor = want;
            [view setNeedsLayout];
        }
    }
    for (UIView *sub in view.subviews) ROScaleMetalViews(sub);
}
static void ROHookScreenGetter(SEL sel) {
                data_off_28386();

    Method m = class_getInstanceMethod([UIScreen class], sel);
    if (!m) return;
    CGFloat (*orig)(id, SEL) = (CGFloat (*)(id, SEL))method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^CGFloat(UIScreen *screen) {
        CGFloat v = orig(screen, sel);
        return screen == [UIScreen mainScreen] ? v * ROLaunchScale : v;
    }));
}
static void ROInstallResolutionHooks(void) {
                data_off_38386();

    static dispatch_once_t once; dispatch_once(&once, ^{
        CGFloat k = [ROConfig sharedConfig].resolutionScale;
        if (k < 0.099 || k > 1.001 || fabs(k - 1.0) <= 0.001) return;
        RORealScale = [UIScreen mainScreen].scale;
        ROLaunchScale = k;
        ROHookScreenGetter(@selector(scale));
        ROHookScreenGetter(@selector(nativeScale));
        dispatch_async(dispatch_get_main_queue(), ^{
            NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
                for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
                    if (![scene isKindOfClass:[UIWindowScene class]]) continue;
                    for (UIWindow *w in ((UIWindowScene *)scene).windows) ROScaleMetalViews(w);
                }
            }];
            [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
        });
    });
}

static int ROCapFPS = 0;

static void ROUpdateCap(void) {
    NSInteger fps = [ROConfig sharedConfig].targetFPS;
    NSProcessInfo *p = [NSProcessInfo processInfo];
    if (fps >= 0 && [[NSUserDefaults standardUserDefaults] boolForKey:@"RO_Thermal"] && (p.thermalState >= NSProcessInfoThermalStateSerious || p.lowPowerModeEnabled)) ;
    __atomic_store_n(&ROCapFPS, (int)fps, __ATOMIC_RELAXED);
}

static void ROInstallPacing(void) {
                data_off_48386();

    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    id<MTLCommandBuffer> probe = [[dev newCommandQueue] commandBuffer];
    if (!probe) return;
    ROSwizzle([probe class], @selector(presentDrawable:), ^id(IMP o) {
        return ^(id<MTLCommandBuffer> cb, id<MTLDrawable> d) {
            int fps = __atomic_load_n(&ROCapFPS, __ATOMIC_RELAXED);
            if (fps > 0) [cb presentDrawable:d afterMinimumDuration:1.0 / fps];
            else ((void (*)(id, SEL, id))o)(cb, @selector(presentDrawable:), d);
        };
    });
}

static void ROInstallSmoothing(void) {
    if ([ROConfig sharedConfig].presetMode == ROPresetModeBalanced) return; // Mặc định: giữ game gốc
    ROUpdateCap();
    ROInstallPacing();
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSString *name in @[NSProcessInfoThermalStateDidChangeNotification, NSProcessInfoPowerStateDidChangeNotification]) {
        [nc addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) { ROUpdateCap(); }];
    }
    
}

// ============================================================
// FAST FLAGS
// ============================================================

@interface ROFastFlags : NSObject
+ (NSDictionary<NSString *, id> *)currentFlagsDictionary;
+ (BOOL)writeFastFlagsConfigurationWithError:(NSError * _Nullable * _Nullable)error;
+ (NSString *)bundleSettingsPath;
+ (NSString *)documentsSettingsPath;
+ (NSString *)applicationSupportSettingsPath;
@end

@implementation ROFastFlags
+ (NSDictionary<NSString *, id> *)currentFlagsDictionary {
                data_off_18386();

    ROConfig *config = [ROConfig sharedConfig];
    NSMutableDictionary<NSString *, id> *flags = [NSMutableDictionary dictionary];
    flags[@"FIntRenderShadowIntensity"] = config.disableShadows ? @(0) : @(1);
    flags[@"FFlagDebugDisableDeferredShading"] = @YES;
    flags[@"DFFlagDisablePostFx"] = config.disablePostFX ? @YES : @NO;
    flags[@"FIntFRMQualityLevelOverride"] = @(1);
    flags[@"FFlagGlobalWindActive"] = @NO;
    flags[@"DFIntTaskSchedulerTargetFps"] = @(config.targetFPS);
    if (config.disableShadows) flags[@"DFFlagDebugPauseVoxelizer"] = @YES;
    flags[@"DFIntDebugFRMQualityLevelOverride"] = @(1);
    if (config.textureClampingEnabled) {
        flags[@"DFFlagTextureQualityOverrideEnabled"] = @YES;
        flags[@"DFIntTextureQualityOverride"] = @(config.maxTextureDimension <= 256 ? 0 : 1);
    }
    if (config.presetMode == ROPresetModePotato) {
        flags[@"FFlagDebugSkyGray"] = @YES;
        flags[@"FIntFRMMinGrassDistance"] = @0;
        flags[@"FIntFRMMaxGrassDistance"] = @0;
        flags[@"FIntGrassMovementReducedMotionFactor"] = @0;
        flags[@"FIntDebugForceMSAASamples"] = @1;
        flags[@"DFIntCSGLevelOfDetailSwitchingDistance"] = @75;
        flags[@"DFIntCSGLevelOfDetailSwitchingDistanceL12"] = @100;
        flags[@"DFIntCSGLevelOfDetailSwitchingDistanceL23"] = @125;
        flags[@"DFIntCSGLevelOfDetailSwitchingDistanceL34"] = @150;
    }
    return [flags copy];
}
+ (NSString *)bundleSettingsPath {
    return [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@/%@", RO_STR(CFG_DIR), RO_STR(FLAGS_JSON)]];
}
+ (NSString *)documentsSettingsPath {
    NSArray *p = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *d = p.firstObject ?: NSTemporaryDirectory();
    return [d stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@/%@", RO_STR(CFG_DIR), RO_STR(FLAGS_JSON)]];
}
+ (NSString *)applicationSupportSettingsPath {
    NSArray *p = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *d = p.firstObject ?: NSTemporaryDirectory();
    return [d stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@/%@", RO_STR(CFG_DIR), RO_STR(FLAGS_JSON)]];
}
+ (BOOL)writeFastFlagsConfigurationWithError:(NSError * _Nullable * _Nullable)error {
    if ([ROConfig sharedConfig].presetMode == ROPresetModeBalanced) {
        for (NSString *p in @[[self bundleSettingsPath], [self documentsSettingsPath], [self applicationSupportSettingsPath]])
            [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
        return YES;
    }

    NSDictionary *flags = [self currentFlagsDictionary];
    NSError *jsonError = nil;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:flags options:NSJSONWritingPrettyPrinted error:&jsonError];
    if (!jsonData) { if (error) *error = jsonError; return NO; }
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL okAny = NO; NSError *last = nil;
    NSArray<NSString *> *targets = @[[self bundleSettingsPath], [self documentsSettingsPath], [self applicationSupportSettingsPath]];
    for (NSString *p in targets) {
        NSString *dir = [p stringByDeletingLastPathComponent];
        if (![fm fileExistsAtPath:dir]) [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSError *w = nil;
        if ([jsonData writeToFile:p options:NSDataWritingAtomic error:&w]) okAny = YES; else last = w;
    }
    if (!okAny && error) *error = last;
    return okAny;
}
@end

// ============================================================
// FLOATING BUTTON
// ============================================================

@interface ROFloatingButton : UIView
@property (nonatomic, copy, nullable) void (^tapHandler)(void);
- (instancetype)initWithFrame:(CGRect)frame;
- (void)loadLogo;
@end

@interface ROFloatingButton ()
@property (nonatomic, assign) BOOL logoLoaded;
@property (nonatomic, strong) UIPanGestureRecognizer *panGesture;
@property (nonatomic, strong) UITapGestureRecognizer *tapGesture;
@property (nonatomic, strong) UILabel *iconLabel;
@property (nonatomic, assign) BOOL isDragging;
@property (nonatomic, strong) UIImpactFeedbackGenerator *impactLight;
@property (nonatomic, strong) UIImpactFeedbackGenerator *impactMedium;
@end

@implementation ROFloatingButton
- (instancetype)initWithFrame:(CGRect)frame { self = [super initWithFrame:frame]; if (self) [self setupUI]; return self; }
- (void)setupUI {
    data_off_18386();

    if (@available(iOS 10.0, *)) {
        if ([UIImpactFeedbackGenerator class]) {
            self.impactLight = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            self.impactMedium = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        }
    }
    self.panGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [self addGestureRecognizer:self.panGesture];
    self.tapGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    [self.tapGesture requireGestureRecognizerToFail:self.panGesture];
    [self addGestureRecognizer:self.tapGesture];
}
- (void)loadLogo {
    if (self.logoLoaded) return;
    self.logoLoaded = YES;
    self.backgroundColor = [UIColor clearColor];
    self.layer.cornerRadius = self.bounds.size.width / 2.0;
    self.layer.masksToBounds = NO;
    self.layer.borderColor = [UIColor colorWithRed:0.35 green:0.62 blue:0.98 alpha:0.90].CGColor;
    self.layer.borderWidth = 1.5;
    self.layer.shadowColor = [UIColor colorWithRed:0.20 green:0.55 blue:1.0 alpha:0.50].CGColor;
    self.layer.shadowOpacity = 0.60;
    self.layer.shadowOffset = CGSizeMake(0, 4);
    self.layer.shadowRadius = 10.0;

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
    UIVisualEffectView *bv = [[UIVisualEffectView alloc] initWithEffect:blur];
    bv.frame = self.bounds;
    bv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bv.layer.cornerRadius = self.bounds.size.width / 2.0;
    bv.layer.masksToBounds = YES;
    bv.userInteractionEnabled = NO;
    [self addSubview:bv];

    UIView *tint = [[UIView alloc] initWithFrame:self.bounds];
    tint.backgroundColor = [UIColor colorWithRed:0.10 green:0.14 blue:0.22 alpha:0.48];
    tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tint.layer.cornerRadius = self.bounds.size.width / 2.0;
    tint.layer.masksToBounds = YES;
    tint.userInteractionEnabled = NO;
    [bv.contentView addSubview:tint];
    self.iconLabel = [[UILabel alloc] initWithFrame:self.bounds];
    self.iconLabel.text = @"⚡";
    self.iconLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    self.iconLabel.textAlignment = NSTextAlignmentCenter;
    self.iconLabel.textColor = [UIColor whiteColor];
    self.iconLabel.userInteractionEnabled = NO;
    [self addSubview:self.iconLabel];

    NSString *path = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:RO_STR(LOGO_FILE)];
    UIImageView *logo = [[UIImageView alloc] initWithFrame:self.bounds];
    logo.contentMode = UIViewContentModeScaleAspectFill;
    logo.layer.cornerRadius = self.bounds.size.width / 2.0;
    logo.clipsToBounds = YES;
    [self addSubview:logo];
                data_off_18386();

    __weak typeof(self) weakSelf = self;
    void (^show)(UIImage *) = ^(UIImage *img) { logo.image = img; weakSelf.iconLabel.hidden = YES; };
    UIImage *cached = [UIImage imageWithContentsOfFile:path];
    if (cached) { show(cached); return; }
    NSURL *url = [NSURL URLWithString:RO_STR(URL_LOGO)];
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        if (err || ![res isKindOfClass:[NSHTTPURLResponse class]] || ((NSHTTPURLResponse *)res).statusCode != 200) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        [data writeToFile:path atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{ show(img); });
    }] resume];
}
- (void)handleTap:(UITapGestureRecognizer *)g {
    (void)g;
    if (self.isDragging) return;
    if (@available(iOS 10.0, *)) {
        if (self.impactMedium) [self.impactMedium impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) {
            UIImpactFeedbackGenerator *f = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
            [f prepare]; [f impactOccurred];
        }
    }
    if (self.tapHandler) self.tapHandler();
}
- (void)handlePan:(UIPanGestureRecognizer *)pan {
                data_off_28386();

    UIView *sv = self.superview; if (!sv) return;
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.isDragging = YES;
        if (@available(iOS 10.0, *)) {
            if (self.impactLight) [self.impactLight impactOccurred];
            else if ([UIImpactFeedbackGenerator class]) {
                UIImpactFeedbackGenerator *f = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                [f prepare]; [f impactOccurred];
            }
        }
        [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.transform = CGAffineTransformMakeScale(1.10, 1.10);
        } completion:nil];
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [pan translationInView:sv];
        self.center = CGPointMake(self.center.x + t.x, self.center.y + t.y);
        [pan setTranslation:CGPointZero inView:sv];
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.transform = CGAffineTransformIdentity;
        } completion:nil];
        UIEdgeInsets in = UIEdgeInsetsZero;
        if (@available(iOS 11.0, *)) in = sv.safeAreaInsets;
        CGFloat r = self.bounds.size.width / 2.0;
        CGFloat minX = in.left + r + 10.0, maxX = sv.bounds.size.width - in.right - r - 10.0;
        CGFloat minY = in.top + r + 10.0, maxY = sv.bounds.size.height - in.bottom - r - 10.0;
        CGFloat tx = (self.center.x < sv.bounds.size.width / 2.0) ? minX : maxX;
        CGFloat ty = MIN(MAX(self.center.y, minY), maxY);
        [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.center = CGPointMake(tx, ty);
        } completion:^(BOOL f) {
            (void)f;
            self.isDragging = NO;
            if (@available(iOS 10.0, *)) {
                if (self.impactLight) [self.impactLight impactOccurred];
                else if ([UIImpactFeedbackGenerator class]) {
                    UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                    [fb impactOccurred];
                }
            }
        }];
    }
}
@end

static BOOL ROOverlayHidden = NO;

static BOOL ROPref(NSString *k) { return [[NSUserDefaults standardUserDefaults] boolForKey:k]; }

static double ROUsedMB(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint / 1048576.0;
}

static void ROLightClean(void) {
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
    malloc_zone_pressure_relief(NULL, 0);
}

@interface ROMemButton : UIView
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, assign) BOOL busy;
- (void)tick;
@end

@implementation ROMemButton
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithRed:0.10 green:0.14 blue:0.22 alpha:0.85];
        self.layer.cornerRadius = frame.size.width / 2.0;
        self.layer.borderWidth = 1.5;
        self.layer.borderColor = [UIColor colorWithRed:0.35 green:0.62 blue:0.98 alpha:0.9].CGColor;
        _label = [[UILabel alloc] initWithFrame:CGRectInset(self.bounds, 3, 3)];
        _label.numberOfLines = 2;
        _label.textAlignment = NSTextAlignmentCenter;
        _label.textColor = [UIColor whiteColor];
        _label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        _label.adjustsFontSizeToFitWidth = YES;
        [self addSubview:_label];
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(clean)]];
        [self addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    }
    return self;
}
- (void)tick {
    if (!self.hidden && !self.busy) self.label.text = [NSString stringWithFormat:@"▤ RAM\n%.0f MB", ROUsedMB()];
}
- (void)drag:(UIPanGestureRecognizer *)p {
    UIView *sv = self.superview;
    if (!sv) return;
    CGPoint t = [p translationInView:sv];
    CGFloat r = self.bounds.size.width / 2.0;
    self.center = CGPointMake(MIN(MAX(self.center.x + t.x, r), sv.bounds.size.width - r),
                              MIN(MAX(self.center.y + t.y, r), sv.bounds.size.height - r));
    [p setTranslation:CGPointZero inView:sv];
}
- (void)clean {
    if (self.busy) return;
    self.busy = YES;
    double before = ROUsedMB();
    self.label.text = @"Đang\ndọn...";
    ROLightClean();
    // Báo "thiếu RAM" để game tự bỏ cache của nó
    UIApplication *app = [UIApplication sharedApplication];
    SEL warn = NSSelectorFromString(@"_performMemoryWarning");
    if ([app respondsToSelector:warn]) ((void (*)(id, SEL))[app methodForSelector:warn])(app, warn);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self.label.text = [NSString stringWithFormat:@"Đã giải\n%.0f MB", MAX(0.0, before - ROUsedMB())];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ self.busy = NO; });
    });
}
@end

static ROMemButton *ROMemView = nil;

static void ROSyncRAMButton(UIView * _Nullable host) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            if (ROPref(@"RO_AutoClean")) ROLightClean();
        }];
    });
    if (!ROMemView && host && ROPref(@"RO_RamBtn")) {
        ROMemView = [[ROMemButton alloc] initWithFrame:CGRectMake(20, 170, 58, 58)];
        [host addSubview:ROMemView];
        NSTimer *t = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *x) { [ROMemView tick]; }];
        [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
    }
    ROMemView.hidden = ROOverlayHidden || !ROPref(@"RO_RamBtn");
    [ROMemView tick];
}
// ============================================================
// MENU VIEW CONTROLLER
// ============================================================

static void ROMarkCleanExit(void);

@interface ROMenuViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onDismiss)(void);
@property (nonatomic, strong) UIView *dialogCard;
@property (nonatomic, strong) UITextField *scaleTextField;
@property (nonatomic, strong) UISlider *scaleSlider;
@property (nonatomic, strong) UISegmentedControl *presetControl;
@property (nonatomic, strong) UISegmentedControl *fpsControl;
@property (nonatomic, strong) UISegmentedControl *textureSizeControl;
@property (nonatomic, strong) UISwitch *textureClampingSwitch;
@property (nonatomic, strong) UISwitch *shadowsSwitch;
@property (nonatomic, strong) UISwitch *postFxSwitch;
@property (nonatomic, assign, readonly) BOOL isDismissing;
- (void)presentInParent:(UIViewController *)parent;
- (void)dismissMenu;
@end

@interface ROMenuViewController () <UITextFieldDelegate, WKUIDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UIView *subControlsContainer;
@property (nonatomic, strong) UIButton *saveExitButton;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *discordButton;
@property (nonatomic, strong) UISelectionFeedbackGenerator *selectionFeedback;
@property (nonatomic, strong) UIImpactFeedbackGenerator *impactLight;
@property (nonatomic, strong) UIImpactFeedbackGenerator *impactMedium;
@property (nonatomic, assign, readwrite) BOOL isDismissing;
@end


static BOOL ROAllowKey = NO;            
static __weak UIWindow *ROPrevKey = nil;
static WKWebView *ROWeb = nil;            
static NSInteger ROLastPreset = 0;


@implementation ROMenuViewController
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
- (BOOL)prefersStatusBarHidden { return NO; }

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> c) {
        (void)c;
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.dialogCard.transform = CGAffineTransformIdentity;
            self.dialogCard.transform = [self cardTransform];
        });
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> c) {
        (void)c;
        self.dialogCard.transform = CGAffineTransformIdentity;
        self.dialogCard.transform = [self cardTransform];
    }];
}

- (CGAffineTransform)cardTransform {
    CGSize v = self.view.bounds.size;
    UIEdgeInsets in = self.view.safeAreaInsets;

    BOOL turn = v.height > v.width;

    CGFloat availW = (turn ? v.height : v.width)  - in.left - in.right  - 24.0;
    CGFloat availH = (turn ? v.width  : v.height) - in.top  - in.bottom - 16.0;
    if (availW <= 0 || availH <= 0) return CGAffineTransformIdentity;

    static const CGFloat kCardW = 750.0;
    static const CGFloat kCardH = 550.0;
    CGFloat k = MIN((CGFloat)1.0, MIN(availW / kCardW, availH / kCardH));

    CGAffineTransform t = CGAffineTransformMakeScale(k, k);
    if (turn) t = CGAffineTransformRotate(t, M_PI_2);
    return t;
}

- (void)ro_showScript:(BOOL)show {
    if (!show) {
        [ROWeb endEditing:YES];
        [ROWeb removeFromSuperview];
        if (ROAllowKey) {
            ROAllowKey = NO;
            [ROPrevKey makeKeyWindow];
        }
        return;
    }
    if (!ROWeb) {
        ROWeb = [[WKWebView alloc] initWithFrame:CGRectZero configuration:[WKWebViewConfiguration new]];
        ROWeb.allowsBackForwardNavigationGestures = YES; 
        ROWeb.layer.cornerRadius = 10;
        ROWeb.clipsToBounds = YES;
        ROWeb.translatesAutoresizingMaskIntoConstraints = NO;
        [ROWeb loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://psbgaming.com/script/"]]];
    }
    ROWeb.UIDelegate = self;
    [self.dialogCard addSubview:ROWeb];
    [NSLayoutConstraint activateConstraints:@[
        [ROWeb.topAnchor constraintEqualToAnchor:self.presetControl.bottomAnchor constant:8],
        [ROWeb.leadingAnchor constraintEqualToAnchor:self.dialogCard.leadingAnchor constant:16],
        [ROWeb.trailingAnchor constraintEqualToAnchor:self.dialogCard.trailingAnchor constant:-16],
        [ROWeb.bottomAnchor constraintEqualToAnchor:self.dialogCard.bottomAnchor constant:-8]
    ]];
    [self.scrollView setContentOffset:CGPointZero animated:NO];

    for (UIWindow *w in self.view.window.windowScene.windows)
        if (w.isKeyWindow && w != self.view.window) ROPrevKey = w;
    ROAllowKey = YES;
    [self.view.window makeKeyWindow];
}

- (nullable WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    if (!action.targetFrame) [webView loadRequest:action.request];
    return nil;
}


- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    self.dialogCard.transform = CGAffineTransformIdentity;
    self.dialogCard.transform = [self cardTransform];

    for (UIView *s in self.dialogCard.subviews) {
        if ([s isKindOfClass:[UIVisualEffectView class]]) {
            s.frame = self.dialogCard.bounds;
            break;
        }
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    [self setupViewHierarchy];
    [self loadConfigIntoUI];
    ROApplyFonts(self.dialogCard);
    if (@available(iOS 10.0, *)) {
        if ([UISelectionFeedbackGenerator class]) {
            self.selectionFeedback = [[UISelectionFeedbackGenerator alloc] init];
            [self.selectionFeedback prepare];
        }
        if ([UIImpactFeedbackGenerator class]) {
            self.impactLight  = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            self.impactMedium = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        }
    }
}

static UIImage *ROSegmentedTintImage(UIColor *color, CGSize size) {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    fmt.opaque = NO;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height)
                                                    cornerRadius:6.0];
        [p fill];
    }];
}

- (void)setupViewHierarchy {
    self.view.backgroundColor = [UIColor clearColor];

    self.dialogCard = [[UIView alloc] init];
    self.dialogCard.backgroundColor = [UIColor colorWithRed:0.08 green:0.11 blue:0.17 alpha:0.75];
    self.dialogCard.layer.cornerRadius = 18.0;
    if (@available(iOS 13.0, *)) {
        if ([self.dialogCard.layer respondsToSelector:@selector(setCornerCurve:)])
            self.dialogCard.layer.cornerCurve = kCACornerCurveContinuous;
    }
    self.dialogCard.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    self.dialogCard.layer.borderWidth = 1.0;
    self.dialogCard.layer.shadowColor = [UIColor colorWithRed:0.15 green:0.45 blue:0.95 alpha:0.40].CGColor;
    self.dialogCard.layer.shadowOffset = CGSizeMake(0, 8);
    self.dialogCard.layer.shadowRadius = 24.0;
    self.dialogCard.layer.shadowOpacity = 0.60;
    self.dialogCard.layer.masksToBounds = NO;
    self.dialogCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.dialogCard];

    UIVisualEffectView *cardBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    cardBlur.frame = self.dialogCard.bounds;
    cardBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cardBlur.layer.cornerRadius = 18.0;
    cardBlur.layer.masksToBounds = YES;
    if (@available(iOS 13.0, *)) {
        if ([cardBlur.layer respondsToSelector:@selector(setCornerCurve:)])
            cardBlur.layer.cornerCurve = kCACornerCurveContinuous;
    }
    cardBlur.userInteractionEnabled = NO;
    [self.dialogCard addSubview:cardBlur];

    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.showsVerticalScrollIndicator = NO;
    self.scrollView.showsHorizontalScrollIndicator = NO;
    [self.dialogCard addSubview:self.scrollView];

    self.contentView = [[UIView alloc] init];
    self.contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.contentView];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = RO_STR(TITLE);
    titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:titleLabel];

    UIButton *resetButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [resetButton setTitle:RO_STR(RESET) forState:UIControlStateNormal];
    resetButton.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [resetButton addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    resetButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:resetButton];
    [NSLayoutConstraint activateConstraints:@[
        [resetButton.centerYAnchor constraintEqualToAnchor:titleLabel.centerYAnchor],
        [resetButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16]
    ]];

    UIColor *segSelectedTint = [UIColor colorWithRed:0.22 green:0.52 blue:1.0 alpha:1.0];
    UIColor *segNormalTint   = [UIColor colorWithRed:0.14 green:0.18 blue:0.28 alpha:1.0];
    UIImage *selImg   = ROSegmentedTintImage(segSelectedTint, CGSizeMake(1, 1));
    UIImage *normImg  = ROSegmentedTintImage(segNormalTint,   CGSizeMake(1, 1));

    NSDictionary *attr = @{ NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.85],
                            NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightMedium] };
    NSDictionary *attrSel = @{ NSForegroundColorAttributeName: [UIColor whiteColor],
                               NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightBold] };
            data_off_18386();

self.presetControl = [[UISegmentedControl alloc] initWithItems:@[RO_STR(S_LIGHT), RO_STR(S_BAL), RO_STR(S_MAN), @"Script"]];
    [self.presetControl setBackgroundImage:normImg forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
    [self.presetControl setBackgroundImage:selImg  forState:UIControlStateSelected barMetrics:UIBarMetricsDefault];
    [self.presetControl setBackgroundImage:selImg  forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
    [self.presetControl setTitleTextAttributes:attr forState:UIControlStateNormal];
    [self.presetControl setTitleTextAttributes:attrSel forState:UIControlStateSelected];
    [self.presetControl addTarget:self action:@selector(presetChanged:) forControlEvents:UIControlEventValueChanged];
    self.presetControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.presetControl];

    self.subControlsContainer = [[UIView alloc] init];
    self.subControlsContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.subControlsContainer];

    UILabel *scaleLabel = [[UILabel alloc] init];
    scaleLabel.text = RO_STR(SCALE_LBL);
    scaleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    scaleLabel.textColor = [UIColor whiteColor];
    scaleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:scaleLabel];

    self.scaleSlider = [[UISlider alloc] init];
    self.scaleSlider.minimumValue = 0.20f; self.scaleSlider.maximumValue = 1.0f;
    self.scaleSlider.minimumTrackTintColor = segSelectedTint;
    [self.scaleSlider addTarget:self action:@selector(sliderValueChanged:) forControlEvents:UIControlEventValueChanged];
    self.scaleSlider.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.scaleSlider];

    self.scaleTextField = [[UITextField alloc] init];
    self.scaleTextField.borderStyle = UITextBorderStyleRoundedRect;
    self.scaleTextField.backgroundColor = [UIColor colorWithRed:0.04 green:0.06 blue:0.10 alpha:0.85];
    self.scaleTextField.textColor = [UIColor whiteColor];
    self.scaleTextField.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.scaleTextField.keyboardType = UIKeyboardTypeDecimalPad;
    self.scaleTextField.textAlignment = NSTextAlignmentCenter;
    self.scaleTextField.delegate = self;
    [self.scaleTextField addTarget:self action:@selector(textFieldDidChange:) forControlEvents:UIControlEventEditingChanged];
    self.scaleTextField.translatesAutoresizingMaskIntoConstraints = NO;

    UIToolbar *tb = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    tb.barStyle = UIBarStyleBlack;
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:RO_STR(DONE) style:UIBarButtonItemStyleDone target:self.scaleTextField action:@selector(resignFirstResponder)];
    tb.items = @[flex, done];
    self.scaleTextField.inputAccessoryView = tb;
    [self.subControlsContainer addSubview:self.scaleTextField];

    UILabel *fpsLabel = [[UILabel alloc] init];
    fpsLabel.text = RO_STR(FPS_LBL);
    fpsLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    fpsLabel.textColor = [UIColor whiteColor];
    fpsLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:fpsLabel];
    RORainbow(fpsLabel);
            data_off_38386();

    self.fpsControl = [[UISegmentedControl alloc] initWithItems:@[@"30", @"60", @"Tối đa"]];
    [self.fpsControl setBackgroundImage:normImg forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
    [self.fpsControl setBackgroundImage:selImg  forState:UIControlStateSelected barMetrics:UIBarMetricsDefault];
    [self.fpsControl setBackgroundImage:selImg  forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
    [self.fpsControl setTitleTextAttributes:attr forState:UIControlStateNormal];
    [self.fpsControl setTitleTextAttributes:attrSel forState:UIControlStateSelected];
    [self.fpsControl addTarget:self action:@selector(fpsChanged:) forControlEvents:UIControlEventValueChanged];
    self.fpsControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.fpsControl];

    UILabel *textureLabel = [[UILabel alloc] init];
    textureLabel.text = RO_STR(TEX_LBL);
    textureLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    textureLabel.textColor = [UIColor whiteColor];
    textureLabel.adjustsFontSizeToFitWidth = YES; textureLabel.minimumScaleFactor = 0.8;
    textureLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:textureLabel];

    self.textureClampingSwitch = [[UISwitch alloc] init];
    self.textureClampingSwitch.onTintColor = segSelectedTint;
    [self.textureClampingSwitch addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    self.textureClampingSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.textureClampingSwitch];

    UILabel *shadowsLabel = [[UILabel alloc] init];
    shadowsLabel.text = RO_STR(SHD_LBL);
    shadowsLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    shadowsLabel.textColor = [UIColor whiteColor];
    shadowsLabel.adjustsFontSizeToFitWidth = YES; shadowsLabel.minimumScaleFactor = 0.8;
    shadowsLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:shadowsLabel];

    self.shadowsSwitch = [[UISwitch alloc] init];
    self.shadowsSwitch.onTintColor = segSelectedTint;
    [self.shadowsSwitch addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    self.shadowsSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.shadowsSwitch];

    UILabel *postFxLabel = [[UILabel alloc] init];
    postFxLabel.text = RO_STR(FX_LBL);
    postFxLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    postFxLabel.textColor = [UIColor whiteColor];
    postFxLabel.adjustsFontSizeToFitWidth = YES; postFxLabel.minimumScaleFactor = 0.8;
    postFxLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:postFxLabel];

    self.postFxSwitch = [[UISwitch alloc] init];
    self.postFxSwitch.onTintColor = segSelectedTint;
    [self.postFxSwitch addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    self.postFxSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.postFxSwitch];

    UILabel *sizeLabel = [[UILabel alloc] init];
    sizeLabel.text = RO_STR(SIZE_LBL);
    sizeLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    sizeLabel.textColor = [UIColor whiteColor];
    sizeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:sizeLabel];

    self.textureSizeControl = [[UISegmentedControl alloc] initWithItems:@[@"4", @"16", @"64", @"128", @"256", @"512"]];
    [self.textureSizeControl setBackgroundImage:normImg forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
    [self.textureSizeControl setBackgroundImage:selImg  forState:UIControlStateSelected barMetrics:UIBarMetricsDefault];
    [self.textureSizeControl setBackgroundImage:selImg  forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
    [self.textureSizeControl setTitleTextAttributes:attr forState:UIControlStateNormal];
    [self.textureSizeControl setTitleTextAttributes:attrSel forState:UIControlStateSelected];
    [self.textureSizeControl addTarget:self action:@selector(fpsChanged:) forControlEvents:UIControlEventValueChanged];
    self.textureSizeControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.subControlsContainer addSubview:self.textureSizeControl];

    [NSLayoutConstraint activateConstraints:@[
        [sizeLabel.topAnchor constraintEqualToAnchor:self.postFxSwitch.bottomAnchor constant:6],
        [sizeLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:8],
        [self.textureSizeControl.topAnchor constraintEqualToAnchor:sizeLabel.bottomAnchor constant:3],
        [self.textureSizeControl.leadingAnchor constraintEqualToAnchor:sizeLabel.leadingAnchor],
        [self.textureSizeControl.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.trailingAnchor],
        [self.textureSizeControl.heightAnchor constraintEqualToConstant:34],
        [self.textureSizeControl.bottomAnchor constraintEqualToAnchor:self.subControlsContainer.bottomAnchor constant:-4]
    ]];

    self.saveExitButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.saveExitButton setTitle:RO_STR(SAVE_EXIT) forState:UIControlStateNormal];
    [self.saveExitButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.saveExitButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    self.saveExitButton.backgroundColor = [UIColor colorWithRed:0.86 green:0.24 blue:0.24 alpha:0.90];
    self.saveExitButton.layer.cornerRadius = 10.0;
    self.saveExitButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    self.saveExitButton.layer.borderWidth = 0.5;
    [self.saveExitButton addTarget:self action:@selector(saveAndExitTapped) forControlEvents:UIControlEventTouchUpInside];
    self.saveExitButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.saveExitButton];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.closeButton setTitle:RO_STR(CLOSE) forState:UIControlStateNormal];
    [self.closeButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.closeButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.closeButton.backgroundColor = [UIColor colorWithRed:0.20 green:0.26 blue:0.35 alpha:0.85];
    self.closeButton.layer.cornerRadius = 10.0;
    self.closeButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    self.closeButton.layer.borderWidth = 0.5;
    [self.closeButton addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    self.closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.closeButton];

    self.discordButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.discordButton setTitle:RO_STR(DISCORD) forState:UIControlStateNormal];
    [self.discordButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.discordButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    self.discordButton.backgroundColor = [UIColor colorWithRed:0.35 green:0.39 blue:0.93 alpha:0.92];
    self.discordButton.layer.cornerRadius = 10.0;
    self.discordButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    self.discordButton.layer.borderWidth = 0.5;
    [self.discordButton addTarget:self action:@selector(discordTapped) forControlEvents:UIControlEventTouchUpInside];
    self.discordButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.discordButton];

    if (@available(iOS 13.0, *)) {
        if ([self.saveExitButton.layer respondsToSelector:@selector(setCornerCurve:)]) {
            self.saveExitButton.layer.cornerCurve = kCACornerCurveContinuous;
            self.closeButton.layer.cornerCurve   = kCACornerCurveContinuous;
            self.discordButton.layer.cornerCurve = kCACornerCurveContinuous;
        }
    }

    UILabel *hintLabel = [[UILabel alloc] init];
    hintLabel.text = RO_STR(HINT);
    hintLabel.font = [UIFont systemFontOfSize:11];
    hintLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.70];
    hintLabel.textAlignment = NSTextAlignmentCenter;
    hintLabel.adjustsFontSizeToFitWidth = YES;
    hintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:hintLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.dialogCard.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.dialogCard.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.dialogCard.widthAnchor  constraintEqualToConstant:750],
        [self.dialogCard.heightAnchor constraintEqualToConstant:550],

        [self.scrollView.topAnchor    constraintEqualToAnchor:self.dialogCard.topAnchor],
        [self.scrollView.leadingAnchor  constraintEqualToAnchor:self.dialogCard.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.dialogCard.trailingAnchor],
        [self.scrollView.bottomAnchor   constraintEqualToAnchor:self.dialogCard.bottomAnchor],

        [self.contentView.topAnchor    constraintEqualToAnchor:self.scrollView.topAnchor],
        [self.contentView.leadingAnchor  constraintEqualToAnchor:self.scrollView.leadingAnchor],
        [self.contentView.trailingAnchor constraintEqualToAnchor:self.scrollView.trailingAnchor],
        [self.contentView.bottomAnchor   constraintEqualToAnchor:self.scrollView.bottomAnchor],
        [self.contentView.widthAnchor    constraintEqualToAnchor:self.scrollView.widthAnchor],

        [titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:8],
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [self.presetControl.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:6],
        [self.presetControl.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.presetControl.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [self.presetControl.heightAnchor constraintEqualToConstant:36],

        [self.subControlsContainer.topAnchor constraintEqualToAnchor:self.presetControl.bottomAnchor constant:80],
        [self.subControlsContainer.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.subControlsContainer.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [scaleLabel.topAnchor constraintEqualToAnchor:self.subControlsContainer.topAnchor constant:2],
        [scaleLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.leadingAnchor],
        [scaleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.subControlsContainer.centerXAnchor constant:-8],

        [self.scaleSlider.topAnchor constraintEqualToAnchor:scaleLabel.bottomAnchor constant:4],
        [self.scaleSlider.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.leadingAnchor],
        [self.scaleSlider.trailingAnchor constraintEqualToAnchor:self.scaleTextField.leadingAnchor constant:-8],
        [self.scaleTextField.centerYAnchor constraintEqualToAnchor:self.scaleSlider.centerYAnchor],
        [self.scaleTextField.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:-8],
        [self.scaleTextField.widthAnchor  constraintEqualToConstant:70],
        [self.scaleTextField.heightAnchor constraintEqualToConstant:42],

        [fpsLabel.topAnchor constraintEqualToAnchor:self.scaleSlider.bottomAnchor constant:6],
        [fpsLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.leadingAnchor],
        [fpsLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.subControlsContainer.centerXAnchor constant:-8],

        [self.fpsControl.topAnchor constraintEqualToAnchor:fpsLabel.bottomAnchor constant:3],
        [self.fpsControl.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.leadingAnchor],
        [self.fpsControl.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:-8],
        [self.fpsControl.heightAnchor constraintEqualToConstant:42],
        [self.fpsControl.bottomAnchor constraintLessThanOrEqualToAnchor:self.subControlsContainer.bottomAnchor constant:-4],

        [textureLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:8],
        [textureLabel.centerYAnchor constraintEqualToAnchor:self.textureClampingSwitch.centerYAnchor],
        [textureLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.textureClampingSwitch.leadingAnchor constant:-4],
        [self.textureClampingSwitch.topAnchor constraintEqualToAnchor:self.subControlsContainer.topAnchor],
        [self.textureClampingSwitch.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.trailingAnchor],

        [shadowsLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:8],
        [shadowsLabel.centerYAnchor constraintEqualToAnchor:self.shadowsSwitch.centerYAnchor],
        [shadowsLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.shadowsSwitch.leadingAnchor constant:-4],
        [self.shadowsSwitch.topAnchor constraintEqualToAnchor:self.textureClampingSwitch.bottomAnchor constant:6],
        [self.shadowsSwitch.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.trailingAnchor],

        [postFxLabel.leadingAnchor constraintEqualToAnchor:self.subControlsContainer.centerXAnchor constant:8],
        [postFxLabel.centerYAnchor constraintEqualToAnchor:self.postFxSwitch.centerYAnchor],
        [postFxLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.postFxSwitch.leadingAnchor constant:-4],
        [self.postFxSwitch.topAnchor constraintEqualToAnchor:self.shadowsSwitch.bottomAnchor constant:6],
        [self.postFxSwitch.trailingAnchor constraintEqualToAnchor:self.subControlsContainer.trailingAnchor],

        [self.saveExitButton.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.saveExitButton.heightAnchor constraintEqualToConstant:42],

        [self.closeButton.topAnchor constraintEqualToAnchor:self.saveExitButton.topAnchor],
        [self.closeButton.leadingAnchor constraintEqualToAnchor:self.saveExitButton.trailingAnchor constant:12],
        [self.closeButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [self.closeButton.widthAnchor constraintEqualToAnchor:self.saveExitButton.widthAnchor],
        [self.closeButton.heightAnchor constraintEqualToConstant:42],

        [self.discordButton.topAnchor constraintEqualToAnchor:self.saveExitButton.bottomAnchor constant:8],
        [self.discordButton.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.discordButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [self.discordButton.heightAnchor constraintEqualToConstant:42],

        [hintLabel.topAnchor constraintEqualToAnchor:self.discordButton.bottomAnchor constant:6],
        [hintLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [hintLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [hintLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-8]
    ]];

            data_off_18386();

    ROFontPicker *fontPicker = [[ROFontPicker alloc] init];
    fontPicker.translatesAutoresizingMaskIntoConstraints = NO;
    fontPicker.tag = 7001;
    [self.contentView addSubview:fontPicker];
    [NSLayoutConstraint activateConstraints:@[
        [fontPicker.topAnchor constraintEqualToAnchor:self.presetControl.bottomAnchor constant:22],
        [fontPicker.leadingAnchor constraintEqualToAnchor:self.presetControl.leadingAnchor],
        [fontPicker.trailingAnchor constraintEqualToAnchor:self.presetControl.trailingAnchor],
        [fontPicker.heightAnchor constraintEqualToConstant:34]
    ]];
    UILabel *fontTitle = [[UILabel alloc] init];
    fontTitle.text = @"Chọn Font chữ";
    fontTitle.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    fontTitle.textColor = [UIColor colorWithWhite:1.0 alpha:0.70];
    fontTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:fontTitle];
    [NSLayoutConstraint activateConstraints:@[
        [fontTitle.topAnchor constraintEqualToAnchor:self.presetControl.bottomAnchor constant:5],
        [fontTitle.leadingAnchor constraintEqualToAnchor:self.presetControl.leadingAnchor]
    ]];
    __weak typeof(self) weakSelf = self;
   UILabel *note = [[UILabel alloc] init];
    note.text = @"Chú ý: sau khi chọn xong, bạn cần bấm Lưu và thoát thì mới có tác dụng.";
    note.font = [UIFont systemFontOfSize:10];
    note.textColor = [UIColor systemYellowColor];
    note.adjustsFontSizeToFitWidth = YES;
    note.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:note];
    [NSLayoutConstraint activateConstraints:@[
        [note.topAnchor constraintEqualToAnchor:fontPicker.bottomAnchor constant:4],
        [note.leadingAnchor constraintEqualToAnchor:fontPicker.leadingAnchor],
        [note.trailingAnchor constraintEqualToAnchor:fontPicker.trailingAnchor]
    ]];


[self ro_buildPerf];
}

- (void)ro_buildPerf {
    NSArray *titles = @[@"Nút dọn RAM nổi", @"Tự dọn khi thiếu RAM", @"Hạ FPS khi máy nóng"];
    NSArray *keys = @[@"RO_RamBtn", @"RO_AutoClean", @"RO_Thermal"];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSUInteger i = 0; i < 3; i++) {
        UILabel *l = [[UILabel alloc] init];
        l.text = titles[i];
        l.textColor = [UIColor whiteColor];
        l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        UISwitch *s = [[UISwitch alloc] init];
        s.tag = i;
        s.on = ROPref(keys[i]);
        [s addTarget:self action:@selector(ro_perfChanged:) forControlEvents:UIControlEventValueChanged];
        [stack addArrangedSubview:[[UIStackView alloc] initWithArrangedSubviews:@[l, s]]];
    }
    [self.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.fpsControl.bottomAnchor constant:8],
        [stack.leadingAnchor constraintEqualToAnchor:self.fpsControl.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:self.fpsControl.trailingAnchor],
        [self.saveExitButton.topAnchor constraintEqualToAnchor:stack.bottomAnchor constant:8]
    ]];
}
- (void)ro_perfChanged:(UISwitch *)s {
    NSArray *keys = @[@"RO_RamBtn", @"RO_AutoClean", @"RO_Thermal"];
    [[NSUserDefaults standardUserDefaults] setBool:s.on forKey:keys[s.tag]];
    ROSyncRAMButton(self.parentViewController.view);
    ROUpdateCap();
}

- (void)loadConfigIntoUI {
    ROConfig *cfg = [ROConfig sharedConfig];
    self.presetControl.selectedSegmentIndex = cfg.presetMode;
    [self applyPresetUIState:cfg.presetMode];
    [self highlightSelectedSegments];
    ROLastPreset = cfg.presetMode;
}
- (void)presetChanged:(UISegmentedControl *)sender {
    if (@available(iOS 10.0, *)) {
        if (self.selectionFeedback) [self.selectionFeedback selectionChanged];
        else if ([UISelectionFeedbackGenerator class]) [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
    }
    NSInteger idx = sender.selectedSegmentIndex;
[self ro_showScript:(idx == 3)];
if (idx != 3 && idx != ROLastPreset) { 
    ROLastPreset = idx;
    [self applyPresetUIState:(ROPresetMode)idx];
}
[self highlightSelectedSegments];
}

- (void)fpsChanged:(UISegmentedControl *)sender {
    (void)sender;
    if (@available(iOS 10.0, *)) {
        if (self.selectionFeedback) [self.selectionFeedback selectionChanged];
        else if ([UISelectionFeedbackGenerator class]) [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
    }
    [self highlightSelectedSegments];
}
- (void)sliderValueChanged:(UISlider *)sender {
    float r = roundf(sender.value * 100.0f) / 100.0f;
    self.scaleTextField.text = [NSString stringWithFormat:@"%.2f", (double)r];
    if (@available(iOS 10.0, *)) {
        if (self.selectionFeedback) [self.selectionFeedback selectionChanged];
        else if ([UISelectionFeedbackGenerator class]) [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
    }
}
- (void)textFieldDidChange:(UITextField *)tf {
    float v = [[tf.text stringByReplacingOccurrencesOfString:@"," withString:@"."] floatValue];
    if (v >= 0.099f && v <= 1.001f) [self.scaleSlider setValue:v animated:YES];
}
- (void)toggleChanged:(UISwitch *)sender {
    (void)sender;
    if (@available(iOS 10.0, *)) {
        if (self.impactLight) [self.impactLight impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    }
}
- (void)textFieldDidEndEditing:(UITextField *)tf {
    float v = [[tf.text stringByReplacingOccurrencesOfString:@"," withString:@"."] floatValue];
    if (v >= 0.099f && v <= 1.001f) self.scaleSlider.value = v;
    else self.scaleTextField.text = [NSString stringWithFormat:@"%.2f", (double)self.scaleSlider.value];
}
- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; return YES; }

- (void)applyPresetUIState:(ROPresetMode)mode {
                data_off_28386();

    ROConfig *cfg = [ROConfig sharedConfig];
    if (mode == ROPresetModePotato) {
        self.subControlsContainer.userInteractionEnabled = NO;
        self.subControlsContainer.alpha = 0.45;
        self.scaleTextField.text = @"0.20"; self.scaleSlider.value = 0.20f;
        self.textureClampingSwitch.on = YES; self.shadowsSwitch.on = YES; self.postFxSwitch.on = YES;
        self.fpsControl.selectedSegmentIndex = 0;
        self.textureSizeControl.selectedSegmentIndex = 0;
    } else if (mode == ROPresetModeBalanced) {
        self.subControlsContainer.userInteractionEnabled = NO;
        self.subControlsContainer.alpha = 0.45;
        self.scaleTextField.text = @"1.00"; self.scaleSlider.value = 1.00f;
        self.textureClampingSwitch.on = NO; self.shadowsSwitch.on = NO; self.postFxSwitch.on = NO;
        self.fpsControl.selectedSegmentIndex = UISegmentedControlNoSegment;
        self.textureSizeControl.selectedSegmentIndex = 5;
    } else {
        NSUInteger dim = cfg.maxTextureDimension;
        self.textureSizeControl.selectedSegmentIndex = dim <= 4 ? 0 : dim <= 16 ? 1 : dim <= 64 ? 2 : dim <= 128 ? 3 : dim <= 256 ? 4 : 5;
        self.subControlsContainer.userInteractionEnabled = YES;
        self.subControlsContainer.alpha = 1.0;
        self.scaleTextField.text = [NSString stringWithFormat:@"%.2f", cfg.resolutionScale];
        self.scaleSlider.value = (float)cfg.resolutionScale;
        self.textureClampingSwitch.on = cfg.textureClampingEnabled;
        self.shadowsSwitch.on = cfg.disableShadows;
        self.postFxSwitch.on = cfg.disablePostFX;
        if (cfg.targetFPS == 30)      self.fpsControl.selectedSegmentIndex = 0;
        else if (cfg.targetFPS == 60) self.fpsControl.selectedSegmentIndex = 1;
        else                          self.fpsControl.selectedSegmentIndex = 2;
    }
    [self highlightSelectedSegments];
}

- (void)highlightSelectedSegments {
    UIColor *segSelectedTint = [UIColor colorWithRed:0.22 green:0.52 blue:1.0 alpha:1.0];
    UIColor *segNormalTint   = [UIColor colorWithRed:0.14 green:0.18 blue:0.28 alpha:1.0];
    UIImage *selImg  = ROSegmentedTintImage(segSelectedTint, CGSizeMake(1, 1));
    UIImage *normImg = ROSegmentedTintImage(segNormalTint,   CGSizeMake(1, 1));
            data_off_8386();

    NSDictionary *attr = @{ NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.85],
                            NSFontAttributeName: ROFont(15, UIFontWeightMedium)  };
    NSDictionary *attrSel = @{ NSForegroundColorAttributeName: [UIColor whiteColor],
                               NSFontAttributeName: ROFont(15, UIFontWeightBold)  };

    void (^apply)(UISegmentedControl *) = ^(UISegmentedControl *sc) {
        if (!sc) return;
        [sc setBackgroundImage:normImg forState:UIControlStateNormal barMetrics:UIBarMetricsDefault];
        [sc setBackgroundImage:selImg  forState:UIControlStateSelected barMetrics:UIBarMetricsDefault];
        [sc setBackgroundImage:selImg  forState:UIControlStateHighlighted barMetrics:UIBarMetricsDefault];
        [sc setTitleTextAttributes:attr forState:UIControlStateNormal];
        [sc setTitleTextAttributes:attrSel forState:UIControlStateSelected];
        [sc setNeedsLayout];
        [sc layoutIfNeeded];
    };

    apply(self.presetControl);
    apply(self.fpsControl);
    apply(self.textureSizeControl);
}

- (void)saveAndExitTapped {
    float scale = [[self.scaleTextField.text stringByReplacingOccurrencesOfString:@"," withString:@"."] floatValue];
    if (scale < 0.099 || scale > 1.001) {
        if (@available(iOS 10.0, *)) {
            if ([UINotificationFeedbackGenerator class])
                [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeError];
        }
        UIAlertController *a = [UIAlertController alertControllerWithTitle:RO_STR(ERR_TITLE)
                                                                   message:RO_STR(ERR_MSG)
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:RO_STR(OK) style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    if (@available(iOS 10.0, *)) {
        if (self.impactMedium) [self.impactMedium impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    }
    ROConfig *cfg = [ROConfig sharedConfig];
    NSInteger seg = self.presetControl.selectedSegmentIndex;
    ROPresetMode selected = (ROPresetMode)(seg == 3 ? ROLastPreset : seg);
    cfg.presetMode = selected;
    if (selected == ROPresetModeManual) {
        cfg.resolutionScale = (CGFloat)scale;
        cfg.textureClampingEnabled = self.textureClampingSwitch.on;
        static const NSUInteger sizes[] = {4, 16, 64, 128, 256, 512};
        NSInteger idx = self.textureSizeControl.selectedSegmentIndex;
        cfg.maxTextureDimension = (idx >= 0 && idx < 6) ? sizes[idx] : 512;
        cfg.disableShadows = self.shadowsSwitch.on;
        cfg.disablePostFX  = self.postFxSwitch.on;
        NSInteger fi = self.fpsControl.selectedSegmentIndex;
        cfg.targetFPS = (fi == 0) ? 30 : (fi == 1) ? 60 : 0;
    } else {
        [cfg applyPreset:selected];
    }
    [cfg save];
    [ROFastFlags writeFastFlagsConfigurationWithError:nil];

    UIAlertController *exitAlert = [UIAlertController alertControllerWithTitle:RO_STR(SAVED_T)
                                                                        message:RO_STR(SAVED_M)
                                                                 preferredStyle:UIAlertControllerStyleAlert];
    [exitAlert addAction:[UIAlertAction actionWithTitle:RO_STR(QUIT_NOW) style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        (void)a; ROMarkCleanExit(); exit(0);
    }]];
    __weak typeof(self) weakSelf = self;
    [exitAlert addAction:[UIAlertAction actionWithTitle:RO_STR(LATER) style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        (void)a; [weakSelf dismissMenu];
    }]];
    [self presentViewController:exitAlert animated:YES completion:nil];
}

- (void)resetTapped {
    [self ro_showScript:NO];
    for (NSString *k in @[@"RO_RamBtn", @"RO_AutoClean", @"RO_Thermal"]) [[NSUserDefaults standardUserDefaults] removeObjectForKey:k]; ROSyncRAMButton(nil);
    [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:kROFontKey];
    ROFontPicker *fp = (ROFontPicker *)[self.contentView viewWithTag:7001];
    fp.selectedSegmentIndex = 0;
    [fp refresh];
    ROApplyFonts(self.dialogCard);
    ROApplyFonts(ROHudLabel);

    self.presetControl.selectedSegmentIndex = ROPresetModeBalanced;
    [self applyPresetUIState:ROPresetModeBalanced];
    [self highlightSelectedSegments];
    [self saveAndExitTapped];
}
- (void)discordTapped {
    if (@available(iOS 10.0, *)) {
        if (self.impactLight) [self.impactLight impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    }
    NSURL *url = [NSURL URLWithString:RO_STR(URL_DISCORD)];
    if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}
- (void)closeTapped {
    if (@available(iOS 10.0, *)) {
        if (self.impactLight) [self.impactLight impactOccurred];
        else if ([UIImpactFeedbackGenerator class]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    }
    [self dismissMenu];
}

- (void)presentInParent:(UIViewController *)parent {
    _isDismissing = NO;
    self.view.userInteractionEnabled = YES;
    self.view.alpha = 0.0;
    [parent addChildViewController:self];
    [parent.view addSubview:self.view];
    
    CGRect sceneBounds = parent.view.bounds;
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = parent.view.window.windowScene;
        if (scene) sceneBounds = scene.coordinateSpace.bounds;
    }
    self.view.frame = sceneBounds;
    self.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    
    [self.view layoutIfNeeded];
    self.dialogCard.transform = CGAffineTransformScale([self cardTransform], 0.86, 0.86);
    [self didMoveToParentViewController:parent];
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.80 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.view.alpha = 1.0;
        self.dialogCard.transform = [self cardTransform];
    } completion:nil];
}
- (void)dismissMenu {
    if (_isDismissing) return;
    _isDismissing = YES;
    [self ro_showScript:NO];
    [self.scaleTextField resignFirstResponder];
    self.view.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self.view.alpha = 0.0;
        self.dialogCard.transform = CGAffineTransformScale([self cardTransform], 0.90, 0.90);
    } completion:^(BOOL f) {
        (void)f;
        [self willMoveToParentViewController:nil];
        [self.view removeFromSuperview];
        [self removeFromParentViewController];
        if (self.onDismiss) self.onDismiss();
    }];
}
@end

static UIViewController * _Nullable ROGameViewController(void) {
    UIWindow *game = nil;
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if (w.hidden || w.windowLevel != UIWindowLevelNormal || !w.rootViewController) continue;
            if (!game || w.isKeyWindow) game = w;
        }
    }
    UIViewController *vc = game.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed &&
           ![vc.presentedViewController isKindOfClass:[UIAlertController class]]) {
        vc = vc.presentedViewController;
    }
    return vc;
}

@interface ROOverlayContainerViewController : UIViewController
@property (nonatomic, assign) UIInterfaceOrientationMask lastMask;
@end

@implementation ROOverlayContainerViewController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    UIViewController *game = ROGameViewController();
    return game ? game.supportedInterfaceOrientations : UIInterfaceOrientationMaskAll;
}
- (BOOL)shouldAutorotate {
    UIViewController *game = ROGameViewController();
    return game ? game.shouldAutorotate : YES;
}
- (BOOL)prefersStatusBarHidden {
    return ROGameViewController().prefersStatusBarHidden;
}
- (BOOL)prefersHomeIndicatorAutoHidden {
    return ROGameViewController().prefersHomeIndicatorAutoHidden;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        (void)t;
        [weakSelf refreshOrientation];
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}
- (void)refreshOrientation {
    UIInterfaceOrientationMask mask = self.supportedInterfaceOrientations;
    if (mask == self.lastMask) return;
    self.lastMask = mask;
    [self setNeedsStatusBarAppearanceUpdate];
    if (@available(iOS 16.0, *)) {
        [self setNeedsUpdateOfSupportedInterfaceOrientations];
    } else {
        [UIViewController attemptRotationToDeviceOrientation];
    }
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)c {
    [super viewWillTransitionToSize:size withTransitionCoordinator:c];
    [c animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        (void)ctx;
        [self.view setNeedsLayout]; [self.view layoutIfNeeded];
        ROLayoutHud();
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        (void)ctx;
        ROLayoutHud();
    }];
}
@end

// ============================================================
// PASS THROUGH WINDOW (chỉ chứa icon menu + menu)
// ============================================================

@interface ROPassThroughWindow : UIWindow
@property (nonatomic, strong) ROFloatingButton *floatingButton;
@property (nonatomic, strong, nullable) ROMenuViewController *menuViewController;
+ (instancetype)sharedWindow;
+ (void)initializeOverlay;
- (void)toggleMenu;
- (void)loadFloatingLogo;
@end

@implementation ROPassThroughWindow
+ (instancetype)sharedWindow {
    static ROPassThroughWindow *s = nil; static dispatch_once_t t;
    dispatch_once(&t, ^{
        UIWindowScene *activeScene = nil;
        if (@available(iOS 13.0, *)) {
            for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
                if (sc.activationState == UISceneActivationStateForegroundActive && [sc isKindOfClass:[UIWindowScene class]]) {
                    activeScene = (UIWindowScene *)sc; break;
                }
            }
            if (!activeScene) {
                for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
                    if ([sc isKindOfClass:[UIWindowScene class]]) { activeScene = (UIWindowScene *)sc; break; }
                }
            }
        }
        if (activeScene) {
            s = [[ROPassThroughWindow alloc] initWithWindowScene:activeScene];
            s.frame = activeScene.coordinateSpace.bounds;
        } else {
            s = [[ROPassThroughWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        }
        s.windowLevel = UIWindowLevelAlert + 100.0;
        s.backgroundColor = [UIColor clearColor];
        s.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        ROOverlayContainerViewController *rootVC = [[ROOverlayContainerViewController alloc] init];
        rootVC.view.backgroundColor = [UIColor clearColor];
        rootVC.view.userInteractionEnabled = YES;
        rootVC.view.frame = s.bounds;
        rootVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        s.rootViewController = rootVC;

        ROFloatingButton *btn = [[ROFloatingButton alloc] initWithFrame:CGRectMake(20, 100, 50, 50)];
        s.floatingButton = btn;
        [rootVC.view addSubview:btn];

        __weak typeof(s) weakW = s;
        btn.tapHandler = ^{ [weakW toggleMenu]; };

        if (@available(iOS 13.0, *)) {
            if (!s.windowScene) {
                __block id<NSObject> obs = nil;
                obs = [[NSNotificationCenter defaultCenter] addObserverForName:UISceneDidActivateNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
                    if (@available(iOS 13.0, *)) {
                        if ([n.object isKindOfClass:[UIWindowScene class]] && !s.windowScene) {
                            UIWindowScene *sc = (UIWindowScene *)n.object;
                            s.windowScene = sc;
                            s.frame = sc.coordinateSpace.bounds;
                            s.rootViewController.view.frame = s.bounds;
                            s.hidden = NO;
                            if (obs) { [[NSNotificationCenter defaultCenter] removeObserver:obs]; obs = nil; }
                        }
                    }
                }];
            }
        }
        s.hidden = NO;
    });
    return s;
}

+ (void)initializeOverlay { dispatch_async(dispatch_get_main_queue(), ^{ [ROPassThroughWindow sharedWindow]; }); }
- (BOOL)canBecomeKeyWindow { return ROAllowKey; }
- (BOOL)canBecomeFirstResponder { return NO; }

- (void)layoutSubviews {
    [super layoutSubviews];
    if (@available(iOS 13.0, *)) {
        if (self.windowScene) {
            CGRect b = self.windowScene.coordinateSpace.bounds;
            if (!CGRectEqualToRect(self.frame, b)) {
                self.frame = b;
            }
        }
    }
}


- (void)loadFloatingLogo {
    [self.floatingButton loadLogo];
}

- (void)toggleMenu {
    if (@available(iOS 13.0, *)) {
        if (!self.windowScene) {
            for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
                if (sc.activationState == UISceneActivationStateForegroundActive && [sc isKindOfClass:[UIWindowScene class]]) {
                    self.windowScene = (UIWindowScene *)sc; break;
                }
            }
        }
        if (self.windowScene) {
            self.frame = self.windowScene.coordinateSpace.bounds;
        }
    } else {
        self.frame = [UIScreen mainScreen].bounds;
    }
    self.rootViewController.view.frame = self.bounds;

    if (self.menuViewController) {
        [self.menuViewController dismissMenu];
    } else {
        ROMenuViewController *menu = [[ROMenuViewController alloc] init];
        self.menuViewController = menu;
        __weak typeof(self) weakSelf = self;
        menu.onDismiss = ^{ weakSelf.menuViewController = nil; };
        [menu presentInParent:self.rootViewController];
        [self.rootViewController.view bringSubviewToFront:self.floatingButton];
        if (ROMemView) [self.rootViewController.view bringSubviewToFront:ROMemView];
    }
}
- (nullable UIView *)hitTest:(CGPoint)point withEvent:(nullable UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (ROAllowKey && hit && hit != self && hit != self.rootViewController.view &&
        hit != self.menuViewController.view) return hit;
    if (ROMemView && [hit isDescendantOfView:ROMemView]) return hit;

    if (self.menuViewController) {
        UIViewController *pv = self.menuViewController.presentedViewController
                             ?: self.rootViewController.presentedViewController;
        if (pv && (hit == pv.view || [hit isDescendantOfView:pv.view])) return hit;
    }

    if (self.floatingButton && !self.floatingButton.hidden &&
        (hit == self.floatingButton || [hit isDescendantOfView:self.floatingButton])) {
        return hit;
    }

    if (self.menuViewController) {
        UIView *card = self.menuViewController.dialogCard;
        if (hit && card && (hit == card || [hit isDescendantOfView:card])) {
            return hit;
        }
    }

    return nil;
}
@end

// ============================================================
// TOGGLE GESTURE
// ============================================================

@interface ROToggleGesture : NSObject <UIGestureRecognizerDelegate>
@end
@implementation ROToggleGesture
+ (instancetype)shared {
    static ROToggleGesture *g; static dispatch_once_t t;
    dispatch_once(&t, ^{ g = [ROToggleGesture new]; });
    return g;
}
- (void)attach:(UIWindow *)window {
    static const void *kAdded = &kAdded;
    if (!window || objc_getAssociatedObject(window, kAdded)) return;
    UITapGestureRecognizer *t = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggle:)];
    t.numberOfTouchesRequired = 3;
    t.numberOfTapsRequired = 2;
    t.cancelsTouchesInView = NO;
    t.delaysTouchesEnded = NO;
    t.delegate = self;
    [window addGestureRecognizer:t];
    objc_setAssociatedObject(window, kAdded, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)windowShown:(NSNotification *)note { if ([note.object isKindOfClass:[UIWindow class]]) [self attach:note.object]; }
- (void)start {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowShown:) name:UIWindowDidBecomeVisibleNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowShown:) name:UIWindowDidBecomeKeyNotification object:nil];
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]])
            for (UIWindow *w in ((UIWindowScene *)sc).windows) [self attach:w];
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
    (void)a; (void)b; return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    (void)gestureRecognizer; (void)otherGestureRecognizer;
    return NO;
}
- (void)toggle:(UITapGestureRecognizer *)tap {
    (void)tap;
    ROPassThroughWindow *overlay = [ROPassThroughWindow sharedWindow];
    
    BOOL menuVisible = overlay.floatingButton && !overlay.floatingButton.hidden;
    
    if (menuVisible) {
        if (overlay.menuViewController) {
            [overlay.menuViewController dismissMenu];
        }
        overlay.floatingButton.hidden = YES;
        ROOverlayHidden = YES; ROSyncRAMButton(nil);
    } else {
        overlay.floatingButton.hidden = NO;
        ROOverlayHidden = NO; ROSyncRAMButton(nil);
        ROLayoutHud();
    }
}
@end

// ============================================================
// SAFE MODE + FPS CAP + HUD START
// ============================================================

static BOOL ROSafeModeTriggered = NO;
static int  ROFrameCount = 0;
static id (*ROOrigNextDrawable)(id, SEL);

static void ROSafeModeCheck(void) {
                data_off_18386();

    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSInteger crashes = [d boolForKey:@"RO_Running"] ? [d integerForKey:@"RO_Crashes"] + 1 : 0;
    if (crashes >= 200) {
        [[ROConfig sharedConfig] applyPreset:ROPresetModeBalanced];
        [[ROConfig sharedConfig] save];
        ROSafeModeTriggered = YES;
        [d setInteger:0 forKey:kROFontKey];
        crashes = 0;
    }
    [d setInteger:crashes forKey:@"RO_Crashes"];
    [d setBool:YES forKey:@"RO_Running"];
    [d synchronize];
    void (^mark)(NSString *, BOOL) = ^(NSString *name, BOOL running) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
            (void)n;
            [d setBool:running forKey:@"RO_Running"];
            [d synchronize];
        }];
    };
    mark(UIApplicationWillResignActiveNotification, NO);
    mark(UIApplicationDidBecomeActiveNotification, YES);
}
static void ROMarkCleanExit(void) {
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"RO_Running"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
static void ROInstallFPSCap(void) {
    NSInteger fps = [ROConfig sharedConfig].targetFPS;
    if (fps != 30 && fps != 60) return;
    Class c = [CADisplayLink class];
    Method add = class_getInstanceMethod(c, @selector(addToRunLoop:forMode:));
    Method set = class_getInstanceMethod(c, @selector(setPreferredFramesPerSecond:));
    if (!add || !set) return;
    void (*origSet)(id, SEL, NSInteger) = (void (*)(id, SEL, NSInteger))method_getImplementation(set);
    void (*origAdd)(id, SEL, NSRunLoop *, NSRunLoopMode) = (void (*)(id, SEL, NSRunLoop *, NSRunLoopMode))method_getImplementation(add);
    method_setImplementation(set, imp_implementationWithBlock(^(CADisplayLink *l, NSInteger v) {
        (void)v; origSet(l, @selector(setPreferredFramesPerSecond:), fps);
    }));
    method_setImplementation(add, imp_implementationWithBlock(^(CADisplayLink *l, NSRunLoop *loop, NSRunLoopMode mode) {
        origSet(l, @selector(setPreferredFramesPerSecond:), fps);
        origAdd(l, @selector(addToRunLoop:forMode:), loop, mode);
    }));
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
    Method range = class_getInstanceMethod(c, NSSelectorFromString(@"setPreferredFrameRateRange:"));
    if (range) {
        void (*origRange)(id, SEL, CAFrameRateRange) = (void (*)(id, SEL, CAFrameRateRange))method_getImplementation(range);
        SEL rangeSel = method_getName(range);
        method_setImplementation(range, imp_implementationWithBlock(^(CADisplayLink *l, CAFrameRateRange r) {
            (void)r; CAFrameRateRange capped = {(float)fps, (float)fps, (float)fps};
            origRange(l, rangeSel, capped);
        }));
    }
#pragma clang diagnostic pop
}
static id ROCountingNextDrawable(id self, SEL _cmd) {
    __atomic_fetch_add(&ROFrameCount, 1, __ATOMIC_RELAXED);
    return ROOrigNextDrawable(self, _cmd);
}
static void ROSharpen(UIView *view) {
    if (fabs(view.contentScaleFactor - RORealScale) > 0.001) {
        if ([view isKindOfClass:[UILabel class]] || [view isKindOfClass:[UITextField class]] ||
            [NSStringFromClass([view class]) containsString:@"Text"]) {
            view.contentScaleFactor = RORealScale;
            view.layer.contentsScale = RORealScale;
            [view setNeedsDisplay];
        }
    }
    view.layer.rasterizationScale = RORealScale;
    for (UIView *sub in view.subviews) ROSharpen(sub);
}

static void ROStartHUD(void) {
    if (RORealScale > 0) {
        NSTimer *sharp = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
            (void)t;
            ROPassThroughWindow *overlay = [ROPassThroughWindow sharedWindow];
            if (!overlay.hidden) ROSharpen(overlay);
        }];
        [[NSRunLoop mainRunLoop] addTimer:sharp forMode:NSRunLoopCommonModes];
    }
    Method m = class_getInstanceMethod([CAMetalLayer class], @selector(nextDrawable));
    if (m) {
        ROOrigNextDrawable = (id (*)(id, SEL))method_getImplementation(m);
        method_setImplementation(m, (IMP)ROCountingNextDrawable);
    }

    ROAttachHud([ROPassThroughWindow sharedWindow]);
    ROSyncRAMButton([ROPassThroughWindow sharedWindow].rootViewController.view);
    UILabel *hud = ROHudLabel;
            data_off_48386();

    NSArray<NSString *> *modeNames = @[RO_STR(MODE_POT), RO_STR(MODE_BAL), RO_STR(MODE_MAN)];
    NSString *mode = modeNames[MIN((NSUInteger)2, (NSUInteger)[ROConfig sharedConfig].presetMode)];
    __block CFTimeInterval last = CACurrentMediaTime();
    NSTimer *timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        (void)t;
        CFTimeInterval now = CACurrentMediaTime();
        int frames = __atomic_exchange_n(&ROFrameCount, 0, __ATOMIC_RELAXED);
        task_vm_info_data_t info;
        mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
        double mb = 0;
        if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS)
            mb = info.phys_footprint / 1048576.0;
        hud.text = [NSString stringWithFormat:RO_STR(FPS_FMT), frames / MAX(0.001, now - last), mb, mode];
        last = now;
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];

    if (ROSafeModeTriggered) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:RO_STR(SAFE_T)
                                                                   message:RO_STR(SAFE_M)
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:RO_STR(OK) style:UIAlertActionStyleDefault handler:nil]];
        for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
            if (![sc isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)sc).windows) {
                if (w.isKeyWindow) { [w.rootViewController presentViewController:a animated:YES completion:nil]; return; }
            }
        }
    }
}

void ROInitializeUI(void);
void ROInitializeUI(void) {
    static dispatch_once_t once; dispatch_once(&once, ^{
        [ROPassThroughWindow initializeOverlay];
        dispatch_async(dispatch_get_main_queue(), ^{
            ROStartHUD();
            [[ROToggleGesture shared] start];
            [[ROToggleGesture shared] attach:[ROPassThroughWindow sharedWindow]];
        });
    });
}

__attribute__((constructor))
static void ROOptimizerEntry(void) {
    NSLog(@"[RobloxOptimizer] Initializing...");
    ROConfig *config = [ROConfig sharedConfig];
    NSLog(@"[RobloxOptimizer] Preset=%ld scale=%.2f maxTex=%lu",
          (long)config.presetMode, (double)config.resolutionScale,
          (unsigned long)config.maxTextureDimension);
    ROInstallFPSCap();
    ROSafeModeCheck();
    ROInstallSmoothing();
    if (config.presetMode != ROPresetModeBalanced) ROInstallMetalHooks();    ROInstallGameFontHook();
    ROInstallResolutionHooks();
                data_off_8386();

    NSError *err = nil;
    if (![ROFastFlags writeFastFlagsConfigurationWithError:&err])
        NSLog(@"[RobloxOptimizer] FastFlags write error: %@", err);

    __block id<NSObject> obs = nil;
    obs = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                           object:nil
                                                            queue:[NSOperationQueue mainQueue]
                                                       usingBlock:^(NSNotification *n) {
        (void)n;
        ROInitializeUI();
        if (obs) { [[NSNotificationCenter defaultCenter] removeObserver:obs]; obs = nil; }
    }];
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) {
            ROInitializeUI();
            if (obs) { [[NSNotificationCenter defaultCenter] removeObserver:obs]; obs = nil; }
        }
    });
}

NS_ASSUME_NONNULL_END
