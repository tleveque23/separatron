#!/bin/zsh
# Builds Separatron-<version>.dmg, which opens on any Apple silicon Mac with
# macOS 26: signed with a Developer ID, notarized by Apple, and stapled.
#
# Once per Mac:
#   1. A "Developer ID Application" certificate in the keychain
#      (Xcode > Settings > Accounts > Manage Certificates > +).
#   2. The notary credentials in the keychain, with an app-specific password
#      from account.apple.com:
#        xcrun notarytool store-credentials separatron-notary \
#          --apple-id <Apple ID> --team-id <Team ID> --password <app-specific password>
#
# Usage: tools/release.sh                 build, sign, notarize, staple
#        tools/release.sh --no-notarize   build and sign only (to try the DMG)
#        tools/release.sh --publish       then upload it to a GitHub release v<version>,
#                                         with docs/release-notes/v<version>.md as its notes
# The version is CFBundleShortVersionString in Info.plist.in, and MARKETING_VERSION in project.yml.
set -euo pipefail
here=${0:A:h:h}
name=Separatron
profile=${NOTARY_PROFILE:-separatron-notary}
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$here/Info.plist.in")
out="$HOME/Library/Developer/$name/release"
work="$out/work"
dmg="$out/$name-$version.dmg"
if ! grep -q "MARKETING_VERSION: \"$version\"" "$here/project.yml"; then
  echo "Set MARKETING_VERSION to \"$version\" in project.yml too, then run xcodegen generate."
  exit 1
fi
notarize=true
[[ " $* " == *" --no-notarize "* ]] && notarize=false

identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"' || true)}"
if [[ "$identity" != "Developer ID Application:"* ]]; then
  echo "No Developer ID Application certificate in the keychain."
  echo "Create one in Xcode > Settings > Accounts > Manage Certificates > +."
  exit 1
fi
if $notarize && ! xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1; then
  echo "No notary credentials named $profile in the keychain. Store them once with:"
  echo "  xcrun notarytool store-credentials $profile --apple-id <Apple ID> --team-id <Team ID> --password <app-specific password>"
  exit 1
fi

# Sends a file to Apple and waits. Prints Apple's log when it is refused.
submit() {
  local log="$work/notary.log"
  xcrun notarytool submit "$1" --keychain-profile "$profile" --wait 2>&1 | tee "$log"
  if ! grep -q "status: Accepted" "$log"; then
    local id=$(grep -m1 -o 'id: [0-9a-f-]*' "$log" | cut -d' ' -f2)
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$profile"
    echo "Notarization refused: $1"
    exit 1
  fi
}

rm -rf "$work"
mkdir -p "$work"
echo "== Build $name $version, signed by $identity"
APP_DEST="$work" SIGN_IDENTITY="$identity" "$here/build.sh"
app="$work/$name.app"
codesign --verify --strict --deep "$app"
[[ "$(codesign -dv "$app" 2>&1)" == *"(runtime)"* ]] || { echo "The app lacks the hardened runtime."; exit 1; }

if $notarize; then
  echo "== Notarize the app"
  ditto -c -k --keepParent "$app" "$work/$name.zip"
  submit "$work/$name.zip"
  xcrun stapler staple "$app"
fi

echo "== Make the disk image"
stage="$work/dmg"
mkdir -p "$stage"
ditto "$app" "$stage/$name.app"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
hdiutil create -volname "$name" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg" >/dev/null
codesign --force --timestamp --sign "$identity" "$dmg"

if $notarize; then
  echo "== Notarize the disk image"
  submit "$dmg"
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
  spctl --assess --type execute --verbose "$app"
fi
echo "wrote $dmg ($(du -h "$dmg" | cut -f1))"

if [[ " $* " == *" --publish "* ]]; then
  $notarize || { echo "--publish needs a notarized image."; exit 1; }
  echo "== Publish v$version on GitHub"
  notes="$here/docs/release-notes/v$version.md"
  if [[ -f "$notes" ]]; then
    gh release create "v$version" "$dmg" --repo tleveque23/separatron --title "$name $version" --notes-file "$notes"
  else
    gh release create "v$version" "$dmg" --repo tleveque23/separatron --title "$name $version" \
      --notes "Open the disk image and drag $name to Applications. Apple silicon Mac with macOS 26 or later."
  fi
fi
