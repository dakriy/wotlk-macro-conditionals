"""The two edits MacroDSL makes to the client's own interface files.

Both take the client's file as bytes and return the patched bytes; nothing is
read or written here, because the installer keeps these in memory between
reading them out of one MPQ and writing them into another.

Why ChatFrame.lua specifically, and not a new standalone file:

    SecureCmdList is a *file-local* table (ChatFrame.lua:964). That is what
    makes it safe -- addons cannot write to it, so dispatching through it does
    not inherit their taint. The global SlashCmdList is addon-writable, and
    simply iterating it to find a command taints the execution path, after
    which CastSpellByName is refused. Registering there was tried and failed
    with "AddOn ACP attempted to call a forbidden function CastSpellByName
    from a tainted execution path".

    Being file-local also means the only way in is to edit the file itself.
    Hence patching rather than hooking.

Both edits require the client binary's interface signature check to be
disabled first, or the client refuses to start. See tools/wow_exe_patch.py.
"""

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


class PatchError(Exception):
    pass


def _newline(raw):
    return b"\r\n" if raw.count(b"\r\n") > 10 else b"\n"


def patch_toc(raw):
    """Append the MacroDSL modules so they load after everything they hook."""
    if b"MacroDSL" in raw:
        raise PatchError("this FrameXML.toc already references MacroDSL")
    nl = _newline(raw)
    if not raw.endswith(nl):
        raw += nl
    tail = nl.join([
        b"",
        b"# MacroDSL - extended macro conditionals.",
        b"# Must load last: post-hooks ActionButton_Update and defines",
        b"# MacroDSL.Handle, which ChatFrame.lua's SecureCmdList entry calls.",
    ] + [m.encode() for m in MODULES] + [b""])
    return raw + tail


def patch_chatframe(raw):
    """Register /mcast and /mc in the untaintable secure command table."""
    if b"MacroDSL" in raw:
        raise PatchError("this ChatFrame.lua already references MacroDSL")
    found = raw.count(ANCHOR)
    if found != 1:
        raise PatchError(
            "expected exactly one /cast registration in ChatFrame.lua, found "
            "%d -- this client build may not be 3.3.5a 12340" % found)
    nl = _newline(raw)
    return raw.replace(ANCHOR, ANCHOR + nl.join(INJECT), 1)
