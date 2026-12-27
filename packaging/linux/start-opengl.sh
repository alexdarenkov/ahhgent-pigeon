#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec ./Agent-Klyuv.x86_64 --rendering-method gl_compatibility --rendering-driver opengl3 "$@"
