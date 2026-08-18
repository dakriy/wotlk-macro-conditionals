"""The interface signature bypass, as byte patches against Wow.exe.

install.py applies these and reports them under --check.

The client validates its interface files on startup and switches on the
result, refusing to run if anything was modified. These edits force that path
to always report success: two comparisons become unconditional jumps, and the
status value 1 ("mismatch") becomes 3, the index the caller's jump table
treats as valid. Same edits Project Reforged's patch-004 makes.
"""

# (label, original bytes, patched bytes) for each site.
SITES = [
    ("guard jump 1",     "04 85 C0 74 39 56",
                         "04 85 C0 EB 39 56"),
    ("guard jump 2",     "C0 FF 85 C0 75 05 5E 8B",
                         "C0 FF 85 C0 EB 05 5E 8B"),
    ("status value 1",   "B6 C0 FF B8 01 00 00 00",
                         "B6 C0 FF B8 03 00 00 00"),
    ("status value 2",   "C0 FF 5F B8 01 00 00 00",
                         "C0 FF 5F B8 03 00 00 00"),
    ("status value 3",   "B8 01 00 00 00 7F 12 83 C8 FF F7",
                         "B8 01 00 00 00 EB 12 83 C8 FF F7"),
    ("return path",      "C0 5F 83 C0 03 5E 8B E5 5D C3 CC",
                         "C0 5F B8 03 00 00 00 EB ED C3 CC"),
]

# patch-004 has a seventh line, "00 A1 26" -> "00 16 4E", which is neither
# applied nor checked here: it touches a PE checksum rather than the signature
# check, and at three bytes the replacement already occurs twice in a pristine
# binary, so finding it proves nothing either way.

PATCHED, UNPATCHED, UNCLEAR = "patched", "unpatched", "unclear"


def _bytes(pattern_hex):
    return bytes.fromhex(pattern_hex.replace(" ", ""))


def _count(blob, pattern):
    count, start = 0, 0
    while True:
        at = blob.find(pattern, start)
        if at < 0:
            return count
        count += 1
        start = at + 1


def survey(blob):
    """Yield (label, state, n_patched, n_original) for every site."""
    for label, original, replacement in SITES:
        n_old = _count(blob, _bytes(original))
        n_new = _count(blob, _bytes(replacement))
        if n_new == 1 and n_old == 0:
            state = PATCHED
        elif n_old == 1 and n_new == 0:
            state = UNPATCHED
        else:
            state = UNCLEAR
        yield label, state, n_new, n_old


def apply(blob):
    """Return blob with every site patched.

    Only call on a binary whose sites are all UNPATCHED; each replacement is
    length-preserving and asserted to hit exactly once.
    """
    for label, original, replacement in SITES:
        old, new = _bytes(original), _bytes(replacement)
        assert len(old) == len(new), label
        if _count(blob, old) != 1:
            raise ValueError("site %r is not uniquely present" % label)
        blob = blob.replace(old, new, 1)
    return blob
