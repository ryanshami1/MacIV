<p align="center">
  <img src="docs/logo.png" alt="MacIV logo" width="160">
</p>

<h1 align="center">MacIV</h1>

<p align="center"><b>The easy way to explore GTA IV on your Mac</b></p>

<p align="center"><a href="https://ryanshami1.github.io/MacIV/">Website</a> · <a href="https://github.com/ryanshami1/MacIV/releases/latest">Download</a> · <a href="https://github.com/ryanshami1/WinIV">WinIV for Windows</a></p>

A native macOS cutscene player, file browser and mod installer for Grand Theft Auto IV and its two episodes. It opens your own install and lets you

- **play all the cutscenes in 3D**, with the original camera, characters, facial animation, lights, sound and subtitles, or fly around with a free camera
- **see cutscenes in the city's light**, with shadows, sky and sea, at the time and in the weather you choose
- **save clips and photos**: a piece of a cutscene as a video, or a 4K or 8K picture with zoom and blur
- **walk and fly around Liberty City** with traffic, people, weather and time of day, and put in cars, people and objects (see [Sandbox](#sandbox))
- **make your own cutscenes** and save them as video
- **look through the missions** of all three stories, watch their cutscenes and visit where they happen
- **play a mission or cutscene in the real game**, and **build your own missions**, with Liberty Pro Max (see [Playing in the game](#playing-in-the-game))
- **tune cars and weapons, dress the player and listen to the radio** (see [Cars, wardrobe and radio](#cars-wardrobe-and-radio))
- **copy your saves and go back to them, look through Niko's phone, and watch TV, the comedy club and the cabaret** (see [Saves, phone and TV](#saves-phone-and-tv))
- **find your car again**: the last one you drove stays on the game's map
- **browse every archive** (IMG and RPF) and search all the files
- **preview** models, textures, animations, sound banks, music and speech, text tables and data files
- **install mods** from folders, `.zip`, `.rar`, `.7z` and OpenIV `.oiv` packages, with an undo for everything (see [Mod support](#mod-support))
- **edit** the archives: replace, add and remove files, change textures, game text and data files
- **put in your own things**: 3D models, sounds and animations, and paint right on a model (see [Making your own things](#making-your-own-things))
- **change the city**: move buildings and objects, and set its traffic, people, weather and light
- **read the game's scripts** and see its collision shapes
- **make mods**: pack your changes into one `.oiv` file, and compare what any mod changes
- **export** raw files, textures (PNG), models (OBJ), audio (WAV) and subtitles (SRT)

![The intro cutscene](docs/intro.webp)

<p>
  <img src="docs/cutscene-rp13.webp" alt="The cutscene rp_13" width="49%">
  <img src="docs/cutscene-b1.webp" alt="The cutscene b_1" width="49%">
  <img src="docs/cutscene-lilj2.webp" alt="The cutscene lilj2_a" width="49%">
  <img src="docs/cutscene-bu04.webp" alt="The cutscene bu04_ba" width="49%">
  <img src="docs/files.webp" alt="Previewing an animation" width="49%">
  <img src="docs/mods.webp" alt="The Mods page" width="49%">
  <img src="docs/sandbox.webp" alt="The sandbox" width="49%">
  <img src="docs/missions.webp" alt="Making a mission" width="49%">
</p>

MacIV only reads the game until you turn on edit mode.

**Contents:** [Requirements](#requirements) · [Setting up](#setting-up) · [Keys](#keys-in-the-cutscene-player) · [Sandbox](#sandbox) · [Cars, wardrobe and radio](#cars-wardrobe-and-radio) · [Saves, phone and TV](#saves-phone-and-tv) · [Playing in the game](#playing-in-the-game) · [Mod support](#mod-support) · [Making your own things](#making-your-own-things) · [Updates](#updates) · [What doesn't work](#what-doesnt-work) · [Build it yourself](#build-it-yourself)

## Requirements

- a Mac with Apple silicon and macOS 15 or later
- your own copy of Grand Theft Auto IV for Windows (The Complete Edition)
- Liberty Pro Max. MacIV doesn't start without it.
- Xcode or the command line tools, only to build MacIV yourself

No game files are included here. The archive key isn't included either: MacIV finds it inside your own `GTAIV.exe` and remembers only where it was.

## Setting up

You need three things: the game's files, their 1.0.8.0 version, and Liberty Pro Max. MacIV shows the same steps when you first open it and puts a green check on the ones that are done.

![The page at first start](docs/setup.webp)

### 1. Get the game files

You need to own the game, for example on Steam. It has no Mac version there, so use one of these to download the Windows files. You don't have to play it there.

**With CrossOver (free 14-day trial)**

1. Download the trial from [CodeWeavers](https://www.codeweavers.com/crossover/download-now) and open it. Choose *Try Now*.
2. Press *Install*, search for Steam and install it.
3. Sign in to Steam there and install Grand Theft Auto IV.
4. When the download is done, quit Steam. The files stay after the trial ends, as long as you don't delete the bottle. They are in

   `~/Library/Application Support/CrossOver/Bottles/<bottle>/drive_c/Program Files (x86)/Steam/steamapps/common/Grand Theft Auto IV/GTAIV`

**With Sikarugir (free)**

1. Install [Homebrew](https://brew.sh), then Sikarugir with the commands on [its GitHub page](https://github.com/Sikarugir-App/Sikarugir). Its makers warn that sikarugir.com is not theirs, so stay away from that site.
2. Open Sikarugir Creator, download an engine and create a new blank wrapper. It is saved in `~/Applications/Sikarugir`.
3. Download [Steam for Windows](https://store.steampowered.com/about/). In the wrapper, choose *Install Software* and pick `SteamSetup.exe`.
4. Set the wrapper's program to `C:\Program Files (x86)\Steam\steam.exe`, open it, sign in and install Grand Theft Auto IV.
5. When the download is done, quit Steam and keep the wrapper. The files are in

   `~/Applications/Sikarugir/<wrapper>.app/Contents/drive_c/Program Files (x86)/Steam/steamapps/common/Grand Theft Auto IV/GTAIV`

To open one of these folders, press ⇧⌘G in Finder and paste the path with your own bottle or wrapper name.

### 2. Downgrade the game to 1.0.8.0

Steam gives you a newer version that Liberty Pro Max can't use. Zolika's zip puts the right one back.

1. On [Zolika's downgrade page](https://zolika1351.pages.dev/mods/ivside/downgrading), go to *Manual method* and press *Download the downgrade archive* (not the 1.0.7.0 one further down).
2. Open the zip in Finder to unpack it.
3. Open the game folder: the one with `GTAIV.exe` in it.
4. Drag everything from the unpacked folder into the game folder and choose *Replace*. You can skip running `vcredist_x86.exe` and the game itself: that is only for Windows.
5. Don't let Steam update or verify the game afterwards, or do this step again.

MacIV's setup page shows a check mark when it is right. To check it yourself, run `shasum -a 256 GTAIV.exe` in the game folder. It should print `3d90e7c516fa450ca002e5031e62c0f66b404590f33e6cc9793b0da4fffbfd0f`.

### 3. Install Liberty Pro Max

[Liberty Pro Max](https://github.com/Awis13/liberty-pro-max) is a separate, free project by Awis13. It turns your own copy of the game into a Mac app.

1. Download *Liberty Pro Max Builder* from [its releases](https://github.com/Awis13/liberty-pro-max/releases) and open it. If macOS blocks it, go to System Settings › Privacy & Security and press *Open Anyway*.
2. Drop the downgraded game folder on it. If it asks for Apple's command line tools, install them with its button.
3. Press *Build Liberty Pro Max* and wait 5 to 20 minutes. It ends up in Applications.

If a step looks different, follow [its own guide](https://github.com/Awis13/liberty-pro-max/blob/main/docs/install-mac.md).

### 4. Open MacIV

1. Download MacIV from [Releases](https://github.com/ryanshami1/MacIV/releases), unpack it and move it to Applications.
2. Open it. If macOS blocks it, go to System Settings › Privacy & Security and press *Open Anyway*. That happens because the app isn't signed with a paid Apple account.

MacIV finds the game in Steam's folder, CrossOver bottles and Sikarugir wrappers. If yours is somewhere else, choose the folder that has `GTAIV.exe` in it.

## Keys in the cutscene player

| key | |
|---|---|
| space | play or pause |
| left, right | 5 seconds back or forward |
| C | switch between the scene camera and the free camera |
| W A S D, Q E | move the free camera (shift for faster, scroll sets the speed) |
| drag | look around |
| P | photo mode |
| esc | back |

The Controls menu has the same things, plus restart, speed, subtitles, sound and full screen.

**Light and weather:** the sun button switches between *city light* (shadows, sky and sea) and *plain light*, and sets the time and weather. The game's files don't say when a scene plays, so it starts at noon on a clear day. What you choose is remembered for that cutscene; *use for all scenes* sets it for every other one too.

**Save a clip:** press the scissors and choose *start here* and *end here*. The video uses the scene's camera. To use your own, press *fly the camera*: the piece plays while you fly, and stops by itself. *Save video* makes an `.mp4` in 720p, 1080p or 4K, with the sound and subtitles if they are on.

**Photo mode** (also in the sandbox): everything stands still and the buttons go away. Move the camera, set the zoom and blur, and click something to focus on it. H hides the last bar. *Save picture* makes a PNG in 4K or 8K.

## Sandbox

The whole city, lit the way GTA IV lights it. At night the streets glow from its lamps and windows. Traffic follows the game's own road map and stops at its traffic lights, boats keep to the water, the subway and the cable cars run on their own lines and stop at the stations, and each neighbourhood has the people and cars the game gives it at that hour. The button with the walking figure turns them off.

- **Add things:** pick a car, person or object on the right and click where it goes. Drag to move it.
- **Helicopters and planes** cross the sky. Your own can fly by themselves or along *my path*: click the places they should fly over. A helicopter lands on the last one.
- **Effects:** smoke, fire, explosions, sparks and the game's 550 others are in a list of their own.
- **Cars** drive by themselves. To choose the way, pick *my path*, click points on the road and press *drive*. End near the start and the car goes round and round. *Parked* keeps it where it is.
- **Motorbikes, boats and trains** are in the same list. A motorbike rides like a car, a boat goes where you put it on the water, and a train goes onto the nearest rails.
- **People** can walk, run, dance, phone, text, smoke, lean and sit. *Moves* lists all of the game's other animations.
- **Pose** a person with the figure button: drag a dot to move that limb, scroll to twist it.
- **Map:** the round map is the game's own. Click it for the whole city, then click a place to go there.
- **Sound:** every car has its own engine and horn, people chat and their steps can be heard, and there are birds, rain, thunder and the sea. The speaker button turns it off.
- **Garry's Mod:** choose *gmod* above the list to use playermodels, props and vehicles from your own Garry's Mod and its addons. The + button, or dropping files on the window, imports an addon (`.gma`), a folder or a model. The people move with GTA IV's animations.

### Changing the city

Choose *city* on the right, then *change the city*. Click a building or an object and drag it, turn it, copy it or take it away, or put in others, also your own 3D models. The game changes only when you press *put it in the game*, and that can be undone like any mod. The walls you bump into stay where a building was, and your own models can be walked through.

### Making a cutscene

1. Set up the people and cars, then choose *scenes* and *new scene*.
2. Click the timeline to pick a moment, then drag someone to where they should be by then. They walk or run there by themselves, and cars drive.
3. Change what someone does, or pose them, at any moment. Each change becomes a mark you can drag or delete.
4. Move the view and press *camera here*. The film cuts to it, or glides there if you choose *glide*.
5. Choose *sounds* and click one to put it at this moment. Whoever is selected says it and moves their mouth, and it gets louder as the camera comes closer.
   - *lines*: 32,000 recorded lines. Search for words, and the subtitle comes along where the game has the text.
   - *voices*: what people say in passing, in each person's own voice
   - *effects*, *places* and *radio*: the game's sounds, bars and stations
   - *mine*: your own files (WAV, MP3, M4A and so on). You can also drop them on the window.
6. *Say* adds a subtitle on its own. *Save video* makes an `.mp4` with everything you hear.

Scenes save by themselves in `~/Library/Application Support/MacIV/Scenes`. Your sandbox is put aside meanwhile and comes back when you press *done*. Nothing here changes the game's or Garry's Mod's files.

## Cars, wardrobe and radio

- **Cars:** pick a car and set its top speed, power, brakes, grip, weight, steering, springs, ride height and how much damage it takes, or use a ready-made tuning. *Test drive* puts you in it in the real game (cars of the main game only). *Use all tuned cars in Liberty Pro Max* makes them drive like that in your own game too.
- **Track my car:** the last car you drove stays on the game's map while you walk. It is on in every game opened from MacIV; the second box adds it to Liberty Pro Max itself (the main story only).
- **Weapons:** change the damage, range, firing speed, magazine, ammunition, reloading, accuracy and push of every weapon in the three games. *Back to normal* undoes it. *Try it in the game* and *use all changed weapons in Liberty Pro Max* work as they do for cars.
- **City life:** sliders for traffic, parked cars, police, people on foot, light, haze, colours and how far you see, or a ready-made mix. The light changes in the picture right away; how full the streets get only shows in the game.
- **Wardrobe:** dress Niko, Johnny or Luis in the clothes from the game. They wear them in the sandbox, in your own scenes and when you play the sandbox in the game.
- **Radio:** choose a station from your own game and keep listening on every page. It pauses when a cutscene or the game starts. Hosts and jingles come between the songs, and so do the game's adverts and Weazel News, which can't be skipped. The news follows your own story, as far as your newest save. Vladivostok FM can also play the music it has in The Ballad of Gay Tony. Stations that are one long mix, such as The Beat 102.7 and Massive B, play without breaks.
- **tw@:** sit down at an internet café. The desktop, the browser and all of the game's websites are laid out from your own game's files, in its own lettering, with its scripts, sounds and ringtone previews, and with the café's music. Click *WEB*, or click the address box and type an address. The Lost and Damned and The Ballad of Gay Tony have their own websites and emails; choose the story first. The emails and the news come from your newest save. Nothing you click changes the save, and nothing comes from the real internet.
- **Your own website:** press *make a website* on the tw@ page. Put together headings, text, pictures and links, and see them in the game's own browser while you work. *Put it in the game* installs it as a mod, so you can type its address at any internet café. *Send it in* saves it as a zip file for the [tw@ website](https://ryanshami1.github.io/twat/), where it goes online once it has been approved.

Your game's files stay as they are.

## Saves, phone and TV

- **Saves:** see each of your saved games with its date, progress, missions and money. Copy one, give the copy a name, and go back to it whenever you like. The save in that slot is copied first, so nothing gets lost. MacIV can also copy new saves by itself; it keeps the ten newest of those. Quit the game before you go back to a save.

- **Change a save:** set your cash, open the islands, open the safehouses and mark missions as completed. Quit the game first; the save is copied before it is changed.

- **Phone:** Niko's phone with the game's own menus, letters, pictures and key tones. It shows the text messages, people and settings that are in your save. Choose *everything in the game* for every text, ringtone, theme and photo. Song names from ZiT! are left out. Click its keys, or use the arrow keys, Return, Escape and the mouse wheel. What you change on it isn't written to your save.

- **TV:** CNT and Weazel from GTA IV and both episodes, almost two and a half hours in all, with a list of the programmes. Click a programme to jump to it.

- **Live on stage:** Ricky Gervais, Katt Williams and Frankie Boyle at the Split Sides comedy club, and eight shows at the Perestroika cabaret. Watch one show or the whole evening.

All of it comes from your own copy of the game.

## Playing in the game

MacIV can open Liberty Pro Max right at a mission. It plays full screen, with its own separate saves, so yours stay as they are. The game folder isn't changed: MacIV makes one changed copy of the game's scripts in `~/Library/Application Support/MacIV/Play`.

![The page of a mission](docs/mission-page.webp)

- **A mission:** click it on the Missions page, then press *play in the game*. You can also watch its cutscenes there, or explore the place where it happens.
- **The bridges** are open from the start, without the police blocking them.
- **A cutscene:** the same button is on each cutscene's page.
- **The two episodes** need a few steps in the game: choose *Episodes from Liberty City*, then the episode, then *Start*. The opening credits come first (return skips them), then your mission.
- **The sandbox:** the controller button in MacIV's sandbox puts you in the real city at the same spot, time and weather, with the people and cars you placed nearby. There is no story. You have every kind of weapon, ammunition that never runs out, $1,000,000 and all islands open. F4 opens Liberty Pro Max's own menu: spawn cars, god mode, wanted level, teleport, weather and more. K swaps your weapon for the other one of its kind.

Quit Liberty Pro Max before you start another one.

There is also something in the sandbox that isn't in this list. Garry would know the word.

### Making a mission

1. In the sandbox, choose *missions* and *new mission*.
2. Press *choose the start* and click where the player begins.
3. Choose which of the three games it is played in.
4. Add people, cars and objects from their lists. Click a person to make them an enemy, give them a weapon, or have the mission fail if they die.
5. Add goals: go to a place, take out one person or every enemy, get in a car, drive it somewhere, wreck it, pick up an object, bring someone along, stay alive for a while, or lose the police. Each has a line that the game shows the player, and can have a time limit.
6. Press *play*. *Share* saves a small `.macivmission` file with no game files in it, which others can open with *open file*.

Time, weather, the player's weapon and the reward come along too. Missions save by themselves in `~/Library/Application Support/MacIV/Missions`.

## i4 for MacIV

i4 is MacIV for iPhone and iPad: each story as one long film that goes on where you stopped, a feed of cutscenes to swipe through, the cutscene list, the sandbox, Niko's wardrobe and the radio, made for touch. It has no game files of its own, so **you need MacIV on your Mac**. i4 gets the files from there over your Wi-Fi.

1. In MacIV, open the page **i4** and press *turn on*. It shows a code.
2. Open i4 on the same Wi-Fi, pick your Mac and type the code.

**While you play:** keep MacIV open with i4 turned on and play GTA IV in Liberty Pro Max. i4's page *companion* is then a second screen: a live map with you on it, your way so far, where you left your car and a marker of your own, and your money, story progress and stats from your newest save. If you also have saves of the episodes, choose the story at the top. Games started from MacIV also show the song in the car.

The map has the people who give you missions and the shops and safehouses you have unlocked. Tap a person for their picture, who they are and what each of their missions is about. *lcpd* is the computer from the game's police cars: search the records by name and see which of the 30 most wanted you have dealt with.

**Without your Mac:** everything you open stays on the device. On i4's page *offline* you can keep a whole story, the city, the radio or the voices for a trip, and a cutscene's own page has a button for just that one. *Offline mode* then uses only what is on the device. The city and GTA IV's cutscenes take about 8 GB.

To put i4 on your device, open MacIV's **i4** page, connect your iPhone or iPad with a cable, pick it and press **install**. It needs Xcode, with your Apple account signed in under Settings, Accounts, and Developer Mode on the device. `./i4/install.sh` in Terminal does the same, and so does opening `i4/i4.xcodeproj` in Xcode, choosing your own team under *Signing & Capabilities* and pressing run. It needs iOS 17. With a free Apple account you may have to do that again every 7 days, and only three apps installed this way fit on a device at once.

**Optional: play the real game on your iPhone.** i4 shows the cutscenes and the city, not the missions. If you want to play the story too, [Liberty Pro Max](https://github.com/Awis13/liberty-pro-max) can go on the phone next to i4. i4 works the same without it. Tick **also install Liberty Pro Max** on the same page, or run this in Terminal:

```bash
./i4/liberty-pro-max/install.sh "/path/to/Grand Theft Auto IV"
```

It builds the iPhone app from Liberty Pro Max's own source and your own `GTAIV.exe` (1.0.8.0), and copies your game to the phone, about 22 GB with both episodes. It needs the Liberty Pro Max Builder app and Xcode on your Mac, 22 GB free there, the iPhone on a cable, and these tools from [Homebrew](https://brew.sh): `brew install cmake ninja pkgconf nasm llvm`. Liberty Pro Max's guide asks for a paid Apple account; with the two small changes in that folder it also starts with a free one on an iPhone 17e. Other iPhones haven't been tried. This is experimental, and it takes one of the three places a free account has. The two `.patch` files change Liberty Pro Max's code and are under its licence, GPL-3.0.

The connection is encrypted and only works with the code, and i4 can't change anything on the Mac.

## Mod support

The Mods page has two places to install to:

- **Liberty Pro Max** puts the mod in Liberty Pro Max's own mods folder. Your game folder isn't touched, and each mod can be taken out again (it goes to the Trash). Turn on *Load mods* in Liberty Pro Max. Mods for the two episodes' archives, a few shader and menu files, and new files inside RPF archives can't go there; MacIV says which.
- **Game folder** changes the game's own files. Turn on edit mode first (or press ⌘E), and quit the game.

To install a mod, use the button or drop it on the Mods page. MacIV works out where each file goes and shows you the list before it changes anything.

| mod | |
|---|---|
| folder, `.zip`, `.rar`, `.7z` or single files | yes |
| OpenIV package (`.oiv`) | yes, also steps that change lines of a text or XML file |
| models, textures, animations and sounds in the game's own format | yes |
| files inside IMG archives | replace, add and remove |
| files inside RPF archives | replace, add and remove |
| plugins (`.asi`, `.dll`) | only into the game folder, for Windows. **They don't run in Liberty Pro Max.** |
| mods for the Xbox 360 or PlayStation 3 version | no |

Installing and undoing are tested on a copy of the game. A test mod that repaints the player's jacket, a car and the loading screen, installed for Liberty Pro Max, has been tried in the real game and works. Large mods from the internet haven't been tried.

In the game folder you can also edit by hand:

- **Replace**, **add** or **remove** files in IMG and RPF archives, on the Files page.
- **Change textures** by picking a picture. It is resized and packed in the texture's own format.
- **Edit data files** such as `handling.dat` as text.
- **Change the game's words:** open a `.gxt` file, search for a line and write your own.

Every change to the game folder is listed on the Mods page. Switch it off and on, move it up or down, compare it with the original, or undo it. **Restore everything** puts the original files back. MacIV changes a copy of an archive, checks it, and only then swaps it in, so a failed change leaves the game as it was. The originals are kept in `~/Library/Application Support/MacIV/Backups`; don't delete that folder while mods are installed. On an APFS disk they take little extra space.

Some mods include plugins (`.asi`), which are Windows programs that run with the game. MacIV points them out. Only install the ones you trust.

## Making your own things

Open a file on the Files page, with edit mode on:

- **3D models:** put a model (`.obj`, `.usdz`, `.usd`, `.stl`, `.ply` or `.abc`) from Blender or another program into one of the game's models. It keeps the bones and materials of the old one. You see it before it goes in.
- **Paint:** press *paint* on a model and paint on it, or put pictures on it.
- **Sounds:** replace a sound with a WAV, MP3, M4A or AIFF file.
- **Animations:** replace a movement with a BVH file, or with one you posed in the sandbox.
- **Scripts and collision:** mission scripts can be read as text, and the invisible shapes that people and cars bump into can be looked at. Neither can be changed.
- **Make a mod:** on the Mods page, pack your changes into one `.oiv` file with a name, a picture and a description. It holds the files you changed, so share only what you are allowed to.

## Updates

Once a day MacIV asks GitHub for the number of the newest version and shows a note on the start page if there is one. It downloads nothing and sends nothing about you or your game, but like any website GitHub sees your internet address. Turn it off in the Start menu with *Look for Updates Every Day*.

## What doesn't work

See [KNOWN_ISSUES.md](KNOWN_ISSUES.md).

## Build it yourself

```bash
./build.sh
```

That makes `build/MacIV.app`.

### Checks

Run these as `.build/release/MacIV <check>`. Folders must already exist.

| check | what it does |
|---|---|
| `--survey` | reads the data of every cutscene and reports anything missing |
| `--index` | reads every archive and test-decodes a sample of the sounds |
| `--snapshot <cutscene> <folder> <seconds>...` | draws moments of a cutscene to PNG files |
| `--audit <folder> 0 1` | draws six frames of every cutscene, in plain and in city light, and reports blank ones or missing models |
| `--cast` | lists characters and props with a texture missing |
| `--exports <folder>` | exports a spread of files and checks that the game folder is refused |
| `--mods <copy of the game> <folder>` | tries every kind of change on a copy, compares the results byte by byte, and refuses to touch the real install |
| `--import` | turns models, pictures, sounds and movements into the game's formats and reads them back |
| `--tools` | reads every script, text table and collision file, and writes the text tables again |
| `--paint <folder>` | paints on cars, people and objects and looks at the result |
| `--effects list <folder>` | plays every effect the game has |
| `--flight <folder>` | flies every helicopter and plane over the city |
| `--updates` | compares version numbers and asks GitHub once |
| `--clip <folder>` | saves clips and photos, then opens the files to see what is in them |
| `--web` | opens every page of the game's internet, runs their scripts and looks for each picture, link, email and sound |
| `--radio` | checks the hosts, jingles, adverts and news on the radio |
| `--guide` | checks the names, pictures and words of the companion's map and police computer |
| `--saves` | copies, renames, changes and restores saves in a temporary folder, and checks that your own stay as they are |
| `--weapons` | changes each weapon in a copy of the tables and checks that nothing else in them changes |
| `--phone` | presses its way through the phone's menus with what is in your saves, and checks the texts, key tones, ringtones, themes and photos |
| `--tv` | plays every TV channel, checks that sound and picture fit together, and looks for the shows on stage |
| `--extras <folder>` | checks car tuning, clothes, radio and the car tracker, and takes pictures of the clothes |
| `--rides <folder>` | rides motorbikes, sails boats, runs ten minutes of trains, and checks the TVs in the rooms and what people wear on their wrists |
| `--sandbox <folder>` | places, moves and undoes things as the page does, and takes a photo |
| `--crowd <folder>` | watches traffic and people in four neighbourhoods |
| `--film <folder>` | makes, plays, saves and exports a small scene, and checks car paths and posing |
| `--sound <folder>` | reads every sound name, listens to the city, and checks the sound of a saved video |
| `--gmod all` | reads every Garry's Mod model |
| `--play <folder>` | prepares every mission for the game and reads it back, without starting the game |

## Thanks

The names of the game's script commands come from [iv-sdk](https://github.com/zolika1351/iv-sdk) by Zolika1351, who also made the downgrade zip. Liberty Pro Max is by [Awis13](https://github.com/Awis13).

## Not affiliated

This is a fan project with no connection to Rockstar Games or Take-Two Interactive, or to OpenIV. Grand Theft Auto is their trademark.
