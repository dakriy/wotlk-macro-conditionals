#!/usr/bin/env bash
# Build the MacroDSL patch archive from src/.
#
#   ./tools/build-mpq.sh [output.MPQ]
#
# Default output: build/patch-enUS-4.MPQ
#
# Drop the result in Data/<locale>/ of the client. Patch archives load in
# ascending order (patch-<locale>-4 .. -9, then -A .. -Z) with later archives
# winning, so pick a suffix higher than anything else you ship.
#
# FrameXML lives in the LOCALE archives on WotLK, not the base ones, which is
# why the default name is locale-qualified. If overrides do not take effect,
# see docs/TECHNICAL_DETAILS.md — archive precedence is the first thing to test.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/src"
OUT="${1:-$ROOT/build/patch-enUS-4.MPQ}"

if [[ ! -f "$SRC/Interface/FrameXML/FrameXML.toc" || ! -f "$SRC/Interface/FrameXML/ChatFrame.lua" ]]; then
    echo "error: src/Interface/FrameXML/FrameXML.toc is missing." >&2
    echo "Run tools/prepare-framexml.py against your extracted FrameXML first." >&2
    exit 1
fi

# Syntax-check before packaging. A Lua error inside FrameXML is far more
# disruptive than one in an addon.
if command -v luac5.1 >/dev/null 2>&1; then
    for f in "$SRC"/Interface/FrameXML/*.lua; do
        luac5.1 -p "$f" || { echo "syntax error in $f" >&2; exit 1; }
    done
    echo "lua syntax ok"
fi

mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"

if command -v smpq >/dev/null 2>&1; then
    # smpq stores paths relative to the current directory, so build from src/.
    cd "$SRC"
    # shellcheck disable=SC2046
    smpq --create --mpq-version 2 "$OUT" $(find . -type f | sed 's|^\./||')
elif command -v MPQEditor >/dev/null 2>&1; then
    MPQEditor new "$OUT" 64
    MPQEditor add "$OUT" "$SRC/*" /r
else
    cat >&2 <<'EOF'
error: no MPQ tool found.

Install one of:
  smpq        Linux CLI (Arch: AUR `smpq`).  Preferred.
  MPQEditor   Ladik's MPQ Editor; has a CLI and runs under wine.

Both must produce a v1 archive — the 3.3.5a client does not read later
formats. Whichever you use, files must be stored with the internal path
Interface\FrameXML\<file>.
EOF
    exit 1
fi

echo "built $OUT"
echo
echo "Install: copy to <WoW>/Data/enUS/patch-enUS-4.MPQ (or your locale dir)."
echo "Requires the interface signature bypass — see docs/INSTALL.md 1b."
