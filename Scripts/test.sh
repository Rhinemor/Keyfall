#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
options=(-target "$(uname -m)-apple-macosx14.0" -swift-version 5 -whole-module-optimization)
resources="$PWD/Resources"
if [[ -n "$KEYFALL_RESOURCES" ]]; then resources="$KEYFALL_RESOURCES"; fi
core=(Sources/{Score,GeneralMIDI,Instruments,Audio,Transport,Geometry}.swift)
# Match an app launched by Finder even when the developer shell inherited a
# much higher open-file limit. The limit change stays in this subshell.
test_keyfall_audio() (
    local initial
    initial="$(ulimit -Sn)"
    if [[ "$initial" == unlimited || "$initial" -gt 256 ]]; then ulimit -Sn 256; fi
    "$@"
)
swiftc "${options[@]}" "${core[@]}" Tests/CoreChecks.swift -o .build/corechecks
.build/corechecks "$resources"/*.mid "$@"
swiftc "${options[@]}" Sources/{MIDIInput,Score}.swift Tests/Keyboard.swift -o .build/keyboard
.build/keyboard
swiftc "${options[@]}" "${core[@]}" Sources/{Controls,Scene,PlayerViews,Panels,VoiceChooser,Mixer,Songs}.swift Tests/Views.swift -o .build/viewtest
.build/viewtest "$resources" .build
swiftc "${options[@]}" "${core[@]}" Sources/Preparation.swift Tests/Library.swift -o .build/library
swiftc "${options[@]}" "${core[@]}" Tests/Playback.swift -o .build/playcheck
if [[ -d "$HOME/Music/Logic Pro Library.bundle/Plug-In Settings/Sampler" ]]; then
    test_keyfall_audio .build/library "$resources" --logic "$@"
    test_keyfall_audio .build/playcheck "$resources" --logic
else
    test_keyfall_audio .build/library "$resources"
fi
test_keyfall_audio .build/playcheck "$resources"
swiftc "${options[@]}" -O "${core[@]}" Sources/Preparation.swift Tests/Transitions.swift -o .build/transitions
test_keyfall_audio .build/transitions "$resources"
if [[ "$ALL_VOICES" == "1" ]]; then
    swiftc "${options[@]}" -O "${core[@]}" Tests/Voices.swift -o .build/voices
    if [[ -d "$HOME/Music/Logic Pro Library.bundle/Plug-In Settings/Sampler" ]]; then
        test_keyfall_audio .build/voices > .build/logic-voices.log || { grep -E '^FAIL|^Tested' .build/logic-voices.log; exit 1; }
        tail -1 .build/logic-voices.log
    fi
    test_keyfall_audio .build/voices --gm > .build/gm-voices.log || { grep -E '^FAIL|^Tested' .build/gm-voices.log; exit 1; }
    tail -1 .build/gm-voices.log
fi
