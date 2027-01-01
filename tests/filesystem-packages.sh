# SPDX-License-Identifier: GPL-3.0-or-later
# Read the same manifests as the worker, including providers with renamed repositories.
declare -A filesystem_packages=()
declare -A filesystem_modules=()
while IFS=$'\t' read -r component package resource; do
    [[ $resource == /System/Libraries/Filesystems/*.so ]]
    filesystem_packages["$component"]=$package
    filesystem_modules["$component"]=$resource
done < <(python3 - "$1" <<'PY'
import json
from pathlib import Path
import sys

for manifest in ("filesystem-resources.json", "filesystem-additional.json"):
    for entry in json.loads((Path(sys.argv[1]) / manifest).read_text()):
        print("filesystem-" + entry["id"], entry["package"], entry["resource"], sep="\t")
PY
)
test "${#filesystem_packages[@]}" -eq 48
