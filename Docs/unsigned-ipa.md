# Unsigned IPA for on-device signing

This repository can publish an **unsigned** Skydive IPA from GitHub Actions.
The archive is meant to be downloaded on an iPhone and re-signed with a tool
such as Feather or Esign. It is not installable as-is.

GitHub-hosted `xcode-27` runners compile a Release device build with
`CODE_SIGNING_ALLOWED=NO`. No certificate, provisioning profile, or Apple team
ID is stored in this repository.

## Download

After a successful **Unsigned IPA** workflow run:

1. Open the [nightly prerelease](https://github.com/hfip/skydive-ios/releases/tag/nightly)
   or the per-build `unsigned-ipa-<run>` prerelease.
2. Download `skydive-unsigned.ipa`.
3. Also download `Host.entitlements` and `Tunnel.entitlements`. Unsigned
   binaries do not carry a code signature, so re-signers cannot always recover
   entitlements from the Mach-O. Keep the plists with the IPA.

The same files are attached to the workflow artifact `skydive-unsigned-ipa`.
Safari on iPhone can download GitHub Release assets directly.

The default placeholder bundle ID is `com.example.skydive`. Extensions use
`com.example.skydive.tunnel` and `com.example.skydive.activity`. Start
**Unsigned IPA** from the Actions tab (`workflow_dispatch`) to build and, if
needed, override the bundle ID. If you change the ID in the signing tool, keep
the host and both extensions on the same prefix: the app looks up its tunnel as
`<host bundle id>.tunnel`.

## Sign on the iPhone

1. Import the IPA into Feather or Esign.
2. Sign with your own p12 and mobileprovision.
3. Confirm the signed app still contains `PlugIns/GlideTunnel.appex` and
   `PlugIns/SkydiveActivity.appex`.
4. Apply the Network Extension entitlement `packet-tunnel-provider` to the app
   and to GlideTunnel if the signer does not copy it from the provisioning
   profile.
5. Install the signed app, trust the developer certificate, enable Developer
   Mode, and pair inside Skydive.

The provisioning profile must already allow Network Extensions
(`packet-tunnel-provider`) for both the host App ID and the tunnel App ID.
A free personal-team profile cannot grant that capability. App Groups are not
required for the embedded tunnel.

## What this build does not include

- A signature, team ID, or `embedded.mobileprovision`
- Developer disk image / personalized developer services
- Pairing records

Phone control still needs Developer Mode, local-network permission, and a
completed pairing. See [setup](setup.md) and [the embedded tunnel](embedded-tunnel.md).
