#!/usr/bin/env python3
"""Prepare the two client files MacroDSL has to modify.

    ./tools/prepare-framexml.py <extracted FrameXML dir>

Reads the client's own FrameXML.toc and ChatFrame.lua, applies two small
edits, and writes the results into src/Interface/FrameXML/ ready to be packed
by build-mpq.sh. Blizzard's originals are never shipped from this repo —
extract them from your own client.

    FrameXML.toc    nine MacroDSL_*.lua lines appended, so our code loads.

    ChatFrame.lua   /mcast registered in SecureCmdList.

Why ChatFrame.lua specifically, and not a new standalone file:

    SecureCmdList is a *file-local* table (ChatFrame.lua:964). That is what
    makes it safe — addons cannot write to it, so dispatching through it does
    not inherit their taint. The global SlashCmdList is addon-writable, and
    simply iterating it to find a command taints the execution path, after
    which CastSpellByName is refused. Registering there was tried and failed
    with "AddOn ACP attempted to call a forbidden function CastSpellByName
    from a tainted execution path".

    Being file-local also means the only way in is to edit the file itself.
    Hence this script rather than a hook.

Both edits require the client binary's interface signature check to be
disabled first — see docs/INSTALL.md section 1b. Without that the client
refuses to start.
"""
import os
import sys

MODULES = [
    "MacroDSL_Core.lua",
    "MacroDSL_Parser.lua",
    "MacroDSL_Resolve.lua",
    "MacroDSL_Conditions.lua",
    "MacroDSL_Selectors.lua",
    "MacroDSL_Exec.lua",
    "MacroDSL_Display.lua",
    "MacroDSL_Commands.lua",
]

# Inserted immediately after Blizzard's own /cast registration, which is well
# before the loop at ChatFrame.lua:1419 that hashes SecureCmdList into
# hash_SecureCmdList. The SLASH_ globals must exist by then or the command is
# never reachable.
ANCHOR = b'SecureCmdList["USE"] = SecureCmdList["CAST"];'

INJECT = [
    b'',
    b'-- MacroDSL: extended macro conditionals.',
    b'-- Registered here rather than in SlashCmdList because SecureCmdList is a',
    b'-- file-local addons cannot taint. MacroDSL.Handle is defined later, by',
    b'-- MacroDSL_Exec.lua; this closure resolves it at call time.',
    b'SLASH_MCAST1 = "/mcast";',
    b'SLASH_MCAST2 = "/mc";',
    b'SecureCmdList["MCAST"] = function(msg)',
    b'\tif ( MacroDSL and MacroDSL.Handle ) then',
    b'\t\tMacroDSL.Handle(msg);',
    b'\tend',
    b'end',
    b'',
]

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "src", "Interface", "FrameXML")


def fail(msg):
    print("error: " + msg, file=sys.stderr)
    sys.exit(1)


def patch_toc(src_path, out_path):
    raw = open(src_path, "rb").read()
    if b"MacroDSL" in raw:
        fail(f"{src_path} already references MacroDSL — pass a pristine file")
    nl = b"\r\n" if raw.count(b"\r\n") > 10 else b"\n"
    if not raw.endswith(nl):
        raw += nl
    tail = nl.join([
        b"",
        b"# MacroDSL - extended macro conditionals.",
        b"# Must load last: post-hooks ActionButton_Update and defines",
        b"# MacroDSL.Handle, which ChatFrame.lua's SecureCmdList entry calls.",
    ] + [m.encode() for m in MODULES] + [b""])
    endings = "CRLF" if nl == b"\r\n" else "LF"
    open(out_path, "wb").write(raw + tail)
    print(f"  FrameXML.toc   +{len(MODULES)} modules ({endings})")


def patch_chatframe(src_path, out_path):
    raw = open(src_path, "rb").read()
    if b"MacroDSL" in raw:
        fail(f"{src_path} already references MacroDSL — pass a pristine file")
    n = raw.count(ANCHOR)
    if n != 1:
        fail(f"anchor found {n} times in ChatFrame.lua, expected exactly 1 — "
             "this client build may differ from 3.3.5a 12340")
    nl = b"\r\n" if raw.count(b"\r\n") > 10 else b"\n"
    patched = raw.replace(ANCHOR, ANCHOR + nl.join(INJECT), 1)
    open(out_path, "wb").write(patched)
    print(f"  ChatFrame.lua  +{len(patched) - len(raw)} bytes (SecureCmdList.MCAST)")


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        print("Extract FrameXML from Data/<locale>/locale-<locale>.MPQ and the\n"
              "patch-<locale>-N.MPQ chain; later archives win.", file=sys.stderr)
        sys.exit(1)

    src_dir = sys.argv[1]
    toc = os.path.join(src_dir, "FrameXML.toc")
    chat = os.path.join(src_dir, "ChatFrame.lua")
    for p in (toc, chat):
        if not os.path.isfile(p):
            fail(f"missing {p}")

    os.makedirs(OUT_DIR, exist_ok=True)
    print(f"writing to {OUT_DIR}")
    patch_toc(toc, os.path.join(OUT_DIR, "FrameXML.toc"))
    patch_chatframe(chat, os.path.join(OUT_DIR, "ChatFrame.lua"))
    print("\nNext: ./tools/build-mpq.sh")


if __name__ == "__main__":
    main()
