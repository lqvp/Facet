#!/bin/bash
# Build a Facet IPA with an ad-hoc signature on Linux with xtool.
#
# xtool 1.x only builds SwiftPM packages, so this script assembles a temporary
# SwiftPM harness around the existing Sources tree and the XcodeGen project.yml
# settings. Both the app and the widget extension are linked with
# -adhoc_codesign so the Mach-O has an LC_CODE_SIGNATURE load command. Without
# it, zsign/Feather cannot add a signature to the tightly packed widget binary.
# The resulting IPA is ad-hoc signed, not developer-signed; re-sign it with your
# provisioning profile before installation. xtool 1.x does not compile asset
# catalogs; the resulting IPA has the app icon PNG and localized strings, but
# not Assets.car (the AppMark and GitHubMark images are missing from this build).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
command -v xtool >/dev/null || { echo "xtool not found in PATH" >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 not found in PATH" >&2; exit 1; }

VERSION="$(grep -m1 'MARKETING_VERSION:' "$ROOT/project.yml" | awk '{print $2}' | tr -d '"')"
VERSION="${VERSION:-0.1.0}"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/facet-xtool.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cp -R "$ROOT/Sources" "$WORK/Sources"
mkdir -p "$WORK/WidgetSources"
cp "$ROOT/Sources/Widgets/FacetWidgets.swift" "$WORK/WidgetSources/"
cp "$ROOT/Sources/Core/Hotd0g.swift" "$WORK/WidgetSources/"
cp "$ROOT/Sources/Core/BadgeStore.swift" "$WORK/WidgetSources/"
cp "$ROOT/Sources/App/BadgeIntents.swift" "$WORK/WidgetSources/"
printf '#import "Hotd0gShim.h"\n' > "$WORK/widget-bridge.h"

python3 - "$ROOT" "$WORK" "$VERSION" <<'PY'
import pathlib
import plistlib
import sys

root = pathlib.Path(sys.argv[1])
work = pathlib.Path(sys.argv[2])
version = sys.argv[3]

variable_keys = [
    "CFBundleDevelopmentRegion",
    "CFBundleExecutable",
    "CFBundleIdentifier",
    "CFBundleInfoDictionaryVersion",
    "CFBundleName",
    "CFBundlePackageType",
    "CFBundleShortVersionString",
    "CFBundleVersion",
]

info = plistlib.loads((root / "Info.plist").read_bytes())
for key in variable_keys:
    info.pop(key, None)
info["CFBundleShortVersionString"] = version
info["CFBundleVersion"] = "1"
(work / "Info.plist").write_bytes(plistlib.dumps(info))

widget = plistlib.loads((root / "Sources/Widgets/Info.plist").read_bytes())
for key in variable_keys:
    widget.pop(key, None)
widget["CFBundleShortVersionString"] = version
widget["CFBundleVersion"] = "1"
(work / "FacetWidgets-Info.plist").write_bytes(plistlib.dumps(widget))
PY

cat > "$WORK/Package.swift" <<EOF
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Facet",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "Facet", targets: ["Facet"]),
        .library(name: "FacetWidgets", targets: ["FacetWidgets"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21"),
    ],
    targets: [
        .target(
            name: "FacetC",
            path: "Sources/Access",
            publicHeadersPath: ".",
            cSettings: [.unsafeFlags(["-fobjc-arc"])]
        ),
        .target(
            name: "Facet",
            dependencies: [
                "FacetC",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ],
            path: "Sources",
            exclude: ["Access", "Widgets", "Resources", "Assets.xcassets"],
            swiftSettings: [.unsafeFlags([
                "-Xcc", "-I$WORK/Sources/Access",
                "-import-objc-header", "$WORK/Sources/Access/CardFace-Bridging-Header.h",
            ])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-adhoc_codesign"])]
        ),
        .target(
            name: "FacetWidgets",
            dependencies: ["FacetC"],
            path: "WidgetSources",
            swiftSettings: [.unsafeFlags([
                "-D", "WIDGET_EXTENSION",
                "-Xcc", "-I$WORK/Sources/Access",
                "-import-objc-header", "$WORK/widget-bridge.h",
            ])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-adhoc_codesign"])]
        ),
    ],
    swiftLanguageModes: [.v5]
)
EOF

cat > "$WORK/xtool.yml" <<EOF
version: 1
bundleID: com.huami.facet
product: Facet
infoPath: Info.plist
iconPath: Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
resources:
- Sources/Resources/en.lproj
- Sources/Resources/zh-Hans.lproj
- Sources/Resources/zh-Hant.lproj
- Sources/Resources/SilentTones/AirBeepStartSilence.caf
- Sources/Resources/SilentTones/AirBeepStartSilence.m4a
- Sources/Resources/SilentTones/AirBeepStopSilence.caf
extensions:
- product: FacetWidgets
  infoPath: FacetWidgets-Info.plist
EOF

(cd "$WORK" && xtool dev build --configuration release --ipa)

mkdir -p "$ROOT/build"
OUTPUT="$ROOT/build/Facet-${VERSION}-xtool-adhoc.ipa"
cp "$WORK/xtool/Facet.ipa" "$OUTPUT"
echo "Wrote $OUTPUT"
echo "The IPA is ad-hoc signed; re-sign it with your provisioning profile before installing."
echo "Note: xtool 1.x does not compile Assets.xcassets; use the Xcode workflow for a full asset build."
