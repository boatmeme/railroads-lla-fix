# Sid Meier's Railroads! — 4 GB crash fix

> **👉 [Download the latest release here](https://github.com/boatmeme/railroads-lla-fix/releases/latest)** — grab `Railroads-Crash-Fix.zip`, unzip it, and double-click `Run-Patcher.bat`. (Details below.)

Sid Meier's Railroads! is a 32-bit game from 2006. On 64-bit Windows it is
capped at **2 GB of RAM**, and once it hits that ceiling it crashes — often
every few minutes. The fix is to flip a single flag in the game program
(`RailRoads.exe`) that tells Windows it's safe to give it up to **4 GB**. This
is the well-known "Large Address Aware" (LAA) fix, automated here so nobody has
to use a hex editor.

Based on the manual fix described in
[this Steam guide](https://steamcommunity.com/sharedfiles/filedetails/?id=1349679487).

---

## For the person playing the game (Windows) — do this

1. Make sure the game is **not running** and Steam is closed.
2. Keep these two files together in the same folder:
   - `Run-Patcher.bat`
   - `Patch-Railroads.ps1`
3. **Double-click `Run-Patcher.bat`.**
4. Click **Yes** when Windows asks for Administrator permission.
5. Wait for it to say **SUCCESS!**, then press a key to close the window.
6. Start the game normally — the frequent crashes should be gone.

That's it. It finds the game by itself in the usual Steam locations. If it
can't, it will ask you to drag `RailRoads.exe` onto the window — you can find
that file via Steam: right-click the game → **Manage → Browse local files**.

### It's safe / how to undo it

- It **backs up** the original first as `RailRoads.exe.backup`.
- To undo: in Steam, right-click the game → **Properties → Installed Files →
  Verify integrity of game files**. (Or run the patcher again from PowerShell
  with `-Restore`.)
- If the game updates and the fix seems lost, just run `Run-Patcher.bat` again.

---

## What it actually changes (for the curious / safety check)

It does **not** touch your save games or settings. It changes exactly one bit
in the program file:

- Reads the program's PE header the proper way (via the `e_lfanew` pointer at
  offset `0x3C`), so it works on any version of `RailRoads.exe` — it does **not**
  blindly trust a fixed byte offset.
- Sets the `IMAGE_FILE_LARGE_ADDRESS_AWARE` flag (`0x0020`) in the COFF header's
  `Characteristics` field. On the common version this turns the byte `0F` into
  `2F`, exactly as the manual guide describes.
- Refuses to touch anything that isn't a 32-bit Windows program, and won't
  re-patch a file that's already done.

---

## For developers (macOS / Linux) — testing

The patch logic is covered by unit tests that build synthetic PE files in
memory and assert that the correct bit is flipped (and nothing else). They run
in the official PowerShell Docker image, so no Windows machine is required:

```bash
./run-tests.sh
```

- [`Patch-Railroads.ps1`](Patch-Railroads.ps1) — the patcher; core logic lives
  in the `Set-LargeAddressAware` function (returns a status object).
- [`Run-Patcher.bat`](Run-Patcher.bat) — one-click, self-elevating launcher.
- [`test/Test-Patcher.ps1`](test/Test-Patcher.ps1) — the tests.
- [`run-tests.sh`](run-tests.sh) — runs the tests via Docker.
