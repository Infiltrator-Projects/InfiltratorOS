#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise extracted, trusted packages against anonymous regular files.

Use one process per module and sector size. Missing format profiles are
recorded separately. Use each filesystem's media suite for those modules.
"""
import argparse
import hashlib
import json
from pathlib import Path
import resource
import subprocess
import tempfile


# These providers have no default formatter. A rejected format request is
# insufficient evidence of a working reader. Run the real provider tests
# against the selected *package* instead of the build tree's own module.
MEDIA_DRIVERS = {
    "ADFS": "adfs", "Bcachefs": "bcachefs", "BeFS": "befs", "F2FS": "f2fs",
    "FOS": "fosfat", "GFS2": "gfs2", "HPFS": "hpfs", "JFS": "jfs",
    "NILFS2": "nilfs2", "OCFS2": "ocfs2", "OMFS": "omfs", "QNX6": "qnx6",
    "ReiserFS": "reiserfs", "UDF": "udf", "VMFS": "vmfs", "VMFS6": "vmfs6",
}


def media_check(sources, name, module, work):
    project = (sources / name).resolve(strict=True)
    driver = MEDIA_DRIVERS[name.removeprefix("Filesystem-")]
    src = project / "tests" / ("test_" + driver + ".c")
    output = work / ("test-" + driver)
    log = []

    def run(command):
        result = subprocess.run(command, capture_output=True, text=True, cwd=work, timeout=180)
        log.append((result.stdout + result.stderr).strip())
        if result.returncode:
            raise RuntimeError(" ".join(map(str, command)) + "\n" + log[-1])

    run(["cc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror", "-UNDEBUG",
         "-I", project / "Libraries/include", src, "-o", output, "-ldl", "-pthread"])
    args = []
    if driver == "udf":
        # Use an external formatter only to prepare a disposable test volume.
        tree = work / "udf"
        (tree / "dir").mkdir(parents=True)
        (tree / "dir/child").write_bytes(b"yes")
        payload = tree / "proof.bin"
        payload.write_bytes(bytes((37*i+i//1024+11) & 255 for i in range(65573)))
        image = work / "udf.img"
        run(["genisoimage", "-quiet", "-udf", "-V", "V2UDF", "-o", image, tree])
        args = [image, payload]
    run([output, module.resolve(strict=True), *args])
    return "\n".join(line for line in log if line)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("packages", type=Path)
    parser.add_argument("libraries", type=Path)
    parser.add_argument("--only", action="append")
    parser.add_argument("--readback", type=Path, help="second extracted tree for read-only interchange checks")
    parser.add_argument("--sources", type=Path,
                        help="checkout parent for the 16 provider media suites without a formatter")
    args = parser.parse_args()
    base = Path(__file__).resolve().parents[1]
    modules = []
    for suffix in ("resources","additional"):
        modules.extend(json.loads((base / "packaging" / f"filesystem-{suffix}.json").read_text()))
    names = {r["repository"] for r in modules}
    if not names or len(names) != len(modules) or len({m["id"] for m in modules}) != len(modules):
        parser.error("Empty or duplicate filesystem inventory")
    if args.only and not set(args.only).issubset(names):
        parser.error("Unknown repository")
    failed = False
    with tempfile.TemporaryDirectory() as tmp:
        exe = Path(tmp) / "fs-check"
        subprocess.run(["cc","-std=c11","-O2","-Wall","-Wextra","-Wpedantic","-Werror",
                        "-I",args.libraries/"include",Path(__file__).with_suffix(".c"),
                        "-o",exe,"-ldl"],check=True)
        resource.setrlimit(resource.RLIMIT_CORE,(0,0))
        for r in sorted(modules,key=lambda m:m["repository"]):
            name = r["repository"]
            if args.only and name not in args.only:
                continue
            module = args.packages / name / r["resource"].lstrip("/")
            if r.get("kind") == "documentation" or module.suffix != ".so":
                print(json.dumps(dict(project=name,error="No runtime module in manifest")), flush=True)
                failed = True
                continue
            if not module.is_file() or module.is_symlink():
                print(json.dumps(dict(project=name,error="Missing module")),flush=True)
                failed = True
                continue
            digest = hashlib.sha256(module.read_bytes()).hexdigest()
            peers, metadata = [], {}
            if args.readback:
                peer = args.readback / name / r["resource"].lstrip("/")
                if not peer.is_file() or peer.is_symlink():
                    print(json.dumps(dict(project=name,error="Missing readback module")),flush=True)
                    failed = True
                    continue
                peers.append(peer.resolve())
                metadata["readback_sha256"] = hashlib.sha256(peer.read_bytes()).hexdigest()
            if args.sources and name.removeprefix("Filesystem-") in MEDIA_DRIVERS:
                # The provider test runs both sector sizes internally. Do not
                # count the same test twice or claim formatter interoperability.
                result = dict(project=name, sha256=digest, suite="provider-media",
                              default_format=False, status=0)
                try:
                    with tempfile.TemporaryDirectory(dir=tmp) as media:
                        result["operations"] = media_check(args.sources, name, module, Path(media))
                    if peers:
                        # The same fixtures are read independently by each binary.
                        with tempfile.TemporaryDirectory(dir=tmp) as media:
                            result["peer_operations"] = media_check(args.sources, name, peers[0], Path(media))
                        result.update(metadata)
                except (OSError, RuntimeError, subprocess.SubprocessError) as exc:
                    failed = True
                    result.update(status=1, error=str(exc))
                print(json.dumps(result), flush=True)
                continue
            for sector in (512,4096):
                try:
                    run = subprocess.run([exe,module.resolve(),r["id"],str(sector),*peers],
                                         capture_output=True, text=True, timeout=90, cwd=tmp)
                    code, log = run.returncode,(run.stdout+run.stderr).strip()
                except subprocess.TimeoutExpired:
                    code, log = 124,"Timed out"
                failed |= code != 0
                print(json.dumps(dict(project=name,sector=sector,sha256=digest,
                                      status=code,operations=log,**metadata)),flush=True)
    return int(failed)

if __name__ == "__main__":
    raise SystemExit(main())
