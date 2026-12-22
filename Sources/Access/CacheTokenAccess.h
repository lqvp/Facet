// SPDX-License-Identifier: GPL-3.0-only
//
//  CacheTokenAccess.h
//  Facet
//
//  MobileGestalt cache access ported from huami1314/splork (GPL-3.0),
//  itself built on lostfnm/hotd0g. See THIRD_PARTY_NOTICES.md.
//
//  Produces access to
//  /private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches
//  with one ordinary signed App Group on sandboxed builds:
//
//  iOS <= 27.2: symlink the App Group's Library/Caches to the MobileGestalt
//               Caches directory, then issue class 7 / part 3 with type3 flags
//               (0x8100000000) and consume the returned scope.
//
//  iOS 27.3+:  hotd0g PhotosFileProvider grants write access to
//               /private/var/mobile/Containers/Shared/AppGroup. During a single
//               class 7 / part 3 query (0xA300000000), swap the App Group
//               container root to a symlink pointing at the MobileGestalt
//               container after verification and before token encoding.
//
//  Unsandboxed builds (TrollStore) skip the token route and open the plist
//  directly.
//
//  Both paths produce the same handle: com.apple.app-sandbox.read-write over
//  .../systemgroup.com.apple.mobilegestaltcache/Library/Caches.

#ifndef CacheTokenAccess_h
#define CacheTokenAccess_h

#import <Foundation/Foundation.h>

NSDictionary *hd_cache_read_info(void);
NSDictionary *hd_cache_rw_test(void);
NSDictionary *hd_cache_write_region(NSString *code);
NSDictionary *hd_cache_restore_backup(void);

// SIM APN / CommCenter preferences under /private/var/wireless/Library/Preferences.
// These use the same signed App Group token route as the MobileGestalt tool and
// additionally try the iOS 27.3+ container-root race through a staging
// directory whose Library/Caches symlink points at the target directory.
NSDictionary *hd_apn_probe(void);
NSDictionary *hd_apn_backup(NSArray<NSString *> *names);
NSDictionary *hd_apn_delete(NSArray<NSString *> *names, NSString *backupDirectory);
NSDictionary *hd_apn_restore(NSString *backupDirectory);

#endif /* CacheTokenAccess_h */
