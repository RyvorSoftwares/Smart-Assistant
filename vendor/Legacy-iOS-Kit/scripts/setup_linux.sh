#!/usr/bin/env bash
set -euo pipefail
: "${LIK_JOB_DIR:?}" "${GITHUB_ENV:?}" "${GITHUB_PATH:?}"
# Never sudo or alter shared runner libraries, package manager state, or home toolchains.
for cmd in git curl tar xz make fakeroot rsync perl file dpkg-deb python3 cc; do
    command -v "$cmd" >/dev/null || { echo "::error::Cerberus runner is missing $cmd; install it as runner administrator."; exit 1; }
done
test "$(uname -m)" = x86_64 || { echo "::error::The legacy Linux toolchain requires x86_64."; exit 1; }
theos="$LIK_JOB_DIR/theos"
git clone --depth 1 --recurse-submodules --shallow-submodules https://github.com/theos/theos.git "$theos"
mkdir -p "$theos/toolchain/linux/iphone" "$theos/sdks"
archive="$LIK_JOB_DIR/toolchain.tar.lzma"
curl -fL --retry 3 https://github.com/sbingner/llvm-project/releases/latest/download/linux-ios-arm64e-clang-toolchain.tar.lzma -o "$archive"
tar -xf "$archive" -C "$theos/toolchain/linux/iphone" --strip-components=1
rm -f -- "$archive"
git clone --depth 1 --filter=blob:none --sparse https://github.com/mstg/iOS-full-sdk.git "$LIK_JOB_DIR/sdks"
git -C "$LIK_JOB_DIR/sdks" sparse-checkout set iPhoneOS9.3.sdk
mv "$LIK_JOB_DIR/sdks/iPhoneOS9.3.sdk" "$theos/sdks/"
rm -rf -- "$LIK_JOB_DIR/sdks"
bin="$theos/toolchain/linux/iphone/bin"
# Prefer an administrator-provided directory, otherwise provision authentic
# Jammy libraries only when the isolated compiler cannot start.
if [ -z "${LIK_COMPAT_LIBDIR:-}" ] && ! "$bin/clang" --version >/dev/null 2>&1; then
    bash "$(dirname "$0")/setup_compat_linux.sh"
    LIK_COMPAT_LIBDIR="$LIK_JOB_DIR/compat/lib-path"
fi
if [ -n "${LIK_COMPAT_LIBDIR:-}" ]; then
    export LD_LIBRARY_PATH="$LIK_COMPAT_LIBDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    printf 'LD_LIBRARY_PATH=%s\n' "$LD_LIBRARY_PATH" >> "$GITHUB_ENV"
fi
if ! "$bin/clang" --version; then
    echo "::error::Legacy clang cannot start. Inspect missing libraries (ldd); configure LIK_COMPAT_LIBDIR with genuine compatible libraries."
    ldd "$bin/clang" || true
    exit 1
fi
printf 'THEOS=%s\n' "$theos" >> "$GITHUB_ENV"
printf '%s\n' "$bin" >> "$GITHUB_PATH"
