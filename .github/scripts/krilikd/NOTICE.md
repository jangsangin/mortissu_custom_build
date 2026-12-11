# Files taken from KRILIKD-KERNEL

The files in this folder, `.github/patches/android16-6.12/` and
`.github/kernel-src/krilikd_exec_gate/` come from KRILIKD-KERNEL
(https://github.com/krilikd-factory/KRILIKD-KERNEL, fork: jangsangin/KRILIKD-KERNEL).
This builder is based on that project; it is not an official KRILIKD build.

| File | Origin | License |
|---|---|---|
| `vpnhide_integrate.py`, `usb_arsenal_already_present.py`, `asb_wakeup_blocker_apply.py`, `krilikd_exec_gate_apply.py`, `cifs_modules_fix.py` | KRILIKD `.github/scripts/` | GPL-3.0-or-later |
| `kernel-src/krilikd_exec_gate/krilikd_exec_gate.c` | KRILIKD `.github/kernel-src/` | GPL-2.0-only |
| `patches/android16-6.12/asb-wakeup-blocker-6.12.69.patch` | KRILIKD `.github/patches/` | GPL-2.0 (kernel code) |
| `patches/android16-6.12/oplus-sdp-900ma.patch` | WildKernels/kernel_patches `a9ccf6e`, vendored by KRILIKD | GPL-2.0-only |

Fetched at build time (keep their own licenses): okhsunrog/vpnhide,
Sakion-Team/Re-Kernel (GPL-2.0), ravindu644/USB-Arsenal.
