#!/usr/bin/env bash
# Download authenticated Ubuntu 22.04 compatibility libraries into this job only.
set -euo pipefail
: "${LIK_JOB_DIR:?}"
command -v apt-get >/dev/null || { echo "::error::apt-get required for isolated compatibility libraries"; exit 1; }
keyring=/usr/share/keyrings/ubuntu-archive-keyring.gpg
test -r "$keyring" || { echo "::error::Ubuntu archive keyring missing; configure LIK_COMPAT_LIBDIR instead"; exit 1; }
work="$LIK_JOB_DIR/compat-apt"
mkdir -p "$work"/{lists/partial,archives/partial,empty,downloads}
touch "$work/status"
cat > "$work/sources.list" <<EOF
deb [arch=amd64 signed-by=$keyring] https://archive.ubuntu.com/ubuntu jammy main universe
deb [arch=amd64 signed-by=$keyring] https://archive.ubuntu.com/ubuntu jammy-updates main universe
deb [arch=amd64 signed-by=$keyring] https://security.ubuntu.com/ubuntu jammy-security main universe
EOF
# APT_CONFIG is read before system config; redirect all configuration and mutable state.
cat > "$work/apt.conf" <<EOF
Dir::Etc::main "/dev/null";
Dir::Etc::parts "$work/empty";
Dir::Etc::sourcelist "$work/sources.list";
Dir::Etc::sourceparts "$work/empty";
Dir::Etc::preferences "/dev/null";
Dir::Etc::preferencesparts "$work/empty";
Dir::State::status "$work/status";
Dir::State::lists "$work/lists";
Dir::State::extended_states "$work/extended_states";
Dir::Cache::archives "$work/archives";
Dir::Cache::pkgcache "";
Dir::Cache::srcpkgcache "";
APT::Architecture "amd64";
APT::Architectures { "amd64"; };
Acquire::Languages "none";
Acquire::Retries "3";
APT::Update::Error-Mode "any";
EOF
export APT_CONFIG="$work/apt.conf"
apt-get update
(
    cd "$work/downloads"
    apt-get download libtinfo5:amd64 libxml2:amd64 libicu70:amd64
)
for deb in "$work"/downloads/*.deb; do
    dpkg-deb -x "$deb" "$LIK_JOB_DIR/compat"
done
# Merge library locations without modifying any of the extracted files.
mkdir -p "$LIK_JOB_DIR/compat/lib-path"
for directory in "$LIK_JOB_DIR/compat/lib/x86_64-linux-gnu" "$LIK_JOB_DIR/compat/usr/lib/x86_64-linux-gnu"; do
    if [ -d "$directory" ]; then
        for lib in "$directory"/*.so*; do
            [ -e "$lib" ] || continue
            ln -sfn "$lib" "$LIK_JOB_DIR/compat/lib-path/$(basename "$lib")"
        done
    fi
done
test -e "$LIK_JOB_DIR/compat/lib-path/libtinfo.so.5"
test -e "$LIK_JOB_DIR/compat/lib-path/libxml2.so.2"
rm -rf -- "$work"
