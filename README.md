# Reel Pace

An installable, offline-first Instagram reels-per-hour tracker for iPhone. It runs in Safari without a backend, build step, or sign-in. Once the app has loaded over HTTPS, tap **Share → Add to Home Screen**; open the installed app online once before using it offline.

## Track without tapping

In Instagram, go to **Settings → Accounts Center → Your information and permissions → Download your information**, choose **JSON**, and select the export ZIP or the watch-history JSON files in Reel Pace. Import a newer export to refresh your daily, Monday–Sunday weekly, and seven-day history. Files are processed locally; only view timestamps and tracker data are saved on the device.

Instagram's export can contain ads and other posts, and watch time is inferred, not measured. The importer reads `videos_watched.json` and `posts_viewed.json` (including numbered chunks) from ZIPs or individual files; it merges identical timestamps and splits estimated sessions at gaps longer than the inactivity threshold, with 30 seconds estimated after the last view. The app uses local calendar boundaries and keeps manual sessions separate. This web app cannot live-monitor or record Instagram. Optional manual mode shows a current session and rolling ten-minute RPH, but isn't needed for imports.

## Run locally

```sh
python3 -m http.server 8000
# Open http://localhost:8000 in a browser.
node --test tracker.test.mjs
```

Serve the directory as static files at the site root or a subpath (such as GitHub Pages `/rph/`). For updates to the app shell, increment the cache version in `sw.js`.

ZIP reading uses a local copy of JSZip 3.10.1 (see `JSZip-LICENSE.md`).
