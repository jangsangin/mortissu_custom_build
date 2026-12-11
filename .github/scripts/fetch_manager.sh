#!/usr/bin/env bash
# Attach the MortisSU manager APK from MiToverG422/MortisSU's latest GitHub Release,
# but only when that release's tag is the exact commit the kernels were built
# from (KSU_SHA). A manager and a driver from different commits can report the
# same version and still disagree on the uapi, so no APK is better than a wrong one.
set -euo pipefail

for v in UPSTREAM OUT_DIR GH_TOKEN GITHUB_ENV KSU_SHA; do
  [ -n "${!v:-}" ] || { echo "::error::fetch_manager: $v is not set"; exit 1; }
done
mkdir -p "$OUT_DIR"

rel="$(gh api "repos/$UPSTREAM/releases/latest" 2>/dev/null || true)"
tag="$(jq -r '.tag_name // empty' <<<"$rel")"
if [ -z "$tag" ]; then
  echo "::warning::$UPSTREAM has no latest release; not attaching a manager"
  exit 0
fi
rel_sha="$(gh api "repos/$UPSTREAM/commits/$tag" --jq .sha 2>/dev/null || true)"
if [ "$rel_sha" != "$KSU_SHA" ]; then
  echo "::warning::latest release $tag is ${rel_sha:0:8}, kernels use ${KSU_SHA:0:8}; not attaching a manager (build with hash=release to get a matching pair)"
  exit 0
fi

# Prefer an arm64 APK; otherwise a single universal APK.
name="$(jq -r '[.assets[] | select(.name | endswith(".apk")) | .name] as $a
  | ($a | map(select(test("arm64";"i"))) | first) // ($a | first) // empty' <<<"$rel")"
if [ -z "$name" ]; then
  echo "::warning::release $tag has no .apk asset; not attaching a manager"
  exit 0
fi
dl="$(mktemp -d)"
gh release download "$tag" -R "$UPSTREAM" -p "$name" --dir "$dl"

aapt="$(command -v aapt || true)"
[ -n "$aapt" ] || aapt="$(find "${ANDROID_HOME:-/usr/local/lib/android/sdk}/build-tools" -name aapt 2>/dev/null | sort -V | tail -n1 || true)"
pkg=""
[ -z "$aapt" ] || pkg="$("$aapt" dump badging "$dl/$name" 2>/dev/null | sed -n "s/^package: name='\([^']*\)'.*/\1/p" | head -n1 || true)"

out="MortisSU_${tag}.apk"
cp "$dl/$name" "$OUT_DIR/$out"
{
  echo "MGR_BUILD=$tag"
  echo "MGR_RUN=$tag"
  echo "MGR_SHA=$rel_sha"
  echo "MGR_NORMAL=$out"
  echo "MGR_SPOOFED="
  echo "MGR_NORMAL_PKG=$pkg"
  echo "MGR_SPOOFED_PKG="
  echo "MGR_NOTE="
} >> "$GITHUB_ENV"
echo "attached MortisSU manager $tag ($name, ${pkg:-?})"
ls -la "$OUT_DIR"
