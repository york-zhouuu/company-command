#!/bin/zsh
set -eu
cd -- "${0:A:h}/wall"
if [[ -x /Applications/Godot.app/Contents/MacOS/Godot ]]; then
    exec /Applications/Godot.app/Contents/MacOS/Godot --path "$PWD" "$@"
fi
exec godot --path "$PWD" "$@"
