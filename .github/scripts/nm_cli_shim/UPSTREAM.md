# Provenance

`nm.c` / `nm.h` are the standalone userspace CLI tool from
[maxsteeel/nomount](https://github.com/maxsteeel/nomount)
(`userspace/src/nm.c`, `userspace/src/nm.h`), vendored as-is from a `master`
snapshot. They are freestanding (no libc; raw `svc`/syscall wrappers per
arch, hand-rolled `strcmp`, custom `_start`), so they build with a bare
`clang` targeting `aarch64-linux-android` — no NDK/Docker required.

## Why this is vendored here

MortisSU's built-in NoMount driver (`userspace/ksud/src/nomount.rs` in
MiToverG422/MortisSU) and this `nm` CLI talk to the **same kernel wire protocol**:
one `add_key("nomount", "trigger", &payload, ...)` syscall against a packed,
page-sized struct. Magic value, command numbers and struct layout are
identical on both sides (confirmed by direct comparison: `MAGIC` ==
`NOMOUNT_MAGIC_SIG` == `0x4E4F4D4F554E54`, `Command`/`NM_CMD_*` enums line
up 1:1, `GetVersion`/`AddRule`/`DelRule`/`GetList` all match).

This means a standalone `nm` binary works identically against:
- the externally-installed upstream NoMount metamodule, or
- MortisSU's built-in (kernel built-in or kernel-module) NoMount driver

with **no MortisSU fork/rebuild needed** — it's a pure userspace CLI shim.
Third-party KernelSU modules that only know how to drive the external
project's `nm` binary (e.g. checking
`/data/adb/modules/nomount/bin/nm`, `/data/adb/ksu/bin/nm`,
`/data/adb/ap/bin/nm`) then work unchanged on a "built-in NoMount" setup.

## Where it's installed

`build_nm_shim.sh` builds this into a tiny static aarch64 binary and packages
it as a flashable module that installs **only** the binary, at
`/data/adb/ksu/bin/nm` — a path ksud itself already uses for `su`/
`folkzygisk` binaries, never under `/data/adb/modules/nomount/`, so it is
never mistaken by MortisSU for an installed NoMount metamodule (which would
make the built-in engine "stand down"). The packaged module ships its own
`skip_mount` marker and no `system/`/`vendor/`/`product/` tree, so it never
participates in Magic Mount or NoMount rule generation either way.
