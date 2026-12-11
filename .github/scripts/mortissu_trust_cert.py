#!/usr/bin/env python3
"""Point MortisSU's trusted-manager signature (kernel/Kbuild) at a certificate.

Usage: mortissu_trust_cert.py <Kbuild> <size_hex_or_dec> <sha256>

MortisSU's Kbuild declares the trusted manager as

    KSU_EXPECTED_SIZE ?= 0
    KSU_EXPECTED_HASH ?=

(`?=` so a build can override them from the environment). A build with
size 0 has *no* trusted manager. This rewrites both lines to `:=` with the
given values, so they win over the environment too.

Exit codes: 0 patched, 3 pattern not found (Kbuild untouched), 2 bad usage.
"""
import re
import sys

SIZE_RE = re.compile(r"^KSU_EXPECTED_SIZE\s*[?:]?=.*$", re.M)
HASH_RE = re.compile(r"^KSU_EXPECTED_HASH\s*[?:]?=.*$", re.M)


def main():
    if len(sys.argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    path, size, digest = sys.argv[1:]
    digest = digest.lower()
    if not re.fullmatch(r"(0x[0-9a-fA-F]+|[0-9]+)", size) or not re.fullmatch(r"[0-9a-f]{64}", digest):
        print(f"bad cert values: {size} {digest}", file=sys.stderr)
        return 2
    with open(path, encoding="utf-8") as f:
        text = f.read()
    text, n_size = SIZE_RE.subn(lambda _: f"KSU_EXPECTED_SIZE := {size}", text, count=1)
    text, n_hash = HASH_RE.subn(lambda _: f"KSU_EXPECTED_HASH := {digest}", text, count=1)
    if not n_size or not n_hash:
        print(f"KSU_EXPECTED_SIZE/HASH not found in {path} (size={n_size} hash={n_hash})", file=sys.stderr)
        return 3
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"trusted manager cert set in {path}: size={size} sha256={digest}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
