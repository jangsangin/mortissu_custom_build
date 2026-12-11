#!/usr/bin/env bash
# Builds the "nm CLI shim" flashable module: a standalone, freestanding
# aarch64 build of maxsteeel/nomount's userspace `nm` CLI (vendored in this
# same directory, see UPSTREAM.md), installed to /data/adb/ksu/bin/nm.
#
# Why this exists: MortisSU's built-in NoMount driver and this `nm` CLI speak
# the exact same kernel wire protocol (one add_key("nomount","trigger",...)
# syscall against an identical packed payload -- same magic, same command
# numbers). So third-party KernelSU modules written against the external
# NoMount metamodule's `nm` binary work unmodified against MortisSU's built-in
# NoMount, with zero MortisSU fork changes, as long as `nm` exists somewhere
# such a module's own script looks for it. /data/adb/ksu/bin/nm is one of
# those conventional lookup paths and is never mistaken for an installed
# NoMount metamodule (which lives under /data/adb/modules/nomount and would
# make the built-in engine "stand down" -- see MortisSU's nomount.md docs).
#
# Usage: build_nm_shim.sh <output_zip_path>
#
# Requires `clang` on PATH with aarch64 codegen support (any recent clang;
# the kernel build's own toolchain, already on PATH by this point, works
# fine -- nm.c/nm.h are freestanding: raw syscalls, hand-rolled strcmp, a
# custom _start, no libc, no NDK/sysroot needed).
set -euo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_ZIP="${1:?usage: build_nm_shim.sh <output_zip_path>}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "::group::Build nm CLI shim"

command -v clang >/dev/null 2>&1 || { echo "::error::clang not found on PATH"; exit 1; }

BIN="$WORK/nm"
clang --target=aarch64-linux-android21 -nostdlib -static -ffreestanding \
      -fno-stack-protector -O2 -s \
      -Wl,-e,_start -Wl,--build-id=none \
      -o "$BIN" "$SELF_DIR/nm.c"

[ -x "$BIN" ] || { echo "::error::nm build did not produce an executable"; exit 1; }
SIZE=$(stat -c%s "$BIN")
echo "Built nm: ${SIZE} bytes"

MOD="$WORK/module"
mkdir -p "$MOD/common/bin" "$MOD/META-INF/com/google/android"
cp "$BIN" "$MOD/common/bin/nm"
chmod 755 "$MOD/common/bin/nm"

cat > "$MOD/module.prop" <<EOF
id=nm_cli_shim
name=NoMount CLI Shim (nm)
version=v1.0
versioncode=1
author=cos-badgeall
description=Installs the standalone upstream \`nm\` CLI (maxsteeel/nomount, vendored under .github/scripts/nm_cli_shim/) to /data/adb/ksu/bin/nm, so scripts written for an external NoMount module work unchanged against MortisSU's built-in NoMount driver. Ships no system/vendor/product tree and contributes zero mount rules; always skip_mount.
EOF

: > "$MOD/skip_mount"

cat > "$MOD/customize.sh" <<'EOF'
SKIPMOUNT=true
PROPFILE=false
POSTFSDATA=true
LATESTARTSERVICE=false

ui_print "- Installing nm CLI shim to /data/adb/ksu/bin/nm"
mkdir -p /data/adb/ksu/bin
cp -f "$MODPATH/common/bin/nm" /data/adb/ksu/bin/nm
chmod 0755 /data/adb/ksu/bin/nm
chown 0:0 /data/adb/ksu/bin/nm
chcon u:object_r:system_file:s0 /data/adb/ksu/bin/nm 2>/dev/null || true
EOF

cat > "$MOD/post-fs-data.sh" <<'EOF'
#!/system/bin/sh
# Defensive: re-ensure the binary is present/executable every boot even if
# /data/adb/ksu/bin was cleared for some reason.
MODDIR=${0%/*}
SRC="$MODDIR/common/bin/nm"
DST=/data/adb/ksu/bin/nm
if [ -f "$SRC" ] && [ ! -x "$DST" ]; then
  mkdir -p /data/adb/ksu/bin
  cp -f "$SRC" "$DST"
  chmod 0755 "$DST"
  chown 0:0 "$DST"
fi
EOF

cat > "$MOD/uninstall.sh" <<'EOF'
#!/system/bin/sh
rm -f /data/adb/ksu/bin/nm
EOF

chmod 755 "$MOD/customize.sh" "$MOD/post-fs-data.sh" "$MOD/uninstall.sh"

printf '#MAGISK\n' > "$MOD/META-INF/com/google/android/update-binary"
printf '#MAGISK\n' > "$MOD/META-INF/com/google/android/updater-script"

mkdir -p "$(dirname "$OUT_ZIP")"
rm -f "$OUT_ZIP"
( cd "$MOD" && zip -r9 -X "$OUT_ZIP" . -x ".*" >/dev/null )

echo "nm CLI shim module: $OUT_ZIP ($(stat -c%s "$OUT_ZIP") bytes)"
echo "::endgroup::"
