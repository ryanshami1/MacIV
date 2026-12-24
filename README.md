<p align="center">
  <img src="docs/logo.png" alt="MacIV logo" width="160">
</p>

<h1 align="center">MacIV</h1>

A native macOS cutscene player, file browser and mod installer for Grand Theft Auto IV and its two episodes. It opens your own install and lets you

- **play all the cutscenes in 3D**, with the original camera, characters, facial animation, lights, sound and subtitles, or fly around with a free camera
- **browse every archive** (IMG and RPF) and search all the files
- **preview** models, textures, animations, sound banks, music and speech, text tables and data files
- **install mods** from folders, `.zip`, `.rar`, `.7z` and OpenIV `.oiv` packages, with an undo for everything (see [Mod support](#mod-support))
- **edit** the archives: replace, add and remove files, change textures, edit data files
- **export** raw files, textures (PNG), models (OBJ), audio (WAV) and subtitles (SRT)

![The intro cutscene](docs/intro.webp)

<p>
  <img src="docs/cutscene-rp13.webp" alt="The cutscene rp_13" width="49%">
  <img src="docs/cutscene-b1.webp" alt="The cutscene b_1" width="49%">
  <img src="docs/cutscene-lilj2.webp" alt="The cutscene lilj2_a" width="49%">
  <img src="docs/cutscene-bu04.webp" alt="The cutscene bu04_ba" width="49%">
  <img src="docs/files.webp" alt="Previewing an animation" width="49%">
  <img src="docs/mods.webp" alt="The Mods page" width="49%">
</p>

MacIV only reads the game until you turn on edit mode.

## Requirements

- macOS 14 or later
- Xcode or the command line tools, to build it
- a copy of Grand Theft Auto IV for Windows (The Complete Edition), for example installed through CrossOver

No game files are included here. The archive key isn't included either: MacIV finds it inside your own `GTAIV.exe` and remembers only where it was.

## Build

```bash
./build.sh
```

That makes `build/MacIV.app`. It looks for the game in Steam's folder and in CrossOver bottles; otherwise choose the folder that has `GTAIV.exe` in it.

## Keys in the cutscene player

| key | |
|---|---|
| space | play or pause |
| left, right | 5 seconds back or forward |
| C | switch between the scene camera and the free camera |
| W A S D, Q E | move the free camera (shift for faster, scroll sets the speed) |
| drag | look around |
| esc | back |

The Controls menu has the same things, plus restart, speed, subtitles, sound and full screen.

## Mod support

Turn on edit mode on the Mods page (or with ⌘E). It changes the game folder you opened, so quit the game first.

To install a mod, use the button or drop it on the Mods page. MacIV works out where each file goes and shows you the list before it changes anything.

| mod | |
|---|---|
| folder, `.zip`, `.rar`, `.7z` or single files | yes |
| OpenIV package (`.oiv`) | yes, except steps that change single lines of a text or XML file |
| models, textures, animations and sounds in the game's own format | yes |
| files inside IMG archives | replace, add and remove |
| files inside RPF archives | replace only |
| plugins (`.asi`) | yes, copied in next to `GTAIV.exe` |
| mods for the Xbox 360 or PlayStation 3 version | no |

Installing and undoing are tested on a copy of the game. Playing the game with a mod installed hasn't been tested yet.

You can also edit by hand:

- **Replace** any file, and **add** or **remove** files in IMG archives, on the Files page.
- **Change textures** by picking a picture. It is resized and packed in the texture's own format.
- **Edit data files** such as `handling.dat` as text.

Every change is listed on the Mods page and can be undone. **Restore everything** puts the original files back. MacIV changes a copy of an archive, checks it, and only then swaps it in, so a failed change leaves the game as it was. The originals are kept in `~/Library/Application Support/MacIV/Backups`; don't delete that folder while mods are installed. On an APFS disk they take little extra space.

Some mods include plugins (`.asi`), which are Windows programs that run with the game. MacIV points them out. Only install the ones you trust.

## What doesn't work

See [KNOWN_ISSUES.md](KNOWN_ISSUES.md).

## Checks

```bash
.build/release/MacIV --survey
.build/release/MacIV --index
.build/release/MacIV --snapshot <cutscene> <folder> <seconds>...
.build/release/MacIV --audit <folder> 0 1
.build/release/MacIV --exports <folder>
.build/release/MacIV --cast
.build/release/MacIV --mods <copy of the game> <folder>
```

`--survey` reads the data of every cutscene and reports anything missing. `--index` reads every archive and test-decodes a sample of the sounds. `--snapshot` draws moments of a cutscene to PNG files. `--audit` draws six frames of every cutscene and reports blank ones or missing models. `--exports` exports a spread of files and checks that the game folder is refused. The folders must exist. `--mods` tries every kind of change on a copy of the game, compares the results byte by byte, and refuses to touch the real install. `--cast` lists characters and props with a texture missing.

## Not affiliated

This is a fan project with no connection to Rockstar Games or Take-Two Interactive, or to OpenIV. Grand Theft Auto is their trademark.
