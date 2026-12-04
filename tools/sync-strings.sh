#!/bin/zsh
# Adds every localizable string in the code to Localization/Localizable.xcstrings
# (English source), then lists the keys that still need a French translation.
# Usage: tools/sync-strings.sh
set -euo pipefail
here=${0:A:h:h}
derived="$HOME/Library/Developer/Separatron/xcode"
rm -rf "$derived/Build/Intermediates.noindex"
xcodebuild -project "$here/Separatron.xcodeproj" -scheme Separatron -derivedDataPath "$derived" build 2>&1 | grep -E "error:|BUILD FAILED" && exit 1
find "$derived/Build/Intermediates.noindex" -name "*.stringsdata" -print0 \
  | xargs -0 xcrun xcstringstool sync "$here/Localization/Localizable.xcstrings" --stringsdata
python3 - "$here/Localization/Localizable.xcstrings" <<'PY'
import json, sys
strings = json.load(open(sys.argv[1]))["strings"]
todo = [k for k, v in strings.items() if v.get("shouldTranslate", True) and "fr" not in v.get("localizations", {})]
stale = [k for k, v in strings.items() if v.get("extractionState") == "stale"]
print(f"{len(strings)} strings, {len(todo)} without French, {len(stale)} no longer used")
for key in todo: print("  fr missing:", key)
for key in stale: print("  stale:", key)
PY
