#!/usr/bin/env python3
"""Validate an unsigned Skydive IPA and the sidecar entitlements shipped with it."""
import argparse
import hashlib
import json
import plistlib
import struct
import subprocess
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--ipa", type=Path, required=True)
parser.add_argument("--entitlements-dir", type=Path, required=True)
parser.add_argument("--bundle-id", required=True)
parser.add_argument("--output", type=Path, required=True)
parser.add_argument("--ci-run", default="")
args = parser.parse_args()

prefix = "Payload/CellUseDemo.app/"
with zipfile.ZipFile(args.ipa) as archive:
    if archive.testzip() is not None:
        raise SystemExit("Archive integrity check failed")
    names = archive.namelist()
    if any("_CodeSignature/" in n or n.endswith("embedded.mobileprovision") for n in names):
        raise SystemExit("Unsigned IPA must not contain a signature or provisioning profile")
    if not any(n.startswith(prefix) for n in names):
        raise SystemExit("IPA is missing Payload/CellUseDemo.app")
    info = plistlib.loads(archive.read(prefix + "Info.plist"))
    if info["CFBundleIdentifier"] != args.bundle_id:
        raise SystemExit(f"Host bundle ID {info['CFBundleIdentifier']!r} != {args.bundle_id!r}")
    if info.get("CFBundleDisplayName") != "Skydive":
        raise SystemExit("Expected Skydive display name")
    executable = archive.read(prefix + info["CFBundleExecutable"])
    if struct.unpack_from("<II", executable) != (0xFEEDFACF, 0x0100000C):
        dylib_name = next((n for n in names if n.startswith(prefix) and n.endswith(".dylib") and n.count("/") == 2), None)
        if dylib_name is None or struct.unpack_from("<II", archive.read(dylib_name)) != (0xFEEDFACF, 0x0100000C):
            raise SystemExit("Expected arm64 Mach-O host executable")
    for appex, suffix, point in (
        ("GlideTunnel.appex", ".tunnel", "com.apple.networkextension.packet-tunnel"),
        ("SkydiveActivity.appex", ".activity", "com.apple.widgetkit-extension"),
    ):
        appex_prefix = prefix + f"PlugIns/{appex}/"
        if appex_prefix + "Info.plist" not in names:
            raise SystemExit(f"Missing embedded {appex}")
        appex_info = plistlib.loads(archive.read(appex_prefix + "Info.plist"))
        expected_id = args.bundle_id + suffix
        if appex_info["CFBundleIdentifier"] != expected_id:
            raise SystemExit(f"{appex} bundle ID {appex_info['CFBundleIdentifier']!r} != {expected_id!r}")
        if appex_info["NSExtension"]["NSExtensionPointIdentifier"] != point:
            raise SystemExit(f"{appex} has unexpected extension point")
        appex_exe = archive.read(appex_prefix + appex_info["CFBundleExecutable"])
        if struct.unpack_from("<II", appex_exe) != (0xFEEDFACF, 0x0100000C):
            raise SystemExit(f"{appex} is not an arm64 Mach-O")
    if "TeamIdentifier" in info or info.get("CFBundleIdentifier", "").startswith("TEAM"):
        raise SystemExit("Unexpected team identifier baked into Info.plist")

host_ent = args.entitlements_dir / "Host.entitlements"
tunnel_ent = args.entitlements_dir / "Tunnel.entitlements"
for path in (host_ent, tunnel_ent):
    if not path.is_file():
        raise SystemExit(f"Missing entitlements sidecar: {path}")
    entitlements = plistlib.loads(path.read_bytes())
    values = entitlements.get("com.apple.developer.networking.networkextension")
    if values != ["packet-tunnel-provider"]:
        raise SystemExit(f"{path.name} is missing packet-tunnel-provider")
    if any("TEAMID" in str(v) or "team-identifier" in k for k, v in entitlements.items()):
        raise SystemExit(f"{path.name} contains a team-specific entitlement")

args.output.mkdir(parents=True, exist_ok=True)
digest = hashlib.sha256(args.ipa.read_bytes()).hexdigest()
revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip()
metadata = {
    "app": "Skydive",
    "bundleIdentifier": args.bundle_id,
    "extensionBundleIdentifiers": [args.bundle_id + ".tunnel", args.bundle_id + ".activity"],
    "sourceRevision": revision,
    "ciRun": args.ci_run,
    "artifact": args.ipa.name,
    "sha256": digest,
    "appBuild": info["CFBundleVersion"],
    "appVersion": info["CFBundleShortVersionString"],
    "minimumOSVersion": info.get("MinimumOSVersion"),
    "architecture": "arm64",
    "signing": "unsigned",
    "developmentTeam": None,
    "entitlements": {
        "host": "Host.entitlements",
        "tunnel": "Tunnel.entitlements",
        "networkExtension": "packet-tunnel-provider",
        "appGroupsRequired": False,
    },
}
(args.output / "build-info.json").write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")
lines = [f"{digest}  {args.ipa.name}"]
for sidecar in (host_ent, tunnel_ent, args.output / "build-info.json"):
    lines.append(f"{hashlib.sha256(sidecar.read_bytes()).hexdigest()}  {sidecar.name}")
(args.output / "SHA256SUMS").write_text("\n".join(lines) + "\n", encoding="utf-8")
print(json.dumps(metadata, indent=2))
