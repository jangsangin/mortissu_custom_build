#!/usr/bin/env bash
# Fetch a MortisSU manager APK into $OUT_DIR.
#
# MortisSU (MiToverG422/MortisSU) publishes no GitHub Releases, so the manager
# comes from the "manager" artifact of its "Build Manager" CI (push runs are
# signed with the project's release key). Order of preference:
#   1. MANAGER_APK_URL (direct .apk link, or a .zip holding one) if set
#   2. the newest successful Build Manager push run whose head commit is KSU_SHA
#   3. the newest successful Build Manager push run on the default branch
#
# Env: OUT_DIR (required), GH_TOKEN (required unless MANAGER_APK_URL is set),
#      UPSTREAM (default MiToverG422/MortisSU), KSU_SHA, MANAGER_APK_URL,
#      GITHUB_ENV (optional: MGR_* lines are appended for the release notes),
#      STRICT=1 to exit 1 instead of warning when no APK can be found.
set -euo pipefail

UPSTREAM="${UPSTREAM:-MiToverG422/MortisSU}"
OUT_DIR="${OUT_DIR:?OUT_DIR is not set}"
mkdir -p "$OUT_DIR"

fail() {
  if [ "${STRICT:-0}" = 1 ]; then echo "::error::fetch_mortissu_manager: $1"; exit 1; fi
  echo "::warning::fetch_mortissu_manager: $1"; exit 0
}

work="$(mktemp -d)"
apk=""; run_id=""; run_no=""; run_sha=""; src=""

pick_apk() {  # $1 = dir; print the best APK path in it
  find "$1" -type f -name '*.apk' | awk '{ s = tolower($0) ~ /arm64/ ? 0 : 1; print s "\t" $0 }' | sort | head -n1 | cut -f2-
}

if [ -n "${MANAGER_APK_URL:-}" ]; then
  curl -fsSL --retry 3 -o "$work/dl" "$MANAGER_APK_URL" || fail "cannot download MANAGER_APK_URL"
  if unzip -tq "$work/dl" >/dev/null 2>&1 && unzip -l "$work/dl" | grep -q 'AndroidManifest.xml'; then
    mv "$work/dl" "$work/manager.apk"
  else
    mkdir -p "$work/x" && unzip -q "$work/dl" -d "$work/x" || fail "MANAGER_APK_URL is neither an APK nor a zip"
    p="$(pick_apk "$work/x")"; [ -n "$p" ] || fail "no .apk inside MANAGER_APK_URL"
    mv "$p" "$work/manager.apk"
  fi
  apk="$work/manager.apk"; src="url"; run_no="custom"
else
  [ -n "${GH_TOKEN:-}" ] || fail "GH_TOKEN is not set"
  wf_id="$(gh api "repos/$UPSTREAM/actions/workflows" --jq '.workflows[] | select(.path == ".github/workflows/build-manager.yml") | .id' 2>/dev/null || true)"
  [ -n "$wf_id" ] || fail "cannot find the Build Manager workflow in $UPSTREAM"
  runs="$(gh api "repos/$UPSTREAM/actions/workflows/$wf_id/runs?status=success&event=push&per_page=50" \
          --jq '.workflow_runs[] | "\(.id) \(.run_number) \(.head_sha) \(.head_branch)"' 2>/dev/null || true)"
  [ -n "$runs" ] || fail "no successful Build Manager push run in $UPSTREAM"
  default_branch="$(gh api "repos/$UPSTREAM" --jq .default_branch 2>/dev/null || echo master)"

  # exact commit first, then the default branch, newest first
  ordered="$( { [ -z "${KSU_SHA:-}" ] || awk -v s="$KSU_SHA" '$3 == s' <<<"$runs"; awk -v b="$default_branch" '$4 == b' <<<"$runs"; } )"
  while read -r id no sha _; do
    [ -n "$id" ] || continue
    art="$(gh api "repos/$UPSTREAM/actions/runs/$id/artifacts" \
           --jq '.artifacts[] | select(.name == "manager" and (.expired | not)) | .id' 2>/dev/null | head -n1 || true)"
    [ -n "$art" ] || continue
    rm -rf "$work/x"; mkdir -p "$work/x"
    gh api "repos/$UPSTREAM/actions/artifacts/$art/zip" > "$work/a.zip" 2>/dev/null || continue
    unzip -q "$work/a.zip" -d "$work/x" 2>/dev/null || continue
    p="$(pick_apk "$work/x")"; [ -n "$p" ] || continue
    mv "$p" "$work/manager.apk"
    apk="$work/manager.apk"; run_id="$id"; run_no="$no"; run_sha="$sha"; src="ci"
    break
  done <<<"$ordered"
  [ -n "$apk" ] || fail "no downloadable manager artifact in the recent Build Manager runs of $UPSTREAM"
  if [ -n "${KSU_SHA:-}" ] && [ "$run_sha" != "$KSU_SHA" ]; then
    echo "::notice::manager from run #$run_no (${run_sha:0:8}), kernel MortisSU ${KSU_SHA:0:8}; same signing key, different commit"
  fi
fi

aapt="$(command -v aapt || true)"
[ -n "$aapt" ] || aapt="$(find "${ANDROID_HOME:-/usr/local/lib/android/sdk}/build-tools" -name aapt 2>/dev/null | sort -V | tail -n1 || true)"
pkg=""
[ -z "$aapt" ] || pkg="$("$aapt" dump badging "$apk" 2>/dev/null | sed -n "s/^package: name='\([^']*\)'.*/\1/p" | head -n1 || true)"

out="MortisSU_${run_no}.apk"
cp "$apk" "$OUT_DIR/$out"
echo "$OUT_DIR/$out" > "$OUT_DIR/.manager_path"
echo "${pkg}" > "$OUT_DIR/.manager_pkg"

if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "MGR_SRC=$src"
    echo "MGR_BUILD=$run_no"
    echo "MGR_RUN=$run_id"
    echo "MGR_SHA=$run_sha"
    echo "MGR_NORMAL=$out"
    echo "MGR_SPOOFED="
    echo "MGR_NORMAL_PKG=$pkg"
    echo "MGR_SPOOFED_PKG="
    echo "MGR_NOTE="
  } >> "$GITHUB_ENV"
fi
echo "MortisSU manager: $out (source $src, run ${run_id:-n/a}, commit ${run_sha:0:8}, package ${pkg:-?})"
