/*
 * MortisSU does not use the inline-hook sucompat API that simonpunk's SUSFS
 * kernel patch (fs/exec.c, fs/open.c, fs/stat.c, drivers/input/input.c,
 * kernel/reboot.c, all guarded by #ifdef CONFIG_KSU_SUSFS) calls directly.
 * MortisSU hides su/root through its own syscall-table dispatcher instead
 * (hook/syscall_event_bridge.c, registered via hook/syscall_hook_manager.c),
 * which keeps running unchanged and is NOT touched by this file.
 *
 * These are deliberately inert: they satisfy the symbols SUSFS's fs-side
 * patch calls so the kernel links, without adding a second, independent
 * su-hiding path alongside MortisSU's own (two independent su-redirection
 * paths acting on the same exec is the kind of thing that is hard to reason
 * about and was not something this integration could compile- or boot-test).
 * This intentionally does NOT give SUSFS's own su-hiding/CONFIG_KSU_SUSFS_SUS_SU
 * behaviour; MortisSU's existing mechanism remains the only one in effect.
 * SUSFS's path/mount/kstat/map/uname/cmdline hiding (the fs/-side half, see
 * apply_susfs.sh) is unaffected by this file and works normally.
 */
#ifndef __KSU_SUSFS_MORTISSU_STUB_H
#define __KSU_SUSFS_MORTISSU_STUB_H
#endif
