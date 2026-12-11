#!/usr/bin/env bash
# SUSFS on MortisSU.
#
# SUSFS has two halves: the kernel half (fs/susfs.c, hooks in fs/, mm/ ...) and
# the KernelSU half (Kconfig KSU_SUSFS*, supercall/hook glue). apply_susfs.sh
# does the kernel half and expects the KernelSU half to exist already.
#
#   * MortisSU already carries `config KSU_SUSFS`  -> go straight to apply_susfs.sh
#   * it does not -> apply simonpunk's KernelSU/10_enable_susfs_for_ksu.patch to
#     the MortisSU tree first, then apply_susfs.sh.
#
# That patch targets official KernelSU, so it can reject on MortisSU's layout.
# This script checks with --dry-run first and, on failure, prints the rejects
# and stops BEFORE anything is modified, so the log shows exactly what to port.
set -euo pipefail

for v in KERNEL_PLATFORM_FOLDER COMMON_KERNEL_FOLDER SUSFS_FOLDER KSU_FOLDER GITHUB_ENV; do
  [ -n "${!v:-}" ] || { echo "::error::apply_susfs_mortissu: $v is not set"; exit 1; }
done

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KCONFIG="$KSU_FOLDER/kernel/Kconfig"
[ -f "$KCONFIG" ] || { echo "::error::apply_susfs_mortissu: $KCONFIG missing"; exit 1; }

if grep -qE '^[[:space:]]*config[[:space:]]+KSU_SUSFS([[:space:]]|$)' "$KCONFIG"; then
  echo "MortisSU already carries the KSU side of SUSFS (config KSU_SUSFS)"
else
  PATCH="$SUSFS_FOLDER/kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch"
  if [ ! -f "$PATCH" ]; then
    echo "::error::apply_susfs_mortissu: MortisSU has no KSU_SUSFS and susfs4ksu ships no $PATCH"
    find "$SUSFS_FOLDER/kernel_patches" -maxdepth 2 -type f | sort | head -40
    exit 1
  fi
  cd "$KSU_FOLDER"
  echo "MortisSU has no KSU_SUSFS; trying ${PATCH##*/}"
  if ! patch -p1 -F2 --forward --dry-run < "$PATCH" > /tmp/ksu_susfs_dry.log 2>&1; then
    cat /tmp/ksu_susfs_dry.log | tail -80
    echo "::error::SUSFS KernelSU patch does not fit this MortisSU tree (nothing was modified). The KSU-side glue has to be ported to MortisSU's hook/ and supercall/ layout; the rejects above show where."
    exit 1
  fi
  patch -p1 -F2 --forward < "$PATCH"
  grep -qE '^[[:space:]]*config[[:space:]]+KSU_SUSFS([[:space:]]|$)' "$KCONFIG" \
    || { echo "::error::patch applied but Kconfig still has no KSU_SUSFS"; exit 1; }
  echo "KSU side of SUSFS applied to MortisSU"
fi

# MortisSU hooks syscalls itself (hook/); SUSFS v2 patches add their own inline
# hooks for the same calls. Surface it in the log rather than guessing.
if grep -rqsE 'syscall_hook|tp_marker' "$KSU_FOLDER/kernel" && grep -qE '^[[:space:]]*config[[:space:]]+KSU_HOOK_SUSFS_INLINE|KSU_SUSFS_SUS_SU' "$KCONFIG"; then
  echo "::warning title=SUSFS + MortisSU hooks::both hook systems are present; if the boot log shows duplicate sucompat handling, one of them has to be turned off"
fi

exec bash "$SCRIPTS_DIR/apply_susfs.sh"
