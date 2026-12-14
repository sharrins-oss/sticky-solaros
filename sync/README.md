# Drive sync for the Sticky

Write on the Sticky, carry on in Google Drive (or the other way round). One **SYNC** button does both directions over Wi-Fi, then switches Wi-Fi off again to save battery.

- **Up:** your `/writing` folder on the card goes to a Drive folder called `writing`.
- **Down:** anything you put in a Drive folder called `to-sticky` lands in `/writing/from-drive` on the card.

It never deletes anything, on either side.

> Status: I use this on my own Sticky and the main paths work (download, upload, edit and re-upload). Some edge cases are not tested yet, listed at the bottom. Tested on SolarOS 4.19.1 only.

## What you need

- The Sticky pack that includes Sync (**Full** or **Writing and reading**), already on your card.
- A Google account. **I strongly suggest a separate, free one just for this.** See "Safety" below for why.
- About 10 minutes the first time. Nothing to install: it all happens in your browser and on the card.

## Set up

### 1. Make the Google script

1. Sign in to your Google account and go to [script.google.com](https://script.google.com).
2. Click **New project**.
3. Delete everything in the editor, then paste in the whole of [`Code.gs`](Code.gs) from this folder.
4. Near the top, change `CHANGE_ME` to a long password you make up: 20 or more letters and numbers, no spaces or symbols. This is the **key**. Keep it somewhere, you need it again in step 3.
5. Click the disk icon to save.

### 2. Give it permission, then publish it

1. In the toolbar, pick **authorise** from the function dropdown and click **Run**.
2. Google will ask for permission. You will probably see a warning that the app is not verified. That is normal, it is your own script. Click **Advanced**, then **Go to (your project name)**, and allow it. It asks for Drive and Docs access.
3. When it finishes, check your Drive: two new folders, `writing` and `to-sticky`.
4. Click **Deploy**, then **New deployment**. Click the gear icon and choose **Web app**.
5. Set **Execute as** to **Me** and **Who has access** to **Anyone**. Click **Deploy**.
6. Copy the **Web app URL**. It starts `https://script.google.com/macros/s/` and ends `/exec`.

### 3. Tell the Sticky about it

1. On your computer, make a text file called `sync.cfg` in the **root** of the SD card (see [`sync.cfg.example`](sync.cfg.example)). Plain text, no quotes:

   ```
   url=https://script.google.com/macros/s/.../exec
   key=the-key-you-made-up
   ```

2. Put your Wi-Fi details on the Sticky the usual way (the Wi-Fi tile) so it can join your network.
3. Put the card back and open **Sync** (on the Writing page), or run `lua /sync.lua`.

### 4. Use it

- Tap **SYNC**: sends new or changed `.md`, `.txt` and `.markdown` files up, then fetches anything new from `to-sticky`.
- Tap **ALL**: sends everything again and re-checks every Drive file. Use it if something looks out of step, or to bring back a file you deleted on the Sticky.
- To start something on your computer and finish it on the Sticky: drop the file (or a Google Doc) into `to-sticky` in Drive, tap SYNC on the Sticky, and find it in `/writing/from-drive`.

## How it behaves

- **A file you edited on the Sticky is never overwritten.** If the Drive copy is newer too, you get the Drive version saved beside yours as `name.drive.md` (then `drive2`, and so on). Merge them by hand. These copies are never sent back up.
- Files you edit in `from-drive` go up to `writing/from-drive` in Drive. The original in `to-sticky` is never touched.
- Drive keeps one previous version of anything the Sticky overwrites, as `name.prev.md`.
- Google Docs in `to-sticky` arrive as `.txt`. First tab only, formatting is lost.
- Subfolders work, up to 3 deep.
- Limits: `.md`, `.txt` and `.markdown` only, and **64 KB per file** (bigger files are skipped and the screen tells you).
- If the link fails twice in a row it gives up, so it does not drain the battery on a dead connection.
- It writes a short log of the last run to `/sync.log` on the card (the URL is blanked out of it).

## Safety (please read)

- **The key is the only lock.** The web app is open to "Anyone" because the Sticky has to be able to reach it, so anyone who has both your URL and your key can read and write the two folders. Keep both private, and do not post a photo of your card, screen or `sync.cfg`.
- **The script asks Google for access to your whole Drive**, even though the code only touches `writing` and `to-sticky`. That is how Google's permissions work for scripts. This is why I suggest a separate Google account: put copies of what you want on the Sticky in that account's `to-sticky` folder and share nothing else with it.
- `sync.cfg` is plain text on the card. The state files `/sync.state` and `/sync.down` also contain your URL. Anyone who gets your card can read them.
- To cut off access any time: in the script, **Deploy, Manage deployments, Archive**. Changing the key and redeploying works too.

## Updating the script

If you paste in a newer `Code.gs`: keep your own `KEY` line, save, run **authorise** again, then **Deploy, Manage deployments**, pick your deployment, click the pencil, choose **New version**, and **Deploy**. The URL stays the same.

## If something goes wrong

| What the Sticky says | What it usually means |
|---|---|
| `missing /sync.cfg`, `set url=`, `set key=` | The file is not in the card root, or a line is missing or misspelled. |
| `bad key` | `key=` on the card does not match `KEY` in the script. They must be identical. |
| `got a web page. Access=Anyone?` | The deployment is not set to **Anyone**. Redeploy it with that setting. |
| `HTTP 403` | Run **authorise** again, then make a **New version** of the deployment. |
| `Google script is old: redeploy` | You updated `Code.gs` but did not publish a new version. See "Updating the script". |
| `No Wi-Fi. Nothing synced.` | Save your network with the Wi-Fi tile first. |
| A timeout error | Try again. I saw a couple of these early on and could not find a cause, and they have not come back since. |
| `over 64K` | That file is too big for the Sticky. Split it. |

**A note on `solaros.http.get`:** on SolarOS 4.19.1 this call is broken. This app avoids it and uses `solaros.http.request` instead. If you write your own apps, do the same.

## Not tested yet

I have not confirmed these on my Sticky, so treat them as unproven: the `.drive.md` clash copy, Wi-Fi switching off again after a sync, files close to 64 KB, non-English text, and syncing a folder shared in from another account. If you try one, please open an issue and tell me what happened.
