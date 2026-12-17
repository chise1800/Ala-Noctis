#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
# Use a native Python installation (Windows builders use Cygwin Bash).
if command -v py >/dev/null 2>&1 && py -3.12 -c "import sys" >/dev/null 2>&1; then
    PY=(py -3.12)
elif command -v python >/dev/null 2>&1 && python -c "import sys; assert sys.version_info >= (3, 10) and sys.platform != 'cygwin'" >/dev/null 2>&1; then
    PY=(python)
elif command -v python3 >/dev/null 2>&1 && python3 -c "import sys; assert sys.version_info >= (3, 10) and sys.platform != 'cygwin'" >/dev/null 2>&1; then
    PY=(python3)
elif command -v py >/dev/null 2>&1; then
    PY=(py -3)
else
    echo "Native Python 3 not available" >&2
    exit 1
fi
"${PY[@]}" -c "import sys; print(sys.executable,sys.version)"
"${PY[@]}" -m pip install --disable-pip-version-check -r Unity/Tools/requirements.txt
"${PY[@]}" Unity/Tools/import_godot.py
test -s Unity/Assets/Resources/Ala/flow.json
test -s Unity/Assets/Resources/Ala/scenes.json
test -s Unity/Assets/StreamingAssets/intro.mp4
echo "ALA_CLOUD_ASSETS_READY"
