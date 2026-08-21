# Installing

This installs the macro system into your WoW client, where it shows up as
**MacroDSL** — you type `/mcast` to use it and `/mdsl` to check on it.

One command to install, [one to undo](#undoing-it-all).

## Before you start

**You need WoW 3.3.5a, enUS, build 12340.** Other builds will not work. To
check, look at the bottom-left corner of the login screen — it should read
`3.3.5a (12340)`.

**Close the game before you start.**

**You need Python 3.** Nothing else — no MPQ tools, no patchers, no
compilers.

- **Linux**: you almost certainly already have it. If not, install the
  `python` (or `python3`) package.
- **Windows**: download it from
  [python.org](https://www.python.org/downloads/windows/), and on the first
  screen of the installer tick **"Add python.exe to PATH"**.

**Replace `<WoW>` below with your game folder** — the one containing `Wow.exe`
and `Data`. Keep the quotes; they're what makes spaces in the path work.

---

## Step 1 — Run the installer

Open a terminal in this project's folder. On Windows: Win+R, `powershell`,
Enter, then `cd` to wherever you unpacked it.

**On Linux**

```bash
python3 install.py "<WoW>"
```

**On Windows**

```powershell
py install.py "<WoW>"
```

That's the whole install. It prints what it did:

```
Game folder:  /home/you/games/World of Warcraft
Locale:       enUS

1/3  Client binary
     patched 6 sites, original saved as Wow.exe.orig
2/3  Interface files
     read FrameXML.toc and ChatFrame.lua from patch-enUS-3.MPQ
3/3  Patch archive
     wrote patch-enUS-4.MPQ (10 files, 195 KB)
```

If it stops, it says why and leaves everything as it found it.

<details>
<summary>What those three steps are</summary>

1. The game refuses to start if its interface files changed, so that check gets
   switched off: six bytes of `Wow.exe`, original saved as `Wow.exe.orig`. If
   you've run [Project Reforged's patcher](https://github.com/Stormhand-dev/WoW-3.3.5-Patcher---Project-Reforged),
   this is already done and the installer moves on.
2. Two of the game's interface files need a few lines added, so they're read
   from the archives and edited in memory. Blizzard's files are never modified
   in place, and none are shipped in this project.
3. The edited copies and the MacroDSL engine go into a single new file in your
   `Data` folder. That one file is the whole installation.

</details>

---

## Step 2 — Check it in game

Start WoW and log in. Type these in chat:

```
/mdsl                                        should say the engine is loaded
/mdsl check Icy                              should resolve to Icy Touch
/mcast Icy Touch                             should cast it
/mcast [runicpower>=40]Death Coil;Icy Touch  should pick based on your resources
```

Then put a `/mcast` line in a normal macro and drag it to your action bar. The
icon should change to whatever the next press will cast.

That's it. [language.md](language.md) and [examples.md](examples.md) cover what
you can write.

---

## When something doesn't work

Run the installer with `--check`. It reports what is installed and changes
nothing:

```bash
python3 install.py "<WoW>" --check
```

| What you see | What it means |
|---|---|
| *"Your game interface files are corrupt"* on the loading screen | The binary patch is missing or partial. `--check` will say which. |
| `/mdsl` isn't recognised at all | The game isn't reading the new file. `--check` will say whether the archive is installed. |
| `/mdsl` answers, icons update, but nothing ever casts | You have the development add-on installed. Delete `<WoW>/Interface/AddOns/MacroDSLDev`. |
| A button does nothing when you press it | Usually correct behaviour — it's waiting for enough energy. Type `/mdsl explain <your macro line>` to see exactly what it decided and why. |
| Something is behaving badly and you want it to stop | `/mdsl safe` turns it off for the rest of the session. |

Reach for `/mdsl explain` first for anything unexpected. It walks your macro
clause by clause against your live values, and casts nothing.

On an internal error the engine switches itself off rather than misbehave. The
worst case is a button that does nothing, never a dead action bar.

To push a change from the project into the game, run the installer again. It
replaces what it wrote last time.

---

## Undoing it all

```bash
python3 install.py "<WoW>" --uninstall
```

That deletes the file it added. It leaves `Wow.exe` patched. That patch only
stops the game rejecting modified interface files and does nothing on its own.
To put the executable back as it was:

```bash
python3 install.py "<WoW>" --uninstall --restore-exe
```

Nothing else is touched. None of Blizzard's files were changed where they sit.

---

## Giving it to other people

They need the patched `Wow.exe` as well as the archive. That's a real cost — a
modified executable often trips antivirus, and it's a bigger ask than handing
someone a file to drop in.

Anyone who skips it isn't broken or disadvantaged. They just have no `/mcast`.

---

## Why it has to patch the game

An add-on physically cannot do this. WoW blocks add-ons from picking a spell
based on live state and then casting it, and there's no way around that from
add-on code. The one place the restriction doesn't apply is the game's own
interface files — which are signature-checked, hence the patch.

The long version, with the functions and failure messages involved, is in
[TECHNICAL_DETAILS.md](TECHNICAL_DETAILS.md).
