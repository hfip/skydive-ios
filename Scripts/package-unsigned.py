#!/usr/bin/env python3
"""Package a compiled .app preserving modes. This is not a signed installable IPA."""
import argparse
import plistlib
import stat
import struct
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--configuration", default="Debug", choices=("Debug", "Release"))
parser.add_argument("--output", type=Path, default=None)
parser.add_argument("--bundle-id", default=None, help="Expected host CFBundleIdentifier")
args = parser.parse_args()

app = root / f".build/DerivedData/Build/Products/{args.configuration}-iphoneos/CellUseDemo.app"
if not app.is_dir() or not (app / "CellUseDemo").is_file():
    raise SystemExit("Compiled CellUseDemo.app not found; run the macOS build first.")

# DeviceHub used dlopen, so checking only linked frameworks misses regressions.
# Xcode may put the app code in a debug dylib instead of the main executable.
for binary in [app / "CellUseDemo", *app.glob("*.dylib")]:
    data = binary.read_bytes()
    if b"AVConference.framework/" in data or b"DHAVConferenceReceiver" in data:
        raise SystemExit(f"Unexpected private AVConference receiver in {binary.name}")

host = plistlib.loads((app / "Info.plist").read_bytes())
if args.bundle_id and host.get("CFBundleIdentifier") != args.bundle_id:
    raise SystemExit(
        f"Host bundle ID {host.get('CFBundleIdentifier')!r} != expected {args.bundle_id!r}"
    )

plugins = app / "PlugIns"
expected = {
    "GlideTunnel.appex": host["CFBundleIdentifier"] + ".tunnel",
    "SkydiveActivity.appex": host["CFBundleIdentifier"] + ".activity",
}
for name, bundle_id in expected.items():
    appex = plugins / name
    if not appex.is_dir():
        raise SystemExit(f"Missing embedded extension: PlugIns/{name}")
    info = plistlib.loads((appex / "Info.plist").read_bytes())
    if info.get("CFBundleIdentifier") != bundle_id:
        raise SystemExit(f"{name} bundle ID {info.get('CFBundleIdentifier')!r} != {bundle_id!r}")
    executable = appex / info["CFBundleExecutable"]
    if not executable.is_file():
        raise SystemExit(f"Missing extension executable: {executable}")
    magic = struct.unpack_from("<II", executable.read_bytes())
    if magic != (0xFEEDFACF, 0x0100000C):
        raise SystemExit(f"{name} is not an arm64 Mach-O")

if any(app.rglob("_CodeSignature")) or any(app.rglob("embedded.mobileprovision")):
    raise SystemExit("Unsigned archive must not contain a signature or provisioning profile")

host_exe = (app / host["CFBundleExecutable"]).read_bytes()
if struct.unpack_from("<II", host_exe) != (0xFEEDFACF, 0x0100000C):
    # Debug builds may keep a stub executable plus a dylib; still require arm64 host slice.
    dylibs = list(app.glob("*.dylib"))
    if not dylibs or struct.unpack_from("<II", dylibs[0].read_bytes()) != (0xFEEDFACF, 0x0100000C):
        raise SystemExit("Expected arm64 Mach-O host executable")

output = args.output or (root / ".build/cell-use-demo-unsigned.ipa")
output.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(app.rglob("*")):
        name = "Payload/CellUseDemo.app/" + path.relative_to(app).as_posix()
        if path.is_symlink():
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (stat.S_IFLNK | 0o777) << 16
            archive.writestr(info, str(path.readlink()))
        elif path.is_file():
            archive.write(path, name)
print(f"Unsigned archive created: {output}. Signing and developer-image readiness are separate steps.")
