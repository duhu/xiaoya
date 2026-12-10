#!/bin/sh
set -eu
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
exec /usr/bin/env python3 -B "$SCRIPT_DIR/release_flow.py" "$@"
