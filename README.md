# Colibri for macOS

An independent SwiftUI client for [JustVugg/colibri](https://github.com/JustVugg/colibri), with local chat, model management, agent sessions and Metal calibration on Apple Silicon.

## Install

Download the app ZIP from [release 0.18.0](https://github.com/Satoru-ita/colibri-macos/releases/tag/v0.18.0). Requires Apple Silicon and macOS 26 or later. Tested on a Mac mini M4, 16 GB. Unzip the app, move it to Applications, then select or import a compatible model in **Modelli**. Download model weights separately. This community build uses an ad-hoc signature and has no Apple notarization. macOS may require approval in Privacy & Security.

## Build 0.18.0

Check out tag `v0.18.0` on an Apple Silicon Mac with Apple command-line developer tools, the macOS 26 SDK or newer, and Python 3. Download `colibri-0.14-build-inputs.tar.gz` and `SHA256SUMS.txt` from [release 0.14.0](https://github.com/Satoru-ita/colibri-macos/releases/tag/v0.14.0). From the checkout, verify the input archive and build in a fresh directory:

```sh
grep 'colibri-0.14-build-inputs.tar.gz$' SHA256SUMS.txt | shasum -a 256 -c -
tar -xzf colibri-0.14-build-inputs.tar.gz
bash build18.sh
```

The build compiles the SwiftUI app, SwiftMath, SwiftTerm and the two native Qwen engines. The Qwen3.6 and Qwen4 Metal executables come from the unmodified C sources at [upstream commit 250de8c](https://github.com/JustVugg/colibri/commit/250de8cee0a18a2fb5c4fb6ce5cf5a0d8532b5ca), which includes [the served float16 K/V fix](https://github.com/JustVugg/colibri/pull/3389). The build downloads that commit using Git. For an offline build, point COLIBRI_UPSTREAM to a local clone containing the commit.

For Qwen4, automatic calibration tests expert-cache capacity within the configured RAM budget and saves the measured slot count per Mac and model. On a 16 GB M4 with a 10 GB budget and an 8,192-token context, 22 slots per layer completed two runs of the 2,714-token prompt with zero new system swap-outs.

The app retains its SwiftUI controls, calibration, gateway and other bundled engines. The 0.14 build-input archive provides the runtime and dependencies. Third-party notices and licenses accompany the distribution.

See the [Apple M4 comparison with 0.17.0](benchmarks/0.18.0/README.md) for Qwen3.6 multislot throughput, Qwen4 latency and system swap-outs.

For Qwen4 wait profiles and automatic expert read-ahead, see the [English guide](GUIDE-0.16.en.md) or the [Italian guide](GUIDA-0.16.md). Open issues about the SwiftUI client in this repository.

## Engine updates and release notices

GitHub Actions checks JustVugg/colibri main every six hours. Each new upstream revision gets a reviewable PR changing engine-revision.txt. The scheduled job explicitly dispatches the macOS build and tests on the proposed branch. Maintainers can run either workflow from the Actions tab. Repository Actions settings must allow GitHub Actions to create pull requests. The CI builds both pinned Metal engines and the SwiftUI app, verifies its signature, exercises the bundled gateway CLI and tests the release-notice filter. GPU inference on a physical Mac remains a release check.

After testing the release candidate on hardware, publish a stable release as Latest, attach Colibri-X.Y.Z-arm64.zip, and include the exact HTML comment `<!-- colibri-macos-tested -->` in the release notes. Builds with the release checker query the public latest release on startup and daily while open. A newer tested release appears as a link below the installed version.
