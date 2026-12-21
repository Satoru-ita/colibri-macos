# Colibri for macOS

An independent SwiftUI client for [JustVugg/colibri](https://github.com/JustVugg/colibri), with local chat, model management, agent sessions and Metal calibration on Apple Silicon.

## Install

Download the app ZIP and guides from [release 0.15.1](https://github.com/Satoru-ita/colibri-macos/releases/tag/v0.15.1). Requires Apple Silicon and macOS 26 or later. Tested on a Mac mini M4, 16 GB. Unzip the app, move it to Applications, then select or import a compatible model in **Modelli**. Download model weights separately. This community build uses an ad-hoc signature and has no Apple notarization. macOS may require approval in Privacy & Security.

## Build 0.15.1

Check out tag `v0.15.1` on an Apple Silicon Mac with Apple command-line developer tools, the macOS 26 SDK or newer, and Python 3. Download `colibri-0.14-build-inputs.tar.gz` and `SHA256SUMS.txt` from [release 0.14.0](https://github.com/Satoru-ita/colibri-macos/releases/tag/v0.14.0). From the checkout, verify the input archive and build in a fresh directory:

```sh
grep 'colibri-0.14-build-inputs.tar.gz$' SHA256SUMS.txt | shasum -a 256 -c -
tar -xzf colibri-0.14-build-inputs.tar.gz
bash build15.sh
```

The build compiles the SwiftUI app, SwiftMath, SwiftTerm and the downstream Qwen3.6 and Qwen4 Metal engines. The inputs archive supplies their source snapshots and the runtime components distributed with the app, including prebuilt Python, OpenMP, macmon and the other engine binaries. Third-party notices and licenses accompany the distribution.

The Qwen3.6 engine is based on upstream `3f367b9` plus local changes. Qwen4 uses a separate engine snapshot with the downstream Metal changes applied by `metal15.sh`. Upstream proposals: [Qwen3.6 multislot](https://github.com/JustVugg/colibri/pull/3419) and [Qwen4 calibration](https://github.com/JustVugg/colibri/pull/3435). Use the snapshots supplied with this release to rebuild this app version.

For Qwen4 wait profiles and automatic expert read-ahead, see the [English guide](GUIDE-0.15.en.md) or the [Italian guide](GUIDA-0.15.md). Open issues about the SwiftUI client in this repository.
