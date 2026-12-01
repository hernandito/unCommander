# Releasing unCommander

Every release goes out with:

```bash
./release.sh 2026.12.01             # checks, builds, commits, pushes (and tags), then waits until GitHub serves it
./release.sh 2026.12.01 --dry-run   # all the checks and the build, nothing pushed
```

Before running it, `CHANGES.txt` must start with `###2026.12.01` and that release's lines.

## What it checks

- This copy has everything on GitHub, so edits made on the website aren't overwritten.
- The version is newer than the published one, the way unRAID compares versions. Otherwise the Plugins page shows no update.
- The PHP files compile and the JavaScript parses.
- `uncommander.plg` is valid XML with Unix line endings, carries the version and has the update URL.
- After pushing, it waits until GitHub serves the new plg (same sha256), so a finished run means the Plugins page can offer it.

## Why there are no MD5s to manage

`uncommander.plg` is self-contained: build.py puts every file inside it. Nothing is downloaded from this repo's releases, so there are no per-file MD5s or release assets to keep in step. The two outside downloads, 7-Zip and HEIC support, are pinned by sha256 inside the plg. Don't hand-edit the plg: change the files in `src/` and let the script build it.

## Test builds

Test builds are numbered after the last release, such as `2026.11.29.t1`, so the real release is always newer and shows up as an update. They're installed from a pasted file and never pushed.
