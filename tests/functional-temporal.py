#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run each project's own release checks against its delivered module.

A source directory holds checkouts named as in temporal-resources.json, at
the tested release with their pinned common submodule. The package directory
contains one extracted root per repository. No elevated permissions needed.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

def field(value):
    if value is None:
        return "__NULL__"
    return value if isinstance(value, str) else json.dumps(value, allow_nan=False)

def exercise(record, sources, binary, work):
    name = record["repository"]
    src = sources / name
    spec = json.loads((src / "SOURCE-MANIFEST.json").read_text())
    calendar = record["kind"] == "calendar"
    native_contract = spec.get("language", spec.get("standard")) == "C++20"
    if native_contract and calendar:
        if (spec["provider"], spec["abi"]) != (record["id"], "infiltratr_temporal_calendar_provider_v1"):
            raise ValueError("calendar manifest differs from installer")
    elif (spec["id"], spec["name"]) != (record["id"], record["name"]):
        raise ValueError("manifest identity differs from installer")
    if binary.is_symlink() or not binary.is_file():
        raise ValueError("missing packaged module")
    common = src / "common"
    identity = subprocess.check_output(["git", "-C", common, "rev-parse", "HEAD"], text=True).strip()
    pinned = subprocess.check_output(["git", "-C", src, "rev-parse", "HEAD:common"], text=True).strip()
    if identity != pinned:
        raise ValueError("provider test driver revision mismatch")
    if native_contract:
        if spec["common_revision"] != pinned:
            raise ValueError("manifest does not match pinned common revision")
        # Current releases ship compiled contract and model tests in the provider.
        # Both targets load TEST_MODULE, including paths containing spaces.
        result = subprocess.run(
            ["make", "-s", "verify-installed", "conformance", "TEST_MODULE=" + str(binary.resolve())],
            cwd=src, env=dict(os.environ, LC_ALL="C.UTF-8", LANGUAGE="en_US"),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=180)
        if result.returncode:
            raise ValueError("installed provider checks failed: " + result.stdout[-1000:])
        return dict(project=name, sha256=hashlib.sha256(binary.read_bytes()).hexdigest(),
                    passed={"verify-installed": 1, "conformance": 1}, failures=[],
                    driver=identity, output=result.stdout.strip()[-1000:])

    # Older releases ship JSON vectors and use the checker from their common revision.
    compiler, language, suffix = ("c++", "c++17", "cpp") if calendar else ("cc", "c11", "c")
    source = common / (record["kind"] + "-tools") / ("provider_check." + suffix)
    exe = work / (record["kind"] + "-" + identity)
    if not exe.exists():
        subprocess.run([compiler, "-O2", "-Wall", "-Wextra", "-Werror", "-Wpedantic",
                        "-std=" + language, "-I", common / "include", source, "-ldl", "-o", exe],
                       check=True, timeout=90)
    counts, failures = {}, []
    for suite in ("reference", "accuracy", "authority"):
        path = src / "tests" / (suite + "-cases.json")
        if suite == "authority" and not path.exists():
            continue
        cases = json.loads(path.read_text())
        if not cases:
            raise ValueError("empty " + suite + " vector set")
        counts[suite] = 0
        for i, case in enumerate(cases):
            argv = [exe, binary, spec["id"], spec["name"], case["op"]]
            argv.extend(field(v) for v in case["args"] + case["expected"])
            try:
                result = subprocess.run(argv, env=dict(os.environ, LC_ALL="C.UTF-8", LANGUAGE="en_US"),
                                        capture_output=True, text=True, timeout=12)
                if result.returncode == 0:
                    counts[suite] += 1
                    continue
                reason = (result.stderr or result.stdout or str(result.returncode))[:400]
            except subprocess.TimeoutExpired:
                reason = "timeout"
            failures.append(dict(suite=suite, index=i, op=case["op"], reason=reason))
    return dict(project=name, sha256=hashlib.sha256(binary.read_bytes()).hexdigest(),
                passed=counts, failures=failures, driver=identity)

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("sources", type=Path)
    p.add_argument("packages", type=Path)
    p.add_argument("--only", action="append", default=[])
    args = p.parse_args()
    registry = Path(__file__).resolve().parents[1] / "packaging/temporal-resources.json"
    entries = json.loads(registry.read_text())
    chosen = {item["repository"] for item in entries}
    if not entries or len(chosen) != len(entries) or set(args.only) - chosen:
        p.error("check the inventory or selected project names")
    failed = False
    with tempfile.TemporaryDirectory() as d:
        for record in entries:
            name = record["repository"]
            if args.only and name not in args.only:
                continue
            try:
                binary = args.packages / name / record["resource"].lstrip("/")
                row = exercise(record, args.sources, binary, Path(d))
            except (KeyError, OSError, ValueError, subprocess.SubprocessError) as exc:
                row = dict(project=name, failures=[dict(reason=str(exc))])
            print(json.dumps(row), flush=True)
            failed |= bool(row["failures"])
    return int(failed)

if __name__ == "__main__":
    sys.exit(main())
