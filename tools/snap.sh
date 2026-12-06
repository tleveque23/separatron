#!/bin/zsh
# Snapshots of every page in light and dark, with seed data, on a fresh test store.
# Usage: tools/snap.sh            all pages
#        APP_SEED_SELECT="Take Five" tools/snap.sh   show that song in the detail
#        APP_SEED_SELECT=none tools/snap.sh          no song chosen (empty detail)
#        APP_SEED_DRUMS=open tools/snap.sh            drum parts shown (or folded), whatever this Mac remembers
#        APP_SEED_CHORDS=on tools/snap.sh             the chord lane under the tracks, with sample chords
#        APP_SEED_LYRICS=on APP_SEED_POSITION=14 tools/snap.sh   lyrics mode, playhead at 14 s
#        APP_SNAPSHOT_PAGES=all,settings tools/snap.sh
#        APP_LANGUAGE=fr tools/snap.sh   in French (English by default)
#        APP_SNAPSHOT_IMPORT=song.flac tools/snap.sh   also imports it and captures the list (import-*.png)
#        APP_SNAPSHOT_SEPARATE=song.flac APP_SNAPSHOT_PAGES=none tools/snap.sh   imports it with Fast, separates it to the end (separate.png)
set -u
app=~/Applications/Separatron.app/Contents/MacOS/Separatron
store=/tmp/Separatron-test.store
shots=/tmp/Separatron-shots
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/com.separatron.app.savedState
# Seed data only fills an empty store, so start from nothing.
rm -f $store $store-shm $store-wal
rm -rf ${store:r}.library ${store:r}.library.trash
rm -rf $shots
APP_STORE=$store APP_SEED=1 APP_SNAPSHOT=$shots $app -AppleLanguages "(${APP_LANGUAGE:-en})"
