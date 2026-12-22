// SPDX-License-Identifier: GPL-3.0-only
//
//  MobileGestaltTool.swift
//  MobileGestalt cache inspector / writer ported from huami1314/splork.
//

import SwiftUI

struct MobileGestaltTool: View {
    @State private var info: MobileGestaltCacheInfo?
    @State private var lines: [String] = []
    @State private var regionCode = "LL"
    @State private var didLoadRegion = false
    @State private var hasBackup = MobileGestaltStore.hasBackup
    @State private var busy = false
    @State private var busyTitle = ""
    @State private var alertMessage: String?
    @State private var confirmWrite = false
    @State private var confirmRestore = false

    var body: some View {
        List {
            Section {
                LabeledContent(L("Mode"), value: modeText)
                if let info, !info.appGroup.isEmpty {
                    LabeledContent(L("App Group"), value: info.appGroup)
                }
                LabeledContent(L("Writable"), value: (info?.cachesWritable ?? false) ? L("Yes") : L("No"))
            } header: {
                Text(L("Access"))
            } footer: {
                Text(L("Sandboxed builds need a signed App Group entitlement (com.apple.security.application-groups); the TrollStore build reads and writes the cache directly. On iOS 27.3 and later the sandbox-token route briefly swaps the App Group container root to win a race with containermanagerd."))
            }

            Section {
                if let info {
                    LabeledContent("CacheUUID", value: info.cacheUUID.isEmpty ? "-" : info.cacheUUID)
                    LabeledContent(L("CacheExtra entries"), value: "\(info.cacheExtraCount)")
                    LabeledContent(L("Region code"), value: info.regionCode.isEmpty ? "-" : info.regionCode)
                    LabeledContent(L("Product type"), value: info.productType.isEmpty ? "-" : info.productType)
                    LabeledContent(L("Plist size"), value: ByteCountFormatter.string(fromByteCount: Int64(info.plistBytes), countStyle: .file))
                } else {
                    Text(L("Tap “Read cache info” to inspect the cache."))
                        .foregroundStyle(.secondary)
                }
                Button {
                    run(L("Reading cache…"), { MobileGestaltStore.readInfo() }) { result in
                        if !result.ok {
                            alertMessage = L("Could not read the MobileGestalt cache. See Output for details.")
                        }
                    }
                } label: {
                    Label(L("Read cache info"), systemImage: "info.circle")
                }
                .disabled(busy)
            } header: {
                Text(L("Cache information"))
            }

            Section {
                Button {
                    run(L("Testing cache read/write…"), { MobileGestaltStore.rwTest() }) { result in
                        alertMessage = result.ok
                            ? L("Cache read/write test passed. The cache was left unchanged.")
                            : L("Cache read/write test failed. See Output for details.")
                    }
                } label: {
                    Label(L("Test cache R/W (reversible)"), systemImage: "arrow.left.arrow.right")
                }
                .disabled(busy)
            } footer: {
                Text(L("Opens the MobileGestalt plist read-write, writes the original bytes back, flips one byte, verifies the change, then restores the original bytes and verifies the readback."))
            }

            Section {
                TextField(L("Region code"), text: $regionCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button {
                    confirmWrite = true
                } label: {
                    Label(L("Write region code"), systemImage: "pencil")
                }
                .disabled(busy || regionCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text(L("Write"))
            } footer: {
                Text(L("Updates CacheExtra region key h63QSdBCiT/z0WU6rdQv6Q and verifies readback. The original plist is backed up before the first write. Restart the device for the change to take effect."))
            }

            Section(L("Backup")) {
                LabeledContent(L("Original cache backed up")) {
                    if hasBackup {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Image(systemName: "circle.dashed").foregroundStyle(.secondary)
                    }
                }
                Button(role: .destructive) {
                    confirmRestore = true
                } label: {
                    Label(L("Restore original cache backup"), systemImage: "arrow.uturn.backward")
                }
                .disabled(busy || !hasBackup)
            }

            Section {
                if lines.isEmpty {
                    Text(L("No output yet.")).foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        Text(lines.joined(separator: "\n"))
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 260)
                    Button(L("Clear")) { lines = [] }
                }
            } header: {
                Text(L("Output"))
            }
        }
        .navigationTitle(L("MobileGestalt"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if info == nil {
                run(L("Reading cache…"), { MobileGestaltStore.readInfo() }) { _ in }
            }
        }
        .overlay { if busy { BusyOverlay(title: busyTitle, log: lines) } }
        .alert(Brand.name, isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button(L("OK")) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
        .confirmationDialog(L("Write region code?"), isPresented: $confirmWrite, titleVisibility: .visible) {
            Button(L("Write"), role: .destructive) {
                let code = regionCode.trimmingCharacters(in: .whitespacesAndNewlines)
                run(L("Writing region code…"), { MobileGestaltStore.writeRegion(code) }) { result in
                    alertMessage = result.ok
                        ? L("Region code written. Restart the device to apply.")
                        : L("Could not write the region code. See Output for details.")
                }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("Restore original MobileGestalt cache?"), isPresented: $confirmRestore, titleVisibility: .visible) {
            Button(L("Restore"), role: .destructive) {
                run(L("Restoring cache…"), { MobileGestaltStore.restoreBackup() }) { result in
                    alertMessage = result.ok
                        ? L("Original MobileGestalt cache restored. Restart the device to apply.")
                        : L("Could not restore the MobileGestalt cache. See Output for details.")
                }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
    }

    private var modeText: String {
        switch info?.mode {
        case "direct": return L("Direct (TrollStore)")
        case "race": return L("Sandbox token (race)")
        case "legacy": return L("Sandbox token (legacy)")
        default: return "-"
        }
    }

    private func run(_ title: String,
                     _ operation: @escaping () -> MobileGestaltOperationResult,
                     completion: @escaping (MobileGestaltOperationResult) -> Void) {
        guard !busy else { return }
        busy = true
        busyTitle = title
        Task {
            let result = await Task.detached(priority: .userInitiated) { operation() }.value
            lines = result.lines
            info = result.info
            hasBackup = result.info.hasBackup || MobileGestaltStore.hasBackup
            if !didLoadRegion, !result.info.regionCode.isEmpty {
                regionCode = result.info.regionCode
                didLoadRegion = true
            }
            for line in result.lines {
                FacetLog.shared.append("[mg] \(line)")
            }
            busy = false
            completion(result)
        }
    }
}
