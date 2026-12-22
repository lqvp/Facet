// SPDX-License-Identifier: GPL-3.0-only
//
//  APNTool.swift
//  Facet
//
//  SIM APN / CommCenter preference inspector and deleter for sandboxed
//  iOS 27.3 builds. The sandbox token route is shared with the MobileGestalt
//  tool; the CoreTelephony reset path is diagnostic because it needs a private
//  entitlement that normal signed builds do not carry.
//

import SwiftUI

struct APNTool: View {
    @State private var info: APNProbeInfo?
    @State private var lines: [String] = []
    @State private var busy = false
    @State private var busyTitle = ""
    @State private var alertMessage: String?
    @State private var selected: Set<String> = []
    @State private var backupPath = ""
    @State private var backups: [String] = []
    @State private var backupToRestore = ""
    @State private var confirmDelete = false
    @State private var confirmRestore = false
    @State private var confirmTelephonySlot = false
    @State private var confirmTelephonyAll = false
    @State private var slot = 1
    @State private var telephonyResult = ""

    private let defaultSelectedNames: Set<String> = [
        "com.apple.commcenter.attach_apn.plist",
        "com.apple.commcenter.omadm_apns.plist",
        "com.apple.commcenter.device_specific_nobackup.plist",
        "com.apple.commcenter.carrier_bundle.plist",
        "com.apple.telephony.overrides.plist",
    ]

    var body: some View {
        List {
            Section {
                if let info {
                    LabeledContent(L("Route"), value: routeText(info.route))
                    LabeledContent(L("App Group"), value: info.appGroup.isEmpty ? "-" : info.appGroup)
                    LabeledContent(L("Token path"), value: info.tokenPath.isEmpty ? "-" : info.tokenPath)
                    LabeledContent(L("Direct grant"), value: directGrantText(info))
                } else {
                    Text(L("Tap “Scan” to inspect CommCenter preferences."))
                        .foregroundStyle(.secondary)
                }
                Button {
                    scan()
                } label: {
                    Label(L("Scan"), systemImage: "magnifyingglass")
                }
                .disabled(busy)
            } header: {
                Text(L("Access"))
            } footer: {
                Text(L("A signed App Group is required for the iOS 27.3 container race. On iOS 27.3 and later the hotd0g parent grant also needs com.apple.developer.siri (or the VoiceShortcuts mach-lookup exception). Without those, the scan shows the failing stage and detail."))
            }

            if let info {
                Section {
                    LabeledContent(L("Directory"), value: "/private/var/wireless/Library/Preferences")
                    LabeledContent(L("Exists"), value: info.dirExists ? L("Yes") : L("No"))
                    LabeledContent(L("Readable"), value: info.dirReadable ? L("Yes") : L("No"))
                    LabeledContent(L("Writable"), value: info.dirWritable ? L("Yes") : L("No"))
                    LabeledContent(L("Mode"), value: info.dirMode.isEmpty ? "-" : info.dirMode)
                    LabeledContent(L("Owner"), value: "\(info.dirUID):\(info.dirGID)")
                    LabeledContent(L("Create/unlink probe"), value: probeText(info))
                } header: {
                    Text(L("CommCenter preferences"))
                } footer: {
                    Text(L("Deleting a file needs write permission on this directory. The create/unlink probe is a harmless temporary file; a failure is shown with its errno. CommCenter keeps its own in-memory copy, so reboot after changing or deleting these files."))
                }
            }

            if let info, !info.apnFiles.isEmpty {
                Section {
                    ForEach(info.apnFiles) { entry in
                        fileRow(entry)
                    }
                    HStack {
                        Button(L("Select APN files")) {
                            selected = Set(info.apnFiles.filter { $0.exists }.map(\.name))
                        }
                        .disabled(busy)
                        Spacer()
                        Button(L("Clear selection")) {
                            selected.removeAll()
                        }
                        .disabled(busy)
                    }
                    .font(.footnote)
                } header: {
                    Text(L("APN-related files"))
                } footer: {
                    Text(L("Files marked APN keys contain top-level keys whose names look like apn/carrier/mms/internet. The four CommCenter APN files plus telephony overrides are selected by default. com.apple.commcenter.plist and com.apple.commcenter.data.plist also hold SIM identity; select them only if you need to."))
                }
            }

            Section {
                Button {
                    guard !selected.isEmpty else {
                        alertMessage = L("Select at least one APN file first.")
                        return
                    }
                    let names = Array(selected).sorted()
                    run(L("Backing up…"), { APNStore.backup(names: names) }) { result in
                        if result.ok {
                            backupPath = result.backupPath
                            backups = APNStore.backups
                            backupToRestore = backups.first ?? ""
                            alertMessage = L("Backup saved. Review it before deleting.")
                        } else {
                            alertMessage = L("Could not back up the selected files. See Output for details.")
                        }
                    }
                } label: {
                    Label(L("Back up selected"), systemImage: "square.and.arrow.up")
                }
                .disabled(busy || selected.isEmpty)

                Button(role: .destructive) {
                    guard !selected.isEmpty else {
                        alertMessage = L("Select at least one APN file first.")
                        return
                    }
                    guard !backupPath.isEmpty else {
                        alertMessage = L("Back up the selected files first. Deletion requires a matching backup.")
                        return
                    }
                    confirmDelete = true
                } label: {
                    Label(L("Delete selected"), systemImage: "trash")
                }
                .disabled(busy || selected.isEmpty || backupPath.isEmpty)

                if !backupPath.isEmpty {
                    Text(backupPath)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } header: {
                Text(L("Backup and delete"))
            } footer: {
                Text(L("Deletion verifies that every selected file has a backup first. It removes only the selected files under /private/var/wireless/Library/Preferences, and then a reboot is required for CommCenter to forget the old values."))
            }

            Section {
                if backups.isEmpty {
                    Text(L("No APN backups yet."))
                        .foregroundStyle(.secondary)
                } else {
                    Picker(L("Backup"), selection: $backupToRestore) {
                        ForEach(backups, id: \.self) { path in
                            Text(URL(fileURLWithPath: path).lastPathComponent).tag(path)
                        }
                    }
                    Button(role: .destructive) {
                        guard !backupToRestore.isEmpty else { return }
                        confirmRestore = true
                    } label: {
                        Label(L("Restore selected backup"), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(busy || backupToRestore.isEmpty)
                }
            } header: {
                Text(L("Restore"))
            } footer: {
                Text(L("Restore writes the backed-up bytes back to the same file names. The file will be owned by the app user rather than _wireless; CommCenter can still read a world-readable file, but reboot and verify cellular settings after restoring."))
            }

            Section {
                Picker(L("SIM slot"), selection: $slot) {
                    Text("1").tag(1)
                    Text("2").tag(2)
                }
                .pickerStyle(.segmented)
                Button {
                    let currentSlot = slot
                    run(L("Reading UI-configured APNs…"), { APNStore.telephonyProbe(slot: currentSlot) }) { result in
                        telephonyResult = result.raw["resultDescription"] as? String ?? ""
                        alertMessage = result.ok
                            ? L("Read UI-configured APNs. See Output for details.")
                            : L("CoreTelephony refused the read. The entitlement state and error are in Output.")
                    }
                } label: {
                    Label(L("Read UI-configured APNs"), systemImage: "list.bullet")
                }
                .disabled(busy)

                Button(role: .destructive) {
                    confirmTelephonySlot = true
                } label: {
                    Label(String(format: L("Reset UI-configured APNs for slot %d"), Int32(slot)),
                          systemImage: "arrow.counterclockwise")
                }
                .disabled(busy)

                Button(role: .destructive) {
                    confirmTelephonyAll = true
                } label: {
                    Label(L("Reset all APN settings"), systemImage: "exclamationmark.triangle")
                }
                .disabled(busy)

                if !telephonyResult.isEmpty {
                    Text(telephonyResult)
                        .font(.system(.caption2, design: .monospaced))
                        .lineLimit(8)
                        .textSelection(.enabled)
                }
            } header: {
                Text(L("CoreTelephony reset"))
            } footer: {
                Text(L("These are the private calls Settings uses. They normally require com.apple.CommCenter.fine-grained (preferences-reset/preferences-write/carrier-settings). A normal signed IPA usually lacks that entitlement, so this section is diagnostic unless your profile carries it. A successful reset still needs a reboot."))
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
                    .frame(maxHeight: 280)
                    Button(L("Clear")) { lines = [] }
                }
            } header: {
                Text(L("Output"))
            }
        }
        .navigationTitle(L("SIM APN"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            backups = APNStore.backups
            backupToRestore = backups.first ?? ""
            if info == nil { scan() }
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
        .confirmationDialog(L("Delete selected APN files?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("Delete"), role: .destructive) {
                let names = Array(selected).sorted()
                let backup = backupPath
                run(L("Deleting…"), {
                    APNStore.delete(names: names, backupDirectory: backup)
                }) { result in
                    if result.ok {
                        if let current = info {
                            var updated = current
                            updated.apnFiles.removeAll { result.deleted.contains($0.name) }
                            info = updated
                        }
                        selected.subtract(result.deleted)
                        alertMessage = L("Selected files deleted. Reboot the device, then check Cellular settings.")
                    } else {
                        alertMessage = L("Deletion failed. Check the errno in Output; a permission failure means this iOS build does not let the app write to /var/wireless.")
                    }
                }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("Restore selected APN backup?"), isPresented: $confirmRestore, titleVisibility: .visible) {
            Button(L("Restore"), role: .destructive) {
                let backup = backupToRestore
                run(L("Restoring…"), { APNStore.restore(backupDirectory: backup) }) { result in
                    if result.ok {
                        info = nil
                        selected.removeAll()
                        alertMessage = L("Backup restored. Reboot the device and verify Cellular settings.")
                    } else {
                        alertMessage = L("Restore failed. See Output for details.")
                    }
                }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("Reset UI-configured APNs for this SIM?"), isPresented: $confirmTelephonySlot, titleVisibility: .visible) {
            Button(L("Reset"), role: .destructive) {
                let currentSlot = slot
                run(L("Resetting UI-configured APNs…"), { APNStore.telephonyReset(slot: currentSlot, all: false) }) { result in
                    telephonyResult = ""
                    alertMessage = result.ok
                        ? L("CoreTelephony accepted the reset. Reboot and check Cellular settings.")
                        : L("CoreTelephony refused the reset. See Output for the error and entitlement state.")
                }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("Reset all APN settings?"), isPresented: $confirmTelephonyAll, titleVisibility: .visible) {
            Button(L("Reset all"), role: .destructive) {
                let currentSlot = slot
                run(L("Resetting all APN settings…"), { APNStore.telephonyReset(slot: currentSlot, all: true) }) { result in
                    telephonyResult = ""
                    alertMessage = result.ok
                        ? L("CoreTelephony accepted the reset. Reboot and check Cellular settings.")
                        : L("CoreTelephony refused the reset. See Output for the error and entitlement state.")
                }
            }
            Button(L("Cancel"), role: .cancel) {}
        }
    }

    private func routeText(_ route: String) -> String {
        switch route {
        case "direct": return L("Direct (TrollStore)")
        case "bookmark": return L("Sandbox token (bookmark)")
        case "race": return L("Sandbox token (iOS 27.3 race)")
        case "none": return L("Not obtained")
        default: return route
        }
    }

    private func directGrantText(_ info: APNProbeInfo) -> String {
        if info.directGrantStage.isEmpty { return "-" }
        return info.directGrantDetail.isEmpty ? info.directGrantStage : "\(info.directGrantStage): \(info.directGrantDetail)"
    }

    private func probeText(_ info: APNProbeInfo) -> String {
        if info.createProbe { return L("Passed") }
        if info.createProbeErrno != 0 { return "\(L("Failed")) (errno \(info.createProbeErrno))" }
        return L("Not attempted")
    }

    @ViewBuilder
    private func fileRow(_ entry: APNEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name)
                    .font(.system(.footnote, design: .monospaced))
                if entry.exists {
                    Text("\(entry.modeString) · \(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file)) · uid \(entry.uid) gid \(entry.gid)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("R:\(entry.readable ? L("Yes") : L("No"))  W:\(entry.writable ? L("Yes") : L("No"))\(entry.isLink ? "  symlink" : "")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if !entry.plistAPNKeys.isEmpty {
                        Text("APN keys: " + entry.plistAPNKeys.joined(separator: ", "))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(L("Not present"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Toggle("", isOn: Binding(
                get: { selected.contains(entry.name) },
                set: { if $0 { selected.insert(entry.name) } else { selected.remove(entry.name) } }
            ))
            .labelsHidden()
            .disabled(!entry.exists || busy)
        }
    }

    private func scan() {
        run(L("Scanning CommCenter preferences…"), { APNStore.probe() }, resetSelection: true) { result in
            if !result.ok {
                alertMessage = L("Could not access CommCenter preferences. See Output for the failing grant stage.")
            }
        }
    }

    private func run(_ title: String,
                     _ operation: @escaping () -> APNOperationResult,
                     resetSelection: Bool = false,
                     completion: @escaping (APNOperationResult) -> Void) {
        guard !busy else { return }
        busy = true
        busyTitle = title
        Task {
            let result = await Task.detached(priority: .userInitiated) { operation() }.value
            lines = result.lines
            if !result.info.entries.isEmpty || result.info.dirExists || !result.info.apnFiles.isEmpty {
                info = result.info
                if resetSelection {
                    selected = Set(result.info.apnFiles
                        .filter { $0.exists && defaultSelectedNames.contains($0.name) }
                        .map(\.name))
                }
            }
            if !result.backupPath.isEmpty {
                backupPath = result.backupPath
                backups = APNStore.backups
                if backupToRestore.isEmpty || !backups.contains(backupToRestore) {
                    backupToRestore = backups.first ?? ""
                }
            }
            for line in result.lines {
                FacetLog.shared.append("[apn] \(line)")
            }
            busy = false
            completion(result)
        }
    }

}
