#!/usr/bin/env bash
# Unsigned Release device build for on-device re-signing. No certificates or team ID.
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="${PROBE_BUNDLE_ID:-com.example.skydive}"
CONFIGURATION="${CONFIGURATION:-Release}"
OUT_DIR="${OUT_DIR:-.build/unsigned-ipa}"

if [[ "$(uname -s)" != Darwin ]]; then
  echo "The iOS app build requires macOS and Xcode 27." >&2
  exit 1
fi
for tool in python3 git rustup cargo rg xcodegen xcodebuild; do
  command -v "$tool" >/dev/null || { echo "Missing build tool: $tool" >&2; exit 1; }
done
xcodebuild -version | grep -E '^Xcode 27(\.|$)' >/dev/null || { echo 'Select Xcode 27 with xcode-select.' >&2; exit 1; }

# Placeholder identity only. Do not bake a team ID into the unsigned product.
mkdir -p Config
cat > Config/Local.xcconfig <<EOF
PROBE_BUNDLE_ID = ${BUNDLE_ID}
PROBE_TEAM =
EOF

python3 Scripts/test-bootstrap.py
python3 Scripts/bootstrap.py
export RUSTUP_TOOLCHAIN=1.95.0
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal
rustup target add --toolchain "$RUSTUP_TOOLCHAIN" aarch64-apple-ios aarch64-apple-ios-sim
bash Scripts/build-glide-pairing.sh
xcodegen generate --spec project.yml
xcodebuild -resolvePackageDependencies -project CellUseDemo.xcodeproj -scheme CellUseDemo
xcodebuild -project CellUseDemo.xcodeproj -scheme CellUseDemo \
  -skipMacroValidation \
  -configuration "$CONFIGURATION" -destination 'generic/platform=iOS' \
  -derivedDataPath .build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
  build

APP=".build/DerivedData/Build/Products/${CONFIGURATION}-iphoneos/CellUseDemo.app"
echo "Unsigned device app: $APP"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR/entitlements"
python3 Scripts/package-unsigned.py \
  --configuration "$CONFIGURATION" \
  --bundle-id "$BUNDLE_ID" \
  --output "$OUT_DIR/skydive-unsigned.ipa"
cp Templates/EmbeddedTunnel/Host.entitlements "$OUT_DIR/entitlements/Host.entitlements"
cp Templates/EmbeddedTunnel/Tunnel.entitlements "$OUT_DIR/entitlements/Tunnel.entitlements"
python3 Scripts/verify-unsigned-ipa.py \
  --ipa "$OUT_DIR/skydive-unsigned.ipa" \
  --entitlements-dir "$OUT_DIR/entitlements" \
  --bundle-id "$BUNDLE_ID" \
  --output "$OUT_DIR" \
  --ci-run "${CI_RUN_URL:-}"
cp "$OUT_DIR/entitlements/Host.entitlements" "$OUT_DIR/Host.entitlements"
cp "$OUT_DIR/entitlements/Tunnel.entitlements" "$OUT_DIR/Tunnel.entitlements"
cat > "$OUT_DIR/SIGNING.txt" <<EOF
Skydive unsigned IPA
====================

This archive is not installable until you re-sign it on the iPhone.

Bundle ID in this build: ${BUNDLE_ID}
Extensions:
  ${BUNDLE_ID}.tunnel     (GlideTunnel packet tunnel)
  ${BUNDLE_ID}.activity   (SkydiveActivity Live Activity)

No Apple team ID is baked in. Leave the team empty in CI; your signing
certificate supplies the team when Feather/Esign re-signs the IPA.

Entitlements (also attached next to the IPA):
  Host.entitlements    app: packet-tunnel-provider
  Tunnel.entitlements  GlideTunnel: packet-tunnel-provider
App Groups are not required.

On the iPhone:
  1. Download skydive-unsigned.ipa from the GitHub Release.
  2. Open it in Feather or Esign.
  3. Sign with your p12 and mobileprovision.
  4. If the tool lets you change the bundle ID, keep the host and both
     extensions on the same prefix (app, app.tunnel, app.activity).
  5. The provisioning profile must include Network Extensions
     (packet-tunnel-provider) for the app and the tunnel extension.
  6. Install, trust the developer certificate, then enable Developer Mode
     and pair inside Skydive.

The IPA cannot start phone control until Developer Mode pairing and the
embedded tunnel are working. See Docs/unsigned-ipa.md.
EOF
echo "Unsigned IPA ready in $OUT_DIR"
