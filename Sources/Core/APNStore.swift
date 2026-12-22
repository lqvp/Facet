// SPDX-License-Identifier: GPL-3.0-only
//
//  APNStore.swift
//  Facet
//
//  Swift wrapper around the APN / CommCenter preference helpers in
//  CacheTokenAccess.m and APNTelephony.m.
//

import Foundation

struct APNEntry: Identifiable, Equatable {
    let name: String
    let path: String
    let exists: Bool
    let size: Int
    let modeString: String
    let uid: Int
    let gid: Int
    let readable: Bool
    let writable: Bool
    let isLink: Bool
    let plistKeys: [String]
    let plistAPNKeys: [String]

    var id: String { name }
}

struct APNProbeInfo: Equatable {
    var route = "none"
    var tokenPath = ""
    var appGroup = ""
    var groups: [String] = []
    var directGrantStage = ""
    var directGrantDetail = ""
    var dirExists = false
    var dirReadable = false
    var dirWritable = false
    var dirMode = ""
    var dirUID = 0
    var dirGID = 0
    var createProbe = false
    var createProbeErrno = 0
    var entries: [APNEntry] = []
    var apnFiles: [APNEntry] = []
    var osVersion = ""
}

struct APNOperationResult {
    let ok: Bool
    let raw: [String: Any]
    let lines: [String]
    let info: APNProbeInfo
    let backupPath: String
    let saved: [String]
    let deleted: [String]
    let failed: [String]
    let restored: [String]
}

enum APNStore {
    private static let queue = DispatchQueue(label: "com.huami.facet.apn", qos: .userInitiated)

    static var backups: [String] {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let base = documents.appendingPathComponent("Facet")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? []
        return names
            .filter { $0.hasPrefix("APN-backup-") }
            .sorted(by: >)
            .map { base.appendingPathComponent($0).path }
    }

    static func probe() -> APNOperationResult {
        run { hd_apn_probe() }
    }

    static func backup(names: [String]) -> APNOperationResult {
        run { hd_apn_backup(names) }
    }

    static func delete(names: [String], backupDirectory: String) -> APNOperationResult {
        run { hd_apn_delete(names, backupDirectory) }
    }

    static func restore(backupDirectory: String) -> APNOperationResult {
        run { hd_apn_restore(backupDirectory) }
    }

    static func telephonyProbe(slot: Int) -> APNOperationResult {
        run { hd_apn_telephony_probe(slot) }
    }

    static func telephonyReset(slot: Int, all: Bool) -> APNOperationResult {
        run { hd_apn_telephony_reset(slot, all) }
    }

    private static func run(_ operation: @escaping () -> Any?) -> APNOperationResult {
        queue.sync {
            // Every sandboxed APN operation calls into the hotd0g shim. Keep
            // its single XPC reply slot serialized with the other Facet tools.
            let raw = Hotd0g.withTransportLock { dictionary(operation()) }
            let info = parse(raw)
            return APNOperationResult(
                ok: bool(raw, "ok"),
                raw: raw,
                lines: raw["lines"] as? [String] ?? [],
                info: info,
                backupPath: string(raw, "backupPath"),
                saved: strings(raw, "saved"),
                deleted: strings(raw, "deleted"),
                failed: strings(raw, "failed"),
                restored: strings(raw, "restored")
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

    private static func string(_ raw: [String: Any], _ key: String) -> String {
        raw[key] as? String ?? ""
    }

    private static func strings(_ raw: [String: Any], _ key: String) -> [String] {
        (raw[key] as? [Any])?.compactMap { $0 as? String } ?? []
    }

    private static func entry(_ raw: Any?) -> APNEntry? {
        let dict = dictionary(raw)
        guard let name = dict["name"] as? String, !name.isEmpty else { return nil }
        return APNEntry(
            name: name,
            path: string(dict, "path"),
            exists: bool(dict, "exists"),
            size: int(dict, "size"),
            modeString: string(dict, "modeString"),
            uid: int(dict, "uid"),
            gid: int(dict, "gid"),
            readable: bool(dict, "readable"),
            writable: bool(dict, "writable"),
            isLink: bool(dict, "isLink"),
            plistKeys: strings(dict, "plistKeys"),
            plistAPNKeys: strings(dict, "plistAPNKeys")
        )
    }

    private static func parse(_ raw: [String: Any]) -> APNProbeInfo {
        var info = APNProbeInfo()
        info.route = string(raw, "route")
        info.tokenPath = string(raw, "tokenPath")
        info.groups = strings(raw, "groups")
        let chosenGroup = string(raw, "appGroup")
        info.appGroup = chosenGroup.isEmpty ? (info.groups.first ?? "") : chosenGroup
        info.directGrantStage = string(raw, "directGrantStage")
        info.directGrantDetail = string(raw, "directGrantDetail")
        info.osVersion = string(raw, "os")
        info.createProbe = bool(raw, "createProbe")
        info.createProbeErrno = int(raw, "createProbeErrno")
        let dir = dictionary(raw["dirStatus"])
        info.dirExists = bool(dir, "exists")
        info.dirReadable = bool(dir, "readable")
        info.dirWritable = bool(dir, "writable")
        info.dirMode = string(dir, "modeString")
        info.dirUID = int(dir, "uid")
        info.dirGID = int(dir, "gid")
        info.entries = ((raw["entries"] as? [Any]) ?? []).compactMap { entry($0) }
        info.apnFiles = ((raw["apnFiles"] as? [Any]) ?? []).compactMap { entry($0) }
        return info
    }
}
