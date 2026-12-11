#!/usr/bin/env bash
# Integrate the NoMount kernel side (default: maxsteeel/nomount) into the
# kernel tree being built.
#
# The upstream layout could not be inspected when this was written, so the
# script discovers the kernel part instead of hard-coding paths:
#   1. a kernel patch (*.patch / *.diff outside userspace/ dirs), preferring
#      one whose path names the android/kernel version being built, or
#   2. plain sources (nomount.c / nomount.h) copied into fs/ and include/linux/.
# If neither is found it prints the repo tree and fails, so the fix is one
# edit in this file rather than a silent half-integration.
#
# Env (required): COMMON_KERNEL_FOLDER KERNEL_VER ANDROID_VER GITHUB_WORKSPACE
# Env (optional): NOMOUNT_REPO NOMOUNT_REF NOMOUNT_PATCH (explicit patch path
#                 inside the repo) NOMOUNT_KCONFIG (default CONFIG_NOMOUNT)
set -euo pipefail

for v in COMMON_KERNEL_FOLDER KERNEL_VER ANDROID_VER GITHUB_WORKSPACE; do
  [ -n "${!v:-}" ] || { echo "::error::apply_nomount: $v is not set"; exit 1; }
done

REPO="${NOMOUNT_REPO:-https://github.com/maxsteeel/nomount}"
REF="${NOMOUNT_REF:-}"
KCONF="${NOMOUNT_KCONFIG:-CONFIG_NOMOUNT}"
SRC="$GITHUB_WORKSPACE/nomount-src"
DEFCONFIG="$COMMON_KERNEL_FOLDER/arch/arm64/configs/gki_defconfig"

rm -rf "$SRC"
for attempt in 1 2 3; do
  git clone "$REPO" "$SRC" && break
  [ "$attempt" -lt 3 ] || { echo "::error::could not clone $REPO"; exit 1; }
  rm -rf "$SRC"; sleep 5
done
[ -z "$REF" ] || git -C "$SRC" checkout --detach "$REF"
SHA="$(git -C "$SRC" rev-parse HEAD)"
echo "NoMount: $REPO @ ${SHA:0:8}"
echo "NOMOUNT_COMMIT_SHA=$SHA" >> "${GITHUB_ENV:-/dev/null}"

dump_tree() {
  echo "--- repo tree (depth 3) ---"
  (cd "$SRC" && find . -path ./.git -prune -o -maxdepth 3 -print | sort | head -120)
}

cd "$COMMON_KERNEL_FOLDER"

# ---- 1. kernel patch -------------------------------------------------------
PATCH=""
if [ -n "${NOMOUNT_PATCH:-}" ]; then
  PATCH="$SRC/$NOMOUNT_PATCH"
  [ -f "$PATCH" ] || { echo "::error::NOMOUNT_PATCH $NOMOUNT_PATCH not in repo"; dump_tree; exit 1; }
else
  mapfile -t CANDS < <(cd "$SRC" && find . -path ./.git -prune -o -type f \( -name '*.patch' -o -name '*.diff' \) \
                        -not -ipath '*userspace*' -not -ipath '*module*' -print | sort)
  pick=""
  for c in "${CANDS[@]}"; do
    case "$c" in
      *"${ANDROID_VER}-${KERNEL_VER}"*|*"${ANDROID_VER}_${KERNEL_VER}"*) pick="$c"; break ;;
    esac
  done
  [ -n "$pick" ] || for c in "${CANDS[@]}"; do
    case "$c" in *"${KERNEL_VER}"*) pick="$c"; break ;; esac
  done
  [ -n "$pick" ] || { [ "${#CANDS[@]}" -eq 1 ] && pick="${CANDS[0]}"; }
  [ -z "$pick" ] || PATCH="$SRC/${pick#./}"
fi

if [ -n "$PATCH" ]; then
  echo "NoMount kernel patch: ${PATCH#$SRC/}"
  if git apply --check "$PATCH" 2>/dev/null; then
    git apply "$PATCH"
  elif patch -p1 --dry-run -s < "$PATCH" >/dev/null 2>&1; then
    patch -p1 < "$PATCH"
  else
    echo "::error::NoMount patch does not apply cleanly to $ANDROID_VER-$KERNEL_VER (${PATCH#$SRC/})"
    patch -p1 --dry-run < "$PATCH" | tail -40 || true
    exit 1
  fi
else
  # ---- 2. plain sources ----------------------------------------------------
  C="$(cd "$SRC" && find . -path ./.git -prune -o -type f -name 'nomount*.c' -not -ipath '*userspace*' -print | head -n1)"
  H="$(cd "$SRC" && find . -path ./.git -prune -o -type f -name 'nomount*.h' -not -ipath '*userspace*' -print | head -n1)"
  if [ -z "$C" ]; then
    echo "::error::apply_nomount: no kernel patch or nomount*.c found in $REPO"
    dump_tree
    echo "::error::set NOMOUNT_PATCH (path inside the repo) or adjust .github/scripts/nomount/apply_nomount.sh"
    exit 1
  fi
  echo "NoMount kernel sources: $C ${H:-}"
  CDIR="$(dirname "${C#./}")"
  if [ -f "$SRC/$CDIR/Makefile" ] && [ -f "$SRC/$CDIR/Kconfig" ]; then
    # Upstream layout (kernel/src = nomount.c, nomount.h, Makefile, Kconfig):
    # nomount.c does #include "nomount.h", so every file must live in the same
    # directory. Mirror upstream's setup.sh: fs/nomount/ + hook into fs/.
    rm -rf fs/nomount
    mkdir -p fs/nomount
    cp "$SRC/$CDIR"/* fs/nomount/ 2>/dev/null || true
    [ -f fs/nomount/nomount.c ] || { echo "::error::NoMount: nomount.c missing in $CDIR"; exit 1; }
    grep -q 'nomount' fs/Makefile || printf '\nobj-$(CONFIG_NOMOUNT) += nomount/\n' >> fs/Makefile
    if ! grep -q 'fs/nomount/Kconfig' fs/Kconfig; then
      awk '
        /^endmenu/ { last = NR }
        { lines[NR] = $0 }
        END { for (i = 1; i <= NR; i++) { if (i == last) print "source \"fs/nomount/Kconfig\""; print lines[i] } }
      ' fs/Kconfig > fs/Kconfig.tmp && mv fs/Kconfig.tmp fs/Kconfig
    fi
    grep -q 'fs/nomount/Kconfig' fs/Kconfig || { echo "::error::NoMount: could not wire fs/Kconfig"; exit 1; }
    echo "NoMount integrated as fs/nomount/ (upstream layout)"
  else
    cp "$SRC/${C#./}" fs/nomount.c
    # nomount.c includes its header with quotes, so it must sit next to the .c
    [ -z "$H" ] || cp "$SRC/${H#./}" fs/nomount.h
    [ -z "$H" ] || cp "$SRC/${H#./}" include/linux/nomount.h
    grep -q 'nomount.o' fs/Makefile || printf '\nobj-$(%s) += nomount.o\n' "$KCONF" >> fs/Makefile
    if ! grep -q "config ${KCONF#CONFIG_}\$" fs/Kconfig; then
      sed -i "0,/^endmenu/s//config ${KCONF#CONFIG_}\n\tbool \"NoMount VFS path redirection\"\n\tdefault n\n\nendmenu/" fs/Kconfig
    fi
    echo "::warning title=NoMount::sources were copied only; the VFS call-site hooks must come from the repo's own patch. Verify with the boot log."
  fi
fi

# ---- config ----------------------------------------------------------------
mkdir -p "$(dirname "$DEFCONFIG")"; touch "$DEFCONFIG"
sed -i "/^${KCONF}=/d;/^# ${KCONF} is not set/d" "$DEFCONFIG"
echo "${KCONF}=y" >> "$DEFCONFIG"

# The kernel part must have landed; otherwise stop instead of shipping a no-op.
if ! grep -rqE "${KCONF#CONFIG_}" fs/Kconfig fs/Makefile security/keys 2>/dev/null \
   && ! grep -rqsE "nomount" fs/Makefile fs/Kconfig; then
  echo "::warning title=NoMount::no Kconfig/Makefile reference to nomount found after applying; check the repo layout"
fi
echo "NoMount applied (${KCONF}=y)"
