#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the installed native modules. Do not use prebuilt provider debs."""
import concurrent.futures
import hashlib
import json
from pathlib import Path
import re
import runpy
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = ROOT / "packaging"


def inventory(kind):
    if kind == "filesystem":
        items = []
        for name in ("filesystem-resources", "filesystem-additional"):
            items += json.loads((REGISTRY / (name + ".json")).read_text())
    else:
        items = [r for r in json.loads((REGISTRY / "temporal-resources.json").read_text())
                 if r["kind"] == kind]
    required = {"filesystem": 48, "calendar": 31, "clock": 23}[kind]
    if len(items) != required or any(len({r[k] for r in items}) != required
                                     for k in ("resource", "package", "repository", "id")):
        raise RuntimeError("incomplete or duplicate inventory")
    return items


def command(*argv, cwd=None):
    return subprocess.check_output(argv, text=True, timeout=180, cwd=cwd).strip()


def temporal_source(root, record, version):
    name = record["repository"]
    if not re.fullmatch(r"(Clock|Calendar)-[A-Za-z0-9-]+", name):
        raise ValueError(name)
    tag = "v" + version.split("+native", 1)[0]
    if not re.fullmatch(r"v[0-9.]+", tag):
        raise ValueError(tag)
    source = root / name
    # A disposable detached checkout of the provider's installed release.
    # The exact checker revision comes from the release's common gitlink.
    command("git", "clone", "-q", "--depth=1", "--single-branch", "--branch", tag,
            "https://github.com/Infiltrator-Projects/" + name + ".git", source)
    common_url = command("git", "config", "-f", ".gitmodules", "--get",
                         "submodule.common.url", cwd=source)
    if common_url != "https://github.com/Infiltrator-Projects/Libraries.git":
        raise ValueError("unexpected common URL " + common_url)
    command("git", "submodule", "update", "--init", "--depth=1", "--", "common", cwd=source)
    return command("git", "rev-parse", "HEAD", cwd=source)


def filesystem(record, exe):
    path = Path(record["resource"])
    if not path.is_file() or path.is_symlink():
        raise ValueError("driver missing")
    result = dict(sha256=hashlib.sha256(path.read_bytes()).hexdigest(), sectors={}, failures=[])
    extra = {"ofs": 3, "ffs": 3, "pfs3": 1, "vmfs": 1,
             "sysv": 32, "swap0": 15, "swap": 10}.get(record["id"], 0)
    result["additional_selectors"] = extra
    for size in ("512", "4096"):
        try:
            check = subprocess.run([exe, path, record["id"], size], text=True, timeout=180,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            result["sectors"][size] = check.stdout.strip()
            expected = f"{record['id']} sector={size} default and {extra} additional selectors PASS"
            if check.returncode or not check.stdout.rstrip().endswith(expected):
                result["failures"].append(dict(sector=size, code=check.returncode, expected=expected))
        except subprocess.TimeoutExpired:
            result["failures"].append(dict(sector=size, reason="timeout"))
    return result


def main(kind, logs):
    records = inventory(kind)
    versions = dict(line.split("\t") for line in (logs / "installed.tsv").read_text().splitlines())
    if sorted(versions) != sorted(r["package"] for r in records):
        raise RuntimeError("installed inventory mismatch")
    passed = cases = 0
    with tempfile.TemporaryDirectory() as tmp, concurrent.futures.ThreadPoolExecutor(4) as pool:
        work = Path(tmp)
        if kind == "filesystem":
            exe = work / "operations"
            command("cc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
                    "-Iconsumer/defragger/shared/infiltratr-common/include", "consumer/defragger/tests/fs_file_lifecycle.c",
                    "-ldl", "-o", exe)
        else:
            exercise = runpy.run_path(str(ROOT / "tests/functional-temporal.py"))["exercise"]
            sources = {r["repository"]: pool.submit(temporal_source, work, r, versions[r["package"]])
                       for r in records}
        for record in records:
            name = record["repository"]
            row = dict(project=name, version=versions[record["package"]])
            try:
                if kind == "filesystem":
                    wanted = {"ofs": "0.1.32", "ffs": "1.0.39", "pfs3": "1.1.4",
                              "sysv": "1.0.4", "vmfs": "0.4.0"}.get(record["id"])
                    if wanted:
                        command("dpkg", "--compare-versions",
                                row["version"].split("+native")[0], "ge", wanted)
                    row.update(filesystem(record, exe))
                else:
                    row["source"] = sources[name].result()
                    row.update(exercise(record, work, Path(record["resource"]), work))
                if not row["failures"]:
                    passed += 1
                cases += sum(row.get("passed", {}).values())
            except (KeyError, ValueError, OSError, subprocess.SubprocessError) as error:
                row["failures"] = [{"reason": str(error)}]
            print(json.dumps(row), flush=True)
    print(f"{kind} {passed}/{len(records)} passed, {cases} temporal vectors", file=sys.stderr)
    return int(passed != len(records))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], Path(sys.argv[2])))
