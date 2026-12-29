# Third-party components

cell-use uses Device Hub iOS, copyright its contributors, under its MIT license:
https://github.com/JaviSoto/device-hub-ios/tree/1fcdfb0a6799b62f05625d0cbb359bec57256b94

The dependency is fetched at an immutable revision. Its unmodified LICENSE,
Licenses directory, and transitive notices are preserved in that checkout; the
app bundles that license as DeviceHub-MIT.txt and its Licenses directory. A copy
of the pinned upstream license is also in this repository's Licenses directory.
Device Hub includes a patched
MIT-licensed idevice library, copyright Jackson Coxson and contributors.

Build 7 applies the checksum-pinned `Patches/devicehub-media-diagnostics.patch`
to three upstream Swift files. Build 8 extends it with an explicit software-only
decoder selection and actual hardware-decoder queries. The bounded media-failure
recorder remains. Decoder recovery and authentication are unchanged. Source and resulting-file hashes
are verified by our bootstrap script; upstream license files remain unchanged.
Build 9 additionally patches the Swift native factory/marshaller, the matching
C/Rust operation enum, native request validation, and protocol dispatch to add
a bounded PNG screenshot experiment. The patch now covers nine files. It leaves
existing screenshot/video operations and authentication intact. The reproducible
patch generator is `Scripts/generate-probe-patch.py`.
Build 10 extends the PNG operation with authenticated tap input and owned input
cleanup, using the upstream HID implementation. It adds a worker-lifecycle patch
and now covers ten upstream files. `Patches/png-input-loop.rs` is the source
fragment used by the generator. Existing video sessions retain their behavior.

No StikPair or StikDebug source is incorporated. Their documentation informed
the feasibility investigation. There is no claimed affiliation with Apple or
the upstream projects.

The public alpha preserves the build 20 native patch, including swipe, keyboard
and release-all input in the PNG session. Historical "Phone Probe" comments in
that checksum-pinned patch refer to the development prototype of cell-use.
The Apache-2.0 license for our original code does not replace dependency licenses.

## Skydive iOS client

The client adds the [WebRTC Swift package](https://github.com/stasel/WebRTC)
pinned in project.yml. Its upstream third-party notices apply.

The Skydive icon, mark, and visual references are from Skydive bundled with
the ChatGPT macOS app. The app and README use those assets for this personal
build. The repository's code license does not grant rights to third-party
artwork or trademarks.

## MuseDive / Muse Gadget SDK

Optional Muse support adapts protocol code from MuseDive for iPhone
(https://github.com/notef-neighbor/musedive-iphone), copyright 2026 notef,
Apache-2.0. MuseDive includes software translated from the Muse Gadget SDK
(https://github.com/facebookincubator/muse-gadget-sdk, commit 6a1630e),
Copyright (c) Meta Platforms, Inc. and affiliates, Apache-2.0.

Adapted files live in `Examples/CellUseDemo/Muse/` (`MuseNoise.swift`,
`MusePairing.swift`, `MuseBridge.swift`, `MuseBridge+Voice.swift`,
`MuseBridge+CallProbe.swift`, `MuseBLEPeripheral.swift`, `MuseVoice.swift`,
`MuseCallProbe.swift`). They keep the upstream copyright headers.

MuseDive also contains MIT-licensed screen-capture code derived from
ESP32 iPhone Agent (https://github.com/onehumanbeing/esp32-iphone-agent).
Skydive does **not** incorporate that ScreenCaptureKit path; screenshots
come from Skydive's existing paired session.

Muse SDK use is personal and non-commercial. No SDK token is stored in
this repository. This project is not endorsed by Meta.
