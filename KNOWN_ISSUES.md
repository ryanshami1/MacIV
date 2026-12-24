# Known issues

Checked against The Complete Edition: 344 cutscenes (GTA IV, The Lost and Damned, The Ballad of Gay Tony).

## Cutscenes

| cutscene | problem |
|---|---|
| `TBoGT/gt11_xa` | can't play: the game has no animation or sound for it |
| `TLAD/e1rb4ba`, `TBoGT/gt10_ba` | no sound: the game has no audio file for them |
| `TBoGT/gt07_ba`, `gt10_p1`, `gt6bap1`, `gt8aap1`, `gt8bbp2` | no subtitles: their text isn't in the game's language files |
| `TBoGT/gt01_aa`, `gt1aap3` | one subtitle line missing, for the same reason |
| `wedint` | one section is listed as 0.6 s shorter than its animation |
| `TLAD/ts01_aa`, `TBoGT/bu01_aa` | a wall blocks the camera for part of one shot |
| `TBoGT/int_ae` | one background character has no animation and stands still |

## Not drawn yet, in any cutscene

- the sea and other water
- particle effects (smoke, fire, blood, muzzle flashes), shadows, weather and time of day
- watches and bracelets that the game adds to a character as separate pieces (hats, glasses and earpieces do show)
- pictures on TV screens, which stay white
- vehicle paint may not be the colour the game picks

A few characters jump for a single frame in the game's own data, for example in `TBoGT/bh02_ba`. MacIV plays that as it is.

## Files

- Independence FM's music track is in a different format and doesn't play.
- Sounds inside sound banks only have number codes, because the game doesn't store their names.
- A few small props have no texture in the game's files and show plain.
- Models that depend on textures from elsewhere in the map can preview without them.

## Mods and editing

- In RPF archives (the player's clothes, and sounds) files can be replaced, but not added or removed.
- Sounds can't be made from WAV or MP3 files; only files already in the game's format can go in.
- Models can be exported to OBJ, but not made from it.
- OpenIV packages: adding, replacing and deleting files works. Steps that change single lines of a text or XML file are listed as left out.
- Mods for the Xbox 360 or PlayStation 3 version don't fit, and neither does Liberty Recompiled, which uses the Xbox 360 files.
- `GTAIV.exe` can't be replaced, because MacIV needs it to open the archives.
- Verifying the game's files in Steam also takes the mods out.
