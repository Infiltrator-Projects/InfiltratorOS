# SPDX-License-Identifier: GPL-3.0-or-later
# Read the same manifests as the worker, including providers with renamed repositories.
declare -A filesystem_packages=()
while read -r component package; do
    filesystem_packages["$component"]=$package
done < <(python3 - "$1" <<'PY'
import json
from pathlib import Path
import sys

for manifest in ("filesystem-resources.json", "filesystem-additional.json"):
    for entry in json.loads((Path(sys.argv[1]) / manifest).read_text()):
        print("filesystem-" + entry["id"], entry["package"])
PY
)
test "${#filesystem_packages[@]}" -eq 48
