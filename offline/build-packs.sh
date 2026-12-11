#!/usr/bin/env bash
# Optional pack builds, isolated from the core app. Requires Linux legacy toolchain.
set -euo pipefail
: "${THEOS:?Run the vendored setup_linux.sh first}"
: "${LIK_JOB_DIR:?Use a dedicated temporary build directory}"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$LIK_JOB_DIR/offline-packages}"
mkdir -p "$out"
work="$(mktemp -d "$LIK_JOB_DIR/offline.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
bin="$THEOS/toolchain/linux/iphone/bin"
sdk="$THEOS/sdks/iPhoneOS9.3.sdk"
clang="$bin/clang"
ldid="$(command -v ldid || true)"
if [ -z "$ldid" ]; then
  ldid="$THEOS/bin/ldid"
fi
test -x "$ldid"
flags=(-target armv7-apple-ios9.0 -isysroot "$sdk" -miphoneos-version-min=9.0 -mlinker-version=274.2 -marm -O2 -fno-optimize-sibling-calls)
package() {
  local stage="$1" id="$2" title="$3"
  mkdir -p "$stage/DEBIAN"
  printf 'Package: %s\nName: %s\nVersion: %s\nArchitecture: iphoneos-arm\nMaintainer: Ryvor Softwares\nSection: Applications\nDepends: uk.co.ryvor.smartassistant (>= 0.1.0), firmware (>= 9.0)\nDescription: Optional standalone Smart Assistant component.\n' "$id" "$title" "${SA_PACK_VERSION:-0.1.0}" > "$stage/DEBIAN/control"
  chmod -R a+rX "$stage"
  dpkg-deb --root-owner-group -Zgzip --build "$stage" "$out/$id.deb"
}
# Use exact reviewed upstream commits, never main/latest.
git init -q "$work/sphinx"
git -C "$work/sphinx" fetch -q --depth=1 https://github.com/cmusphinx/pocketsphinx.git 7c3f085cd5413c0a3bb06d3accc615d066b87dcf
git -C "$work/sphinx" checkout -q --detach FETCH_HEAD
cmake -S "$work/sphinx" -B "$work/sphinx-build" -DCMAKE_SYSTEM_NAME=Generic \
  -DCMAKE_C_COMPILER="$clang" -DCMAKE_C_FLAGS="-target armv7-apple-ios9.0 -isysroot $sdk -miphoneos-version-min=9.0 -marm" \
  -DCMAKE_AR="$bin/llvm-ar" -DCMAKE_RANLIB="$bin/llvm-ranlib" \
  -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF
cmake --build "$work/sphinx-build" --target pocketsphinx -j2
speech="$work/speech/usr/libexec/smartassistant"
mkdir -p "$speech"
"$clang" "${flags[@]}" -I"$work/sphinx/include" -I"$work/sphinx-build/include" \
  -c "$root/offline/stt.c" -o "$work/stt.o"
# The legacy Darwin linker crashes reading LLVM's archive index. Link the
# actual Mach-O objects rather than passing the static archive to ld64.
mapfile -d '' objects < <(find "$work/sphinx-build/src/CMakeFiles/pocketsphinx.dir" -type f -name '*.obj' -print0 | sort -z)
test "${#objects[@]}" -gt 50
"$clang" "${flags[@]}" -v "$work/stt.o" "${objects[@]}" -lc++ -o "$speech/stt"
"$ldid" -S "$speech/stt"
cp -R "$work/sphinx/model/en-us" "$speech/"
# Grammar search does not need a general language model. Retain only acoustic model and dictionary.
find "$speech/en-us" -maxdepth 1 -type f ! -name 'cmudict-en-us.dict' -delete
cp "$root/offline/commands.jsgf" "$speech/"
cp "$work/sphinx/LICENSE" "$speech/POCKETSPHINX-LICENSE"
package "$work/speech" uk.co.ryvor.smartassistant.speech 'Smart Assistant Offline Speech'

git init -q "$work/llama"
git -C "$work/llama" fetch -q --depth=1 https://github.com/karpathy/llama2.c.git 350e04fe35433e6d2941dce5a1f53308f87058eb
git -C "$work/llama" checkout -q --detach FETCH_HEAD
# clock_gettime is only available starting at iOS 10; upstream uses it
# in a benchmark helper, not in inference. Use the legacy equivalent.
python3 - "$work/llama/runq.c" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
old = "struct timespec time;\n    clock_gettime(CLOCK_REALTIME, &time);\n    return time.tv_sec * 1000 + time.tv_nsec / 1000000;"
new = "struct timeval time;\n    gettimeofday(&time, NULL);\n    return (long)((uint64_t)time.tv_sec * 1000 + time.tv_usec / 1000);"
assert s.count(old) == 1, "upstream timer changed"
p.write_text("#include <sys/time.h>\n" + s.replace(old, new))
PY
llm="$work/llm/usr/libexec/smartassistant"
mkdir -p "$llm"
"$clang" "${flags[@]}" -I"$work/llama" "$root/offline/llm.c" -lc++ -o "$llm/llm"
"$ldid" -S "$llm/llm"
cp "$work/llama/LICENSE" "$llm/LLAMA2C-LICENSE"
package "$work/llm" uk.co.ryvor.smartassistant.llm 'Smart Assistant Experimental AI Runtime'
python3 "$root/offline/verify_packs.py" "$out"
