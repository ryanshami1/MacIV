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

- pieces that fly off as small 3D objects: confetti, money, empty shells and debris. Smoke, fire, blood, flashes and rain are drawn
- the picture on computers, cash machines and other screens that the game draws itself, which stay dark. TVs show a programme from the game, but not the one the scene had
- vehicle paint may not be the colour the game picks

The game's files don't say at what time or in what weather a cutscene plays, so *city light* starts at noon on a clear day until you choose something else for that scene. How bright lamps are in rooms, and how much darker rooms get at night, is MacIV's own choice. *Plain light* has no shadows, sky or sea.

A few characters jump for a single frame in the game's own data, for example in `TBoGT/bh02_ba`. MacIV plays that as it is.

## Sandbox and scenes

- Planes can't land. Trains and boats go through anything in their way, and nobody gets on or off a train. Only boats, cars and motorbikes have someone at the wheel you can see. Parked cars leave out spaces that are in a driving lane.
- People mostly keep to the pavement, but some cross away from the crossings and don't wait for the lights. Cars brake for them.
- People get past walls by stepping aside or turning round, so now and then someone brushes a railing or a bench.
- Nobody falls over or gets hurt: there is no physics.
- When someone speaks in your own scenes, the mouth follows the sound of the voice, not the exact words.
- About 23,000 of the recorded lines have no text MacIV can match, so they can't be searched by their words. Some sounds only show a number code.
- The radio songs belong to their artists. Sites can block a video that has one in it.
- On a long jump of the camera while playing a scene, the city can take a second to appear. In a saved video it is always complete.

## Playing in the game

- It needs Liberty Pro Max. Liberty Recompiled isn't supported.
- Every mission begins from a new game, so weapons, contacts or a car from earlier missions can be missing. Only a few missions have been tried in the game, and none all the way through.
- The sandbox in the game has been tried with GTA IV itself, not with the episodes. You carry one weapon of each kind at a time, as always in the game.
- For the episodes you choose the episode in the game's menu yourself, and the opening credits play first.
- In missions you make, all ten goals and the ways to fail have been tried in GTA IV itself. Missions in the episodes haven't. Garry's Mod models, effects, poses and car paths don't come along.

## i4

- It has no files, mods or cars pages, no scene or mission maker, and it can't start missions in the real game.
- Garry's Mod models can't be used.
- It only gets files while it is open on the screen.
- A cutscene waits until the city around it is there. The first time in a new part of the city that can be over 300 MB, so it takes a while on slow Wi-Fi; after that it is on the device.
- The companion's place comes from Liberty Pro Max's log, which has a new one only every few seconds; in between the map glides. Money and stats are as of the last save. A marker on the phone isn't set in the game.
- The missions, unlocked places and most wanted on the companion are read from saves of the complete edition's GTA IV story. The episodes' saves show their progress, money and stats, and can't be changed with *change it*; this was tested with made-up saves, not yet with real ones. The map shows where a person usually waits; the game decides when they are there. On the police computer, *current crimes* and *backup* need the game itself, and a photo search isn't possible, so these answer with the game's own error messages.
- The radio's long mixes don't show their single songs: the game's files that MacIV can read don't say when each starts.
- The missions themselves can't be played in it. Liberty Pro Max can be installed next to it for that (optional, experimental, see the README), but the two don't work together: it has its own saves, which don't sync through iCloud with a free Apple account.
- The optional Liberty Pro Max was only tried on an iPhone 17e, and only its first minutes.

## Garry's Mod models

- About 250 models show plain because their textures aren't on the Mac. A few that hold only animations or arms can't be shown.
- Faces don't move, and cloth or hair with its own bones stays stiff.
- Workshop addons in the old squeezed `.bin` form need Garry's Mod to have been started once.

## Files

- Independence FM's music track is in a different format and doesn't play.
- Some sounds inside sound banks only show a number code, because their name isn't in the game's tables.
- A few small props have no texture in the game's files and show plain.
- Models that depend on textures from elsewhere in the map can preview without them.

## Mods and editing

- Car tuning can't be used together with another mod that changes `handling.dat`, and the car tracker not with one that changes the game's `main.sco`.
- In tw@, buying a ringtone, booking a date or answering a mission's email is only for show. A few links lead nowhere, as in the game.
- On the radio, some songs only show the name of their file, because the game has no title for them.
- Plugins (`.asi`, `.dll`) don't run in Liberty Pro Max, and it takes no changes to the episodes' IMG archives.
- Tried in GTA IV itself: it runs with your own models, sounds, animations, paint, city changes, city life settings and car tuning all in at once. It has moved, removed and added objects where they should be, loads your own models and plays an added animation. How all of these look and sound in the game hasn't been checked yet, and none of it has been tried in the episodes.
- A building you move leaves its walls behind: you still bump into them, and can walk through it at its new place. Your own models can be walked through too.
- Paint on a car mixes with the colour the game gives that car.
- Scripts and collision can be looked at, not changed. Most script commands without a public name show as a number.
- Mods for the Xbox 360 or PlayStation 3 version don't fit, and neither does Liberty Recompiled, which uses the Xbox 360 files.
- `GTAIV.exe` can't be replaced, because MacIV needs it to open the archives.
- Verifying or updating the game in Steam also takes the mods out, and undoes the downgrade to 1.0.8.0.
