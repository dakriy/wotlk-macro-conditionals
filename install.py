#!/usr/bin/env python3
"""Install MacroDSL into a World of Warcraft 3.3.5a client.

    python3 install.py "/path/to/World of Warcraft"

Does the whole thing: patches the client's interface check, reads the two
files it needs out of the game's own archives, adds MacroDSL to them, and
writes the result back as a patch archive the client loads on startup.

Nothing outside the game folder is touched, Wow.exe is backed up before it is
modified, and --uninstall puts everything back.

Requires nothing but Python 3.6+.
"""

import argparse
import os
import re
import shutil
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "tools"))

import framexml_patch
import mpq
import wow_exe_patch

ENGINE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                          "src", "Interface", "FrameXML")

TOC = r"Interface\FrameXML\FrameXML.toc"
CHATFRAME = r"Interface\FrameXML\ChatFrame.lua"
MARKER = r"Interface\FrameXML\MacroDSL_Core.lua"

# Patch archives load in this order, with later ones winning: patch-<loc>.MPQ,
# then -2 .. -9, then -A .. -Z. The loader stops at the first gap, so ours has
# to be the very next slot after the client's own highest.
SUFFIXES = [""] + [str(n) for n in range(2, 10)] + \
           [chr(c) for c in range(ord("A"), ord("Z") + 1)]


class Problem(Exception):
    """Something the user needs to fix; printed without a traceback."""


def say(message=""):
    print(message, flush=True)


# --------------------------------------------------------------------------
# Locating things

def find_locale(wow_dir, requested=None):
    data = os.path.join(wow_dir, "Data")
    if not os.path.isdir(data):
        raise Problem("%s has no Data folder -- is that the game folder, the "
                      "one with Wow.exe in it?" % wow_dir)
    found = []
    for name in sorted(os.listdir(data)):
        if re.fullmatch(r"[a-z]{2}[A-Z]{2}", name) and os.path.isfile(
                os.path.join(data, name, "locale-%s.MPQ" % name)):
            found.append(name)
    if requested:
        if requested not in found:
            raise Problem("no %s data in %s (found: %s)"
                          % (requested, data, ", ".join(found) or "none"))
        return requested
    if not found:
        raise Problem("found no locale data under %s" % data)
    if len(found) > 1:
        raise Problem("this client has more than one locale installed (%s) -- "
                      "pick one with --locale" % ", ".join(found))
    return found[0]


def archive_chain(wow_dir, locale):
    """Existing patch archives for a locale, in the order the client reads."""
    folder = os.path.join(wow_dir, "Data", locale)
    chain = []
    for suffix in SUFFIXES:
        name = "patch-%s%s.MPQ" % (locale, "-" + suffix if suffix else "")
        path = os.path.join(folder, name)
        if os.path.isfile(path):
            chain.append((suffix, path))
    return chain


def is_ours(path):
    try:
        return MARKER in mpq.Archive(path)
    except (mpq.MPQError, OSError):
        return False


def plan_archives(wow_dir, locale):
    """Return (source archive to read FrameXML from, archive path to write).

    The client's own highest archive is where its real FrameXML lives; ours
    goes in the slot immediately above it. If we are already installed, that
    slot is the one we occupy, and the source is the archive below it.
    """
    chain = archive_chain(wow_dir, locale)
    if not chain:
        raise Problem("no patch archives in Data/%s -- this does not look "
                      "like a complete client" % locale)

    mine = [entry for entry in chain if is_ours(entry[1])]
    stock = [entry for entry in chain if entry not in mine]
    if not stock:
        raise Problem("every patch archive in Data/%s came from MacroDSL; "
                      "restore the client's own files first" % locale)

    top_suffix = stock[-1][0]
    next_suffix = SUFFIXES[SUFFIXES.index(top_suffix) + 1]
    target = os.path.join(wow_dir, "Data", locale,
                          "patch-%s-%s.MPQ" % (locale, next_suffix))

    if mine and any(os.path.abspath(p) != os.path.abspath(target)
                    for _, p in mine):
        stray = [p for _, p in mine if os.path.abspath(p) != os.path.abspath(target)]
        raise Problem("MacroDSL is already installed as %s, which is not the "
                      "slot it belongs in. Delete it and run this again."
                      % os.path.basename(stray[0]))

    return stock[-1][1], target


def read_interface_files(archive_path):
    archive = mpq.Archive(archive_path)
    missing = [name for name in (TOC, CHATFRAME) if name not in archive]
    if missing:
        raise Problem("%s does not contain %s"
                      % (os.path.basename(archive_path),
                         " or ".join(os.path.basename(m.replace("\\", "/"))
                                     for m in missing)))
    return archive.read(TOC), archive.read(CHATFRAME)


def engine_files():
    if not os.path.isdir(ENGINE_DIR):
        raise Problem("cannot find the engine source at %s" % ENGINE_DIR)
    files = {}
    for name in sorted(os.listdir(ENGINE_DIR)):
        if name.startswith("MacroDSL_") and name.endswith(".lua"):
            with open(os.path.join(ENGINE_DIR, name), "rb") as handle:
                files["Interface\\FrameXML\\" + name] = handle.read()
    expected = set(framexml_patch.MODULES)
    got = set(os.path.basename(n.replace("\\", "/")) for n in files)
    if got != expected:
        raise Problem("engine source is incomplete -- missing %s"
                      % ", ".join(sorted(expected - got)))
    return files


# --------------------------------------------------------------------------
# The steps themselves

def patch_executable(exe_path, make_backup=True):
    """Returns a one-line description of what happened."""
    with open(exe_path, "rb") as handle:
        blob = handle.read()

    states = list(wow_exe_patch.survey(blob))
    todo = [s for s in states if s[1] == wow_exe_patch.UNPATCHED]
    murky = [s for s in states if s[1] == wow_exe_patch.UNCLEAR]

    if murky:
        raise Problem(
            "this Wow.exe is not a stock 3.3.5a build 12340 -- %d of its %d "
            "interface-check sites are unrecognisable, so it was left alone.\n"
            "Check the build number on the login screen, or restore a clean "
            "copy of Wow.exe." % (len(murky), len(states)))
    if not todo:
        return "already patched, left alone"
    if len(todo) != len(states):
        raise Problem(
            "this Wow.exe is half patched (%d of %d sites) and cannot safely "
            "be finished. Restore your backup and run this again."
            % (len(states) - len(todo), len(states)))

    note = ""
    backup = exe_path + ".orig"
    if make_backup:
        if os.path.exists(backup):
            note = ", backup already at %s" % os.path.basename(backup)
        else:
            shutil.copy2(exe_path, backup)
            note = ", original saved as %s" % os.path.basename(backup)

    patched = wow_exe_patch.apply(blob)
    temp = exe_path + ".patching"
    try:
        with open(temp, "wb") as handle:
            handle.write(patched)
        shutil.copymode(exe_path, temp)
        os.replace(temp, exe_path)
    except OSError as err:
        if os.path.exists(temp):
            os.unlink(temp)
        raise Problem("cannot write %s: %s\nClose the game and any launcher, "
                      "then run this again." % (exe_path, err))

    with open(exe_path, "rb") as handle:
        after = wow_exe_patch.survey(handle.read())
    if any(state != wow_exe_patch.PATCHED for _, state, _, _ in after):
        raise Problem("the patch did not survive being written to disk. "
                      "Restore %s." % backup)
    return "patched %d sites%s" % (len(todo), note)


def build_archive(target, toc, chatframe):
    files = engine_files()
    files[TOC] = framexml_patch.patch_toc(toc)
    files[CHATFRAME] = framexml_patch.patch_chatframe(chatframe)

    folder = os.path.dirname(target)
    temp = target + ".building"
    try:
        mpq.write(temp, files)
        os.replace(temp, target)
    except OSError as err:
        if os.path.exists(temp):
            os.unlink(temp)
        raise Problem("cannot write into %s: %s" % (folder, err))
    return files


def warn_about_dev_addon(wow_dir):
    dev = os.path.join(wow_dir, "Interface", "AddOns", "MacroDSLDev")
    if os.path.isdir(dev):
        say()
        say("Warning: the development add-on is installed at")
        say("  %s" % dev)
        say("It loads after the real engine and silently replaces it, which "
            "looks like")
        say("everything working except that nothing ever casts. Delete that "
            "folder.")


# --------------------------------------------------------------------------
# Commands

def do_install(wow_dir, locale, make_backup):
    exe = os.path.join(wow_dir, "Wow.exe")
    if not os.path.isfile(exe):
        raise Problem("no Wow.exe in %s -- point this at the folder the game "
                      "is installed in" % wow_dir)

    say("Game folder:  %s" % wow_dir)
    say("Locale:       %s" % locale)
    source, target = plan_archives(wow_dir, locale)
    say()

    say("1/3  Client binary")
    say("     %s" % patch_executable(exe, make_backup))

    say("2/3  Interface files")
    toc, chatframe = read_interface_files(source)
    say("     read FrameXML.toc and ChatFrame.lua from %s"
        % os.path.basename(source))

    say("3/3  Patch archive")
    existed = os.path.exists(target)
    files = build_archive(target, toc, chatframe)
    say("     %s %s (%d files, %d KB)"
        % ("replaced" if existed else "wrote", os.path.basename(target),
           len(files), (os.path.getsize(target) + 1023) // 1024))

    warn_about_dev_addon(wow_dir)
    say()
    say("Done. Start the game and type /mdsl -- it should answer.")
    say("Then try:  /mcast [runicpower>=40]Death Coil;Icy Touch")
    return 0


def do_check(wow_dir, locale):
    exe = os.path.join(wow_dir, "Wow.exe")
    say("Game folder:  %s" % wow_dir)
    say("Locale:       %s" % locale)
    say()

    if not os.path.isfile(exe):
        say("Wow.exe       missing")
    else:
        with open(exe, "rb") as handle:
            states = list(wow_exe_patch.survey(handle.read()))
        done = sum(1 for _, state, _, _ in states
                   if state == wow_exe_patch.PATCHED)
        if done == len(states):
            say("Wow.exe       interface check is bypassed (all %d sites)"
                % len(states))
        elif done:
            say("Wow.exe       HALF PATCHED -- %d of %d sites. Restore your "
                "backup." % (done, len(states)))
        else:
            say("Wow.exe       not patched -- the game will refuse to start "
                "with MacroDSL installed")
        # Only worth the detail when something is wrong with it.
        if done != len(states):
            for label, state, n_new, n_old in states:
                say("              %-12s %s"
                    % (state, label if state != wow_exe_patch.UNCLEAR
                       else "%s (%d patched / %d original found)"
                            % (label, n_new, n_old)))

    installed = [path for _, path in archive_chain(wow_dir, locale)
                 if is_ours(path)]
    if not installed:
        say("Archive       not installed")
    else:
        for path in installed:
            archive = mpq.Archive(path)
            count = sum(1 for m in framexml_patch.MODULES
                        if "Interface\\FrameXML\\" + m in archive)
            say("Archive       %s (%d of %d modules)"
                % (os.path.basename(path), count, len(framexml_patch.MODULES)))

    dev = os.path.join(wow_dir, "Interface", "AddOns", "MacroDSLDev")
    if os.path.isdir(dev):
        say("Dev add-on    installed -- delete it, it shadows the real engine")
    return 0


def do_uninstall(wow_dir, locale, restore_exe):
    removed = False
    for _, path in archive_chain(wow_dir, locale):
        if is_ours(path):
            os.unlink(path)
            say("Removed %s" % os.path.basename(path))
            removed = True
    if not removed:
        say("No MacroDSL archive found in Data/%s" % locale)

    exe = os.path.join(wow_dir, "Wow.exe")
    backup = exe + ".orig"
    if not restore_exe:
        say("Left Wow.exe as it is. The patch only stops the game rejecting "
            "modified")
        say("interface files, so it does nothing on its own -- pass "
            "--restore-exe to undo it.")
    elif not os.path.isfile(backup):
        say("No %s to restore." % os.path.basename(backup))
    else:
        shutil.copy2(backup, exe)
        os.unlink(backup)
        say("Restored Wow.exe from %s" % os.path.basename(backup))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Install MacroDSL into a WoW 3.3.5a client.")
    parser.add_argument("wow_dir", metavar="WOW_FOLDER",
                        help="the folder containing Wow.exe")
    parser.add_argument("--check", action="store_true",
                        help="report what is installed, change nothing")
    parser.add_argument("--uninstall", action="store_true",
                        help="remove the patch archive")
    parser.add_argument("--restore-exe", action="store_true",
                        help="with --uninstall, also restore Wow.exe.orig")
    parser.add_argument("--locale", metavar="XXYY",
                        help="which locale to install for, e.g. enUS "
                             "(only needed if the client has several)")
    parser.add_argument("--no-backup", action="store_true",
                        help="do not save a copy of Wow.exe before patching")
    args = parser.parse_args(argv)

    wow_dir = os.path.abspath(os.path.expanduser(args.wow_dir))
    try:
        if not os.path.isdir(wow_dir):
            raise Problem("%s is not a folder" % wow_dir)
        locale = find_locale(wow_dir, args.locale)
        if args.check:
            return do_check(wow_dir, locale)
        if args.uninstall:
            return do_uninstall(wow_dir, locale, args.restore_exe)
        return do_install(wow_dir, locale, not args.no_backup)
    except Problem as err:
        say()
        print("Stopped: %s" % err, file=sys.stderr)
        return 1
    except (mpq.MPQError, framexml_patch.PatchError) as err:
        say()
        print("Stopped: %s" % err, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
