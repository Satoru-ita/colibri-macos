#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="Colibri 0.15.1.app"
r="$app/Contents/Resources"
mkdir -p "$r" "$app/Contents/MacOS" .native
if [ ! -f "$r/engine/qwen36" ]; then
 rsync -a --exclude=colibri-desktop runtime/ "$r/"
fi
if [[ upstream/c/qwen36_graph.h -nt Lab/chunks/qwen36 || ! -x Lab/chunks/qwen36 || upstream/c/qwen36.c -nt Lab/chunks/qwen36 ]]; then bash metal12.sh; fi
cp Qwen4/coli engine/autotune.py engine/openai_server.py engine/qwen_metal_pool.py Lab/chunks/qwen36 "$r/engine/"
bash metal15.sh
cp Lab/qwen4-release/qwen4-metal Lab/qwen4-meter/macmon Qwen4/qwen4_calibration.py Qwen4/prompt-2714-tokens.txt "$r/engine/"
cp Lab/qwen4-meter/LICENSE "$r/macmon-LICENSE"
cp Benchmark/results.json "$r/"
cp Vendor/SwiftTerm/LICENSE "$r/SwiftTerm-LICENSE"
cp group_calibration.py calibrate.py preview.py agent_mac.py "$r/"
sed 's/0.2.0/0.15.1/;s/<string>2<\//<string>17<\//' Info2.plist > "$app/Contents/Info.plist"
math=Vendor/SwiftMath/Sources/SwiftMath
cp -R "$math/mathFonts.bundle" "$r/"
cp Vendor/SwiftMath/LICENSE "$r/SwiftMath-LICENSE"
flags=(-target arm64-apple-macos26.0 -module-cache-path "$PWD/.cache")
if [ ! -f .native/libSwiftMath.a ]; then
 swiftc "${flags[@]}" -emit-library -static -emit-module -module-name SwiftMath -emit-module-path .native/SwiftMath.swiftmodule MathResources.swift "$math"/MathBundle/*.swift $(find "$math/MathRender" -name '*.swift') -o .native/libSwiftMath.a
fi
if [ ! -f .native/libSwiftTerm.a ]; then bash term-build.sh; fi
swiftc "${flags[@]}" -I .native -L .native -lSwiftMath -lSwiftTerm Sources/*.swift -o "$app/Contents/MacOS/Colibri"
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" Colibri-0.15.1-arm64.zip
