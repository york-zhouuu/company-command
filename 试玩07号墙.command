#!/bin/zsh
set -eu
cd -- "${0:A:h}/experiments/appearance-probe"
exec ./启动连续炮击.command
