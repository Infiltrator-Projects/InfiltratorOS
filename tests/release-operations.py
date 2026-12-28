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


def filesystem_releases(records):
    # Compare the two inventories before loading any installed driver.
    # Native packages have different ELF hashes from portable packages.
    # Compare release versions, then record each installed digest below.
    pins = ROOT / "consumer/defragger/tests/qualified-releases.tsv"
    minimum = {}
    for line in pins.read_text().splitlines():
        repo, ident, tag, digest, asset, source, binary = line.split("\t")
        if repo in minimum or not re.fullmatch(r"v[0-9]+([.][0-9]+){2}", tag):
            raise ValueError(f"Invalid filesystem release for {repo}")
        if not all(re.fullmatch(r"[0-9a-f]{64}", value) for value in (digest, binary)):
            raise ValueError(f"Invalid filesystem digests for {repo}")
        if not re.fullmatch(r"[0-9a-f]{40}", source):
            raise ValueError(f"Invalid filesystem source revision for {repo}")
        minimum[repo] = (ident, tag[1:], source)
    if {repo: ident for repo, (ident, _, _) in minimum.items()} != {
            r["repository"]: r["id"] for r in records}:
        raise ValueError("Filesystem inventory differs from the pinned Common V2 consumer")
    return minimum


def filesystem(record, exe, version, pin):
    path = Path(record["resource"])
    if not path.is_file() or path.is_symlink():
        raise ValueError("driver missing")
    result = dict(sha256=hashlib.sha256(path.read_bytes()).hexdigest(), sectors={}, failures=[])
    # Source-first installers build the ELF on this host. Verify against
    # the installed package's own digest when supplied. Retain evidence
    # of older packaging conventions that do not publish these fields.
    fields = command("dpkg-query", "-W",
                     "-f=rev=${X-Infiltrator-Source-Revision}\\nhash=${X-Infiltrator-Resource-SHA256}\\n",
                     record["package"])
    source = dict(line.split("=", 1) for line in fields.splitlines())
    if source["hash"] and source["hash"] != result["sha256"]:
        raise ValueError("Installed filesystem module differs from its package digest")
    if source["rev"]:
        if not re.fullmatch(r"[0-9a-f]{40}", source["rev"]):
            raise ValueError("Unexpected installed source revision")
        if version.split("+native")[0] == pin[1] and source["rev"] != pin[2]:
            raise ValueError("Installed source revision differs from pinned release")
    result["source_revision"] = source["rev"] or None
    result["package_digest_verified"] = bool(source["hash"])
    result["pinned_source_match"] = source["rev"] == pin[2] if source["rev"] else None
    extra = {"ofs": 3, "ffs": 3, "pfs3": 1, "vmfs": 1,
             "cpm": 3, "hfsplus": 5, "qnx6": 7, "minix1": 1, "minix2": 1,
             "sysv": 32, "swap0": 15, "swap": 10}.get(record["id"], 0)
    result["additional_selectors"] = extra
    for size in ("512", "512e", "4096"):
        logical = 512 if size == "512e" else int(size)
        physical = 4096 if size == "512e" else logical
        try:
            check = subprocess.run([exe, path, record["id"], size], text=True, timeout=180,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            result["sectors"][size] = check.stdout.strip()
            expected = f"{record['id']} sector={size} default and {extra} additional selectors PASS"
            excluded = 6 if record["id"] == "qnx6" and size == "4096" else 0
            rejected = check.stdout.count("incompatible block/sector geometry rejected without writes PASS")
            result.setdefault("geometry", {})[size] = dict(
                logical=logical, physical=physical, compatible=1 + extra - excluded, expected_rejections=excluded, observed_rejections=rejected)
            nested = record["id"] in {"ofs", "ffs", "pfs3", "sfs", "sfs2"}
            expected_trees = 1 + extra if nested else 0
            trees = check.stdout.count("nested-remount-pass ")
            result["geometry"][size]["nested_remounts"] = trees
            native = {"ffs": logical, "udf": max(2048, logical)}.get(record["id"])
            geometry_ok = True
            prefix = {"pfs3": 8, "sfs": 31, "sfs2": 31}.get(record["id"])
            if prefix:
                observed = [int(n) for n in re.findall(r"directory-prefix=(\d+) ", check.stdout)]
                result["geometry"][size]["entries_before_kernel"] = observed
                geometry_ok = observed == [prefix] * expected_trees
            if native:
                widths = [int(n) for n in re.findall(r"native-block=(\d+) ", check.stdout)]
                result["geometry"][size]["block_bytes"] = widths
                geometry_ok = widths == [native] * (1 + extra)
            if record["id"] == "omfs":
                widths = [int(n) for n in re.findall(r"omfs-system=(\d+) ", check.stdout)]
                result["geometry"][size]["system_blocks"] = widths
                geometry_ok = widths == [max(2048, logical)]
            if record["id"] == "hfs":
                offsets = [int(n) for n in re.findall(r"hfs-bitmap=(\d+) ", check.stdout)]
                result["geometry"][size]["bitmap_offsets"] = offsets
                geometry_ok = len(offsets) == 1 and offsets[0] >= 4096
            if (check.returncode or not geometry_ok or rejected != excluded or trees != expected_trees
                    or not check.stdout.rstrip().endswith(expected)):
                result["failures"].append(dict(sector=size, code=check.returncode, expected=expected,
                                               expected_remounts=expected_trees, observed_remounts=trees))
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
            minimum = filesystem_releases(records)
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
                    wanted = minimum[name][1]
                    command("dpkg", "--compare-versions",
                            row["version"].split("+native")[0], "ge", wanted)
                    row["minimum_version"] = wanted
                    row.update(filesystem(record, exe, row["version"], minimum[name]))
                else:
                    row["source"] = sources[name].result()
                    row.update(exercise(record, work, Path(record["resource"]), work))
                if not row["failures"]:
                    passed += 1
                cases += sum(row.get("passed", {}).values())
            except (KeyError, ValueError, OSError, subprocess.SubprocessError) as error:
                row["failures"] = [{"reason": str(error)}]
            print(json.dumps(row), flush=True)
    if kind == "filesystem":
        print(f"filesystem {passed}/{len(records)} passed", file=sys.stderr)
    else:
        print(f"{kind} {passed}/{len(records)} passed, {cases} temporal vectors", file=sys.stderr)
    return int(passed != len(records))


if __name__ == "__main__":
    if sys.argv[1:] == ["--check-filesystem-inventory"]:
        print(f"Validated {len(filesystem_releases(inventory('filesystem')))} native filesystem release requirements")
    else:
        sys.exit(main(sys.argv[1], Path(sys.argv[2])))
