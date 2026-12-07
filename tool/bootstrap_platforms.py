#!/usr/bin/env python3
"""Generate Flutter Android/iOS/Windows scaffolding and configure local ELM327 networking."""
from pathlib import Path
import plistlib
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ANDROID_MANIFEST = ROOT / "android/app/src/main/AndroidManifest.xml"
IOS_PLIST = ROOT / "ios/Runner/Info.plist"
WINDOWS_RUNNER = ROOT / "windows/runner"

# Generate all target platform folders if any is missing. This also makes the
# script safe to rerun on a fresh checkout or a partially generated workspace.
if not ANDROID_MANIFEST.exists() or not IOS_PLIST.exists() or not WINDOWS_RUNNER.exists():
    subprocess.run(
        [
            "flutter", "create", ".",
            "--platforms=android,ios,windows",
            "--project-name=sokol_obd2_scanner",
        ],
        cwd=ROOT,
        check=True,
    )

# flutter create may add its stock widget test to an existing app. That test
# references MyApp, which this project does not define; remove only that
# generated placeholder and never touch project-specific tests.
generated_test = ROOT / "test/widget_test.dart"
if generated_test.exists():
    test_source = generated_test.read_text(encoding="utf-8")
    if "MyApp" in test_source and "SokolApp" not in test_source:
        generated_test.unlink()

# Android: permit ordinary TCP/IP networking and local, non-TLS ELM327 traffic.
android_ns = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", android_ns)
tree = ET.parse(ANDROID_MANIFEST)
manifest = tree.getroot()
existing = {
    node.get("{" + android_ns + "}name")
    for node in manifest.findall("uses-permission")
}
for permission in (
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.ACCESS_WIFI_STATE",
):
    if permission not in existing:
        ET.SubElement(
            manifest,
            "uses-permission",
            {"{" + android_ns + "}name": permission},
        )

application = manifest.find("application")
if application is None:
    raise RuntimeError("AndroidManifest.xml has no <application> element")
application.set("{" + android_ns + "}usesCleartextTraffic", "true")
tree.write(ANDROID_MANIFEST, encoding="utf-8", xml_declaration=True)

# iOS: explain the local-network prompt and allow local IP networking in ATS.
with IOS_PLIST.open("rb") as source:
    plist = plistlib.load(source)
plist["NSLocalNetworkUsageDescription"] = (
    "Додатку SOKOL OBD2 потрібен доступ до локальної мережі "
    "для зв'язку зі сканером ELM327 Wi-Fi."
)
ats = plist.setdefault("NSAppTransportSecurity", {})
ats["NSAllowsLocalNetworking"] = True
with IOS_PLIST.open("wb") as target:
    plistlib.dump(plist, target, fmt=plistlib.FMT_XML, sort_keys=False)

print("Android, iOS and Windows scaffolding/network settings are ready.")
