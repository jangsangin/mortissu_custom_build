# OnePlus 15 · MortisSU + NoMount 커널 빌더

jangsangin/cos-badgeall(FinaSU 기반)을 **MortisSU**(MiToverG422/MortisSU) 기반으로 재구성한 빌드.
NoMount(maxsteeel/nomount) 드라이버를 커널에 내장(`CONFIG_NOMOUNT=y`)한다. 대상 기기는 **OnePlus 15**.

## 실행
Actions → "Build and Release OnePlus Kernels" → Run workflow.
- `ksu_options` 기본값 `[{"type":"MORTISSU","hash":"master"}]` — master 최신 커밋. 브랜치·태그·커밋도 가능.
- `nomount_ref` 기본값 `latest` — NoMount 최신 v* 태그(릴리스 zip과 같은 버전). `master`/`dev`/커밋도 가능.
- `manager_apk_url` — 비우면 MortisSU "Build Manager" CI의 최신 `manager` 아티팩트 서명을 커널이 신뢰.
  직접 빌드한 매니저를 쓰려면 그 APK(또는 APK가 든 zip) 직링크를 넣는다.

## FinaSU 버전과 다른 점
- MortisSU 커널 Kbuild 기본값은 신뢰 매니저가 없음(`KSU_EXPECTED_SIZE=0`) → 빌드 때 매니저 APK 인증서를 넣어 고정.
- SUSFS 없음: MortisSU에는 SUSFS 연동 코드가 없어 항상 SUSFS 없이 빌드.
- NoMount는 FinaSU 내장 방식이 아니라 커널 내장 드라이버 + NoMount 메타모듈(사용자 공간 `nm`, 모듈 마운트)로 동작.
  릴리스에 NoMount 메타모듈 zip을 함께 첨부한다(LKM은 로드하지 않음).
- `nm` CLI shim 제거(메타모듈이 `nm`을 제공).

## Features (per `configs/a16/OP15-*.json`)
NoMount built-in,
BBR/BBRv3, TTL, IP set, Unicode fix, NTSync, Droidspaces, Performance/opt OFF.
Baseband Guard: `"bbg": false` by default (suspected boot-failure cause on some
builds); set `"bbg": true` in the json to enable.

### Ported from KRILIKD-KERNEL
Each key in the json switches one layer on (`true`) or off. A layer that does not
fit the tree is skipped with a warning before anything is changed; the build
step summary lists what was actually applied. Sources and licenses:
`.github/scripts/krilikd/NOTICE.md`.

| json key | What it adds | Notes |
|---|---|---|
| `vpnhide` | okhsunrog/vpnhide built in (`CONFIG_VPNHIDE`) | Latest release tag (pin with `vpnhide_commit`). Falls back to network-only if SUSFS holds the fs/ call sites. Configure with the vpnhide app; don't install vpnhide-kmod too. |
| `net_extra` | CONNMARK, CIFS, BIC/Westwood/HTCP congestion control | CIFS builds netfs in (stock ships it as a module). TPROXY, REJECT, IPv4 NAT, WireGuard, BTF/eBPF/FUSE-BPF are already on in stock GKI, so they are not added again. |
| `usb_arsenal` | ravindu644/USB-Arsenal gadget patches (ISO/DVD mass storage) | Pin with `usb_arsenal_commit`. |
| `rekernel` | Sakion-Team/Re-Kernel as a built-in driver | Pinned to `ac08296` (KRILIKD known-good); override with `rekernel_commit`. |
| `awl` | ASB exact-name wakeup-source blocker (`/sys/kernel/asb_wakeup/blocklist`) | Reviewed patch exists for 6.12.69 only; empty policy by default. |
| `sdp900` | USB data-port input limit 500 → 900 mA | Check `cat /proc/sdp900ma`; boot arg `oplus_sdp_900ma=0` turns it off. |
| `exec_gate` | KriZygisk exec gate (`/dev/krilikd_exec_gate`) | Idle until a root monitor arms it; no exported symbols. |

## Differences from the BakaSU builder
- `Add FinaSU` step replaces `Add BakaSU` (clones LyraVoid/FinaSU, version =
  30000 + commits, symlinks `common/drivers/kernelsu`, dereferences `uapi`).
- NoMount-Suite (Bouteillepleine/NoMount-Suite, the `hookless`/`pathhide`/`ghost`
  kernel-source patch stack) is not built at all; FinaSU ships its own built-in
  NoMount engine as a userspace driver instead (see LyraVoid/FinaSU).
- `FinaSU SUSFS verify and post fixes` runs after SUSFS (ported from finagki), and
  selects `CONFIG_KSU_HOOK_SUSFS_INLINE` when FinaSU's checker passes.
- Cron workflows (nms-canary, kernel monitor) removed.

## Not build-tested
This was assembled without running CI. First run may need small fixes.
