#!/bin/sh
# Verify that Momomacs vendors the canonical Momo Channel palette unchanged.
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
generator=${MOMO_THEME:-momo-theme}
vendored="$repo_root/modules/UI/guix-gold/guix-gold-colors.el"
temporary=$(mktemp "${TMPDIR:-/tmp}/guix-gold-colors.XXXXXX")
trap 'rm -f "$temporary"' EXIT HUP INT TERM

"$generator" render emacs/guix-gold-colors.el >"$temporary"
if ! cmp -s "$temporary" "$vendored"; then
  echo "Momomacs Guix Gold colors have drifted from Momo Channel." >&2
  diff -u "$vendored" "$temporary" >&2 || true
  exit 1
fi

echo "Guix Gold generated colors are in sync."
