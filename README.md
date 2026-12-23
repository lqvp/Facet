<p align="center">
  <img src="Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="Facet" width="112" height="112">
</p>

<h1 align="center">Facet</h1>

<p align="center">
  <a href="https://github.com/lqvp/Facet/releases/latest"><img src="https://img.shields.io/badge/version-0.2.6-blue" alt="Version"></a>
  <a href="#download"><img src="https://img.shields.io/badge/iOS-26.0%E2%80%9327.4%20beta-black?logo=apple" alt="Platform"></a>
  <a href="https://github.com/lqvp/Facet"><img src="https://img.shields.io/badge/Swift-SwiftUI-orange?logo=swift" alt="SwiftUI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPLv3-blue" alt="License"></a>
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README_ZH-CN.md">简体中文</a>
</p>

> **Fork note:** This public fork adds the iOS 27.3 MobileGestalt and SIM APN tools. The ad-hoc-signed IPA (not developer-signed) is published in [this fork's Releases](https://github.com/lqvp/Facet/releases/latest). It is not an upstream release.

An iOS customization utility for Wallet card artwork, custom app icons, app badges, status bar overrides, camera switches, system tweaks, call recording tones, Shortcuts, and Control Center widgets. Supports **iOS 26.0–27.4 beta** and **TrollStore** devices. Developed by [huamidev](https://github.com/huami1314).

## Features

| Category | Tools |
| --- | --- |
| Wallet Card Face | Browse Wallet passes, card detail page, interactive drag & pinch-to-zoom crop (`1536×969`), 50+ built-in gallery designs, text overlay, bulk apply, automatic backup & one-tap restore |
| AirDrop | Remove the 10-minute “Everyone” timeout across all regions (including CN models), optional direct “Everyone” switch & one-tap restore |
| Watch Pairing | Bidirectional `NanoRegistry` cross-version unlock: pair newer watchOS on current iOS or revive retired Apple Watch models on newer iOS |
| Liquid Glass | Live preview, per-surface specular rim highlight removal (Dock / Folders / Widgets), clear-glass shadow removal, force Liquid Glass on legacy or opted-out apps, opacity fine-tuning |
| CarPlay Wallpaper | Preview & replace CarPlay Dark and Light `.cpbitmap` wallpapers (single or batch) at native dimensions with automatic backups |
| Passcode Theme | Import ZIP / `.passthm` digit artwork, preview all ten keys, inspect system caches automatically, apply with verified backups, restore saved artwork, and optionally refresh SpringBoard |
| Custom App Icons | Replace Home Screen app icons with square drag/zoom crop, auto-hide original apps in place, single or full layout restore |
| App Badges | Customize any app's Home Screen red badge (number or text), or clear all badges at once |
| Status Bar | Carrier name (dual-SIM), network type (`5G` / `5GA` / `5G+` / `4G` / `LTE` / Satellite, iOS 27+), cellular bars, clock text, battery percentage, Wi-Fi bars, hide system icons (VPN, Location, Rotation Lock, Alarm, Silent Bell, Focus, Bluetooth on iOS 27+), one-tap restore |
| Camera | Verified native Camera switches (Live histogram, Telephoto zoom PIP, Viewfinder pro indicators / shutter speed / white balance, Dual front & rear video) |
| System Tweaks | Show seconds in system time (`HH:mm:ss`, Date & Time — does not affect status bar), status bar build version, freeze Clock icon second hand, Metal performance HUD, accessory developer mode |
| Call Recording Tones | Silence call recording start/stop disclosure tones, automatic backup & restore |
| MobileGestalt | Inspect the MobileGestalt cache plist, run a reversible read/write test, change the region code with automatic backup and restore (TrollStore accesses it directly; sandboxed builds need an App Group entitlement) |
| SIM APN | Inspect CommCenter's APN-related plists under `/private/var/wireless/Library/Preferences`, back them up, delete selected files, and optionally probe/reset the UI-configured APNs through CoreTelephony (signed builds need an App Group and, on iOS 27.3+, `com.apple.developer.siri`; the CoreTelephony reset calls usually need `com.apple.CommCenter.fine-grained`) |
| Shortcuts & Control Center | App Intents (Clear Badges & Respring, Clear All App Badges, Clear App Badge for a single app, Refresh SpringBoard) & iOS 18+ Control Center widgets |
| Refresh SpringBoard | Built-in NeoSpring respring |
| Diagnostics & Languages | Built-in log viewer; English, Simplified Chinese, Traditional Chinese |

### Switch Operation & Verification Guide (PDF)

- **English**: [`docs/Facet_Switches_Verification_Guide_EN.pdf`](docs/Facet_Switches_Verification_Guide_EN.pdf)
- **简体中文**: [`docs/Facet_Switches_Verification_Guide_ZH.pdf`](docs/Facet_Switches_Verification_Guide_ZH.pdf)

### Passcode Theme

Open **Tools → Passcode Theme**. This tool uses the same native Form sections and action rows as the other Facet tools.

**Import Theme** accepts ZIP or ZIP-based `.passthm` archives containing a complete 0–9 image set, including TelephonyUI filenames such as `en-2-A B C--white.png`. The tool displays the actual ten key images in a compact grid. Import progress and any error remain visible after Files closes. Saved themes contain the digit images only; complete older digit themes remain loadable.

1. Open the tool and import a theme. Facet automatically examines existing PNG caches in `TelephonyUI-8`, `TelephonyUI-9` and `TelephonyUI-10` under `/private/var/mobile/Library/Caches`. Import stays available while preparation runs. A failed check displays the reason and a retry action; no manual check is required in the normal flow. Apply becomes available once the imported theme and system keypad are both ready.
2. Select **Apply** in the top-right toolbar, matching the other Facet tools. Facet prepares artwork at the existing images' native sizes, saves persistent copies of the originals, writes replacements, and reads the files back to verify them. A failed operation attempts to restore the prior bytes and reports any recovery failure. Apply uses the native toolbar style in both light and dark appearances.
3. After a successful Apply or Restore, the result alert offers **Refresh SpringBoard** and **Later**, as in the other Facet tools. Check your Lock Screen first. If the previous artwork is still visible, choose **Refresh SpringBoard**; otherwise choose **Later**. Refresh runs only after that explicit tap. A failed operation shows an error without offering a refresh.
4. Use **Restore original passcode theme** in the final section at the bottom to restore and verify the saved artwork. The first backup contains the images on the phone before Facet changed them, including artwork installed by another app; it is not necessarily Apple's factory artwork.

Keypad writes use the Library access already obtained for inspection, without a mandatory second grant for each TelephonyUI directory. The existing-file writer validates the opened descriptor before truncation, handles interrupted and partial writes, checks synchronization, and retains transaction readback and recovery. Device errors identify the failing operation. Cache discovery and unsupported image layouts can also prevent Apply from becoming available.

**Device report:** a user reported successful Apply on an **iPhone 16 Pro running iOS 27.3 (build 24C65)**, with the new artwork visible without refreshing SpringBoard. This is one user's device report, not validation of Restore, the optional refresh action, or other devices and OS versions. File readback verifies the stored bytes; the Lock Screen appearance must still be checked on the device.

#### Verification

On macOS 13 or later with a Swift 5.9+ toolchain, `scripts/test-lock-screen.sh` checks the archive parser, staged import lifecycle, saved themes and migration of complete older digit themes. The first run fetches the pinned ZIPFoundation dependency.

`scripts/test-keypad-artwork.sh` tests the production path helper and existing-file writer on isolated real macOS files: replacement with shorter data, missing-file preservation, `/var` aliases, and rejection of symbolic links, directories and disallowed paths. Additional tests cover interrupted/partial writes and recovery failures. These checks do not exercise iOS access grants.

With Xcode, an iOS Simulator runtime and XcodeGen installed, `scripts/test-keypad-ui.sh` exercises the production screen and importer in an isolated simulator host. It selects synthetic `.passthm` and ZIP files through Apple's Files picker, checks cancellation/reopening and preservation after an invalid import, and verifies English feature text with English and Vietnamese launch languages. Automatic preparation uses in-memory keypad fixtures. Opt-in fixture writes exercise success/error feedback and the optional refresh callback; successful alerts in these tests refer only to synthetic files. Light/dark screenshots include the enabled top-right Apply button and the final Restore action. The harness does not write device caches or perform a real SpringBoard refresh. Full-app startup, physical-device cache changes, iCloud and third-party file providers remain outside this UI test's scope. Logs, source hashes and screenshots are retained in `KEYPAD_UI_RESULT_DIR` (CI defaults to `$RUNNER_TEMP/facet-keypad-ui-results`).

### SIM APN

Open **Tools → SIM APN**. Tap **Scan** to inspect `/private/var/wireless/Library/Preferences`. The access section shows whether the direct bookmark grant or the iOS 27.3+ App Group container race produced the token, the token path, and the failing grant stage if neither worked. The file section shows each APN-related plist with its mode, UID/GID, read/write state, and top-level APN-like keys.

**Back up selected** writes the selected plists and a manifest under `Documents/Facet/APN-backup-<timestamp>/`. **Delete selected** refuses to run unless every selected file is present in that backup with a matching manifest entry and size. After a successful delete, reboot the device: CommCenter keeps an in-memory copy until it restarts. **Restore selected backup** writes a temporary sibling, renames it over the target, verifies the readback, and leaves the file at mode 0644; the restored file is owned by the app user rather than `_wireless`, so verify cellular settings after rebooting.

Deletion needs write permission on `/private/var/wireless/Library/Preferences`. The tool tests this with a harmless create/unlink probe and shows the errno if the OS denies it. The optional **CoreTelephony reset** section calls the same private `resetUIConfiguredApns:completion:` / `resetAPNSettings:` methods that Settings uses; those normally require `com.apple.CommCenter.fine-grained`, which a normal signed IPA does not carry, so the section reports the entitlement state and error instead of assuming success.

## Compatibility

- Currently supports only **iOS 26.0 – 27.4 beta** (requires `hotd0g`-compatible build) and **TrollStore** devices.
- **Status Bar**: automatically uses the classic `statusBarOverrides` struct on **iOS 16–26** and `StatusBarOverrides.archive` on **iOS 27+**.
- **Control Center Widgets**: requires **iOS 18.0+**.
- **MobileGestalt cache**: the TrollStore build reads and writes the cache directly. Sandboxed builds need a provisioning profile carrying an App Group (`com.apple.security.application-groups`); without one the tool reports that no App Group is available. On iOS 27.3 and later the sandboxed route briefly swaps the App Group container root during a container query. Changes take effect after a restart.
- **SIM APN**: the signed build needs the same App Group, and on iOS 27.3+ the hotd0g parent grant also needs `com.apple.developer.siri` (or the VoiceShortcuts mach-lookup exception). The tool extends the App Group race with a staging directory whose `Library/Caches` symlink resolves to `/private/var/wireless/Library/Preferences`. If a race is interrupted, the next run restores the real App Group container from the saved temporary directory before removing staging data. The tool reports the exact grant stage, token path, file mode/UID/GID and `access(W_OK)` result; it never claims deletion succeeded when `unlink` fails. A reboot is required for CommCenter to forget old values. A no-sandbox TrollStore build can access the files directly.

## Screenshots

<p align="center">
  <img src="docs/facet-tools.png" alt="Tools" width="22%">
  <img src="docs/app-card-list.png" alt="Wallet Cards" width="22%">
  <img src="docs/statusbar-page.png" alt="Status Bar" width="22%">
  <img src="docs/facet-about.png" alt="About" width="22%">
</p>

## Download

Download the IPA from [this fork's Releases](https://github.com/lqvp/Facet/releases/latest). No App Group or pairing file is required for the standard tools; the MobileGestalt cache tool needs an App Group on sandboxed builds (the TrollStore build does not). The SIM APN tool needs that App Group as well, plus `com.apple.developer.siri` (or the VoiceShortcuts mach-lookup exception) on iOS 27.3+ signed builds.

When self-signing, make sure the app's Bundle ID matches your provisioning profile's App ID (or use a wildcard profile), or install via SideStore, AltStore, or LiveContainer.

### Building on Linux with xtool

xtool 1.x cannot open `Facet.xcodeproj` directly (Xcode-project support is in the 2.0 beta and needs an Xcode installation). `scripts/build-xtool-ipa.sh` assembles a temporary SwiftPM harness around `Sources/` and writes an ad-hoc-signed IPA to `build/Facet-<version>-xtool-adhoc.ipa`. The ad-hoc signature gives the app and widget extension an `LC_CODE_SIGNATURE` load command, so zsign/Feather can re-sign them; it is not a developer signature. xtool 1.x does not compile asset catalogs, so this build has the app icon PNG and localized strings but no `Assets.car` (the in-app AppMark and GitHubMark images are missing). Use the GitHub Actions Xcode workflow for a complete build.

## Credits

- [lostfnm / Simon Münch — hotd0g](https://github.com/lostfnm/hotd0g)
- [YangJiiii / rooootdev — blobswap](https://github.com/YangJiiii/blobswap)
- [rooootdev — NeoSpring](https://github.com/rooootdev/neospring)
- [LinkPass888 — AirBeep](https://github.com/LinkPass888/AirBeep)
- [leminlimez — Nugget](https://github.com/leminlimez/Nugget)
- [leminlimez — CarCanvas](https://github.com/leminlimez/CarCanvas)
- [huami1314 — splork](https://github.com/huami1314/splork)
- [forcequitOS — worse_query](https://github.com/forcequitOS/worse_query)
- [huami1314 — GestaltX](https://github.com/huami1314/GestaltX)
