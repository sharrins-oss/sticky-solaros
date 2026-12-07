STICKY SOLAROS PACK: Full (v0.1.0)
https://github.com/sharrins-oss/sticky-solaros

What this is: apps for the Seeed reTerminal Sticky running SolarOS 4.19.1, written
and tested on one Sticky (the author's). Everything here is plain files on the SD
card, no firmware changes.

INSTALL
1. Extract this zip into the ROOT of your SD card (FAT32, 32GB or smaller works).
   Nothing here touches your own launcher.json, .shell/startup or Wi-Fi settings.
   READ_ME_FIRST.txt, LICENSE and extras/ can be deleted from the card afterwards.
2. Copy launcher_apps.json over launcher.json. That makes it your front page.
   (Use your card's file manager, or on the Sticky:  cp /launcher_apps.json /launcher.json)
3. Put these lines in /.shell/startup, in this order, with launcher last:
     setterm orientation 90
     sh /go/gestures.sh
     launcher
   Use 270 instead of 90 if portrait comes out upside down. Without gestures.sh,
   tilt auto-rotate and swipe-down-to-reboot will not work.
4. Reboot.

GOOD TO KNOW
- Wi-Fi passwords you type in the Wi-Fi app are saved in PLAIN TEXT on the card
  (/wifi/nets.txt). Do not share your card.
- Apps that need the network turn Wi-Fi on when they need it and off again after.
  The Wi-Fi app leaves it on until you tap OFF.
- Everything is marked tested or not in the README. Please report problems as a
  GitHub issue.

SYNC WITH GOOGLE DRIVE (optional)
Needs your own Google Apps Script web app, see the README. extras/sync_Code.gs is the
script and extras/sync.cfg.example shows the /sync.cfg you create on the card.
Never share your real sync.cfg: the url and key in it protect your Drive folder.

TUBE AND TUNER HAVE NO LAUNCHER TILE
Both are on the card (lua /tube.lua and lua /tuner.lua). To add a tile, open
launcher_apps.json, add a line like the one below inside "items" (mind the commas),
pick a free column/row, and raise "rows" if you need to:
  {"name":"Tube","icon":"map-marker","command":"lua /tube.lua","column":0,"row":3}
  {"name":"Tuner","icon":"musical-note","command":"lua /tuner.lua","column":1,"row":3}
Then copy it over launcher.json again.

BOOKS
Put your own epubs in /inbox, then run Scan books and Import books from the Books page.

TALOS: the story text is (c) Stephen Harrington, all rights reserved, see talos/COPYRIGHT.txt.
GAME BOY: put your own .gb/.gbc ROMs on the card (a /roms folder is tidy). No ROMs are included.

