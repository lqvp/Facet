// SPDX-License-Identifier: GPL-3.0-only
//
//  APNTelephony.h
//  Facet
//
//  Optional diagnostic / reset path for the CoreTelephony UI-configured APN
//  settings. These private XPC calls are normally gated by the
//  com.apple.CommCenter.fine-grained entitlement, so signed sideloaded builds
//  usually cannot use them. The tool reports the entitlement state and the
//  returned error instead of assuming success.
//

#ifndef APNTelephony_h
#define APNTelephony_h

#import <Foundation/Foundation.h>

NSDictionary *hd_apn_telephony_probe(NSInteger slot);
NSDictionary *hd_apn_telephony_reset(NSInteger slot, BOOL all);

#endif /* APNTelephony_h */
