#!/bin/bash
# Puts a release on moyur.saswatasg.com.
#
#   ./build.sh release ship                      # Apple Silicon, into build/
#   MOYUR_ARCH=x86_64 ./build.sh release ship    # Intel, into build/intel/
#   swift scripts/shield_feed.swift sign scripts/shield-feed.json
#   ./publish.sh                                 # copies them into site/public
#   ./publish.sh deploy                          # …and sends the site to Vercel
#
# The files keep their names from release to release, so the page links to
# them once and the updater reads one address forever:
#   /Moyur.dmg  /Moyur.zip  /appcast.json  /appcast.json.zip  /devtools/…
#   /intel/…    the same, for Intel Macs
#   /shield/feed.json  /shield/feed.json.sig
# Then site/make.py draws the pages, reading the version, build and hashes
# from the appcasts it was given, so the page and the feed can't disagree.
#
# Each build is checked before it's copied: notarised and stapled, signed by
# Moyur's team, and its appcast's hashes the files' own. Nothing is copied if
# one of them fails.
set -euo pipefail
cd "$(dirname "$0")"

TEAM="39YQVKQGX4"
SITE="site/public"
STEP="${1:-copy}"

fail() { echo "publish: $*" >&2; exit 1; }

check() {
  local FROM="$1" ARCH="$2"
  local FEED="$FROM/appcast.json"
  [ -f "$FEED" ] || fail "$FEED is missing — ./build.sh release ship makes it"
  for FILE in Moyur.dmg Moyur.zip appcast.json.zip; do
    [ -f "$FROM/$FILE" ] || fail "$FROM/$FILE is missing"
  done
  local VERSION; VERSION="$(plutil -extract version raw -o - "$FEED")"
  [ "$VERSION" = "$(cat VERSION)" ] || fail "$FEED is $VERSION, VERSION is $(cat VERSION)"
  [ "$(shasum -a 256 "$FROM/Moyur.zip" | cut -d' ' -f1)" = "$(plutil -extract sha256 raw -o - "$FEED")" ] \
    || fail "$FROM/Moyur.zip isn't the one $FEED names"
  [ "$(shasum -a 256 "$FROM/Moyur.dmg" | cut -d' ' -f1)" = "$(plutil -extract dmgSha256 raw -o - "$FEED")" ] \
    || fail "$FROM/Moyur.dmg isn't the one $FEED names"
  xcrun stapler validate -q "$FROM/Moyur.dmg" || fail "$FROM/Moyur.dmg isn't notarised and stapled"
  spctl --assess --type open --context context:primary-signature "$FROM/Moyur.dmg" 2>/dev/null \
    || fail "Gatekeeper refuses $FROM/Moyur.dmg"
  # The app inside the ZIP: Moyur's team, for the chip it's said to be for.
  local LOOK; LOOK="$(mktemp -d)"
  ditto -x -k "$FROM/Moyur.zip" "$LOOK"
  codesign --verify --deep --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"" "$LOOK/Moyur.app" \
    || { rm -rf "$LOOK"; fail "the app in $FROM/Moyur.zip isn't signed by $TEAM"; }
  lipo -archs "$LOOK/Moyur.app/Contents/MacOS/Moyur" | grep -qw "$ARCH" \
    || { rm -rf "$LOOK"; fail "the app in $FROM/Moyur.zip isn't built for $ARCH"; }
  rm -rf "$LOOK"
  echo "checked: $FROM ($VERSION for $ARCH, build $(plutil -extract build raw -o - "$FEED"))"
}

copy() {
  local FROM="$1" TO="$2"
  mkdir -p "$TO"
  cp "$FROM/Moyur.dmg" "$FROM/Moyur.zip" "$FROM/appcast.json" "$FROM/appcast.json.zip" "$TO/"
  if [ -d "$FROM/devtools" ]; then
    mkdir -p "$TO/devtools"
    # Only the packages this appcast names.
    local PACKAGES
    PACKAGES="$({ plutil -extract devtools json -o - "$FROM/appcast.json" 2>/dev/null || true; } \
      | { grep -o '"url" *: *"[^"]*"' || true; } | sed 's/.*\///; s/"$//')"
    for PACKAGE in $PACKAGES; do
      [ -f "$FROM/devtools/$PACKAGE" ] || fail "$FROM/devtools/$PACKAGE, named in the appcast, is missing"
      cp "$FROM/devtools/$PACKAGE" "$TO/devtools/"
    done
  fi
}

check build arm64
HAS_INTEL=0
if [ -f build/intel/appcast.json ]; then check build/intel x86_64; HAS_INTEL=1; fi
[ -f build/shield-feed/feed.json ] && [ -f build/shield-feed/feed.json.sig ] \
  || fail "the signed shield feed is missing — swift scripts/shield_feed.swift sign scripts/shield-feed.json"

mkdir -p "$SITE"
copy build "$SITE"
[ "$HAS_INTEL" = 1 ] && copy build/intel "$SITE/intel"
mkdir -p "$SITE/shield"
cp build/shield-feed/feed.json build/shield-feed/feed.json.sig "$SITE/shield/"
python3 site/make.py

if [ "$STEP" = "deploy" ]; then
  command -v vercel >/dev/null || fail "the Vercel CLI isn't installed"
  # The site is one Vercel project, "moyur", linked the first time.
  [ -f "$SITE/.vercel/project.json" ] || (cd "$SITE" && vercel link --yes --project moyur)
  # Linking leaves .env.local, with an access token, in the folder that's
  # served: never deployed (.vercelignore), and not kept either.
  rm -f "$SITE"/.env* "$SITE/.gitignore"
  (cd "$SITE" && vercel deploy --prod --yes)
fi
echo "published: $(cat VERSION) into $SITE$([ "$STEP" = deploy ] && echo ', and deployed')"
