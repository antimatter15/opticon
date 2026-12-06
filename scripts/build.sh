#!/bin/bash
# Builds Opticon.app into build/, signed for Eponymous Labs.
#
#   ./scripts/build.sh             build (Developer ID if available, else Apple Development)
#   ./scripts/build.sh --install   build, copy to /Applications and launch
#   ./scripts/build.sh --dmg       build, then make build/Opticon-<version>.dmg (drag to Applications)
#   ./scripts/build.sh --release   build for other Macs: Developer ID signed, notarized and stapled,
#                                  checked with Gatekeeper, in a notarized build/Opticon-<version>.dmg
#   ./scripts/build.sh --publish   --release, then put it up as an update: a zip signed with the
#                                  Sparkle key (login keychain), a new appcast.xml, and the .dmg, in
#                                  s3://opticon-updates (needs AWS credentials). Installed copies pick
#                                  it up in the background and offer "Restart to Update" in the menu.
#
# Signing: a "Developer ID Application" certificate for the Eponymous Labs team (distributable,
# notarizable) if one is in the keychain, otherwise the team's "Apple Development" certificate
# (runs on this Mac only). The identity is chosen by SHA-1, so an expired certificate with the
# same name can't be picked. Override with OPTICON_SIGN_IDENTITY=<sha1 or name>; OPTICON_TEAM_ID
# to use another team. Notarization uses the notarytool keychain profile named by
# OPTICON_NOTARY_PROFILE (default "opticon-notary"); see README › Distributing.
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID="${OPTICON_TEAM_ID:-VV9VCS7UWW}"   # Eponymous Labs, Inc
NOTARY_PROFILE="${OPTICON_NOTARY_PROFILE:-opticon-notary}"
APP=build/Opticon.app
MODE="${1:-}"
BUCKET="${OPTICON_UPDATE_BUCKET:-opticon-updates}"
SPARKLE=.build/artifacts/sparkle/Sparkle

./scripts/build-webrtc-apm.sh   # Vendor/WebRTCAPM.xcframework, if missing
# Universal if the toolchain can, else this Mac's architecture. The products folder is asked for with
# the same flags as the build that worked (it has moved between toolchains: a fixed path here once
# picked up a stale binary from an older one).
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}" 2>/dev/null || { ARCHS=(); swift build -c release; }
BIN=$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)

[ -f Resources/AppIcon.icns ] || swift scripts/make-icon.swift .

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Opticon" "$APP/Contents/MacOS/Opticon"
cp "$BIN/OpticonMicHelper" "$APP/Contents/MacOS/OpticonMicHelper"
cp "$BIN/OpticonIndicatorHelper" "$APP/Contents/MacOS/OpticonIndicatorHelper"
# SQL on the index for agents and scripts (`OpticonQuery --sql "…"`: see Sources/OpticonQuery).
cp "$BIN/OpticonQuery" "$APP/Contents/MacOS/OpticonQuery"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/Diarization "$APP/Contents/Resources/Diarization"
cp -R Resources/Prologue "$APP/Contents/Resources/Prologue"
# The history before the first recording: web/prologue, the same files as the website, shown in a web view
# (Sources/Opticon/Prologue/PrologueWeb.swift). Without the files for working on it, with only the symbols it
# draws (web/prologue/sym-used.txt: scripts/web-symbols.py writes it; run that after changing what's drawn), and its pictures (img) pointing at the folder copied above.
WEB="$APP/Contents/Resources/PrologueWeb"
rsync -a --exclude README.md --exclude artifact.html --exclude .DS_Store --exclude sym-used.txt --exclude '/sym/' --exclude '/img' --exclude '/og.jpg' --exclude '/favicon.*' --exclude '/apple-touch-icon.png' web/prologue/ "$WEB/"
mkdir -p "$WEB/sym"
rsync -a --files-from=web/prologue/sym-used.txt web/prologue/sym/ "$WEB/sym/"
ln -s ../Prologue "$WEB/img"
# Sparkle (updates). Opticon isn't sandboxed, so its XPC services aren't needed.
mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
# A unique build number per build, so copies sent out can be told apart.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M)" "$APP/Contents/Info.plist"
# The commit it was built from (Settings › About), "-modified" if there were changes not committed.
COMMIT=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
git diff --quiet HEAD 2>/dev/null || COMMIT="$COMMIT-modified"
/usr/libexec/PlistBuddy -c "Delete :OpticonCommit" "$APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :OpticonCommit string $COMMIT" "$APP/Contents/Info.plist"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")

# Valid identities whose certificate belongs to $TEAM_ID, as "sha1<TAB>name".
team_identities() {
  security find-identity -v -p codesigning | awk -F'"' '/^ *[0-9]+\)/ { split($1, a, " "); print a[2] "\t" $2 }' |
  while IFS=$'\t' read -r sha name; do
    ou=$(security find-certificate -a -Z -c "$name" -p 2>/dev/null |
      awk -v want="$sha" '/SHA-1 hash:/ { keep = ($3 == want) } keep' |
      openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU=\([A-Z0-9]*\).*/\1/p' | head -1)
    [ "$ou" = "$TEAM_ID" ] && printf '%s\t%s\n' "$sha" "$name"
  done
}

if [ -n "${OPTICON_SIGN_IDENTITY:-}" ]; then
  IDENTITY="$OPTICON_SIGN_IDENTITY"; LABEL="$OPTICON_SIGN_IDENTITY"
else
  IDS=$(team_identities)
  PICK=$(printf '%s\n' "$IDS" | grep "Developer ID Application" | head -1 || true)
  if [ -z "$PICK" ] && { [ "$MODE" == "--release" ] || [ "$MODE" == "--publish" ]; }; then
    cat >&2 <<MSG
--release needs a "Developer ID Application" certificate for team $TEAM_ID, and there isn't one
in the keychain. Other Macs refuse apps signed with "Apple Development".

Create one (needs the Account Holder or an Admin of the team):
  Xcode › Settings › Accounts › (team) › Manage Certificates… › + › Developer ID Application
Then run this again.
MSG
    exit 1
  fi
  [ -z "$PICK" ] && PICK=$(printf '%s\n' "$IDS" | grep "Apple Development" | head -1 || true)
  if [ -z "$PICK" ]; then
    echo "No valid signing certificate for team $TEAM_ID in the keychain." >&2
    exit 1
  fi
  IDENTITY=$(printf '%s' "$PICK" | cut -f1); LABEL=$(printf '%s' "$PICK" | cut -f2)
fi

SIGN_ARGS=(--force --options runtime --entitlements Resources/Opticon.entitlements --sign "$IDENTITY")
[[ "$LABEL" == Developer\ ID* ]] && SIGN_ARGS+=(--timestamp)
# Sparkle's pieces first (inside out), then the app.
FW_SIGN=(--force --options runtime --sign "$IDENTITY")
[[ "$LABEL" == Developer\ ID* ]] && FW_SIGN+=(--timestamp)
FW="$APP/Contents/Frameworks/Sparkle.framework"
codesign "${FW_SIGN[@]}" "$FW/Versions/B/Autoupdate"
codesign "${FW_SIGN[@]}" "$FW/Versions/B/Updater.app"
codesign "${FW_SIGN[@]}" "$FW"
codesign "${SIGN_ARGS[@]}" "$APP/Contents/MacOS/OpticonMicHelper"
codesign "${FW_SIGN[@]}" "$APP/Contents/MacOS/OpticonIndicatorHelper"
codesign "${FW_SIGN[@]}" "$APP/Contents/MacOS/OpticonQuery"
codesign "${SIGN_ARGS[@]}" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP — $(defaults read "$PWD/$APP/Contents/Info" CFBundleIdentifier), signed by: $LABEL (team $TEAM_ID)"

notarize() {
  if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    cat >&2 <<MSG
No working notarytool credentials named "$NOTARY_PROFILE". Store them once (an app-specific
password from account.apple.com › Sign-In and Security › App-Specific Passwords):
  xcrun notarytool store-credentials "$NOTARY_PROFILE" --apple-id <you@example.com> --team-id $TEAM_ID
MSG
    exit 1
  fi
  local zip=build/Opticon-notarize.zip
  ditto -c -k --keepParent "$APP" "$zip"
  echo "Submitting to Apple for notarization (usually a few minutes)…"
  local ok=0
  submit_to_notary "$zip" "Notarization" || ok=1
  rm -f "$zip"
  [ "$ok" = 0 ] || exit 1
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  # What a friend's Mac will decide: must say "accepted" and "Notarized Developer ID".
  spctl --assess --type execute -vv "$APP" 2>&1 | tee /dev/stderr | grep -q "Notarized Developer ID" ||
    { echo "Gatekeeper doesn't accept the app as notarized." >&2; exit 1; }
  echo "Notarized and stapled."
}

# A disk image with Opticon, an Applications shortcut and a "drag here" background.
make_dmg() {
  local out="$1" stage=build/dmg-stage rw=build/Opticon-rw.dmg vol="Opticon"
  [ -f Resources/dmg-background.tiff ] || swift scripts/make-dmg-background.swift .
  rm -rf "$stage" "$rw" "$out"
  mkdir -p "$stage/.background"
  ditto "$APP" "$stage/Opticon.app"
  ln -s /Applications "$stage/Applications"
  cp Resources/dmg-background.tiff "$stage/.background/background.tiff"
  hdiutil create -quiet -volname "$vol" -srcfolder "$stage" -fs HFS+ -format UDRW -ov "$rw"
  local dev mnt
  dev=$(hdiutil attach -readwrite -noverify -noautoopen "$rw" | awk '/Apple_HFS/ { print $1 }')
  mnt=$(hdiutil info | awk -v d="$dev" '$1 == d && /\/Volumes\// { sub(/^.*\/Volumes\//, "/Volumes/"); print }' | head -1)
  # Window layout (icon positions match the background). Needs Finder; skipped with a warning if it can't.
  if ! osascript >/dev/null 2>&1 <<OSA
tell application "Finder"
  tell disk "$(basename "$mnt")"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 800, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Opticon.app" of container window to {150, 185}
    set position of item "Applications" of container window to {450, 185}
    update without registering applications
    delay 1
    close
  end tell
end tell
OSA
  then
    echo "warning: couldn't lay out the disk image window (Finder automation not allowed?); it still works." >&2
  fi
  # The volume's icon (sidebar, desktop) is Opticon's.
  cp Resources/AppIcon.icns "$mnt/.VolumeIcon.icns"
  xcrun SetFile -a V "$mnt/.VolumeIcon.icns" 2>/dev/null || true
  xcrun SetFile -a C "$mnt" 2>/dev/null || echo "warning: couldn't set the disk image's volume icon." >&2
  rm -rf "$mnt/.fseventsd" "$mnt/.Trashes"
  chmod -Rf go-w "$mnt" 2>/dev/null || true
  sync
  hdiutil detach -quiet "$dev" || { sleep 2; hdiutil detach -force -quiet "$dev"; }
  hdiutil convert -quiet "$rw" -format UDZO -imagekey zlib-level=9 -o "$out"
  rm -rf "$stage" "$rw"
  codesign --force --sign "$IDENTITY" $([[ "$LABEL" == Developer\ ID* ]] && echo --timestamp) "$out"
}

# Gives the .dmg file Opticon's icon in Finder. Lives in the file's Finder metadata (not its data),
# so it doesn't touch the signature or the stapled ticket; some ways of sending files drop it.
set_file_icon() {
  local file icon
  file="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
  icon="$(pwd)/Resources/AppIcon.icns"
  osascript -l JavaScript -e "ObjC.import('AppKit');
    \$.NSWorkspace.sharedWorkspace.setIconForFileOptions(\$.NSImage.alloc.initWithContentsOfFile('$icon'), '$file', 0)" >/dev/null ||
    echo "warning: couldn't set the disk image's file icon." >&2
}

# Sends a file to Apple's notary service and waits for the answer. Returns 1 (after printing Apple's
# log) unless it's accepted. $2 names the step in the error message.
submit_to_notary() {
  local file="$1" what="$2" out id status
  out=$(xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json) || true
  id=$(printf '%s' "$out" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))' 2>/dev/null || true)
  status=$(printf '%s' "$out" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))' 2>/dev/null || true)
  if [ "$status" != "Accepted" ]; then
    echo "$what failed (status: ${status:-unknown}). Apple's log:" >&2
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2 || printf '%s\n' "$out" >&2
    return 1
  fi
}

notarize_dmg() {
  local dmg="$1"
  echo "Notarizing the disk image…"
  submit_to_notary "$dmg" "Disk image notarization" || exit 1
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature -vv "$dmg" 2>&1 | tee /dev/stderr | grep -q "Notarized Developer ID" ||
    { echo "Gatekeeper doesn't accept the disk image as notarized." >&2; exit 1; }
}

# The update: the notarized app zipped and signed for Sparkle, a one-item appcast pointing at it, both
# (and the .dmg, for new downloads) uploaded to the bucket. The appcast goes last, so it never points
# at a zip that isn't there yet.
publish() {
  local build zip sig url now
  build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
  zip="build/Opticon-$VERSION-$build.zip"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$zip"
  sig=$("$SPARKLE/bin/sign_update" "$zip")   # sparkle:edSignature="…" length="…"
  url="https://$BUCKET.s3.amazonaws.com/$(basename "$zip")"
  now=$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")
  cat > build/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Opticon</title>
    <item>
      <title>Opticon $VERSION</title>
      <pubDate>$now</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <enclosure url="$url" $sig type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
  aws s3 cp "$zip" "s3://$BUCKET/$(basename "$zip")" --only-show-errors
  aws s3 cp "$DMG" "s3://$BUCKET/Opticon.dmg" --only-show-errors --content-type application/x-apple-diskimage
  aws s3 cp build/appcast.xml "s3://$BUCKET/appcast.xml" --only-show-errors --content-type application/xml --cache-control "no-cache, max-age=0"
  echo "Published Opticon $VERSION (build $build): https://$BUCKET.s3.amazonaws.com/appcast.xml"
  echo "Download link for new users: https://$BUCKET.s3.amazonaws.com/Opticon.dmg"
}

DMG="build/Opticon-$VERSION.dmg"
if [[ "$MODE" == "--release" || "$MODE" == "--publish" ]]; then
  notarize          # the app itself, stapled, so it's approved even after it's copied out of the image
  make_dmg "$DMG"
  notarize_dmg "$DMG"
  set_file_icon "$DMG"
  echo "Ready to send: $DMG ($(du -h "$DMG" | cut -f1)), build $(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")"
  [[ "$MODE" == "--publish" ]] && publish
elif [[ "$MODE" == "--dmg" ]]; then
  make_dmg "$DMG"
  set_file_icon "$DMG"
  echo "Made $DMG ($(du -h "$DMG" | cut -f1)), signed by $LABEL — not notarized, so other Macs will block it (use --release)."
elif [[ "$LABEL" == Developer\ ID* && -n "${OPTICON_NOTARY_PROFILE:-}" ]]; then
  notarize
fi

if [[ "$MODE" == "--install" ]]; then
  pkill -x Opticon 2>/dev/null || true
  # A hung instance can't handle a normal quit; force it after 3 s.
  for _ in 1 2 3 4 5 6; do pgrep -x Opticon >/dev/null || break; sleep 0.5; done
  pkill -9 -x Opticon 2>/dev/null && sleep 0.5 || true
  rm -rf /Applications/Opticon.app
  cp -R "$APP" /Applications/
  sleep 0.5
  open /Applications/Opticon.app || (sleep 1 && open /Applications/Opticon.app)
  echo "Installed to /Applications/Opticon.app"
fi
