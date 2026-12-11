# OnePlus 15 · MortisSU kernel builder

Based on WildKernels/OnePlus_KernelSU_SUSFS, with the OP15 configs, manifests and
build scripts taken from Bouteillepleine/OnePlus-BakaSu_NMS. Root is **MortisSU**
([MiToverG422/MortisSU](https://github.com/MiToverG422/MortisSU)) only; device is
**OnePlus 15** only (6.12.23 / .58 / .69 / .81).

The MortisSU source is **fetched automatically** from upstream at build time
(`git clone` in the `Add MortisSU` step). Nothing of it is vendored here.

## Run
Actions → "Build and Release OnePlus Kernels" → Run workflow.
`ksu_options` default `[{"type":"MORTISSU","hash":"release"}]`:
- `release` = latest MortisSU release tag; the release's APK is attached as manager.
- any branch / tag / sha also works, but then no manager APK is attached unless it
  equals the latest release commit.
- `susfs_ref` stays `off` (see below).

## How MortisSU is wired in
1. `Add MortisSU` clones the repo, pins `KSU_VERSION` (30000 + commit count) and the
   source dir in `kernel/Kbuild`, dereferences `kernel/include/uapi`, symlinks
   `common/drivers/kernelsu`, adds the Makefile/Kconfig entries (same as MortisSU's
   own `kernel/setup.sh`) and sets `CONFIG_KSU=y`, `CONFIG_KPROBES=y`.
2. `MortisSU trusted manager`: MortisSU trusts **no** manager unless the signing
   certificate is compiled in (`KSU_EXPECTED_SIZE/HASH`). The certificate is read
   from the latest upstream release APK. To trust your own key instead, set the
   repository variables `MORTISSU_EXPECTED_SIZE` (e.g. `0x033b`) and
   `MORTISSU_EXPECTED_HASH` (sha256 of the DER cert, lowercase hex).
3. `Apply NoMount` (json key `nomount`, default `true`) — see below.

## NoMount
`.github/scripts/nomount/apply_nomount.sh` clones `maxsteeel/nomount`, applies its
kernel part to `common/` and sets `CONFIG_NOMOUNT=y`. Optional keys in the device
json: `nomount_repo`, `nomount_commit`, `nomount_patch` (path of the kernel patch
inside the repo). The `nm` CLI shim (`nm_cli_shim.zip` release asset) installs
`/data/adb/ksu/bin/nm` for modules that expect it.

**Not verified:** that repo could not be read when this was written, so the script
finds the kernel patch by name/version and fails with a printed repo tree if it
cannot. If the first run stops there, set `nomount_patch` in the json.

## SUSFS
Not supported on MortisSU: SUSFS needs KernelSU-side glue (`KSU_SUSFS`) which
MortisSU does not have, so the build fails early if `susfs_ref` is set. The
SUSFS scripts under `.github/scripts/` are kept only for reference.

## Features (per `configs/a16/OP15-*.json`)
BBR/BBRv3, TTL, IP set, Unicode fix, NTSync, Droidspaces, vpnhide, net_extra,
usb_arsenal, rekernel, sdp900, exec_gate (see the original table in git history).
Baseband Guard: `"bbg": false` by default.

## Not build-tested
Assembled without running CI. First run may need small fixes.
