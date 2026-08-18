#!/usr/bin/env python3
"""Report whether Wow.exe has the interface signature bypass applied.

    ./tools/check-interface-patch.py "<WoW>/Wow.exe"

MacroDSL needs Project Reforged's patch-004, which stops the client rejecting
its own modified interface files. This reports the state of each site that
patch rewrites, so it is unaffected by the patcher's other, unrelated patches
(4 GB RAM limit, mouse camera fix) being applied or not.
"""

import sys

# (label, original bytes, patched bytes) for each site patch-004 rewrites.
#
# The client validates its interface files, then switches on the result. These
# force that path to always report success: two comparisons become
# unconditional jumps, and the status value 1 ("mismatch") becomes 3, the index
# the caller's jump table treats as valid.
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

# patch-004's seventh line, "00 A1 26" -> "00 16 4E", is not checked: it touches
# a PE checksum rather than the signature check, and at three bytes the
# replacement already occurs twice in a pristine binary, so finding it proves
# nothing either way.


def find(blob, pattern_hex):
    """Count occurrences of a hex byte pattern."""
    pattern = bytes.fromhex(pattern_hex.replace(" ", ""))
    count, start = 0, 0
    while True:
        at = blob.find(pattern, start)
        if at < 0:
            return count
        count += 1
        start = at + 1


def main():
    if len(sys.argv) != 2:
        print(__doc__.strip().splitlines()[2].strip(), file=sys.stderr)
        return 2

    path = sys.argv[1]
    try:
        with open(path, "rb") as fh:
            blob = fh.read()
    except OSError as err:
        print("cannot read %s: %s" % (path, err), file=sys.stderr)
        return 2

    patched, unpatched, unclear = [], [], []
    for label, original, replacement in SITES:
        has_new = find(blob, replacement)
        has_old = find(blob, original)
        if has_new == 1 and has_old == 0:
            patched.append(label)
            print("  patched      %s" % label)
        elif has_old == 1 and has_new == 0:
            unpatched.append(label)
            print("  NOT patched  %s" % label)
        else:
            unclear.append(label)
            print("  UNCLEAR      %s (found %d patched / %d original)"
                  % (label, has_new, has_old))

    print()
    if unclear:
        print("Cannot tell. This does not look like a stock 3.3.5a build 12340 "
              "Wow.exe, or another tool has already modified these sites.")
        return 1
    if unpatched and patched:
        print("Half patched -- %d of %d sites took. Restore your backup and "
              "run the patcher again." % (len(patched), len(SITES)))
        return 1
    if unpatched:
        print("Not patched. The client will refuse to start with MacroDSL "
              "installed. See INSTALL.md step 1.")
        return 1

    print("Interface signature bypass is applied. Other Reforged patches may "
          "also be present; this check neither requires nor objects to them.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
