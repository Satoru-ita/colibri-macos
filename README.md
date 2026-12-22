# Colibri for macOS

An independent SwiftUI client for [JustVugg/colibri](https://github.com/JustVugg/colibri), with local chat, model management, agent sessions and Metal calibration on Apple Silicon.

## Install

Download the app ZIP and guides from [release 0.16.0](https://github.com/Satoru-ita/colibri-macos/releases/tag/v0.16.0). Requires Apple Silicon and macOS 26 or later. Tested on a Mac mini M4, 16 GB. Unzip the app, move it to Applications, then select or import a compatible model in **Modelli**. Download model weights separately. This community build uses an ad-hoc signature and has no Apple notarization. macOS may require approval in Privacy & Security.

## Build 0.16.0

Check out tag `v0.16.0` on an Apple Silicon Mac with Apple command-line developer tools, the macOS 26 SDK or newer, and Python 3. Download `colibri-0.14-build-inputs.tar.gz` and `SHA256SUMS.txt` from [release 0.14.0](https://github.com/Satoru-ita/colibri-macos/releases/tag/v0.14.0). From the checkout, verify the input archive and build in a fresh directory:

```sh
grep 'colibri-0.14-build-inputs.tar.gz$' SHA256SUMS.txt | shasum -a 256 -c -
tar -xzf colibri-0.14-build-inputs.tar.gz
bash build16.sh
```

The build compiles the SwiftUI app, SwiftMath, SwiftTerm and the two native Qwen engines. The Qwen3.6 and Qwen4 Metal executables come from the unmodified C sources at [upstream commit 57b4f9a](https://github.com/JustVugg/colibri/commit/57b4f9abf59794808064efb0783d65caf8109a1c), the merge of [batch #3514](https://github.com/JustVugg/colibri/pull/3514) into dev. The build downloads that commit using Git. For an offline build, point COLIBRI_UPSTREAM to a local clone containing the commit.

The app retains its SwiftUI controls, calibration, gateway and other bundled engines. The 0.14 build-input archive provides the runtime and dependencies. Third-party notices and licenses accompany the distribution.

See the [Apple M4 comparison with 0.15.1](benchmarks/0.16.0/README.md) for the native-engine measurements.

For Qwen4 wait profiles and automatic expert read-ahead, see the [English guide](GUIDE-0.16.en.md) or the [Italian guide](GUIDA-0.16.md). Open issues about the SwiftUI client in this repository.
