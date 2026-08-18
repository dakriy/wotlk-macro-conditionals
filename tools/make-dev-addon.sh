#!/usr/bin/env bash
# Build a development addon wrapper around the same sources.
#
#   ./tools/make-dev-addon.sh "/path/to/WoW/Interface/AddOns"
#
# Why: the 3.3.5a client does not load loose files for Interface/FrameXML, so
# every change to the real patch means quit -> rebuild MPQ -> relaunch. As an
# addon the same files are loose and /reload picks them up instantly.
#
# The addon CANNOT cast — that is the whole reason the real thing ships as
# FrameXML — so the cast and display hooks are disabled via MACRODSL_ADDON_MODE.
# What you get is the parser, the condition library and `/mdsl explain`, which
# is where nearly all the development time goes anyway.
#
# Workflow: build and debug the priority logic here, then run build-mpq.sh.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/src/Interface/FrameXML"
DEST_ROOT="${1:-}"

if [[ -z "$DEST_ROOT" ]]; then
    echo "usage: $0 <path to Interface/AddOns>" >&2
    exit 1
fi

DEST="$DEST_ROOT/MacroDSLDev"
mkdir -p "$DEST"

cat > "$DEST/_DevMode.lua" <<'EOF'
-- Loaded first. Tells MacroDSL_Core that we are running as an addon, so the
-- cast and display hooks refuse to install. Hooking SlashCmdList.CAST from an
-- addon would taint every macro on the action bar and break casting outright.
MACRODSL_ADDON_MODE = true
EOF

cp "$SRC"/MacroDSL_*.lua "$DEST/"

cat > "$DEST/MacroDSLDev.toc" <<'EOF'
## Interface: 30300
## Title: MacroDSL (development)
## Notes: Evaluation-only harness. Casting is disabled by design.
## Author: -

_DevMode.lua
MacroDSL_Core.lua
MacroDSL_Parser.lua
MacroDSL_Resolve.lua
MacroDSL_Conditions.lua
MacroDSL_Selectors.lua
MacroDSL_Exec.lua
MacroDSL_Display.lua
MacroDSL_Commands.lua
EOF

echo "wrote $DEST"
echo
echo "WARNING: delete this addon before installing the real FrameXML build."
echo "Addons load after FrameXML, so leaving it in place shadows the engine:"
echo "everything still looks loaded but casting silently stops. The engine now"
echo "detects this and prints a warning, but the addon should not be left there."
echo
echo "In game: /mdsl explain /mcast [runicpower>=40]Death Coil;Icy Touch"
echo "Re-run this script after editing src/, then /reload."
