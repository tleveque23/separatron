#!/bin/zsh
# Builds Separatron and installs it to ~/Applications/Separatron.app.
# Build products live in ~/Library/Developer/Separatron, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
#
# APP_DEST=<folder> builds the app there instead of ~/Applications (tools/release.sh).
# SIGN_IDENTITY=<name> signs with that certificate. A Developer ID one adds the
# hardened runtime and a secure timestamp, which notarization needs.
set -euo pipefail
here=${0:A:h}
name="Separatron"
scratch="$HOME/Library/Developer/$name/build"
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# Sign with your Apple Development certificate when you have one (Xcode >
# Settings > Accounts). Otherwise sign ad hoc, which is fine for your own Mac.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

swift build -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error|warning|Build complete" | grep -v "^\[" || true
bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error" | head -20
  exit 1
fi

dest="${APP_DEST:-$HOME/Applications}"
app="$dest/$name.app"
mkdir -p "$dest"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
cp "$bin" "$app/Contents/MacOS/$name"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
# The icon: Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
# FretBinder's icon, for About and What's New.
cp -X "$here/Icon/FretBinder.png" "$app/Contents/Resources/"
# The app's license, and the licenses of what it includes (THIRD-PARTY-NOTICES.md).
mkdir -p "$app/Contents/Resources/Licenses"
cp -X "$here/LICENSE" "$here/THIRD-PARTY-NOTICES.md" "$here"/Licenses/*.txt "$app/Contents/Resources/Licenses/"
# Translations: Localization/Localizable.xcstrings -> <lang>.lproj/Localizable.strings.
xcrun xcstringstool compile "$here/Localization/Localizable.xcstrings" --output-directory "$app/Contents/Resources" >/dev/null
# Why the tuner needs the microphone, in the question macOS asks.
xcrun xcstringstool compile "$here/Localization/InfoPlist.xcstrings" --output-directory "$app/Contents/Resources" >/dev/null
# The separation worker, run by the app with its own Python runtime.
cp "$here/Worker/separatron_worker.py" "$here/Worker/separatron_chords.py" "$here/Worker/separatron_lyrics.py" "$here/Worker/separatron_download.py" "$here/Worker/separatron_beats.py" "$here/Worker/separatron_guitar.py" "$app/Contents/Resources/"
# A stand-in for Xcode's install_name_tool, which uv calls: no command line tools needed.
mkdir -p "$app/Contents/Resources/bin"
cp "$here/Worker/install_name_tool" "$app/Contents/Resources/bin/"
# uv, which installs the engine's Python and packages: nothing to install with Homebrew.
uv="${UV_BINARY:-$(command -v uv || true)}"
[[ -x "$uv" ]] || { echo "build failed: uv not found (brew install uv, or set UV_BINARY)"; exit 1; }
cp "${uv:A}" "$app/Contents/Helpers/uv"
chmod 755 "$app/Contents/Helpers/uv"
xattr -cr "$app"
sign_flags=()
[[ "$identity" == "Developer ID Application:"* ]] && sign_flags=(--options runtime --timestamp)
# The helper first, then the app around it (no --deep).
codesign --force "${sign_flags[@]}" --sign "$identity" "$app/Contents/Helpers/uv" 2>&1 | grep -v "replacing existing signature" || true
# With the hardened runtime, the microphone (the tuner) needs an entitlement.
codesign --force "${sign_flags[@]}" --entitlements "$here/Separatron.entitlements" --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
