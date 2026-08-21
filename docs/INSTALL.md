# Installing

This installs the macro system into your WoW client, where it shows up as
**MacroDSL** — you type `/mcast` to use it and `/mdsl` to check on it.

It is one command. Nothing here is permanent: [uninstalling](#undoing-it-all)
is one command too.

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

**In the commands below, replace `<WoW>` with the folder your game is in** —
the one containing `Wow.exe` and the `Data` folder. Keep the quotes; they are
what makes spaces in the path work.

---

## Step 1 — Run the installer

Open a terminal in this project's folder — on Windows, press Win+R, type
`powershell`, Enter, and `cd` to wherever you unpacked it.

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

1. The game checks its own interface files and refuses to start if any of them
   changed, so that check gets switched off — six bytes of `Wow.exe`, with
   your original saved next to it as `Wow.exe.orig`. If you have previously
   run [Project Reforged's patcher](https://github.com/Stormhand-dev/WoW-3.3.5-Patcher---Project-Reforged),
   this is already done and the installer says so and moves on.
2. Two of the game's own interface files need a few lines added, so they are
   read out of the game's archives and edited in memory. Blizzard's files are
   never modified where they sit, and none of them are shipped in this
   project.
3. Everything — the edited copies and the MacroDSL engine — is written into a
   single new file in your `Data` folder. That one file is the whole
   installation.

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

Then put a `/mcast` line into a normal macro and drag it to your action bar.
The icon should change to whatever the next press will cast.

That's it. See [language.md](language.md) and [examples.md](examples.md) for what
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

`/mdsl explain` is the tool to reach for first for anything unexpected: it
walks through your macro line by line with your live values and casts nothing.

The engine also switches itself off rather than misbehaving if it ever hits an
internal error, so the worst case is a button that does nothing — never a dead
action bar.

If you change anything in the project and want it in the game, just run the
installer again; it replaces what it wrote last time.

---

## Undoing it all

```bash
python3 install.py "<WoW>" --uninstall
```

That deletes the file it added. It leaves `Wow.exe` patched, because that
patch only stops the game rejecting modified interface files and does nothing
on its own — but if you want the executable back as it was:

```bash
python3 install.py "<WoW>" --uninstall --restore-exe
```

Nothing else is touched. None of Blizzard's files were changed where they sit.

---

## Giving it to other people

They need the patched `Wow.exe` as well as the archive, which is a real cost: a
modified executable often trips antivirus, and it's a much bigger ask than
handing someone a file to drop in.

Anyone who doesn't install it isn't broken or disadvantaged. They just don't
have a `/mcast` command.

---

## Why it has to patch the game

Short version: an add-on physically cannot do this. WoW deliberately blocks
add-ons from picking a spell based on what's happening and then casting it, and
that block has no way around it from add-on code. The only place that
restriction doesn't apply is the game's own interface files — which are
signature-checked, hence the patch.

The long version, with the specific functions and failure messages involved, is
in [TECHNICAL_DETAILS.md](TECHNICAL_DETAILS.md).
