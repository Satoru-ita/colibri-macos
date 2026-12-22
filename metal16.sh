#!/bin/bash
set -euo pipefail
commit=57b4f9abf59794808064efb0783d65caf8109a1c
repo=${COLIBRI_UPSTREAM:-Lab/official-colibri}
if [[ ! -d "$repo/.git" ]]; then
    git init -q "$repo"
fi
if ! git -C "$repo" cat-file -e "$commit^{commit}" 2>/dev/null; then
    git -C "$repo" fetch --depth 1 https://github.com/JustVugg/colibri.git "$commit"
fi
src=$(mktemp -d)
trap 'rm -rf "$src"' EXIT
git -C "$repo" archive "$commit" c | tar -xf - -C "$src"
MACOSX_DEPLOYMENT_TARGET=26.0 make -j4 -C "$src/c" qwen36 qwen38 METAL=1 OMPDIR="$PWD/libomp/23.1.7"
for name in qwen36 qwen38; do
    dest="$1/$name"
    if [[ "$name" == qwen38 ]]; then dest="$1/qwen4-metal"; fi
    cp "$src/c/$name" "$dest"
    install_name_tool -change @@HOMEBREW_PREFIX@@/opt/libomp/lib/libomp.dylib @executable_path/libomp.dylib "$dest"
    codesign -fs - "$dest"
done
