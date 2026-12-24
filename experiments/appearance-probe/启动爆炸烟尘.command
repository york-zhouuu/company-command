#!/bin/zsh
set -eu
cd -- "${0:A:h}"
exec ./启动墙体实验.command --resolution 1280x820 --disable-vsync res://blast/blast.tscn "$@"
