# sticky-solaros

I wanted an e-paper typewriter. What I ended up with is a pocket device for writing, reading and playing small games, launched from a touch menu, and usable with or without a keyboard.

This repo holds the apps I wrote for the Seeed reTerminal Sticky running [SolarOS](https://github.com/nilseuropa/solar_os), plus SD card packs you can drop straight onto a card.

> Everything here was built and tested on one Sticky (mine). I've marked what I have and haven't run on the device in the tables below. If you try it on something else, or something breaks, please open an issue.

## Screenshots

Photos of the real device (e-paper, so they look a bit grey).

| Apps | Util | Weather |
|---|---|---|
| <img src="docs/img/launcher-apps.png" width="200"> | <img src="docs/img/launcher-util.png" width="200"> | <img src="docs/img/weather.png" width="200"> |

| Reader | Sudoku | Poker |
|---|---|---|
| <img src="docs/img/reader.png" width="200"> | <img src="docs/img/sudoku.png" width="200"> | <img src="docs/img/poker.png" width="200"> |

Mah jong (landscape):

<img src="docs/img/mahjong.png" width="400">

## Why this exists

The aim is a low cost, low power, genuinely useful device for someone who is broke but has a little technical savvy. The Sticky cost me 60 pounds. With a cheap card and a Bluetooth keyboard you get a pocket computer for writing, reading and games that lasts days between charges, not hours.

I use mine as a portable computer, so I can travel without a laptop: keyboard when I'm sitting down, touch when I'm not (one-handed on the tube is a real use case, so portrait mode matters).

## What you need

- A **reTerminal Sticky** running **SolarOS** (I'm on 4.19.1). This is the only thing I bought.
- A small **microSD card, formatted FAT32**. Mine is 4GB and the whole setup uses around 30MB. A 32GB SanDisk SDHC card also works fine (one FAT32 partition). Heads up: I couldn't get two bigger cards (including a 128GB one) to mount at all, even after reformatting to FAT32. Stick to a 32GB or smaller SDHC card. If you find out why larger cards fail, please tell me.
- A **Bluetooth LE keyboard** if you want to use it as a portable computer (that's how I use it). Classic Bluetooth keyboards will not pair, the Sticky is BLE only. Games, reading, weather and most utilities work with touch alone.
- A computer to copy files to the card.

I already owned the card and keyboard, so they aren't in my 60 pound figure.

## Downloads

Pick one pack from the [latest release](../../releases/latest) and extract it onto the root of your SD card.

| Pack | What's in it |
|---|---|
| **Full** | Everything below |
| **Writing and reading** | Writer file browser, Drive sync, epub reader and importer, RSS, Browse, Weather, Calculator, Timer, Wi-Fi, Power, Rotation lock, Clock sync. Tube and Tuner are on the card but have no tile, see below |
| **Games** | Sudoku, Baubles, Tetris, Poker, Cribbage, Solitaire, Mah jong, Gwent, Five Letters, Crossword, Talos, Game Boy launcher, plus Wi-Fi, Power, Rotation lock and Clock sync |

Each pack has its own launcher pages, so no tile points at an app that isn't on your card. Install one pack. (Invaders on the Games page is SolarOS's own built-in game, not mine.)

The same files, unzipped, are in the `sdcard/` folder of this repo if you want to read the code.

## Install

1. Extract the pack to the **root** of your FAT32 SD card.
2. Copy the front page file over `launcher.json`: `launcher_apps.json` for **Full** and **Writing and reading**, `launcher_games.json` for **Games**. (Or on the Sticky: `cp /launcher_apps.json /launcher.json`.)
3. Add these lines to `/.shell/startup`, in this order, with `launcher` last:
   ```
   setterm orientation 90
   sh /go/gestures.sh
   launcher
   ```
   Use `270` instead of `90` if portrait comes out upside down on your unit. Without `gestures.sh` tilt auto-rotate and swipe-down-to-reboot won't work.
4. Reboot. You should see the launcher.

Nothing in the packs touches your own `launcher.json`, `.shell/startup` or Wi-Fi settings.

### Launcher pages

The launcher is one screen of tiles. Nested launchers don't work on SolarOS, so each page is a small script (`page1.lua` to `page6.lua`) that copies a `launcher_<name>.json` over `launcher.json` and reopens the launcher. Pages: Apps, Games, Books, Util, Writing, Card games. Each page has Apps, Games and Util tiles along the bottom to hop between them (only the ones that exist in your pack).

### Adding a tile (Tube and Tuner)

Tube and Tuner are on the card but I left them off the launcher. To add one, open `launcher_apps.json`, add a line inside `"items"` (mind the commas), pick a free column and row, raise `"rows"` if you need to, then copy the file over `launcher.json` again:

```
{"name":"Tube","icon":"map-marker","command":"lua /tube.lua","column":0,"row":3}
{"name":"Tuner","icon":"musical-note","command":"lua /tuner.lua","column":1,"row":3}
```

Any app in the pack can be added the same way: the command is `lua /name.lua`.

## Battery and Wi-Fi

Real numbers, not a proper test: while developing and testing it generally lasts 2 to 3 days. It once drained overnight when I left Wi-Fi on after an evening of heavy testing. I don't have a clean battery figure yet, but it lasts far longer than my phone or a laptop. E-ink holds the picture with no power.

Apps that need the network (Weather, Tube, RSS, Crossword, Browse, Sync clock) turn Wi-Fi on when they need it and turn it off again when they finish. The exception is **Wi-Fi** (`wifijoin`), which leaves Wi-Fi on until you tap OFF, because that is its job. Nothing polls in the background.

## Apps

Status key: **works** = I've tested it on the device. **partly** = some of it run, the rest not. **untested** = built and mock tested only. **in development** = included so you can try it, it may be rough or change.

### Writing and reading

| App | What it does | Status |
|---|---|---|
| Writer + file browser | Browse folders, open and create txt and md files in SolarOS's Writer | works (file opening and NEW partly) |
| Sync | Two-way sync of `/writing` with a Google Drive folder, see below | works both ways, edge cases untested |
| Reader | Epub, txt and md reader, mono or small face, size buttons | works |
| Book import | Drop epubs in `/inbox`, run two launcher tiles, they are chopped into 64KB chunks and added to the library | works |
| RSS | Feed reader, saves full articles for offline reading, feeds in `/feeds.txt` | runs, features partly |
| Browse | Text-only web browser: numbered links, bookmarks, back, link picker for files | loaded BBC News on v1, latest untested |
| Calculator | Left to right touch calculator, portrait or landscape | touch works, keyboard and landscape untested |
| Timer | Three rows, each a countdown or a stopwatch, alarm beeps | works |

### Everyday

| App | What it does | Status |
|---|---|---|
| Weather | Open-Meteo weather and air quality, the next few hours (temperature and chance of rain), a plain English air quality line, plus the Sticky's indoor sensor | works |
| Tube | TfL line status, no API key. No launcher tile, see above | works |
| Wi-Fi | Scan and join networks from the touchscreen | works |
| Power | Battery and keyboard battery, sleep and power off | works |
| Sync clock | One-tap NTP clock sync | works |
| Rotation lock | LOCK stops tilt auto-rotate, FREE brings it back | works |
| Tuner | Guitar tuner using the built-in microphone. No launcher tile, see above | experimental, see below |

### Games

| Game | Notes | Status |
|---|---|---|
| Sudoku | 60 hand-checked base puzzles scrambled into a huge supply of games. Hints never show the digit. Autosave | works |
| Baubles | Bubble shooter, aim and fire, 10 levels | works |
| Tetris | One-handed portrait touch layout, left or right hand | works |
| Poker | 5 and 7 card stud against 1 to 3 computer players, play chips | works |
| Cribbage | You against the Sticky, to 121 or 61, optional muggins | works |
| Solitaire | Klondike, draw 1 or 3, undo, hint | works |
| Mah jong | Solitaire with solvable deals, hard mode | works |
| Gwent | A card game against the Sticky in the style of the Witcher games' Gwent | in development |
| Five Letters | Guess the five letter word in six goes | in development |
| Crossword | Pulls the Guardian crossword feed for offline play | works |
| Talos | A text adventure based on my novel *Talos* | works |
| Game Boy launcher | Touch browser for your own `.gb` and `.gbc` ROMs, opens them in SolarOS's Game Boy app. No ROMs included | works |

Deals in Solitaire are random, so not every game can be won.

## Notes on specific apps

**Sync (Google Drive).** One SYNC button does both directions: `/writing` goes up to a Drive folder called `writing`, and a Drive folder called `to-sticky` comes down to `/writing/from-drive`. It never deletes anything. A file you edited on the Sticky is never overwritten: a newer Drive copy is saved next to it as `name.drive.md`. Limits: `.md`, `.txt` and `.markdown` only, 64KB per file, Google Docs arrive as plain text. Setup uses a small Google Apps Script web app, ideally in a separate Google account:
1. Create an Apps Script project and paste in `extras/sync_Code.gs` from the pack.
2. Set your own secret key on the `KEY` line.
3. Run `authorise()` once and approve the Drive permission.
4. Deploy as a web app (execute as you, access for anyone), and copy the URL.
5. On the card, create `/sync.cfg` from `extras/sync.cfg.example` with your URL and key.

After editing the script later, redeploy with Deploy > Manage deployments > New version so the URL stays the same. Keep your key and URL private, they are the only thing protecting your folder. Never commit your own `sync.cfg`.

**Weather.** It works out roughly where you are by asking `ipwho.is` (then `ipapi.co`) for a city from your IP address, and saves the answer in `/weather/loc.txt`. That means a third party sees your IP address. It's city level and can be wrong on a mobile hotspot. If the lookup fails it falls back to London. Edit `PLACE`, `LAT` and `LON` near the top of `weather.lua` to hard-code your own.

**Wi-Fi.** Passwords you type are saved in plain text in `/wifi/nets.txt` on the card. Don't share your card or publish that file.

**RSS and Crossword.** For personal use. The default `feeds.txt` has a few BBC and Guardian feeds, the crossword app reads the Guardian's public crossword feed. I'm not affiliated with either, and you should check each site's terms before using them.

**Rotation.** Small apps (Sudoku, Weather, the games) relayout fine when you tilt the device. RSS, Browse, the Writer file browser and Talos can crash or lock when rotated mid-app, apparently from running out of memory. Use the Rotation lock first, or swipe down from the top to reboot if one locks up.

**Tuner.** Experimental. It works at very close range (about an inch from a small acoustic, much closer to an amp) because the Sticky's microphone has no hardware gain. Needs a quiet room. Add a tile (see above) or run it with `lua /tuner.lua`.

**Game Boy launcher.** Put your own ROMs anywhere on the card (a `/roms` folder is tidy), then tap the Game Boy tile on the Games page, browse and tap a ROM. HOME goes to the folder set by `home=` in `/gb_files.cfg`. It hands off to SolarOS's own Game Boy app, so closing a game returns you to the launcher. No ROMs are included and none are linked to, please only use ROMs you own. If a launch fails, the status line shows the error, and an issue with that text helps a lot.

**Five Letters.** In development. The word lists are built from open word lists (see `fiveletters/WORDLIST-LICENSE.txt`). If it rejects a word that should be valid, an issue with the word helps.

**Gwent.** In development and lightly tested. It's my own take on the card game from the Witcher games, written from scratch for the Sticky, and it isn't affiliated with or endorsed by CD Projekt.

**Book import.** Put your own epubs in `/inbox`, run the Scan tile then the Import tile on the Books page. This needs `unzip` and the included `imp_split.py`. No books are included in the packs.

## SolarOS and Lua notes I've verified on the device

Useful if you want to write your own apps. All checked on a Sticky running SolarOS 4.19.1.

- Canvas is about 400x240 (landscape) or 240x400 (portrait), not the physical 800x480. Design for that.
- **Don't use `solaros.http.get`.** In 4.19.1 it reads a body argument a GET doesn't have and can fail with `bad argument #0`. Use `solaros.http.request("GET", url, nil, headers, timeout_ms, max_bytes)` or `stream_open`.
- `storage.read_file` caps at 64KB (65536), from the start only, no seek. `storage.scandir` returns nested tables, not plain names.
- No `os` or `io` in Lua. Lua cannot launch another Lua script ("already running").
- Bluetooth keys arrive through `gfx.getch(ms)`, not `input.read`. Arrow keys are 128 up, 129 down, 130 left, 131 right.
- Touch and edge swipes arrive through `input.read`. A left edge swipe has `gesture_name` containing "edge" and `direction_name` "east".
- Wi-Fi: call `wifi.start()` then `wifi.connect_saved()` once and wait. Repeating `connect_saved` leaves it stuck "connecting".
- Draw with the native `gfx` calls (`line`, `rect`, `fill_circle`, `text` and so on). Hundreds of tiny rectangles per tap lag badly.
- Lua heap is small. Allocations of a few hundred KB work, a megabyte does not.
- Lua 5.5 makes `for` loop variables read-only. Copy to a local before assigning.

## Credits and licence

- Code is under the **MIT licence** (see `LICENSE`), copyright Stephen Harrington.
- **Talos** story files (`talos/act1.lua` to `act4.lua`) are the text of my novel and are **all rights reserved**. The game engine (`talos.lua`) is MIT. The novel is on [Amazon](https://www.amazon.com/dp/B0FVVYRPSD).
- Sudoku puzzles were generated for this project.
- The Reader fonts (Lexend) are under the SIL Open Font Licence, see `lexend/OFL.txt`.
- The Five Letters word lists come from SCOWL and other open word lists, see `fiveletters/WORDLIST-LICENSE.txt`.
- Thanks to [nilseuropa](https://github.com/nilseuropa) for SolarOS.

Seeed, reTerminal and Sticky, and SolarOS, belong to their owners. This is an independent hobby project.
