#!/bin/bash
# Records the demo video for the site.
# Expects TVCap to be showing Settings on its first row.
#   TVCAP_DATA  TVCap's data folder (default: ~/Library/Application Support/TVCap)
set -e
cd "$(dirname "$0")"
out=site/demo/demo.mov
t() { ./tvcap "$@" >/dev/null; }
data="${TVCAP_DATA:-$HOME/Library/Application Support/TVCap}"
keep="$data/.demo-backup"
mkdir -p "$keep" && cp "$data/shortcuts.json" "$keep/" && mv "$data/macros" "$keep/macros"
trap 'rm -rf "$data/macros"; mv "$keep/macros" "$data/macros"; mv "$keep/shortcuts.json" "$data/shortcuts.json"; rmdir "$keep"' EXIT
mkdir "$data/macros"
jq -n '[{name:"TV",open:"com.apple.TVWatchList",key:"1"},{name:"Music",open:"com.apple.TVMusic",key:"2"},{name:"Photos",open:"com.apple.TVPhotos",key:"3"},{name:"Podcasts",open:"com.apple.podcasts",key:"4"},{name:"Settings",open:"com.apple.TVSettings",key:"5"}]' > "$data/shortcuts.json"
jq -n '{open:"com.apple.TVWatchList",wait:4,steps:[{action:"tap",key:"down",t:0},{action:"tap",key:"down",t:0.6},{action:"tap",key:"right",t:1.2}]}' > "$data/macros/Top 10 row.json"
jq -n '{open:"com.apple.TVSettings",wait:3,steps:[{action:"tap",key:"down",t:0},{action:"tap",key:"select",t:0.6}]}' > "$data/macros/Open Settings.json"
D=com.matthewlyle.tvcap
was_palette=$(defaults read $D editor.palette 2>/dev/null || echo Auto); was_frame=$(defaults read $D editor.frame 2>/dev/null || echo 0)
trap 'defaults write $D editor.palette "$was_palette"; defaults write $D editor.frame -int "$was_frame"; rm -rf "$data/macros"; mv "$keep/macros" "$data/macros"; mv "$keep/shortcuts.json" "$data/shortcuts.json"; rmdir "$keep"' EXIT
defaults write $D editor.palette None; defaults write $D editor.frame -int 2
# `show` would bring TVCap to the front, where typed keys become presses on the TV.
shot="${TMPDIR:-/tmp}/shot.png"
rm -f "$shot" "${shot%.png} edited.png"
t sidebar remote; sleep 1
t demo start "$PWD/$out"; sleep 1.5
t key down; sleep 1.1
t key down; sleep 1.1
t key down; sleep 1.3
t key up; sleep 1.6
t snap "$shot"; sleep 2.6
t edit "$shot"; sleep 2.2
t editor backdrop lagoon; sleep 1.6
t editor frame tv; sleep 1.6
t editor box 1052 352 1848 416; sleep 1.5
t editor label 700 384 Move this up; sleep 2.2
t editor save; sleep 2.4
t editor close; sleep 1.6
clip="${TMPDIR:-/tmp}/clip.mov"
rm -f "$clip" "$clip.events.json" "${clip%.mov} edited.mov"
t rec start "$clip"; sleep 1.2
t key down; sleep 1.1
t key down; sleep 1.1
t key up; sleep 1.1
t key up; sleep 1.4
t rec stop; sleep 2.4
t edit "$clip"; sleep 2.6
t editor trim 1 4.5; sleep 1.8
t editor play; sleep 3.6
t editor save; sleep 1.8
t editor close; sleep 1.6
./tvcap demo stop
