# Build and test on a Mac

This fork is meant to be built on a Mac, signed on the iPhone with Feather, and
then paired with Muse if you want that assistant. ChatGPT remains the default.

You need Xcode 27, a physical iPhone on iOS 27, and an Apple signing team whose
profile includes Network Extensions (`packet-tunnel-provider`). Your Feather
certificate already needs that capability.

## 1. Unsigned IPA for Feather

```sh
git clone https://github.com/hfip/skydive-ios.git
cd skydive-ios
git checkout cursor/muse-brain-aab9   # or main after the Muse PR lands
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Edit `Config/Local.xcconfig`:

```xcconfig
PROBE_BUNDLE_ID = com.example.skydive
PROBE_TEAM =
```

Install the same tools as the README (`xcodegen`, `ripgrep`, Rust). Then:

```sh
bash Scripts/build-macos.sh
```

That script writes an unsigned archive. For a Release IPA with the two
extensions embedded:

```sh
PROBE_BUNDLE_ID=com.example.skydive bash Scripts/build-unsigned-ipa.sh
```

The IPA is `.build/unsigned-ipa/skydive-unsigned.ipa`. Copy it to the iPhone
(AirDrop, Files, or a cable). Also copy:

- `.build/unsigned-ipa/Host.entitlements`
- `.build/unsigned-ipa/Tunnel.entitlements`

In Feather:

1. Import `skydive-unsigned.ipa`.
2. Sign with your p12 and mobileprovision.
3. Keep the host and both extensions on the same bundle-ID prefix
   (`….tunnel` and `….activity`).
4. Confirm Network Extensions / `packet-tunnel-provider` is applied to the app
   and to GlideTunnel.
5. Install, trust the certificate, enable Developer Mode, and pair Skydive
   under Settings → Phone control.

The GitHub **Unsigned IPA** workflow is manual (`workflow_dispatch` only). Use
the Mac build above rather than waiting on a hosted runner.

## 2. ChatGPT path (unchanged default)

Leave Settings → Assistant on **ChatGPT**. Connect ChatGPT, set up phone
control, then Start session. Behavior should match the previous ChatGPT client.

## 3. Pair Muse (second phone)

1. Create a Muse SDK token at https://gadgets.muse.ai/settings/sdk-tokens.
   Read the SDK terms first. Personal, non-commercial use only.
2. In Skydive, open Settings → Assistant → **Muse** → **Muse setup**.
3. Paste the token and save it. It is stored in the Keychain, not in the IPA.
4. Tap **Start MG-ios Bluetooth pairing**. Allow Bluetooth if asked.
5. On a **second** phone with the official Muse app, enable community /
   developer devices and add **MG-ios**.
6. Wait until Skydive shows the Muse link as paired. Then tap Connect if needed.

Unpair from the same Muse setup screen. Unpairing removes the saved Muse link.

## 4. First Muse command

1. Finish Skydive phone-control pairing (Developer Mode, local tunnel).
2. Keep the iPhone unlocked and in portrait.
3. Start a Muse session from the home screen.
4. From Muse (the Muse app or a Muse chat that can reach this gadget), ask it
   to run `device.health`, then `phone.screen`.
5. Ask for a simple action such as “go Home” (`phone.home`) or “tap Settings”
   if that label is visible.

If a command says phone control is not ready, return to Skydive, confirm the
local VPN is connected, and start the session again.

## What this Mac build does not do

- It does not embed your SDK token, Apple certificate, or provisioning profile.
- Muse pairing and a live Muse command have to be checked on device. The
  Swift package tests cover command decoding and coordinate mapping only.
