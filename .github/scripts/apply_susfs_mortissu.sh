#!/usr/bin/env bash
# SUSFS on MortisSU.
#
# SUSFS has two halves:
#   * the kernel half  (fs/susfs.c, hooks in fs/, mm/, drivers/input, kernel/
#     reboot.c, kernel/sys.c ...) -- applied by apply_susfs.sh, unchanged here.
#   * a KernelSU half, normally supplied by patching KernelSU/kernel/* with
#     simonpunk's kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch.
#
# That patch's base tree hooks execve/faccessat/stat/reboot/input the same
# way SUSFS's kernel half expects to call them: inline, from fixed call sites
# in fs/exec.c etc. MortisSU hooks those same syscalls its OWN way, through a
# central dispatcher (hook/syscall_event_bridge.c + hook/syscall_hook_manager.c,
# a hooked syscall table), which also carries MortisSU features the upstream
# patch's tree does not have (preinit integration, adb-root escalation,
# per-process tracker marking). The 10_... patch's Kbuild hunk even DELETES
# hook/syscall_event_bridge.o, hook/syscall_hook_manager.o, hook/tp_marker.o
# and the per-arch hook/*/syscall_hook.o from the build -- i.e. it assumes
# none of that exists. Applying it verbatim would silently remove MortisSU's
# own root-hiding/dispatch mechanism (not just its SUSFS parts) in a way this
# integration cannot compile- or boot-test.
#
# So this script does NOT apply that patch. Instead it adds exactly the small,
# self-contained pieces SUSFS's kernel half actually calls across the
# process boundary, and nothing else:
#   1. the KSU_SUSFS Kconfig menu (verbatim from the 10_... patch, append-only)
#   2. susfs_mortissu_stub.c, generated fresh by gen_susfs_stub.py every run:
#      inert implementations of whichever of the handful of symbols SUSFS's
#      fs/exec.c, fs/open.c, fs/stat.c and drivers/input/input.c call
#      (ksu_handle_execveat*, ksu_handle_faccessat, ksu_handle_stat,
#      ksu_handle_input_handle_event + their enabling static keys) MortisSU's
#      own live tree does not already define itself -- it has been adding
#      real implementations of some of these over time, so this is checked on
#      every build rather than assumed fixed. Whichever of these end up as
#      stubs are permanently disabled/no-op -- see susfs_mortissu_stub.h for
#      why -- so MortisSU's own, already-working su-hiding stays the only one
#      in effect for those, and SUSFS's fs/mount/kstat/map/uname/cmdline
#      hiding (independent of sucompat) works normally regardless.
#   3. kernel/supercall/supercall.c's ksu_handle_sys_reboot(): SUSFS's
#      kernel/reboot.c hunk calls this exact function (same name, same
#      signature) directly, rather than through a kprobe. MortisSU already
#      has a function with that exact name and signature -- it is currently
#      reached through a kprobe on the reboot syscall. Made non-static (so
#      the main kernel image can call it) and the now-redundant kprobe
#      wrapper removed, so it runs exactly once per reboot(2) call instead of
#      twice.
# KSU_NO_PREINIT is defined automatically by apply_susfs.sh when the KSU tree
# has no ksu_setup_preinit_file() (MortisSU's preinit is named differently),
# which excludes the one block in fs/exec.c that would otherwise reference
# preinit symbols this script does not provide.
set -euo pipefail

for v in KERNEL_PLATFORM_FOLDER COMMON_KERNEL_FOLDER SUSFS_FOLDER KSU_FOLDER GITHUB_ENV; do
  [ -n "${!v:-}" ] || { echo "::error::apply_susfs_mortissu: $v is not set"; exit 1; }
done

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KCONFIG="$KSU_FOLDER/kernel/Kconfig"
KBUILD="$KSU_FOLDER/kernel/Kbuild"
STUB_C="$KSU_FOLDER/kernel/feature/susfs_mortissu_stub.c"
STUB_H="$KSU_FOLDER/kernel/feature/susfs_mortissu_stub.h"
SUPERCALL_C="$KSU_FOLDER/kernel/supercall/supercall.c"
SUPERCALL_H="$KSU_FOLDER/kernel/supercall/supercall.h"

for f in "$KCONFIG" "$KBUILD" "$SUPERCALL_C" "$SUPERCALL_H" "$SCRIPTS_DIR/gen_susfs_stub.py" "$SCRIPTS_DIR/susfs_mortissu_stub.h" "$SCRIPTS_DIR/susfs_kconfig_menu.txt"; do
  [ -f "$f" ] || { echo "::error::apply_susfs_mortissu: expected file missing: $f"; exit 1; }
done

if grep -qE '^[[:space:]]*config[[:space:]]+KSU_SUSFS([[:space:]]|$)' "$KCONFIG"; then
  echo "MortisSU Kconfig already has KSU_SUSFS; leaving it alone"
else
  # Insert before the LAST "endmenu" line (the one closing the outer
  # "menu KernelSU"), not after it, so the new menu nests inside like
  # upstream's own patch does rather than becoming a sibling top-level menu.
  # Purely cosmetic for menuconfig; defconfig values would work either way.
  LAST_ENDMENU_LINE="$(grep -nx 'endmenu' "$KCONFIG" | tail -1 | cut -d: -f1)"
  [ -n "$LAST_ENDMENU_LINE" ] || { echo "::error::apply_susfs_mortissu: no 'endmenu' line in $KCONFIG"; exit 1; }
  python3 - "$KCONFIG" "$LAST_ENDMENU_LINE" "$SCRIPTS_DIR/susfs_kconfig_menu.txt" <<'PYEOF'
import sys
kconfig_path, at_line, menu_path = sys.argv[1:4]
at_line = int(at_line)
lines = open(kconfig_path, encoding="utf-8").read().split("\n")
menu = open(menu_path, encoding="utf-8").read().rstrip("\n").split("\n")
lines[at_line-1:at_line-1] = [""] + menu + [""]
open(kconfig_path, "w", encoding="utf-8").write("\n".join(lines))
PYEOF
  grep -qE '^[[:space:]]*config[[:space:]]+KSU_SUSFS([[:space:]]|$)' "$KCONFIG" \
    || { echo "::error::apply_susfs_mortissu: KSU_SUSFS Kconfig insert did not take"; exit 1; }
  [ "$(grep -cx 'endmenu' "$KCONFIG")" -ge 2 ] \
    || { echo "::error::apply_susfs_mortissu: KSU_SUSFS menu did not nest correctly in $KCONFIG"; exit 1; }
  echo "added the KSU_SUSFS Kconfig menu to $KCONFIG (nested under menu \"KernelSU\")"
fi

cp "$SCRIPTS_DIR/susfs_mortissu_stub.h" "$STUB_H"
# Generated fresh every run: MortisSU is fetched live, and it has already
# started shipping real implementations of some of these symbols itself
# (ksu_su_compat_enabled, ksu_handle_execveat_sucompat and
# ksu_handle_input_handle_event were all added upstream after this
# integration was first written -- a fixed stub file collided with them as
# duplicate symbols at link time). This checks what is already defined in
# the live tree and only emits what is still missing, so it keeps working as
# MortisSU's own coverage grows instead of breaking the next time it does.
python3 "$SCRIPTS_DIR/gen_susfs_stub.py" "$KSU_FOLDER/kernel" "$STUB_C"
if ! grep -q 'feature/susfs_mortissu_stub.o' "$KBUILD"; then
  grep -q 'kernelsu-objs += feature/sucompat.o' "$KBUILD" \
    || { echo "::error::apply_susfs_mortissu: feature/sucompat.o line not found in $KBUILD; adjust the anchor"; exit 1; }
  sed -i '/kernelsu-objs += feature\/sucompat.o/a kernelsu-objs += feature/susfs_mortissu_stub.o' "$KBUILD"
  grep -q 'feature/susfs_mortissu_stub.o' "$KBUILD" || { echo "::error::apply_susfs_mortissu: Kbuild wiring failed"; exit 1; }
fi
echo "feature/susfs_mortissu_stub.c generated (inert fill-ins for whatever SUSFS's sucompat/input API MortisSU doesn't already implement itself)"

if grep -qE '^(static[[:space:]]+)?int[[:space:]]+ksu_handle_sys_reboot\(' "$SUPERCALL_C" \
   && ! grep -qE '^int[[:space:]]+ksu_handle_sys_reboot\(' "$SUPERCALL_C"; then
  # still static: drop "static " from its definition and from the forward
  # declaration if any, and declare it in supercall.h so other TUs can see it.
  sed -i -E '0,/^static int ksu_handle_sys_reboot\(/s//int ksu_handle_sys_reboot(/' "$SUPERCALL_C"
  grep -qE '^int[[:space:]]+ksu_handle_sys_reboot\(' "$SUPERCALL_C" \
    || { echo "::error::apply_susfs_mortissu: could not make ksu_handle_sys_reboot non-static"; exit 1; }
fi
if grep -qE 'static struct kprobe reboot_kp' "$SUPERCALL_C"; then
  python3 - "$SUPERCALL_C" <<'PYEOF'
import re, sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
# the kprobe wrapper, its struct, and the init/exit register/unregister calls
# this is this script's own surgery (not from any upstream patch), scoped to
# exactly the symbols the comment block above names.
s, n1 = re.subn(
    r"\nstatic int reboot_handler_pre\(struct kprobe \*p, struct pt_regs \*regs\)\n\{.*?\n\}\n",
    "\n", s, count=1, flags=re.S)
s, n2 = re.subn(
    r"\nstatic struct kprobe reboot_kp = \{.*?\n\};\n",
    "\n", s, count=1, flags=re.S)
s, n3 = re.subn(
    r'[ \t]*rc = register_kprobe\(&reboot_kp\);\n[ \t]*if \(rc\) \{\n[ \t]*pr_err\("reboot kprobe failed: %d\\n", rc\);\n[ \t]*\} else \{\n[ \t]*pr_info\("reboot kprobe registered successfully\\n"\);\n[ \t]*\}\n',
    "", s, count=1)
s, n4 = re.subn(r'[ \t]*unregister_kprobe\(&reboot_kp\);\n', "", s, count=1)
if min(n1, n2, n3, n4) == 0:
    print(f"::error::apply_susfs_mortissu: reboot kprobe surgery matched {n1},{n2},{n3},{n4} (expected 1 each)", file=sys.stderr)
    sys.exit(1)
open(p, "w", encoding="utf-8").write(s)
PYEOF
  echo "removed the now-redundant reboot kprobe in $SUPERCALL_C"
fi
grep -q 'int ksu_handle_sys_reboot(int magic1, int magic2, unsigned int cmd, void __user \*\*arg);' "$SUPERCALL_H" \
  || sed -i '/void ksu_supercalls_exit(void);/a int ksu_handle_sys_reboot(int magic1, int magic2, unsigned int cmd, void __user **arg);' "$SUPERCALL_H"
grep -q 'ksu_handle_sys_reboot' "$SUPERCALL_H" || { echo "::error::apply_susfs_mortissu: could not declare ksu_handle_sys_reboot in $SUPERCALL_H"; exit 1; }

echo "KernelSU-side SUSFS glue ready (MortisSU's own su-hiding and reboot handling, unchanged in substance)"
exec bash "$SCRIPTS_DIR/apply_susfs.sh"
