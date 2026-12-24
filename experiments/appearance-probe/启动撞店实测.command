#!/bin/zsh
set -eu
cd -- "${0:A:h}"
exec ./启动墙体实验.command --disable-vsync res://impact/impact.tscn -- "$@"
