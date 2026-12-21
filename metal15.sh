#!/bin/bash
set -eu
cd "$(dirname "$0")"
base=Lab/qwen4-dev/c
dst=Lab/qwen4-release/c
mkdir -p "$dst"
rsync -a --exclude='*.o' --exclude='*.d' --exclude=qwen38 --exclude=libomp.dylib "$base/" "$dst/"
patch -s -d "$dst" -p2 < Qwen4/prefill-3496.patch
patch -s -d "$dst" -p2 < Qwen4/polled-wait.patch
cp Vendor/Qwen4Metal/keepalive.h "$dst/"
cat "$base/metal/qwen38.metal" Vendor/Qwen4Metal/keepalive.metal > "$dst/metal/qwen38.metal"
python3 - "$base" "$dst" <<'PY'
from pathlib import Path
import sys
a,b=map(Path,sys.argv[1:])
def patch(name, edits):
    s=(b/name).read_text()
    for before,after in edits:
        if s.count(before)!=1: raise RuntimeError(f'{name}: upstream context changed')
        s=s.replace(before,after)
    (b/name).write_text(s)
patch('qwen38_metal.m',[('static int q38m_init_locked(void) {','static double q38m_now(void);\n#include "keepalive.h"\nstatic int q38m_init_locked(void) {'),('        id<MTLFunction> fm =','        ka_init(lib);\n        id<MTLFunction> fm ='),('ok = q38m_wait(g_dcb,','ka_touch();\n            ok = q38m_wait(g_dcb,')])
patch('qwen38_core.h',[('static inline int q38_kv16(void){','static inline int q38_kv16(void){\n    if (!getenv("COLI_METAL") || strcmp(getenv("COLI_METAL"),"0")) return 0; /* GPU reads float32 KV */')])
PY
MACOSX_DEPLOYMENT_TARGET=26.0 make -B -C "$dst" qwen38 METAL=1 OMPDIR="$PWD/libomp/23.1.7"
cp "$dst/qwen38" Lab/qwen4-release/qwen4-metal
install_name_tool -change @@HOMEBREW_PREFIX@@/opt/libomp/lib/libomp.dylib @executable_path/libomp.dylib Lab/qwen4-release/qwen4-metal
codesign -fs - Lab/qwen4-release/qwen4-metal
