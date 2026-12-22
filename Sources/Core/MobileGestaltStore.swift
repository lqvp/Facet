// SPDX-License-Identifier: GPL-3.0-only
//
//  MobileGestaltStore.swift
//  Swift wrapper around the MobileGestalt cache access ported from
//  huami1314/splork (GPL-3.0). See THIRD_PARTY_NOTICES.md.
//

import Foundation

struct MobileGestaltCacheInfo: Equatable {
    var cacheUUID = ""
    var cacheExtraCount = 0
    var regionCode = ""
    var productType = ""
    var plistBytes = 0
    var mode = ""
    var osVersion = ""
    var appGroup = ""
    var cachesWritable = false
    var hasBackup = false
    var backupPath = ""
    var attempts = 0
    var raceWin = false
    var legacyWin = false
}

struct MobileGestaltOperationResult {
    let ok: Bool
    let raw: [String: Any]
    let lines: [String]
    let info: MobileGestaltCacheInfo
}

enum MobileGestaltStore {
    static let regionKey = "h63QSdBCiT/z0WU6rdQv6Q"

    /// The ObjC side owns a temporary App Group swap / container query. Keep
    /// every call on one serial queue so two operations never overlap.
    private static let queue = DispatchQueue(label: "com.huami.facet.mobilegestalt", qos: .userInitiated)

    static var backupPath: String {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Facet/MobileGestalt-original.plist").path
    }

    static var hasBackup: Bool {
        FileManager.default.fileExists(atPath: backupPath)
    }

    static func readInfo() -> MobileGestaltOperationResult {
        run { hd_cache_read_info() }
    }

    static func rwTest() -> MobileGestaltOperationResult {
        run { hd_cache_rw_test() }
    }

    static func writeRegion(_ code: String) -> MobileGestaltOperationResult {
        run { hd_cache_write_region(code) }
    }

    static func restoreBackup() -> MobileGestaltOperationResult {
        run { hd_cache_restore_backup() }
    }

    private static func run(_ operation: @escaping () -> Any?) -> MobileGestaltOperationResult {
        queue.sync {
            // The sandboxed route calls hd_photos_grant, which shares the
            // shim's single XPC reply slot with every other hotd0g feature.
            let raw = Hotd0g.withTransportLock { dictionary(operation()) }
            return MobileGestaltOperationResult(
                ok: bool(raw, "ok"),
                raw: raw,
                lines: raw["lines"] as? [String] ?? [],
                info: parse(raw)
            )
        }
    }

    private static func dictionary(_ value: Any?) -> [String: Any] {
        if let value = value as? [String: Any] { return value }
        if let value = value as? NSDictionary {
            var out: [String: Any] = [:]
            for (key, item) in value {
                if let key = key as? String { out[key] = item }
            }
            return out
        }
        return [:]
    }

    private static func bool(_ raw: [String: Any], _ key: String) -> Bool {
        if let number = raw[key] as? NSNumber { return number.boolValue }
        return raw[key] as? Bool ?? false
    }

    private static func int(_ raw: [String: Any], _ key: String) -> Int {
        if let number = raw[key] as? NSNumber { return number.intValue }
        return raw[key] as? Int ?? 0
    }

    private static func parse(_ raw: [String: Any]) -> MobileGestaltCacheInfo {
        var info = MobileGestaltCacheInfo()
        info.cacheUUID = raw["cacheUUID"] as? String ?? ""
        info.cacheExtraCount = int(raw, "cacheExtraCount")
        info.regionCode = raw["regionCode"] as? String ?? ""
        info.productType = raw["productType"] as? String ?? ""
        info.plistBytes = int(raw, "plistBytes")
        info.mode = raw["mode"] as? String ?? ""
        info.osVersion = raw["os"] as? String ?? ""
        info.appGroup = raw["group"] as? String ?? ""
        info.cachesWritable = bool(raw, "cachesWritable")
        info.hasBackup = bool(raw, "backupExists") || hasBackup
        info.backupPath = raw["backupPath"] as? String ?? backupPath
        info.attempts = int(raw, "attempts")
        info.raceWin = bool(raw, "raceWin")
        info.legacyWin = bool(raw, "legacyWin")
        return info
    }
}
