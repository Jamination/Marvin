# This part is deterministic and runs even in a shallow clone.
set -eu
cd "$(dirname "$0")/../.."
python3 bench/game/test_check.py
if [ "$(uname -m)" = x86_64 ]; then
    python3 bench/game/check.py --marvin "$1" --codegen-only
fi
