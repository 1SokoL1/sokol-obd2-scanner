#!/usr/bin/env python3
"""Generate missing Flutter Android/iOS scaffolding and add local-network permissions."""
from pathlib import Path
import plistlib
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ANDROID_MANIFEST = ROOT / "android/app/src/main/AndroidManifest.xml"
IOS_PLIST = ROOT / "ios/Runner/Info.plist"

if not ANDROID_MANIFEST.exists() or not IOS_PLIST.exists():
    subprocess.run(
        ["flutter", "create", ".", "--platforms=android,ios", "--project-name=sokol_obd2_scanner"],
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

android_ns = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", android_ns)
tree = ET.parse(ANDROID_MANIFEST)
manifest = tree.getroot()
existing = {node.get("{" + android_ns + "}name") for node in manifest.findall("uses-permission")}
for permission in (
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
):
    if permission not in existing:
        ET.SubElement(manifest, "uses-permission", {"{" + android_ns + "}name": permission})
tree.write(ANDROID_MANIFEST, encoding="utf-8", xml_declaration=True)

with IOS_PLIST.open("rb") as source:
    plist = plistlib.load(source)
plist.setdefault(
    "NSLocalNetworkUsageDescription",
    "SOKOL OBD2 connects to your local Wi-Fi ELM327 vehicle diagnostic adapter.",
)
with IOS_PLIST.open("wb") as target:
    plistlib.dump(plist, target, fmt=plistlib.FMT_XML, sort_keys=False)

print("Android/iOS scaffolding and local-network permissions are ready.")
