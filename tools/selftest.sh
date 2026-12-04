#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp. Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.separatron.app.savedState
store=/tmp/Separatron-self.store
rm -f $store $store-shm $store-wal
rm -rf ${store:r}.library ${store:r}.library.trash
# In English, so the checks compare known words.
APP_STORE=$store ~/Applications/Separatron.app/Contents/MacOS/Separatron -AppleLanguages "(en)" --selftest
