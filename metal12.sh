set -eu
D="Lab/chunks"
mkdir -p "$D"
MACOSX_DEPLOYMENT_TARGET=26.0 make -B -C upstream/c qwen36 METAL=1 OMPDIR="$PWD/libomp/23.1.7"
cp upstream/c/qwen36 "$D/"
install_name_tool -change @@HOMEBREW_PREFIX@@/opt/libomp/lib/libomp.dylib @executable_path/libomp.dylib "$D/qwen36"
codesign -fs - "$D/qwen36"
