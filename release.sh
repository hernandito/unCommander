#!/usr/bin/env bash
# Cut an unCommander release:   ./release.sh 2026.12.01            (checks, builds, commits, tags, pushes, verifies)
#                               ./release.sh 2026.12.01 --dry-run  (every check and the build, nothing pushed)
#
# unCommander's plg is self-contained: every file is inside it, so there are no per-file MD5s or
# release assets to keep in step. What can still go wrong, and what this checks:
#   - the version isn't newer than the one on GitHub   -> the Plugins page shows no update
#   - CHANGES.txt doesn't start with this version      -> wrong release notes on the Plugins page
#   - Windows line endings or broken XML in the plg    -> unRAID can't read it
#   - a PHP or JavaScript syntax error                 -> the page breaks after updating
#   - GitHub has edits this copy doesn't (website)     -> they'd be overwritten
#   - GitHub not serving the new plg yet               -> waits until it does, so "done" means done
set -euo pipefail
cd "$(dirname "$0")"
V="${1:-}"; DRY="${2:-}"
URL=https://raw.githubusercontent.com/hernandito/unCommander/main/uncommander.plg
die() { echo "✗ $*" >&2; exit 1; }
ok()  { echo "✓ $*"; }
[[ -n $V ]] || die "usage: ./release.sh VERSION [--dry-run]"
[[ $V =~ ^20[0-9]{2}\.[01][0-9]\.[0-3][0-9][a-z]?$ ]] || die "a release version looks like 2026.12.01 (test builds use VERSION.t1 and are never released)"

# 1. this copy has everything GitHub has
git fetch -q --depth=1 origin main
[[ $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] || die "GitHub has changes this copy doesn't (edited on the website?) - bring them in first"
ok "in step with GitHub ($(git rev-parse --short HEAD))"

# 2. release notes
[[ $(head -1 CHANGES.txt) == "###$V" ]] || die "CHANGES.txt must start with the line ###$V"
ok "release notes start with $V"

# 3. newer than what's published, the way unRAID compares (string and version order both)
PUBPLG=$(curl -fsSL "$URL?nocache=$RANDOM") || die "couldn't read the published plg"
PUB=$(grep -m1 -o 'ENTITY version "[^"]*"' <<<"$PUBPLG" | cut -d'"' -f2)
[[ -n $PUB ]] || die "couldn't find the version in the published plg"
[[ $V != "$PUB" && $V > $PUB && $(printf '%s\n' "$PUB" "$V" | sort -V | tail -1) == "$V" ]] || die "$V is not newer than the published $PUB"
ok "$V is newer than the published $PUB"

# 4. code checks
command -v php >/dev/null && { find src -name '*.php' -print0 | xargs -0 -n1 php -l >/dev/null || die "PHP syntax error"; ok "PHP files compile"; }
command -v node >/dev/null && { for f in $(find src -name '*.js' ! -path '*/lib/*'); do node --check "$f" || die "JavaScript error in $f"; done; ok "JavaScript files parse"; }

# 5. build and check the plg
UC_VERSION="$V" UC_PLUGIN_URL="$URL" python3 build.py
command -v xmllint >/dev/null && { xmllint --noout uncommander.plg || die "uncommander.plg isn't valid XML"; ok "plg is valid XML"; }
! grep -q $'\r' uncommander.plg || die "uncommander.plg has Windows line endings"
grep -q "<!ENTITY version \"$V\">" uncommander.plg || die "version $V isn't in the plg"
grep -q "pluginURL=\"$URL\"" uncommander.plg || die "the update URL isn't in the plg"
ok "plg: version $V, update URL set, LF line endings"
# every file in src/ is inside the plg, byte for byte, as unRAID will write it out
python3 -I - "$PWD" <<'PY' || die "the plg doesn't carry every file exactly"
import sys, pathlib, xml.etree.ElementTree as ET
root = pathlib.Path(sys.argv[1]); src = root / 'src'
plg = (root / 'uncommander.plg').read_text()
ents = dict(name='uncommander', plugdir='/usr/local/emhttp/plugins/uncommander', cfgdir='/boot/config/plugins/uncommander')
body = plg[plg.index('<PLUGIN '):]
for k, v in ents.items(): body = body.replace(f'&{k};', v)
body = body.replace('&version;', 'x')
inline = {f.get('Name'): f.findtext('INLINE') for f in ET.fromstring(body).iter('FILE') if f.get('Name')}
want = [p for p in src.rglob('*') if p.is_file() and p.suffix not in ('.png', '.ico') and '/plugins/uncommander/lib/' not in str(p) and '/plugins/uncommander/bin/' not in str(p)]
bad = []
for p in want:
    name = '/' + str(p.relative_to(src)); txt = p.read_text()
    if p.name == 'README.md': txt = txt.replace(' (Beta)', '')
    if inline.get(name) != txt: bad.append(name)
print(f'{len(want)} files checked, {len(bad)} different'); [print('  differs:', b) for b in bad]
sys.exit(1 if bad or len(inline) != len(want) else 0)
PY
ok "every source file is inside the plg exactly"
SHA=$(sha256sum uncommander.plg | cut -d' ' -f1)

if [[ $DRY == --dry-run ]]; then
  git status --short
  ok "dry run passed - nothing committed or pushed (sha256 $SHA)"
  exit 0
fi

# 6. commit, tag, push
git add -A
git diff --cached --quiet || git commit -q -m "v$V - $(sed -n 2p CHANGES.txt | sed 's/^- //' | cut -c1-120)" ${RELEASE_TRAILERS:+-m "$RELEASE_TRAILERS"}
git -c push.negotiate=true push -q origin HEAD:main
ok "pushed main"
# the tag is only a bookmark (nothing downloads by it), so a refused tag push doesn't stop the release
git tag -f "v$V" >/dev/null
if git push -q -f origin "v$V" 2>/dev/null; then ok "pushed tag v$V"; else echo "! tag v$V not pushed (not needed for updates)"; fi

# 7. wait until GitHub serves exactly this plg (its cache can lag a few minutes)
for i in $(seq 1 60); do
  [[ $( (curl -fsSL "$URL" || true) | sha256sum | cut -d' ' -f1) == "$SHA" ]] && { ok "GitHub serves $V (sha256 matches) - the Plugins page will offer the update"; exit 0; }
  sleep 10
done
die "pushed, but GitHub still serves the old plg after 10 minutes - check again shortly"
