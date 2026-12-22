// SPDX-License-Identifier: GPL-3.0-only
//
//  APNTelephony.m
//  Facet
//
//  The Settings app resets per-SIM UI APNs through CoreTelephonyClient's
//  resetUIConfiguredApns:completion: and resets all APNs through
//  resetAPNSettings:. Those symbols are private, so they are resolved by class
//  and selector at runtime. No CoreTelephony link dependency is required.
//

#import "APNTelephony.h"

#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <stdarg.h>

@class CTAPNClient;

@interface CTAPNClient : NSObject
- (id)getUIConfiguredApns:(id)context error:(NSError **)error;
- (void)resetUIConfiguredApns:(id)context completion:(void (^)(NSError *error))completion;
- (void)resetAPNSettings:(void (^)(NSError *error))completion;
@end

@interface CTAPNContext : NSObject
- (instancetype)initWithSlot:(long long)slot;
@end

static NSArray<NSString *> *APNCommCenterEntitlements(void) {
    NSArray<NSString *> *out = @[];
    void *security = dlopen("/System/Library/Frameworks/Security.framework/Security",
                            RTLD_LAZY | RTLD_LOCAL);
    if (!security) return out;
    typedef CFTypeRef (*CreateTask)(CFAllocatorRef);
    typedef CFTypeRef (*CopyEntitlement)(CFTypeRef, CFStringRef, CFErrorRef *);
    CreateTask create = (CreateTask)dlsym(security, "SecTaskCreateFromSelf");
    CopyEntitlement copy = (CopyEntitlement)dlsym(security, "SecTaskCopyValueForEntitlement");
    if (create && copy) {
        CFTypeRef task = create(NULL);
        if (task) {
            CFTypeRef value = copy(task, CFSTR("com.apple.CommCenter.fine-grained"), NULL);
            if (value) {
                if (CFGetTypeID(value) == CFArrayGetTypeID()) {
                    out = [(__bridge NSArray *)value copy];
                }
                CFRelease(value);
            }
            CFRelease(task);
        }
    }
    dlclose(security);
    return out ?: @[];
}

static void *APNCoreTelephonyHandle(void) {
    static void *handle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        handle = dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony",
                        RTLD_LAZY | RTLD_LOCAL);
    });
    return handle;
}

static void APNTelephonyLog(NSMutableArray<NSString *> *lines, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);
static void APNTelephonyLog(NSMutableArray<NSString *> *lines, NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    NSLog(@"[apn-telephony] %@", line);
    [lines addObject:line];
}

static NSDictionary *APNTelephonyFinish(NSMutableArray<NSString *> *lines,
                                        NSMutableDictionary<NSString *, id> *info,
                                        BOOL ok) {
    info[@"lines"] = [lines copy];
    info[@"ok"] = @(ok);
    return [info copy];
}

static BOOL APNTelephonyHasEntitlement(NSArray<NSString *> *entitlements, NSString *value) {
    for (id item in entitlements) {
        if ([item isKindOfClass:NSString.class] && [item isEqualToString:value]) return YES;
    }
    return NO;
}

static BOOL APNTelephonyPrepare(NSMutableArray<NSString *> *lines,
                                NSMutableDictionary<NSString *, id> *info,
                                NSInteger slot,
                                CTAPNClient **clientOut,
                                CTAPNContext **contextOut) {
    NSArray<NSString *> *entitlements = APNCommCenterEntitlements();
    info[@"entitlements"] = entitlements;
    BOOL canReset = APNTelephonyHasEntitlement(entitlements, @"preferences-reset");
    BOOL canWrite = APNTelephonyHasEntitlement(entitlements, @"preferences-write");
    BOOL canCarrier = APNTelephonyHasEntitlement(entitlements, @"carrier-settings");
    info[@"hasPreferencesReset"] = @(canReset);
    info[@"hasPreferencesWrite"] = @(canWrite);
    info[@"hasCarrierSettings"] = @(canCarrier);
    APNTelephonyLog(lines, @"fine-grained entitlements=%@ (reset=%d write=%d carrier=%d)",
                    entitlements, canReset, canWrite, canCarrier);

    if (!APNCoreTelephonyHandle()) {
        APNTelephonyLog(lines, @"CoreTelephony.framework could not be loaded");
        return NO;
    }
    Class clientClass = NSClassFromString(@"CoreTelephonyClient");
    Class contextClass = NSClassFromString(@"CTXPCServiceSubscriptionContext");
    if (!clientClass || !contextClass) {
        APNTelephonyLog(lines, @"CoreTelephonyClient or CTXPCServiceSubscriptionContext is unavailable");
        return NO;
    }
    if (![contextClass instancesRespondToSelector:@selector(initWithSlot:)]) {
        APNTelephonyLog(lines, @"CTXPCServiceSubscriptionContext does not implement initWithSlot:");
        return NO;
    }
    id client = nil;
    id context = nil;
    @try {
        client = [[clientClass alloc] init];
        context = [[contextClass alloc] initWithSlot:(long long)slot];
    } @catch (NSException *exception) {
        APNTelephonyLog(lines, @"CoreTelephony client/context creation threw %@: %@",
                        exception.name, exception.reason ?: @"");
        return NO;
    }
    if (!client || !context) {
        APNTelephonyLog(lines, @"could not create the CoreTelephony client or SIM context");
        return NO;
    }
    if (clientOut) *clientOut = client;
    if (contextOut) *contextOut = context;
    info[@"slot"] = @(slot);
    return YES;
}

NSDictionary *hd_apn_telephony_probe(NSInteger slot) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    CTAPNClient *client = nil;
    CTAPNContext *context = nil;
    if (!APNTelephonyPrepare(lines, info, slot, &client, &context)) {
        return APNTelephonyFinish(lines, info, NO);
    }
    NSError *error = nil;
    id result = nil;
    @try {
        result = [client getUIConfiguredApns:context error:&error];
    } @catch (NSException *exception) {
        APNTelephonyLog(lines, @"getUIConfiguredApns threw %@: %@", exception.name, exception.reason ?: @"");
        return APNTelephonyFinish(lines, info, NO);
    }
    info[@"resultDescription"] = result ? [result description] : @"";
    info[@"error"] = error.localizedDescription ?: @"";
    APNTelephonyLog(lines, @"getUIConfiguredApns slot=%ld result=%@ error=%@",
                    (long)slot, result ?: @"(nil)", error.localizedDescription ?: @"(none)");
    BOOL ok = (error == nil && result != nil);
    return APNTelephonyFinish(lines, info, ok);
}

NSDictionary *hd_apn_telephony_reset(NSInteger slot, BOOL all) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    info[@"all"] = @(all);
    CTAPNClient *client = nil;
    CTAPNContext *context = nil;
    if (!APNTelephonyPrepare(lines, info, slot, &client, &context)) {
        return APNTelephonyFinish(lines, info, NO);
    }
    SEL selector = all ? @selector(resetAPNSettings:) : @selector(resetUIConfiguredApns:completion:);
    if (![client respondsToSelector:selector]) {
        APNTelephonyLog(lines, @"%@ is not implemented by this CoreTelephonyClient", NSStringFromSelector(selector));
        return APNTelephonyFinish(lines, info, NO);
    }

    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSError *resetError = nil;
    __block BOOL completed = NO;
    @try {
        if (all) {
            [client resetAPNSettings:^(NSError *error) {
                resetError = error;
                completed = YES;
                dispatch_semaphore_signal(semaphore);
            }];
        } else {
            [client resetUIConfiguredApns:context completion:^(NSError *error) {
                resetError = error;
                completed = YES;
                dispatch_semaphore_signal(semaphore);
            }];
        }
    } @catch (NSException *exception) {
        APNTelephonyLog(lines, @"%@ threw %@: %@", NSStringFromSelector(selector),
                        exception.name, exception.reason ?: @"");
        return APNTelephonyFinish(lines, info, NO);
    }
    long waited = dispatch_semaphore_wait(semaphore,
                                          dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC));
    info[@"completed"] = @(completed);
    info[@"error"] = resetError.localizedDescription ?: @"";
    if (waited != 0) {
        APNTelephonyLog(lines, @"%@ timed out after 8s", NSStringFromSelector(selector));
        return APNTelephonyFinish(lines, info, NO);
    }
    APNTelephonyLog(lines, @"%@ completed=%d error=%@", NSStringFromSelector(selector),
                    completed, resetError.localizedDescription ?: @"(none)");
    BOOL ok = completed && resetError == nil;
    return APNTelephonyFinish(lines, info, ok);
}
